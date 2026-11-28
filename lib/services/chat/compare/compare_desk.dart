// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Compare mode: a turn writes two replies to the very same request, the
// user prefers one, corrects one, or turns both down, and what they decided
// is kept for training (comparison_record.dart).
//
// The desk owns everything between "the request is ready" and "this is the
// reply". The turn waits on [run] BEFORE its reply bubble exists, so a
// stopped or abandoned comparison leaves nothing half-written, and the
// passes after a reply (Pockets, the scene sheet, position, the clock) run
// once, for the reply that was chosen.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/services/chat/compare/comparison_log.dart';
import 'package:front_porch_ai/services/chat/compare/comparison_reasons.dart';
import 'package:front_porch_ai/services/chat/compare/comparison_record.dart';
import 'package:front_porch_ai/services/image/comfy_gguf_city96_gate.dart'
    show kCity96NoAsk;
import 'package:front_porch_ai/services/llm_service.dart';
import 'package:front_porch_ai/utils/think_tags.dart';

/// [raw] cut where the chat's own reply loop would cut it: at the first stop
/// string to finish, looking only after a closed think block (a model
/// drafts "Name:" lines while it thinks).
String cutAtStops(String raw, List<String> stops) {
  if (stops.isEmpty) return raw;
  final lower = raw.toLowerCase();
  var from = 0;
  final open = lower.indexOf('<think>');
  if (open >= 0) {
    final close = lower.indexOf('</think>', open);
    if (close < 0) return raw;
    from = close + '</think>'.length;
  }
  int? cut;
  var firstEnd = raw.length + 1;
  for (final stop in stops) {
    if (stop.isEmpty) continue;
    final at = raw.indexOf(stop, from);
    if (at >= 0 && at + stop.length < firstEnd) {
      firstEnd = at + stop.length;
      cut = at;
    }
  }
  return cut == null ? raw : raw.substring(0, cut);
}

/// Whether the turn now running was started from the phone web app (the
/// zone its calls are wrapped in, see [kCity96NoAsk]). Nobody there can
/// answer a comparison on this screen, so such a turn is written the usual
/// way.
bool startedAwayFromThisScreen() => Zone.current[kCity96NoAsk] == true;

/// One reply while it is being written, and once it is whole.
class CompareDraft {
  String _received = '';

  /// The reply so far, thinking included, cut at the chat's stops.
  String raw = '';
  bool done = false;

  /// `complete`, `cancelled`, or `error: …`.
  String ended = 'complete';

  /// What the model's stream threw, when it did.
  Object? error;
  int thinkMs = 0;
  int writeMs = 0;
  DateTime? _thinkFrom;

  bool get failed => ended != 'complete';
  String get thinking => splitMessageForEdit(raw).thinking;
  String get visible => splitMessageForEdit(raw).body.trim();
  bool get stillThinking =>
      !done && _thinkFrom != null && thinkMs == 0 && visible.isEmpty;

  ComparisonCandidate toCandidate() => ComparisonCandidate(
    raw: raw,
    thinkMs: thinkMs,
    writeMs: writeMs,
    ended: ended,
  );
}

/// The two replies the user is choosing between.
class PendingComparison {
  PendingComparison({
    required this.shownLeft,
    required this.round,
    required this.characterName,
    required this.facts,
  });

  final List<CompareDraft> drafts = [CompareDraft(), CompareDraft()];

  /// The candidate shown first (left, or on top). Drawn at random, so
  /// neither side means "the first one written".
  final int shownLeft;

  /// 1, or more after "both bad".
  final int round;
  final String characterName;

  /// What the scene had settled, to name a slip by.
  final List<String> facts;

  /// The candidates in the order they are shown.
  List<int> get order => [shownLeft, 1 - shownLeft];

  /// Both replies are whole: a decision can be taken.
  bool get ready => drafts.every((d) => d.done);
  bool get identical => ready && drafts[0].raw.trim() == drafts[1].raw.trim();
}

/// What the user decided.
class ComparisonDecision {
  const ComparisonDecision({
    required this.outcome,
    this.chosen,
    this.strong = false,
    this.corrected,
    this.slips = const [],
    this.reasons = const [],
    this.note = '',
  });

  final ComparisonOutcome outcome;
  final int? chosen;
  final bool strong;

  /// The corrected visible text, for [ComparisonOutcome.fixed].
  final String? corrected;
  final List<ComparisonSlip> slips;
  final List<String> reasons;
  final String note;
}

/// Thrown out of [CompareDesk.run] when the turn was stopped or left.
class ComparisonAbandoned implements Exception {
  const ComparisonAbandoned();
  @override
  String toString() => 'The comparison was left before a reply was chosen.';
}

