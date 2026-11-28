// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// One comparison, as it is kept: the request two replies were written from,
// both replies, and what the user decided. One JSON object per line of
// `datasets/comparisons.jsonl`, never rewritten.
//
// Pure Dart, no Flutter: the export tool under tools/ reads the same shape.

import 'dart:convert';

import 'package:front_porch_ai/utils/think_tags.dart';

/// Bumped when a field changes meaning. Readers skip nothing they know.
const kComparisonRecordVersion = 1;

/// What the user decided.
enum ComparisonOutcome {
  /// One reply was preferred as it stood.
  chose('chose'),

  /// One reply was corrected by hand; the correction went to the chat.
  fixed('fixed'),

  /// No real difference. Kept, and left out of training.
  tie('tie'),

  /// Neither would do; another pair was asked for.
  bothBad('both_bad'),

  /// The turn was stopped or left before a decision.
  abandoned('abandoned');

  const ComparisonOutcome(this.wire);
  final String wire;

  static ComparisonOutcome? parse(Object? raw) {
    for (final o in values) {
      if (o.wire == raw) return o;
    }
    return null;
  }
}

/// The marker a photo's bytes are replaced with: a record never holds one.
const kComparisonImageRemoved = '[image removed]';

/// One reply as the server wrote it.
class ComparisonCandidate {
  const ComparisonCandidate({
    required this.raw,
    this.thinkMs = 0,
    this.writeMs = 0,
    this.ended = 'complete',
  });

  /// The whole reply, thinking included, cut where the chat would cut it.
  final String raw;

  /// How long the thinking and the whole reply took.
  final int thinkMs;
  final int writeMs;

  /// `complete`, `cancelled`, or `error: …`.
  final String ended;

  /// The reasoning, without its tags; empty when there was none.
  String get thinking => splitMessageForEdit(raw).thinking;

  /// What the chat shows.
  String get visible => splitMessageForEdit(raw).body.trim();

  Map<String, Object?> toJson() => {
    'raw': raw,
    'thinking': thinking,
    'visible': visible,
    'think_ms': thinkMs,
    'write_ms': writeMs,
    'ended': ended,
  };

  static ComparisonCandidate fromJson(Map json) => ComparisonCandidate(
    raw: '${json['raw'] ?? ''}',
    thinkMs: (json['think_ms'] as num?)?.toInt() ?? 0,
    writeMs: (json['write_ms'] as num?)?.toInt() ?? 0,
    ended: '${json['ended'] ?? 'complete'}',
  );
}

/// A reply that broke something the scene had settled.
class ComparisonSlip {
  const ComparisonSlip({
    required this.candidate,
    required this.reason,
    required this.fact,
  });

  /// 0 or 1.
  final int candidate;

  /// A continuity reason id (comparison_reasons.dart).
  final String reason;

  /// The fact it broke, in the user's or the scene sheet's words.
  final String fact;

  Map<String, Object?> toJson() => {
    'candidate': candidate,
    'reason': reason,
    'fact': fact,
  };

  static ComparisonSlip? fromJson(Object? json) {
    if (json is! Map) return null;
    final candidate = json['candidate'];
    if (candidate is! int || candidate < 0 || candidate > 1) return null;
    return ComparisonSlip(
      candidate: candidate,
      reason: '${json['reason'] ?? ''}',
      fact: '${json['fact'] ?? ''}',
    );
  }
}

/// A whole comparison.
class ComparisonRecord {
  const ComparisonRecord({
    required this.id,
    required this.time,
    required this.appVersion,
    required this.chatId,
    required this.position,
    required this.characterId,
    required this.characterName,
    required this.regenerate,
    required this.model,
    required this.backend,
    required this.thinkingOn,
    required this.requestBody,
    required this.candidates,
    required this.shownLeft,
    required this.outcome,
    this.otherRequestBody,
    this.stops = const [],
    this.state = const {},
    this.chosen,
    this.strong = false,
    this.corrected,
    this.landed,
    this.slips = const [],
    this.reasons = const [],
    this.reasonsVersion = 0,
    this.note = '',
    this.decideMs = 0,
    this.round = 1,
    this.amends,
  });

  final String id;
  final DateTime time;
  final String appVersion;

  final String chatId;

  /// Where in the chat the reply stands.
  final int position;

  /// The character's portable id and name.
  final String characterId;
  final String characterName;
  final bool regenerate;

  final String model;
  final String backend;
  final bool thinkingOn;

  /// The body sent for the first reply, and for the second only when it
  /// differed (a server that made the app retry with a changed request).
  final Map<String, dynamic> requestBody;
  final Map<String, dynamic>? otherRequestBody;

  /// The chat's whole stop list; the body carries only what the server takes.
  final List<String> stops;

  /// What the app held as true when the request was built: the scene sheet,
  /// what each character had on, which switches were on.
  final Map<String, dynamic> state;

  /// Exactly two.
  final List<ComparisonCandidate> candidates;

  /// Which candidate was shown on the left (or on top).
  final int shownLeft;

  final ComparisonOutcome outcome;

  /// The candidate preferred, or corrected. Null for a tie, both bad, or an
  /// abandoned turn.
  final int? chosen;
  final bool strong;

  /// The user's corrected text, for [ComparisonOutcome.fixed].
  final String? corrected;

  /// The text the chat holds for this turn, once it landed.
  final String? landed;

  final List<ComparisonSlip> slips;
  final List<String> reasons;
  final int reasonsVersion;
  final String note;
  final int decideMs;

