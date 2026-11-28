// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Front Porch AI is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with Front Porch AI. If not, see <https://www.gnu.org/licenses/>.

part of '../chat_service.dart';

/// Turn admission for `_generateResponse`: the checks between raising
/// `_isGenerating` and the turn's own try/finally.
extension ChatServiceGenerationEntry on ChatService {
  /// The speakers to run the turn with, or null when it may not run: the
  /// backend is down, or a Continue whose speaker has left or is unclear.
  ///
  /// Every refusal (and a throw) leaves through the one `finally`, which
  /// ends the turn that never ran. A refusal that only returned left the
  /// flag up: Send then did nothing and a chat switch waited forever.
  Future<({CharacterCard? guest, CharacterCard? force})?> _admitTurn(
    GenerationMode mode,
    CharacterCard? guestSpeaker,
    CharacterCard? forceSpeaker,
  ) async {
    var admitted = false;
    try {
      if (await _abortIfBackendDown()) return null;
      // Continue is regen's sibling for WHO is speaking. Infer guest / group
      // member from the bubble; refuse rather than guess.
      if (mode == GenerationMode.continue_ && _messages.isNotEmpty) {
        final last = _messages.last;
        guestSpeaker ??= _sceneGuestForMessage(last);
        if (guestSpeaker == null && _isGuestAuthoredMessage(last)) {
          _setGuestStatus(
            'Can’t continue "${last.sender}" — they have left the scene.',
            isError: true,
          );
          return null;
        }
        if (guestSpeaker == null && _activeGroup != null) {
          forceSpeaker ??= _resolveGroupSpeakerForMessage(last);
          if (forceSpeaker == null) {
            _setGuestStatus(
              'Can’t continue "${last.sender}" — who said it is ambiguous.',
              isError: true,
            );
            return null;
          }
        }
      }
      admitted = true;
      return (guest: guestSpeaker, force: forceSpeaker);
    } finally {
      if (!admitted) {
        // No turn will run — terminate BOTH live streams. The sentence
        // stream has no error sentinel: `call_overlay` closes its controller
        // on '__DONE__' alone, and `TtsService.speakStreaming` blocks in
        // `await for` until that close, so a silent bail freezes a voice call
        // on "Thinking…" with the mic never re-armed. The phone's chat ends
        // its pending reply on the token sentinel.
        _tokenBroadcast.add('__ERROR__');
        _sentenceBroadcast.add('__DONE__');
        _isGenerating = false;
        notifyListeners();
      }
    }
  }

  // ── Compare mode (lib/services/chat/compare/) ──
  CompareDesk _buildCompareDesk() => CompareDesk(
    log: ComparisonLog(
      () => File(
        path.join(
          _storageService.directories.datasetsDir.path,
          kComparisonsFileName,
        ),
      ),
      onError: (e) => debugPrint('[Compare] a comparison was not saved: $e'),
    ),
  );

  /// Whether this turn writes two replies for the user to choose between:
  /// the chat's switch is on, and it is a send or a regenerate the user
  /// started at this screen in a one-to-one chat. Continue, a rewrite from
  /// a word, groups, guests, turns the app starts, voice calls, a turn with
  /// a photo and a turn started from the phone web app are written the
  /// usual way.
  bool _comparesTurn(_GenTurn t, {required bool hasPhoto}) =>
      CompareSetting.enabledFor(_currentSessionId) &&
      t.mode == GenerationMode.normal &&
      t.directUserSend &&
      t.guestSpeaker == null &&
      !t.autonomous &&
      !_isSeeded(t) &&
      _activeGroup == null &&
      !_callMode &&
      !hasPhoto &&
      !startedAwayFromThisScreen();

  /// Holds the turn, before its reply bubble exists, until the user has
  /// chosen between two replies to [params]; the chosen one is the turn's
  /// stream, whole. The after-reply passes then run once, for it.
  ///
  /// Stopped or left: a regenerate throws, which puts the old reply back;
  /// a send ends as a stopped send always has, with an empty reply to
  /// regenerate from.
  Future<Stream<String>> _compareReplies(
    _GenTurn t,
    GenerationParams params,
    LLMService llm,
    LlmRequestCancel cancel,
  ) async {
    final card = t.speakingCharacter;
    final id = _getCharacterIdFromCard(card);
    final regenerate = _isPostGenerating;
    final scene = sceneSheet.lines;
    final worn = pocketsFor(id)?.worn ?? const <PocketItem>[];
    // Nothing is being written into the chat while the user reads.
    _generationPhase = GenerationPhase.idle;
    final String chosen;
    try {
      chosen = await compareDesk.run(
        CompareContext(
          chatId: _currentSessionId ?? '',
          position: persistMessagePosition(
            base: _history.basePosition,
            index: _messages.length,
          ),
          characterId: id,
          characterName: card.name,
          regenerate: regenerate,
          model: llm is OpenRouterService
              ? llm.modelName
              : path.basename(_koboldService.loadedModelPath ?? ''),
          backend: llm.backendName,
          thinkingOn: params.reasoningEnabled,
          appVersion: appVersion,
          stops: t.stopList,
          cancel: cancel,
          state: {
            'scene': [
              for (final line in scene)
                {'kind': line.kind.name, 'who': line.who, 'state': line.state},
            ],
            'wearing': {
              card.name: [for (final item in worn) item.display],
            },
            'switches': {
              'realism': _realismEnabled,
              'pockets': pocketsEnabledFor(id),
              'scene_sheet': SceneSheetSetting.enabled,
            },
          },
          facts: [
            for (final line in scene) sceneLineText(line),
            if (worn.isNotEmpty)
              '${card.name} is wearing '
                  '${worn.map((item) => item.display).join(', ')}',
          ],
        ),
        () => llm.generateStream(params),
      );
    } on ComparisonAbandoned {
      // However the wait ended, the turn ends as a stopped one.
      _cancelRequested = true;
      if (!regenerate) return const Stream.empty();
      _pendingRealismMetadata = null;
      rethrow;
    }
    // Cut already, by the desk: the loop must not cut a correction.
    t.stopList = const [];
    return Stream.value(chosen);
  }

  /// A compared reply is in the chat and saved: its thinking took what the
  /// chosen reply's did, and the choice is recorded now, never before.
  Future<void> _landComparedReply(_GenTurn t) async {
    if (!compareDesk.awaitsLanding) return;
    final ms = compareDesk.chosenThinkMs;
    if (ms > 0) t.streamTarget.thinkingDurationMs = ms;
    await compareDesk.landedAs(t.streamTarget.displayText);
  }
}
