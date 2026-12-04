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

/// User impersonation — generate a message in the user's voice. Extracted verbatim (zero behaviour change) to shrink the god file.
extension ChatServiceImpersonate on ChatService {
  Future<void> impersonateUser({
    String prefix = '',
    required Function(String accumulated) onToken,
  }) async {
    if ((_activeCharacter == null && _activeGroup == null) ||
        _isTurnBusy ||
        _sceneGuest.busy) {
      return;
    }
    if (await _abortIfBackendDown()) return;

    _isGenerating = true;
    _generationPhase = GenerationPhase.impersonating;
    _cancelRequested = false;
    notifyListeners();

    try {
      final userName = _userPersonaService.persona.name;

      // The person the user is answering, not whoever happens to be first
      // on the roster. 1:1 is the open character.
      CharacterCard speakingCharacter;
      if (_activeGroup != null) {
        speakingCharacter =
            _impersonateGroupSpeaker() ?? _pickPresentGroupSpeaker();
      } else {
        speakingCharacter = _activeCharacter!;
      }

      // A chat's own system prompt (the card's, the settings one, a group's,
      // a member's) is written for the character's side, so a chat sends
      // impersonateSystemHead in its place (see impersonate_prompt.dart).
      // Director Mode keeps its request as it was: the user is off stage
      // there and the line becomes a director's note.
      final directing = _directing;
      var systemPrompt = '';
      if (directing) {
        systemPrompt = _activeGroup!.systemPrompt.isNotEmpty
            ? _activeGroup!.systemPrompt
            : observerModeSystemPrompt;
        final groupCharPrompt = getSystemPromptForGroupCharacter(
          speakingCharacter,
        ).trim();
        if (groupCharPrompt.isNotEmpty) {
          systemPrompt +=
              '\n\n[Group-specific instructions for ${speakingCharacter.name}]\n$groupCharPrompt';
        } else if (speakingCharacter.systemPrompt.isNotEmpty) {
          systemPrompt +=
              '\n\n[Specific instructions for ${speakingCharacter.name}]\n${speakingCharacter.systemPrompt.trim()}';
        }
      }

      if (_amendmentsAllowed) {
        systemPrompt = _storageService.generationSettings
            .withSystemPromptAddition(systemPrompt);
      }

      // Lorebook via the shared injector — the same positioned buckets the
      // main generation path uses. Read-only: impersonation never scans or
      // mutates trigger state.
      final loreInjection = _lorebookInjector.buildInjection(
        sessionSeed: _currentSessionId ?? '',
        contextSize: _sessionGenSettings.resolveContextSize(_storageService),
      );
      String loreBefore = loreInjection.beforeChar;
      String loreAfter = loreInjection.afterChar;
      String loreAnTop = loreInjection.authorNoteTop;
      String loreAnBottom = loreInjection.authorNoteBottom;
      String loreExTop = loreInjection.examplesTop;
      String loreExBottom = loreInjection.examplesBottom;
      List<LoreDepthEntry> loreDepth = loreInjection.depthEntries;

      // Persona & scenario
      // Use evolved versions if character evolution is enabled and available
      String personaBlock;
      if (_activeGroup != null) {
        personaBlock = buildGroupRosterLine(
          memberNames: [for (final ch in _groupCharacters) ch.name],
          userName: userName,
          observerMode: _observerMode,
        );
      } else {
        personaBlock =
            "${speakingCharacter.name}'s Persona: ${_growthDesk.resolvedCardPersonality(speakingCharacter, userName)}";
      }
      final growthBlock = _growthDesk.resolvedGrowthBlock(
        speakingCharacter,
        userName,
      );

      // User persona — inject user's self-description + learned facts
      final userPersonaBlock = await _buildUserPersonaBlock(userName);

      String rawScenario = '';
      if (_activeGroup != null && _activeGroup!.scenario.isNotEmpty) {
        rawScenario = _activeGroup!.scenario;
      } else {
        rawScenario = _growthDesk.effectiveScenario(speakingCharacter);
      }
      String scenario = rawScenario;

      String history = _buildChatHistory();

      // Character examples / post-history few-shot the character's voice
      // and often repeat "do not write for the user", so they stay out.
      final suffix = impersonateSuffix(userName: userName, prefix: prefix);
      const mesExampleBlock = '';
      var postHistoryBlock = _amendmentsAllowed
          ? _storageService.generationSettings.withPostHistoryAddition('')
          : '';

      String authorNoteBlock = '';
      if (_authorNote.isNotEmpty) {
        authorNoteBlock = _buildAuthorNoteBlock();
      }

      // ── Macro resolution pass ──
      // Same full chat context the main generation path uses.
      final macroCtx = _buildChatMacroContext(
        speakingCharacter,
        scenario: scenario,
      );
      systemPrompt = _macroResolver.resolve(
        systemPrompt,
        macroCtx,
        section: 'systemPrompt',
      );
      String loreMacro(String s) =>
          s.isEmpty ? s : _macroResolver.resolve(s, macroCtx, section: 'lore');
      loreBefore = loreMacro(loreBefore);
      loreAfter = loreMacro(loreAfter);
      loreAnTop = loreMacro(loreAnTop);
      loreAnBottom = loreMacro(loreAnBottom);
      loreExTop = loreMacro(loreExTop);
      loreExBottom = loreMacro(loreExBottom);
      loreDepth = [
        for (final d in loreDepth)
          LoreDepthEntry(
            depth: d.depth,
            role: d.role,
            content: loreMacro(d.content),
          ),
      ];
      final loreDepthJoined = loreDepth.map((d) => d.content).join('\n');
      scenario = _macroResolver.resolve(
        scenario,
        macroCtx,
        section: 'scenario',
      );
      postHistoryBlock = _macroResolver.resolve(
        postHistoryBlock,
        macroCtx,
        section: 'postHistory',
      );
      // Everyone the user is in the scene with: never written, and a line
      // of theirs ends the reply.
      final characterNames = [
        if (_activeGroup != null)
          for (final c in _groupCharacters) c.name
        else ...[
          _activeCharacter!.name,
          for (final g in _sceneGuest.cards) g.name,
        ],
      ];
      // What ends the user's side of the request. The typed start is put in
      // after macro resolution, like the suffix it replaces.
      final String tail;
      if (directing) {
        final identity = impersonateIdentityBlock(
          userName: userName,
          characterName: speakingCharacter.name,
        );
        final cardFrame = impersonateCardFrame(
          userName: userName,
          characterName: speakingCharacter.name,
        );
        systemPrompt = '$identity$cardFrame$systemPrompt';
        tail = impersonatePrefixRule(
          userName: userName,
          characterName: speakingCharacter.name,
          prefix: prefix,
        );
      } else {
        systemPrompt = [
          impersonateSystemHead(
            userName: userName,
            characterNames: characterNames,
          ),
          if (systemPrompt.trim().isNotEmpty) systemPrompt.trim(),
          impersonateReferenceHeader,
        ].join('\n\n');
        tail = impersonateInstruction(
          userName: userName,
          characterNames: characterNames,
          lastSpeaker: _impersonateLastSpeakerName(),
          prefix: prefix,
        );
      }

      // ── Context Shift: budget-aware history trimming ──
      // Same single-source PromptPlan as the main generation path (spec §7):
      // one section list renders the system text, user text, and fixed count.
      // No state zone here, and that is not a divergence from §6.1: writing
      // the USER's next line needs the card, the scene and the transcript,
      // never the character's private feelings, needs or objectives — this
      // path has never registered those sections at all. Character examples
      // and card post-history are omitted; global additions remain.
      final plan = PromptPlan();
      plan.add(id: 'system', inSystem: true, text: '$systemPrompt\n');
      plan.add(id: 'persona', inSystem: true, text: '$personaBlock\n');
      plan.add(id: 'user_persona', inSystem: true, text: userPersonaBlock);
      plan.add(id: 'examples', inSystem: true, text: mesExampleBlock);
      plan.add(id: 'start', text: '<START>\n');
      plan.add(id: 'history', text: '', counted: false);
      final afterHistory = openOwnLines([
        loreBefore,
        growthBlock,
        loreAfter,
        ScenarioFade.wrapScenario(
          scenario,
          ScenarioFade.strengthForUserMessageCount(
            _messages.where((m) => m.isUser).length,
          ),
        ),
        loreExTop,
        loreExBottom,
      ]);
      plan.add(id: 'lore.before', text: afterHistory[0]);
      plan.add(id: 'growth', text: afterHistory[1]);
      plan.add(id: 'lore.after', text: afterHistory[2]);
      plan.add(id: 'scenario', text: afterHistory[3]);
      plan.add(id: 'lore.ex_top', text: afterHistory[4]);
      plan.add(id: 'lore.ex_bottom', text: afterHistory[5]);
      plan.add(id: 'post_history', text: postHistoryBlock);
      plan.add(id: 'lore.an_top', text: loreAnTop);
      plan.add(id: 'author_note', text: authorNoteBlock);
      plan.add(id: 'lore.an_bottom', text: loreAnBottom);
      plan.add(id: 'lore.depth', text: loreDepthJoined, rendered: false);
      // One request for every server. No reply is started for the model:
      // each server and model took a started reply its own way (a loop, a
      // single line, an empty box; 1.1.9 to 1.1.12).
      plan.add(id: 'impersonate', text: tail);
      plan.add(id: 'suffix', text: directing ? suffix : '');
      final fixedTokens = await _countTokens(plan.fixedCountText);
      final contextBudget = _sessionGenSettings.resolveContextSize(
        _storageService,
      );
      final generationReserve =
          _sessionGenSettings.resolveMaxLength(_storageService) + 50;
      final historyBudget = contextBudget - fixedTokens - generationReserve;

      if (historyBudget > 0) {
        final result = await _buildChatHistoryWithBudget(
          historyBudget,
          depthLore: loreDepth,
        );
        history = result.history;
      } else if (_messages.isNotEmpty) {
        // Same overflow floor as the main generate path: last user line +
        // everything after (think-stripped). Not raw .text (Nina-class hole).
        history = _overflowContinuityHistory().history;
      }

      // Every backend now speaks the OpenAI chat protocol (local KoboldCpp via
      // its /v1/chat/completions door), so the plan's system zone rides a
      // proper 'system' role message and the transcript zone the 'user' one.
      plan.section('history').text = history;
      final chatSystemPrompt = plan.systemText;
      final prompt = plan.userText;

      // Stop sequences: character names only (not user — we ARE the user).
      // Same prioritized builder as the main generation path — no second
      // stop-assembly path (spec §5e).
      final g = _sessionGenSettings;
      final stopList = buildPrioritizedStops(
        configured: g.resolveStopSequences(_storageService),
        userName: userName,
        impersonating: true,
        characterNames: _activeGroup != null
            ? _groupCharacters.map((c) => c.name).toList()
            : [_activeCharacter!.name],
      );

      final genParams = GenerationParams(
        prompt: prompt,
        systemPrompt: chatSystemPrompt,
        maxLength: g.resolveMaxLength(_storageService),
        minLength: g.resolveMinLength(_storageService),
        minP: g.resolveMinP(_storageService),
        topP: g.resolveTopP(_storageService),
        topK: g.resolveTopK(_storageService),
        dryMultiplier: g.resolveDryMultiplier(_storageService),
        presencePenalty: g.resolvePresencePenalty(_storageService),
        temperature: g.resolveTemperature(_storageService),
        repeatPenalty: g.resolveRepeatPenalty(_storageService),
        repPenTokens: g.resolveRepeatPenaltyTokens(_storageService),
        dynatempRange: g.resolveDynamicTempEnabled(_storageService)
            ? g.resolveDynamicTempRange(_storageService)
            : null,
        xtcThreshold: g.resolveXtcThreshold(_storageService),
        xtcProbability: g.resolveXtcProbability(_storageService),
        stopSequences: stopList,
        reasoningEnabled: false,
        reasoningEffort: g.resolveReasoningEffort(_storageService),
        bannedPhrases: g.resolveBannedPhrases(_storageService).isNotEmpty
            ? g.resolveBannedPhrases(_storageService)
            : null,
        kvChat: _kvChatKey,
        stillWant: () => !_cancelRequested,
      );

      // What the box shows for the reply so far. A chat's reply is cleaned
      // (impersonateShownText): the typed start once, no `Name:` label, cut
      // at a character's line. Director Mode shows it as it always has.
      // Server stop lists are capped, so both trim "\nChar:" bleed here.
      ImpersonateView view(String reply, {bool done = false}) {
        if (!directing) {
          return impersonateShownText(
            raw: reply,
            typed: prefix,
            userName: userName,
            characterNames: characterNames,
            stops: stopList,
            done: done,
          );
        }
        final all = '$prefix$reply';
        final trimmed = trimAtFirstStop(all, stopList);
        return (text: trimmed, cut: trimmed != all);
      }

      final stream = _mouthGenerateStream(genParams);
      var reply = '';
      String accumulated = prefix;
      bool inThinkBlock = false;

      await for (final token in stream) {
        if (_cancelRequested) break;
        // Filter out <think>...</think> reasoning blocks entirely
        if (token.contains('<think>')) {
          inThinkBlock = true;
          continue;
        }
        if (token.contains('</think>')) {
          inThinkBlock = false;
          continue;
        }
        if (inThinkBlock) continue;
        reply += token;
        final shown = view(reply);
        accumulated = shown.text;
        onToken(accumulated);
        if (shown.cut) break;
      }
      // Text held back while it could still have been a label or a
      // restated start is settled now that the reply has ended.
      final settled = view(reply, done: true).text;
      if (settled != accumulated) {
        accumulated = settled;
        onToken(accumulated);
      }

      // Sanitize once at completion (or after user cancel).
      // During streaming the raw text is shown — acceptable because the
      // user can only edit AFTER generation finishes, at which point
      // the sanitized form is presented.
      if (_sessionGenSettings.resolveOutputSanitizerEnabled(_storageService)) {
        final rules = _sessionGenSettings.resolveOutputSanitizerRules(
          _storageService,
        );
        final sanitized = sanitizeOutput(accumulated, rules);
        if (sanitized != accumulated) {
          onToken(sanitized);
        }
      }
    } catch (e) {
      debugPrint('[ChatService] Impersonate error: $e');
    } finally {
      _isGenerating = false;
      _generationPhase = GenerationPhase.idle;
      notifyListeners();
    }
  }

  /// Who wrote the last line the user is answering, by the name on that
  /// line (a group member, the open character or a Scene Guest). Null when
  /// no character has spoken yet.
  String? _impersonateLastSpeakerName() {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final message = _messages[i];
      if (message.isUser || message.isStatusBanner) continue;
      if (message.sender == 'System' || message.characterId == '__director__') {
        continue;
      }
      final name = message.sender.trim();
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  /// Last character line the user is answering. Skips banners and the
  /// director. Null when nobody has spoken yet.
  CharacterCard? _impersonateGroupSpeaker() {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final message = _messages[i];
      if (message.isUser || message.isStatusBanner) continue;
      if (message.sender == 'System' || message.characterId == '__director__') {
        continue;
      }
      final card = _resolveGroupSpeakerForMessage(message);
      if (card != null) return card;
    }
    return null;
  }
}
