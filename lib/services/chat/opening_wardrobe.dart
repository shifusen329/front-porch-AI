// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Dresses a character as a new chat opens. Pockets & Wardrobe used to start
// from the outfit a card's author listed and nothing else, so a card with
// no list opened with an empty Wearing row, whatever its greeting said.
//
// The opening message is read for what the character has on, each alternate
// greeting for itself; failing that the card; and when neither says, the
// user is asked. Only while the chat is still its greeting alone: from the
// first reply on, the Pockets pass keeps the record.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/opening_wardrobe_prompt.dart';
import 'package:front_porch_ai/services/chat/pockets.dart';

/// Where on the opening message each character's result is kept:
/// `{characterId: {from, worn, skipped?}}`. A chat reopened while still its
/// greeting alone finds it there and neither asks the model nor the user
/// again, and leaves alone a record the user has since changed by hand.
const kOpeningWardrobeMetaKey = 'opening_wardrobe';

/// How long the model may take. A first message sent meanwhile waits on it,
/// so the first reply is written knowing the outfit.
const kOpeningWardrobeTimeout = Duration(seconds: 20);

/// A character nothing dresses, for the user to dress.
@immutable
class WearingQuestion {
  const WearingQuestion({required this.characterId, required this.name});

  final String characterId;
  final String name;
}

typedef _Result = ({WardrobeSource from, List<String> worn, bool skipped});

class OpeningWardrobe {
  OpeningWardrobe({
    required this.messages,
    required this.enabledFor,
    required this.recordFor,
    required this.write,
    required this.fire,
    required this.save,
    required this.notify,
  });

  /// The chat's own message list.
  final List<ChatMessage> Function() messages;

  /// Whether Pockets is on for this character.
  final bool Function(String characterId) enabledFor;
  final Pockets? Function(String characterId) recordFor;
  final void Function(String characterId, Pockets record) write;

  /// Asks the model. Null when it gave no answer.
  final Future<String?> Function(
    String Function({required bool toolsMode}) buildPrompt,
  )
  fire;
  final Future<void> Function() save;
  final VoidCallback notify;

  /// What each greeting was found to say, for as long as the app runs:
  /// switching back to a greeting already read dresses the character from
  /// here, with no second call. Keyed by character, greeting and card text.
  final _known = <String, _Result>{};
  final _reading = <String, Future<void>>{};
  final _questions = <WearingQuestion>[];

  /// The greeting, when the chat is still that alone.
  ChatMessage? get _opening {
    final list = messages();
    return list.length == 1 && !list.first.isUser ? list.first : null;
  }

  /// The next character to ask the user about, while the chat is still its
  /// greeting alone.
  WearingQuestion? get question =>
      _opening == null || _questions.isEmpty ? null : _questions.first;

  /// Completes once every read under way has landed or run out of time.
  Future<void> settled() => Future.wait(_reading.values.toList());

  _Result? _kept(ChatMessage opening, String characterId) {
    final all = opening.activeMetadata?[kOpeningWardrobeMetaKey];
    final one = all is Map ? all[characterId] : null;
    if (one is! Map) return null;
    return (
      from: WardrobeSource.values.firstWhere(
        (s) => s.name == one['from'],
        orElse: () => WardrobeSource.none,
      ),
      worn: [for (final item in one['worn'] as List? ?? const []) '$item'],
      skipped: one['skipped'] == true,
    );
  }

  // A copy, never a write into the map: a message's first swipe shares its
  // map with the message.
  void _keep(ChatMessage opening, String characterId, _Result result) {
    final all = opening.activeMetadata?[kOpeningWardrobeMetaKey];
    opening.activeMetadata = {
      ...?opening.activeMetadata,
      kOpeningWardrobeMetaKey: {
        if (all is Map) ...all,
        characterId: {
          'from': result.from.name,
          'worn': result.worn,
          if (result.skipped) 'skipped': true,
        },
      },
    };
  }