/// What the turn knows that the record needs.
class CompareContext {
  const CompareContext({
    required this.chatId,
    required this.position,
    required this.characterId,
    required this.characterName,
    required this.regenerate,
    required this.model,
    required this.backend,
    required this.thinkingOn,
    required this.appVersion,
    required this.stops,
    required this.cancel,
    this.state = const {},
    this.facts = const [],
    this.onWritten,
  });

  final String chatId;
  final int position;
  final String characterId;
  final String characterName;
  final bool regenerate;
  final String model;
  final String backend;
  final bool thinkingOn;
  final String appVersion;
  final List<String> stops;

  /// Calls both requests off.
  final LlmRequestCancel cancel;
  final Map<String, dynamic> state;
  final List<String> facts;

  /// Both replies are written and the model is idle while the user reads.
  final VoidCallback? onWritten;
}

class CompareDesk extends ChangeNotifier {
  CompareDesk({
    required this.log,
    DateTime Function()? now,
    bool Function()? leftFirst,
  }) : _now = now ?? DateTime.now,
       _leftFirst = leftFirst ?? (() => DateTime.now().microsecond.isEven);

  final ComparisonLog log;
  final DateTime Function() _now;
  final bool Function() _leftFirst;

  PendingComparison? _pending;
  CompareContext? _context;
  Completer<ComparisonDecision>? _decision;
  final _reading = <StreamSubscription<String>>[];
  final _bodies = <Map<String, dynamic>>[];
  DateTime? _readyAt;
  Timer? _tick;
  ComparisonRecord Function(String landed)? _commit;
  int _chosenThinkMs = 0;

  /// The comparison waiting on the user, or null.
  PendingComparison? get pending => _pending;

  /// The request body a reply was sent with, as the service encoded it.
  /// Handed to both requests of a compared turn.
  void noteBody(Map<String, dynamic> body) =>
      _bodies.add(comparisonBodyWithoutImages(body));

  // Rebuilding two panes of rendered text on every token is too much; the
  // card is told at most twelve times a second while replies stream.
  void _told() {
    _tick ??= Timer(const Duration(milliseconds: 80), () {
      _tick = null;
      notifyListeners();
    });
  }

  void _read(Stream<String> stream, CompareDraft draft, CompareContext turn) {
    final from = _now();
    void finish(String ended, [Object? error]) {
      if (draft.done) return;
      draft
        ..done = true
        ..ended = ended
        ..error = error
        ..writeMs = _now().difference(from).inMilliseconds;
      final pending = _pending;
      if (pending != null && pending.ready) {
        _readyAt = _now();
        turn.onWritten?.call();
        // Neither could be written: the turn fails as any reply would,
        // with the model's own error.
        final decision = _decision;
        final failed = pending.drafts.every(
          (d) => d.error != null && d.raw.trim().isEmpty,
        );
        if (failed && decision != null && !decision.isCompleted) {
          decision.completeError(pending.drafts.first.error!);
        }
      }
      _told();
    }

    _reading.add(
      stream.listen(
        (token) {
          final before = draft.raw.length;
          draft._received += token;
          draft.raw = cutAtStops(draft._received, turn.stops);
          final lower = draft._received.toLowerCase();
          if (draft._thinkFrom == null && lower.contains('<think>')) {
            draft._thinkFrom = _now();
          }
          if (draft._thinkFrom != null &&
              draft.thinkMs == 0 &&
              lower.contains('</think>')) {
            final ms = _now().difference(draft._thinkFrom!).inMilliseconds;
            draft.thinkMs = ms <= 0 ? 1 : ms;
          }
          if (draft.raw.length != before) _told();
        },
        onError: (Object e) => finish('error: $e', e),
        onDone: () => finish('complete'),
        cancelOnError: true,
      ),
    );
  }

  Future<void> _stopReading() async {
    final reading = _reading.toList();
    _reading.clear();
    for (final sub in reading) {
      // A cancel that never completes must not hold the turn.
      unawaited(sub.cancel().catchError((Object _) {}));
    }
  }

  ComparisonRecord _record(
    CompareContext turn,
    PendingComparison shown,
    ComparisonDecision decided, {
    String? landed,
  }) {
    final time = _now();
    // One body per request sent; a server that made the app send again
    // adds more. The last two are the ones the replies came from.
    final last = _bodies.isEmpty ? const <String, dynamic>{} : _bodies.last;
    final other = _bodies.length < 2 ? last : _bodies[_bodies.length - 2];
    final same = mapEquals(_flat(last), _flat(other));
    return ComparisonRecord(
      id:
          '${turn.chatId}-${turn.position}-${time.millisecondsSinceEpoch}'
          '-${shown.round}',
      time: time,
      appVersion: turn.appVersion,
      chatId: turn.chatId,
      position: turn.position,
      characterId: turn.characterId,
      characterName: turn.characterName,
      regenerate: turn.regenerate,
      model: turn.model,
      backend: turn.backend,
      thinkingOn: turn.thinkingOn,
      requestBody: last,
      otherRequestBody: same ? null : other,
      stops: turn.stops,
      state: turn.state,
      candidates: [for (final d in shown.drafts) d.toCandidate()],
      shownLeft: shown.shownLeft,
      outcome: decided.outcome,
      chosen: decided.chosen,
      strong: decided.strong,
      corrected: decided.corrected,
      landed: landed,
      slips: decided.slips,
      reasons: decided.reasons,
      reasonsVersion: kComparisonReasonsVersion,
      note: decided.note,
      decideMs: _readyAt == null
          ? 0
          : time.difference(_readyAt!).inMilliseconds,
      round: shown.round,
    );
  }