  /// 1 for the first pair of a turn, 2 after one "both bad", and so on.
  final int round;

  /// The id of an earlier record this one replaces the decision of.
  final String? amends;

  /// Both replies were written from the very same request.
  bool get sameRequest => otherRequestBody == null;

  /// One chat in ten is held out of training, the same chats every time.
  bool get heldOut => comparisonHeldOut(chatId);

  Map<String, Object?> toJson() => {
    'v': kComparisonRecordVersion,
    'id': id,
    'time': time.toUtc().toIso8601String(),
    'app': appVersion,
    'split': heldOut ? 'held_out' : 'train',
    'chat': {
      'id': chatId,
      'position': position,
      'character': characterId,
      'character_name': characterName,
      'regenerate': regenerate,
    },
    'model': {'name': model, 'backend': backend, 'thinking': thinkingOn},
    'request': {
      'body': requestBody,
      'identical': sameRequest,
      'other_body': ?otherRequestBody,
      'stops': stops,
    },
    'state': state,
    'candidates': [for (final c in candidates) c.toJson()],
    'shown_left': shownLeft,
    'round': round,
    'outcome': outcome.wire,
    'chosen': chosen,
    'strength': chosen == null ? null : (strong ? 'strong' : 'slight'),
    'corrected': corrected,
    'landed': landed,
    'slips': [for (final s in slips) s.toJson()],
    'reasons': reasons,
    'reasons_v': reasonsVersion,
    'note': note,
    'decide_ms': decideMs,
    'amends': ?amends,
  };

  /// One line of the file.
  String toLine() => jsonEncode(toJson());

  /// Reads a line; null when it is not a whole record (a torn last line).
  static ComparisonRecord? fromLine(String line) {
    final text = line.trim();
    if (text.isEmpty) return null;
    Object? json;
    try {
      json = jsonDecode(text);
    } catch (_) {
      return null;
    }
    if (json is! Map) return null;
    final outcome = ComparisonOutcome.parse(json['outcome']);
    final chat = json['chat'];
    final request = json['request'];
    final candidates = json['candidates'];
    if (outcome == null ||
        chat is! Map ||
        request is! Map ||
        request['body'] is! Map ||
        candidates is! List ||
        candidates.length != 2 ||
        candidates.any((c) => c is! Map)) {
      return null;
    }
    final model = json['model'] is Map ? json['model'] as Map : const {};
    final other = request['other_body'];
    final chosen = json['chosen'];
    return ComparisonRecord(
      id: '${json['id'] ?? ''}',
      time:
          DateTime.tryParse('${json['time']}') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      appVersion: '${json['app'] ?? ''}',
      chatId: '${chat['id'] ?? ''}',
      position: (chat['position'] as num?)?.toInt() ?? 0,
      characterId: '${chat['character'] ?? ''}',
      characterName: '${chat['character_name'] ?? ''}',
      regenerate: chat['regenerate'] == true,
      model: '${model['name'] ?? ''}',
      backend: '${model['backend'] ?? ''}',
      thinkingOn: model['thinking'] == true,
      requestBody: Map<String, dynamic>.from(request['body'] as Map),
      otherRequestBody: other is Map ? Map<String, dynamic>.from(other) : null,
      stops: [for (final s in request['stops'] as List? ?? const []) '$s'],
      state: json['state'] is Map
          ? Map<String, dynamic>.from(json['state'] as Map)
          : const {},
      candidates: [
        for (final c in candidates) ComparisonCandidate.fromJson(c as Map),
      ],
      shownLeft: json['shown_left'] == 1 ? 1 : 0,
      outcome: outcome,
      chosen: chosen is int && chosen >= 0 && chosen <= 1 ? chosen : null,
      strong: json['strength'] == 'strong',
      corrected: json['corrected'] as String?,
      landed: json['landed'] as String?,
      slips: [
        for (final s in json['slips'] as List? ?? const [])
          ?ComparisonSlip.fromJson(s),
      ],
      reasons: [for (final r in json['reasons'] as List? ?? const []) '$r'],
      reasonsVersion: (json['reasons_v'] as num?)?.toInt() ?? 0,
      note: '${json['note'] ?? ''}',
      decideMs: (json['decide_ms'] as num?)?.toInt() ?? 0,
      round: (json['round'] as num?)?.toInt() ?? 1,
      amends: json['amends'] as String?,
    );
  }
}

/// Whether a chat is held out of training: one in ten, by its id alone, so
/// the answer is the same on every run and every device.
bool comparisonHeldOut(String chatId) {
  // FNV-1a. String.hashCode is not promised to stay the same.
  var hash = 0x811c9dc5;
  for (final unit in chatId.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash % 10 == 0;
}

/// [body] with any photo's bytes taken out. Compare mode never runs on a
/// turn with a photo; this is the second lock on that door.
Map<String, dynamic> comparisonBodyWithoutImages(Map<String, dynamic> body) {
  Object? walk(Object? node) {
    if (node is Map) {
      return <String, dynamic>{
        for (final e in node.entries)
          '${e.key}': e.key == 'image_url' || e.key == 'images'
              ? kComparisonImageRemoved
              : walk(e.value),
      };
    }
    if (node is List) return [for (final item in node) walk(item)];
    if (node is String && node.startsWith('data:image/')) {
      return kComparisonImageRemoved;
    }
    return node;
  }

  return walk(body)! as Map<String, dynamic>;
}