  /// Puts [worn] on the character and leaves what they carry alone.
  void _dress(String characterId, List<String> worn) {
    final record = recordFor(characterId) ?? Pockets();
    record.worn
      ..clear()
      ..addAll([
        for (final item in worn)
          if (PocketItem.parseDisplay(item) case final parsed
              when !parsed.isEmpty)
            parsed,
      ]);
    write(characterId, record);
  }

  void _settle(
    ChatMessage opening,
    String characterId,
    String name,
    _Result result,
  ) {
    _questions.removeWhere((q) => q.characterId == characterId);
    if (result.from != WardrobeSource.none) {
      _dress(characterId, result.worn);
    } else if (!result.skipped) {
      _questions.add(WearingQuestion(characterId: characterId, name: name));
    }
    _keep(opening, characterId, result);
  }

  /// Dresses [name] for the greeting now showing. [opening] is that
  /// greeting's text when it is theirs to be read from, else empty.
  /// [cardText] is what the card says about them. [authored]: the card's
  /// author wrote an outfit for this very greeting, which stands as it is.
  ///
  /// Returns at once; the model's answer lands when it comes.
  void read({
    required String characterId,
    required String name,
    required String opening,
    required String cardText,
    bool authored = false,
  }) {
    _questions.removeWhere((q) => q.characterId == characterId);
    final first = _opening;
    if (first == null || authored || !enabledFor(characterId)) return;

    // Read before, and the chat saved since: the record as saved stands.
    final kept = _kept(first, characterId);
    if (kept != null) {
      if (kept.from == WardrobeSource.none && !kept.skipped) {
        _questions.add(WearingQuestion(characterId: characterId, name: name));
      }
      return;
    }

    final key = '$characterId|${opening.hashCode}|${cardText.hashCode}';
    final known = _known[key];
    if (known != null) {
      _settle(first, characterId, name, known);
      return;
    }
    if (_reading.containsKey(key)) return;

    final listed = [
      for (final item in recordFor(characterId)?.worn ?? const <PocketItem>[])
        item.display,
    ];
    _reading[key] =
        () async {
          OpeningWardrobeAnswer? answer;
          try {
            answer = parseOpeningWardrobe(
              await fire(
                ({required bool toolsMode}) => buildOpeningWardrobePrompt(
                  name: name,
                  opening: opening,
                  cardText: cardText,
                  toolsMode: toolsMode,
                ),
              ).timeout(kOpeningWardrobeTimeout),
            );
          } catch (e) {
            // Failed or out of time: the chat still opens, with the outfit the
            // card listed or none.
            debugPrint('[Wardrobe] opening outfit not read: $e');
          }
          final choice = chooseOpeningWardrobe(answer: answer, listed: listed);
          final result = (from: choice.from, worn: choice.worn, skipped: false);
          // A call that failed says nothing about the greeting: only a real
          // answer is remembered, so the next opening asks again.
          if (answer != null) _known[key] = result;
          // The chat moved on, or another greeting is showing: this answer
          // is about a message that is no longer the opening.
          if (!identical(_opening, first)) return;
          _settle(first, characterId, name, result);
          debugPrint(
            '[Wardrobe] $name opens dressed from: ${result.from.name} '
            '(${result.worn.length} items)',
          );
          await save();
          notify();
        }().whenComplete(() {
          // Not an arrow: remove() hands back this very future, and whenComplete
          // waits on whatever its callback returns.
          _reading.remove(key);
        });
  }

  /// The user's answer to [question]; an empty [worn] is "skip": the
  /// character stays as they are and is not asked about again for this
  /// greeting.
  Future<void> answer(WearingQuestion asked, List<String> worn) async {
    if (!_questions.remove(asked)) return;
    final first = _opening;
    if (first != null) {
      _settle(first, asked.characterId, asked.name, (
        from: worn.isEmpty ? WardrobeSource.none : WardrobeSource.asked,
        worn: worn,
        skipped: worn.isEmpty,
      ));
      await save();
    }
    notify();
  }
}