  // Bodies are compared by their encoded text: nested lists and maps.
  static Map<String, String> _flat(Map<String, dynamic> body) => {
    for (final e in body.entries) e.key: '${e.value}',
  };

  /// Writes two replies with [generate], waits for the user, and returns
  /// the reply for the chat, thinking included. Throws
  /// [ComparisonAbandoned] when the turn is stopped or left, and the
  /// model's own error when neither reply could be written.
  Future<String> run(
    CompareContext turn,
    Stream<String> Function() generate,
  ) async {
    _commit = null;
    _chosenThinkMs = 0;
    _context = turn;
    try {
      for (var round = 1; ; round++) {
        _bodies.clear();
        _readyAt = null;
        final shown = _pending = PendingComparison(
          shownLeft: _leftFirst() ? 0 : 1,
          round: round,
          characterName: turn.characterName,
          facts: turn.facts,
        );
        final decision = _decision = Completer<ComparisonDecision>();
        notifyListeners();
        for (final draft in shown.drafts) {
          _read(generate(), draft, turn);
        }
        final decided = await decision.future;
        await _stopReading();
        if (decided.outcome == ComparisonOutcome.bothBad) {
          await log.append(_record(turn, shown, decided));
          continue;
        }
        // No real difference: the one shown first goes on.
        final keep = shown.drafts[decided.chosen ?? shown.shownLeft];
        _chosenThinkMs = keep.thinkMs;
        _commit = (landed) => _record(turn, shown, decided, landed: landed);
        final corrected = decided.corrected;
        return decided.outcome == ComparisonOutcome.fixed && corrected != null
            ? joinMessageEdit(thinking: keep.thinking, body: corrected)
            : keep.raw;
      }
    } finally {
      _pending = null;
      _decision = null;
      _context = null;
      await _stopReading();
      notifyListeners();
    }
  }

  /// The user's decision. False when there is nothing to decide, the
  /// replies are not whole yet, or a decision was already taken: a second
  /// tap does nothing.
  bool decide(ComparisonDecision decided) {
    final shown = _pending;
    final decision = _decision;
    if (shown == null || decision == null || decision.isCompleted) {
      return false;
    }
    if (!shown.ready) return false;
    final chosen = decided.chosen;
    final needsOne =
        decided.outcome == ComparisonOutcome.chose ||
        decided.outcome == ComparisonOutcome.fixed;
    if (needsOne && (chosen == null || shown.drafts[chosen].failed)) {
      return false;
    }
    decision.complete(decided);
    return true;
  }

  /// The turn was stopped, or the chat was left. Both requests are called
  /// off and the wait ends with [ComparisonAbandoned]. True when a
  /// comparison was waiting.
  bool abandon() {
    final shown = _pending;
    final decision = _decision;
    final turn = _context;
    if (shown == null ||
        decision == null ||
        turn == null ||
        decision.isCompleted) {
      return false;
    }
    turn.cancel.cancel();
    for (final draft in shown.drafts) {
      if (!draft.done) {
        draft
          ..done = true
          ..ended = 'cancelled';
      }
    }
    if (shown.drafts.any((d) => d.raw.trim().isNotEmpty)) {
      unawaited(
        log.append(
          _record(
            turn,
            shown,
            const ComparisonDecision(outcome: ComparisonOutcome.abandoned),
          ),
        ),
      );
    }
    decision.completeError(const ComparisonAbandoned());
    return true;
  }

  /// How long the chosen reply's thinking took, for the chat to show.
  int get chosenThinkMs => _chosenThinkMs;

  /// A reply was chosen and has yet to land in the chat.
  bool get awaitsLanding => _commit != null;

  /// The chosen reply is in the chat and saved as [landed]: the record is
  /// written now, never before, so the file never claims a choice the chat
  /// does not hold.
  Future<void> landedAs(String landed) async {
    final commit = _commit;
    if (commit == null) return;
    _commit = null;
    await log.append(commit(landed));
  }

  @override
  void dispose() {
    _tick?.cancel();
    abandon();
    super.dispose();
  }
}
