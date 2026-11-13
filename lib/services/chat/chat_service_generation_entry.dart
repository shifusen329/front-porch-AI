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

  // ── The reply check (lib/services/chat/reply_check.dart) ─────────────────
  //
  // Sits between the last token and the wrap-up, so a reply that is going
  // to be replaced is never spoken, scanned for lore or scored. A reply the
  // check accepts, cannot judge or is switched off for goes to
  // [_finalizeGenerationTurn] exactly as it always did.

  /// The turn's last step: check the reply, rewrite it if it contradicts the
  /// chat, and wrap up whichever reply stands.
  Future<void> _finalizeChecked(_GenTurn t) async {
    final note = await _replyObjection(t);
    if (note != null && await _rewriteRejectedReply(t, note)) {
      // The rewrite was a turn of its own and was wrapped up as one.
      return;
    }
    await _finalizeGenerationTurn(t);
  }

  /// The note for a rewrite when [t]'s reply contradicts the chat and a
  /// rewrite is still allowed; null in every other case. Never throws.
  Future<String?> _replyObjection(_GenTurn t) async {
    if (_replyCheckDepth == 0) {
      _replyCheckRewrites = 0;
      _replyCheckFirstNote = '';
    }
    if (!ReplyCheckSetting.enabled) return null;
    try {
      final skip = _replyCheckSkipReason(t);
      final llm = skip == null ? _replyCheckLlm() : null;
      if (llm == null) {
        debugPrint('[ReplyCheck] not checked: ${skip ?? 'no model to ask'}');
      }
      _replyCheckDoubt = '';
      final verdict = llm == null ? null : await _askReplyCheck(llm, t);
      if (verdict == null || !verdict.contradicts) {
        // Every checked reply says so on its bubble, pass or not.
        if (_replyCheckRewrites > 0) {
          _stampReplyCheck(t, 'rewritten', _replyCheckFirstNote);
        } else if (llm != null) {
          _stampReplyCheck(
            t,
            verdict == null
                ? 'unchecked'
                : _replyCheckDoubt.isEmpty
                ? 'passed'
                : 'cleared',
            _replyCheckDoubt,
          );
        }
        return null;
      }
      final spent = _replyCheckRewrites >= ReplyCheckSetting.rewrites;
      if (spent || _cancelRequested || t.epoch != _generationEpoch) {
        debugPrint('[ReplyCheck] kept as written: no rewrite left');
        _stampReplyCheck(t, 'unresolved', verdict.note);
        return null;
      }
      if (_replyCheckFirstNote.isEmpty) _replyCheckFirstNote = verdict.note;
      return verdict.note;
    } catch (e) {
      debugPrint('[ReplyCheck] skipped: $e');
      return null;
    } finally {
      replyCheckLive.value = '';
      replyCheckPhase.value = kReplyCheckIdle;
    }
  }

  /// Why this turn is not checked, for the log; null when it is. Left out:
  /// Continue and a rewrite from a word (they extend text already
  /// accepted), guest and soft-member turns, calls (spoken while they
  /// stream), replies the app starts on its own, replies to a one-time
  /// directive a rewrite would not get again, photo turns, and anything too
  /// short to contradict much.
  String? _replyCheckSkipReason(_GenTurn t) {
    if (t.mode != GenerationMode.normal || _isSeeded(t)) {
      return 'Continue, Impersonate or a rewrite from a word';
    }
    if (_isLiteTurn(t)) return 'a guest or soft-member turn';
    if (_callMode) return 'a voice call';
    if (t.autonomous) return 'a reply the app started';
    if (t.epoch != _generationEpoch || _cancelRequested) return 'stopped';
    if (_messages.isEmpty || !identical(_messages.last, t.streamTarget)) {
      return 'the reply is not the last message';
    }
    for (final id in const ['chance_time', 'porch_night', 'item_intro']) {
      if (t.plan.section(id).text.trim().isNotEmpty) {
        return 'a reply to a one-time event ($id)';
      }
    }
    final asked = _messages.lastWhere(
      (m) => m.isUser,
      orElse: () => t.streamTarget,
    );
    if (asked.activeMetadata?['is_user_image'] == true) return 'a photo turn';
    final words = t.streamTarget.displayText.trim().split(RegExp(r'\s+'));
    return words.length >= 6 ? null : 'under six words';
  }

  /// The model that judges, or null when it cannot be used: KoboldCpp
  /// answers one request at a time, and a server of its own must be set.
  LLMService? _replyCheckLlm() {
    final LLMService llm;
    switch (ReplyCheckSetting.server) {
      case ReplyCheckServer.chatModel:
        llm = _mouthLlm;
      case ReplyCheckServer.helperModel:
        llm = _sideLaneLlm;
      case ReplyCheckServer.own:
        if (!ReplyCheckSetting.ownIsSet) return null;
        final url = ReplyCheckSetting.ownUrl.trim();
        final model = ReplyCheckSetting.ownModel.trim();
        final kept = _replyCheckOwn;
        llm = kept != null && kept.apiUrl == url && kept.modelName == model
            ? kept
            : _replyCheckOwn = OpenRouterService(apiUrl: url, modelName: model);
    }
    return llm is KoboldService ? null : llm;
  }

  /// One verdict by the chosen approach. With two questions, the quick
  /// answer only raises the objection and the second answer decides: a
  /// second quick question about what was quoted, or with
  /// [ReplyCheckApproach.thinking] the question again with thinking on. A
  /// second answer that never comes is no verdict, and the reply is kept.
  Future<ReplyCheckVerdict?> _askReplyCheck(LLMService llm, _GenTurn t) async {
    final skipped = beginReplyCheckWait();
    Future<ReplyCheckVerdict?> ask({
      required bool careful,
      bool suspicious = false,
      String finding = '',
      ReplyCheckVerdict? objection,
    }) async {
      final clock = Stopwatch()..start();
      replyCheckLive.value = '';
      replyCheckPhase.value = (
        // A second question always carries what the first one found.
        stage: finding.isEmpty
            ? ReplyCheckStage.checking
            : ReplyCheckStage.confirming,
        attempt: _replyCheckRewrites,
        of: ReplyCheckSetting.rewrites,
        finding: finding,
      );
      final verdict = await askReplyCheck(
        llm,
        replyCheckParams(
          systemText: t.plan.systemText,
          // The whole request, the app's tracked state included: it is how
          // the check knows what changed across a time skip. Without it, a
          // scene from before the skip was taken as how things still stand.
          userText: t.plan.userText,
          reply: t.streamTarget.displayText,
          careful: careful,
          suspicious: suspicious,
          objection: objection?.raw,
          stillWant: () => !_cancelRequested,
        ),
        timeout: careful ? kReplyCheckCarefulTimeout : kReplyCheckQuickTimeout,
        skipped: skipped,
        onText: (soFar) => replyCheckLive.value = soFar,
        read: objection == null
            ? parseReplyCheckAnswer
            : (answer) {
                final stands = parseReplyCheckPairAnswer(answer);
                return stands == null
                    ? null
                    : ReplyCheckVerdict(
                        contradicts: stands,
                        earlier: objection.earlier,
                        now: objection.now,
                      );
              },
      );
      debugPrint(
        '[ReplyCheck] ${objection != null
            ? 'second'
            : careful
            ? 'closer'
            : 'quick'} look '
        '(${llm.backendName}, ${clock.elapsedMilliseconds} ms): '
        '${verdict == null
            ? 'no verdict'
            : verdict.contradicts
            ? 'objects. ${verdict.note}'
            : 'no objection'}',
      );
      return verdict;
    }

    switch (ReplyCheckSetting.approach) {
      case ReplyCheckApproach.quick:
        return ask(careful: false);
      case ReplyCheckApproach.careful:
        return ask(careful: true);
      case ReplyCheckApproach.twoStep:
      case ReplyCheckApproach.thinking:
        final lean = replyCheckLeansToObject(t.streamTarget.displayText);
        final quick = await ask(careful: false, suspicious: lean);
        if (quick == null || !quick.contradicts) return quick;
        // What the first look doubted, for the bubble when the second one
        // does not agree or does not answer.
        _replyCheckDoubt = quick.note;
        return ReplyCheckSetting.approach == ReplyCheckApproach.thinking
            ? ask(careful: true, finding: quick.note)
            : ask(
                careful: false,
                suspicious: lean,
                finding: quick.note,
                objection: quick,
              );
    }
  }

  void _stampReplyCheck(_GenTurn t, String status, String reason) {
    t.streamTarget.activeMetadata = {
      ...?t.streamTarget.activeMetadata,
      kReplyCheckMetaKey: {
        'status': status,
        'rewrites': _replyCheckRewrites,
        if (reason.isNotEmpty) 'reason': reason,
      },
    };
  }

  /// Regenerates [t]'s reply with [note], the way Regenerate with a note
  /// does: the rejected reply becomes the earlier swipe. True when a new
  /// reply stands (its own turn wrapped it up); false when none arrived, and
  /// the rejected reply is back in place for the caller to wrap up.
  Future<bool> _rewriteRejectedReply(_GenTurn t, String note) async {
    final rejected = t.streamTarget;
    final swipesBefore = rejected.swipes.length;
    _replyCheckRewrites++;
    replyCheckLive.value = '';
    replyCheckPhase.value = (
      stage: ReplyCheckStage.rewriting,
      attempt: _replyCheckRewrites,
      of: ReplyCheckSetting.rewrites,
      finding: note,
    );
    // What regenerateLastMessage gives its body: nothing generating, the
    // settling flag held so no send, delete or chat switch lands mid-way.
    t.perfPoller?.cancel();
    t.perfPoller = null;
    _llmProvider?.endMouthSpeech();
    _isGenerating = false;
    final callerHeld = _isPostGenerating;
    _isPostGenerating = true;
    _replyCheckDepth++;
    notifyListeners();
    debugPrint(
      '[ReplyCheck] rewriting, try $_replyCheckRewrites of '
      '${ReplyCheckSetting.rewrites}',
    );
    try {
      await _regenerateLastMessageHeld(critique: note);
    } catch (e) {
      _clockWriter.restoreCapturedThroughReader();
      debugPrint('[ReplyCheck] rewrite failed: $e');
    } finally {
      _replyCheckDepth--;
      // A regeneration already under way ends its own hold on the rotation.
      if (!callerHeld) _groupManager?.endRegeneration();
      _isPostGenerating = callerHeld;
      _clockReader.applyTipClock();
      replyCheckLive.value = '';
      replyCheckPhase.value = kReplyCheckIdle;
    }
    final last = _messages.isEmpty ? null : _messages.last;
    if (identical(last, rejected) && rejected.swipes.length > swipesBefore) {
      return true;
    }
    if (!identical(last, rejected)) {
      // The rewrite left something after the reply (an error banner). The
      // reply is kept as regenerate leaves it; wrapping it up from here
      // would score whatever is last.
      _isGenerating = false;
      notifyListeners();
      return true;
    }
    // No rewrite arrived: this turn carries on with the reply it wrote.
    debugPrint('[ReplyCheck] no rewrite arrived; the first reply stands');
    _pendingRealismMetadata = null;
    t.epoch = _generationEpoch;
    _stampReplyCheck(t, 'unresolved', note);
    return false;
  }
}

// One chat is open at a time, and a rewrite is a turn inside a turn: these
// follow the outermost one. Reset by [_replyObjection] when it is entered
// at depth 0.
int _replyCheckDepth = 0;
int _replyCheckRewrites = 0;
String _replyCheckDoubt = '';
String _replyCheckFirstNote = '';
OpenRouterService? _replyCheckOwn;
