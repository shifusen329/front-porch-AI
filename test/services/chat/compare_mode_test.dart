// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Compare mode (lib/services/chat/compare/): a turn writes two replies to
// the same request, the user prefers one, corrects one or turns both down,
// and the decision is kept for training.
//
// The turns run the real chat engine against a listening server
// (FakeBackendServer), which records every request and answers each with
// the next reply in its queue.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/image/comfy_gguf_city96_gate.dart'
    show withoutCity96Ask;
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/storage/directories.dart';
import 'package:front_porch_ai/services/storage/root_relocation.dart';
import 'package:front_porch_ai/ui/chat_components/chat_components.dart';
import 'package:front_porch_ai/utils/utils.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../helpers/double_tap.dart';

const _greeting = 'The fire is lit. Come in out of the rain.';
const _a = ' *Mira bolts the door.* "There. Nobody comes in."';
const _b =
    '<think>\nShe would check the window first.\n</think>\n\n'
    ' *Mira goes to the window.* "Quiet out there."';
const _c = ' *Mira sits by the fire.* "Tell me everything."';
const _d = ' *Mira pours two cups.* "Drink first."';

typedef _Rig = ({
  ChatService chat,
  FakeBackendServer backend,
  StorageService storage,
});

/// The real chat engine on a listening server, a made-up character opened
/// as a new chat, and compare mode switched on for that chat through the
/// real switch. [replies] answer the reply requests, in the order asked.
Future<_Rig> _rig({
  bool compare = true,
  bool sceneSheet = false,
  bool thinking = false,
  List<String> replies = const [_a, _b, _c, _d],
  String? liveUrl,
  String liveModel = '',
}) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': false,
  });
  final backend = await FakeBackendServer.start(
    replyPieces: const [' *Mira nods.* "Go on."'],
  );
  backend.chatReplyQueue.addAll([
    for (final reply in replies) [reply],
  ]);
  final db = AppDatabase.forTesting();
  final storage = StorageService();
  final chat =
      ChatService(
          KoboldService(storage),
          UserPersonaService(db),
          storage,
          WorldRepository(storage, db),
        )
        ..setDatabase(db)
        ..testLlmServiceOverride = OpenRouterService(
          apiUrl: liveUrl ?? '${backend.baseUrl}/v1',
          modelName: liveUrl == null ? 'smoke-model' : liveModel,
        );
  await storage.initialized;
  await storage.setSceneSheet(sceneSheet);
  // With thinking off the app strips a stray thought from any reply.
  await storage.backendSettings.setReasoningEnabled(thinking);
  // Some real servers refuse Min-P (TODO.md, "A server that refuses
  // Min-P"); the user sets it to 0 for those, and so does the live check.
  if (liveUrl != null) await storage.generationSettings.setMinP(0);
  await chat.setActiveCharacter(
    CharacterCard(
      name: 'Mira',
      description: 'Exists only inside the compare-mode test.',
      firstMessage: _greeting,
      frontPorchExtensions: FrontPorchExtensions(
        realismEnabled: false,
        needsSimEnabled: false,
        chaosModeEnabled: false,
      ),
    )..dbId = 'char-compare',
  );
  await CompareSetting.setFor(chat.currentSessionId!, compare);
  addTearDown(() async {
    await chat.compareDesk.log.settled;
    chat.dispose();
    await backend.close();
    await db.close();
  });
  return (chat: chat, backend: backend, storage: storage);
}

/// Waits until both replies are whole and the user can decide.
Future<PendingComparison> _shown(ChatService chat, {int round = 1}) async {
  for (var i = 0; i < 3000; i++) {
    final pending = chat.compareDesk.pending;
    if (pending != null && pending.ready && pending.round == round) {
      return pending;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final pending = chat.compareDesk.pending;
  fail(
    'no comparison was shown; generating=${chat.isGenerating}, '
    'drafts=${pending?.drafts.map((d) => '${d.done}/${d.ended}').toList()}, '
    'last message="${chat.messages.last.displayText}"',
  );
}

/// The candidate whose reply holds [words].
int _with(PendingComparison shown, String words) {
  final at = shown.drafts.indexWhere((d) => d.raw.contains(words));
  expect(at, isNot(-1), reason: 'a reply with "$words"');
  return at;
}

/// How a turn that was never compared ended: the app's own notice in full,
/// anything else by its length alone.
String _ended(ChatService chat) {
  final last = chat.messages.last;
  if (last.sender == 'System') return 'the notice "${last.displayText}"';
  final who = last.isUser ? 'the user' : 'the character';
  return 'a message of ${last.displayText.length} characters from $who';
}

Future<List<ComparisonRecord>> _kept(ChatService chat) async {
  await chat.compareDesk.log.settled;
  return chat.compareDesk.log.readAll();
}

List<Object?> _asked(FakeBackendServer backend) => [
  for (final body in backend.chatBodies) (jsonDecode(body) as Map)['messages'],
];

ComparisonRecord _record({
  String id = 'r1',
  String chatId = 'chat-1',
  ComparisonOutcome outcome = ComparisonOutcome.chose,
  int? chosen = 0,
  String? corrected,
  Map<String, dynamic>? otherBody,
  String? amends,
  List<ComparisonSlip> slips = const [],
}) => ComparisonRecord(
  id: id,
  time: DateTime.utc(2026, 11, 27, 12),
  appVersion: '1.3.1',
  chatId: chatId,
  position: 2,
  characterId: 'mira',
  characterName: 'Mira',
  regenerate: false,
  model: 'smoke-model',
  backend: 'Remote API',
  thinkingOn: true,
  requestBody: {
    'model': 'smoke-model',
    'messages': [
      {'role': 'system', 'content': 'You are Mira.'},
      {'role': 'user', 'content': 'Alex: Lock the door.'},
    ],
  },
  otherRequestBody: otherBody,
  stops: const ['\nAlex:'],
  candidates: const [
    ComparisonCandidate(raw: _b, thinkMs: 400, writeMs: 900),
    ComparisonCandidate(raw: _a, writeMs: 700),
  ],
  shownLeft: 1,
  outcome: outcome,
  chosen: chosen,
  strong: true,
  corrected: corrected,
  landed: 'what the chat holds',
  slips: slips,
  reasons: const ['c.thing'],
  reasonsVersion: kComparisonReasonsVersion,
  note: 'the door was locked',
  decideMs: 5000,
  amends: amends,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('fpai_cmp_').path,
      );
  tearDown(() {
    CompareSetting.reset();
    SceneSheetSetting.reset();
  });

  group('the record', () {
    test('comes back as it was written, thinking apart from the text', () {
      final written = _record(
        outcome: ComparisonOutcome.fixed,
        corrected: 'She tries the handle. It holds.',
        slips: const [
          ComparisonSlip(candidate: 0, reason: 'c.thing', fact: 'door locked'),
        ],
      );
      final line = written.toLine();
      expect(line, isNot(contains('\n')));
      final read = ComparisonRecord.fromLine(line)!;
      expect(read.toLine(), line);
      expect(read.candidates[0].thinking, 'She would check the window first.');
      expect(read.candidates[0].visible, startsWith('*Mira goes'));
      expect(read.candidates[0].visible, isNot(contains('think')));
      expect(read.slips.single.fact, 'door locked');
      expect(read.outcome, ComparisonOutcome.fixed);
      expect(read.strong, isTrue);
    });

    test('a torn or foreign line is skipped, not thrown on', () {
      final line = _record().toLine();
      expect(ComparisonRecord.fromLine(line.substring(0, 80)), isNull);
      expect(ComparisonRecord.fromLine('{"outcome":"chose"}'), isNull);
      expect(ComparisonRecord.fromLine(''), isNull);
    });

    test('a chat is held out or not by its id alone, one in ten', () {
      final ids = [for (var i = 0; i < 2000; i++) '17${i * 7919}'];
      final held = ids.where(comparisonHeldOut).length;
      expect(held, inInclusiveRange(140, 260));
      expect(
        [for (final id in ids.take(50)) comparisonHeldOut(id)],
        [for (final id in ids.take(50)) comparisonHeldOut(id)],
      );
      // Pinned by value: the split must not move between versions, or a
      // chat trained on yesterday is tested on tomorrow.
      expect(comparisonHeldOut('chat-a'), isFalse);
      expect(comparisonHeldOut('c9'), isFalse);
      expect(
        _record(chatId: ids.firstWhere(comparisonHeldOut)).toJson()['split'],
        'held_out',
      );
      expect(
        _record(
          chatId: ids.firstWhere((id) => !comparisonHeldOut(id)),
        ).toJson()['split'],
        'train',
      );
    });

    test('a photo never reaches a record', () {
      final clean = comparisonBodyWithoutImages({
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': 'look'},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/png;base64,AAAA'},
              },
            ],
          },
        ],
      });
      expect(jsonEncode(clean), isNot(contains('AAAA')));
      expect(jsonEncode(clean), contains(kComparisonImageRemoved));
      expect(jsonEncode(clean), contains('look'));
    });

    test(
      'the file is appended to, and a torn last line costs nothing',
      () async {
        final dir = Directory.systemTemp.createTempSync('fpai_cmp_log_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/datasets/$kComparisonsFileName');
        final log = ComparisonLog(() => file);
        expect(await log.readAll(), isEmpty);
        await Future.wait([
          log.append(_record(id: 'one')),
          log.append(_record(id: 'two')),
        ]);
        await file.writeAsString('{"v":1,"id":"torn', mode: FileMode.append);
        expect([for (final r in await log.readAll()) r.id], ['one', 'two']);
        expect(await log.count(), 2);
      },
    );
  });

  group('a reply is cut where the chat would cut it', () {
    test('at the first stop to finish, not the first in the list', () {
      const text = 'She waits.\nAlex: I knock.\nMira: again';
      expect(cutAtStops(text, const ['\nMira:', '\nAlex:']), 'She waits.');
      expect(cutAtStops(text, const []), text);
      expect(cutAtStops('nothing to cut', const ['\nAlex:']), 'nothing to cut');
    });

    test('never inside the thinking, and not while it is still open', () {
      const thought = '<think>\nAlex: would say no\n</think>\nShe waits.';
      expect(cutAtStops(thought, const ['\nAlex:']), thought);
      expect(
        cutAtStops('$thought\nAlex: I knock.', const ['\nAlex:']),
        thought,
      );
      const open = '<think>\nAlex: would say';
      expect(cutAtStops(open, const ['\nAlex:']), open);
    });
  });

  group('the export', () {
    Map<String, dynamic> first(ComparisonExport out, String file) =>
        jsonDecode(out.files[file]!.trim().split('\n').first)
            as Map<String, dynamic>;

    test('a preference is a pair for the same prompt', () {
      final train = [
        for (var i = 0; i < 400; i++) 'c$i',
      ].firstWhere((id) => !comparisonHeldOut(id));
      final out = exportComparisons([_record(chatId: train, chosen: 1)]);
      final pair = first(out, kComparisonPairsFile);
      expect(pair['kind'], 'preference');
      expect((pair['prompt'] as List).last['content'], 'Alex: Lock the door.');
      expect((pair['chosen'] as List).single['role'], 'assistant');
      expect((pair['chosen'] as List).single['content'], contains('bolts'));
      expect((pair['rejected'] as List).single['content'], contains('window'));
      expect(
        (pair['rejected'] as List).single['content'],
        isNot(contains('think')),
        reason: 'thinking stays out unless asked for',
      );
      expect(out.files[kComparisonHeldOutFile], isEmpty);
      expect(out.counts['pairs'], 1);

      final thinking = exportComparisons([
        _record(chatId: train, chosen: 0),
      ], options: const ComparisonExportOptions(withThinking: true));
      expect(
        (first(thinking, kComparisonPairsFile)['chosen'] as List)
            .single['content'],
        startsWith('<think>'),
      );
    });

    test('a correction beats its original, with what was wrong', () {
      final train = [
        for (var i = 0; i < 400; i++) 'c$i',
      ].firstWhere((id) => !comparisonHeldOut(id));
      final out = exportComparisons([
        _record(
          chatId: train,
          outcome: ComparisonOutcome.fixed,
          chosen: 1,
          corrected: 'She tries the handle. It holds.',
          slips: const [
            ComparisonSlip(
              candidate: 1,
              reason: 'c.thing',
              fact: 'door locked',
            ),
          ],
        ),
      ]);
      final pair = first(out, kComparisonPairsFile);
      expect(pair['kind'], 'correction');
      expect((pair['chosen'] as List).single['content'], contains('handle'));
      expect((pair['rejected'] as List).single['content'], contains('bolts'));
      expect(out.counts['pairs'], 1, reason: 'not against the other reply');
      final fix = first(out, kComparisonCorrectionsFile);
      expect(fix['corrected'], 'She tries the handle. It holds.');
      expect(fix['original'], contains('bolts'));
      expect((fix['slips'] as List).single['fact'], 'door locked');
      expect((fix['slips'] as List).single['principle'], contains('doors'));
      expect(fix['note'], 'the door was locked');
    });

    test('held-out chats, ties, rejected pairs and stopped turns stay out of '
        'training', () {
      final ids = [for (var i = 0; i < 400; i++) 'c$i'];
      final train = ids.firstWhere((id) => !comparisonHeldOut(id));
      final held = ids.firstWhere(comparisonHeldOut);
      final out = exportComparisons([
        _record(id: 'held', chatId: held),
        _record(
          id: 'tie',
          chatId: train,
          outcome: ComparisonOutcome.tie,
          chosen: null,
        ),
        _record(
          id: 'bad',
          chatId: train,
          outcome: ComparisonOutcome.bothBad,
          chosen: null,
        ),
        _record(
          id: 'left',
          chatId: train,
          outcome: ComparisonOutcome.abandoned,
          chosen: null,
        ),
        _record(id: 'two', chatId: train, otherBody: const {'messages': []}),
        _record(id: 'old', chatId: train, chosen: 0),
        _record(id: 'new', chatId: train, chosen: 1, amends: 'old'),
      ]);
      final pairs = out.files[kComparisonPairsFile]!.trim().split('\n');
      expect(pairs, hasLength(1));
      expect(jsonDecode(pairs.single)['id'], 'new');
      expect(first(out, kComparisonHeldOutFile)['id'], 'held');
      expect(out.counts['ties'], 1);
      expect(out.counts['both_bad'], 1);
      expect(out.counts['abandoned'], 1);
      expect(out.counts['different_requests'], 1);
      expect(out.counts['held_out_pairs'], 1);
    });
  });

  group('a compared turn', () {
    test('asks twice with the same request, lands the chosen reply once, '
        'and records it after it has landed', () async {
      final h = await _rig(sceneSheet: true, thinking: true);
      final sending = h.chat.sendMessage('Lock the door behind us.');
      final shown = await _shown(h.chat);

      expect(h.backend.chatBodies, hasLength(2));
      expect(_asked(h.backend)[0], _asked(h.backend)[1]);
      expect(h.chat.messages.map((m) => m.isUser), [
        false,
        true,
      ], reason: 'no reply is in the chat while the user chooses');
      expect(h.chat.isGenerating, isTrue);
      expect(await _kept(h.chat), isEmpty, reason: 'nothing is recorded yet');

      final window = _with(shown, 'window');
      expect(
        h.chat.compareDesk.decide(
          ComparisonDecision(
            outcome: ComparisonOutcome.chose,
            chosen: window,
            strong: true,
            reasons: const ['w.prose'],
            note: 'checks the window',
          ),
        ),
        isTrue,
      );
      // A second tap decides nothing.
      expect(
        h.chat.compareDesk.decide(
          ComparisonDecision(
            outcome: ComparisonOutcome.chose,
            chosen: 1 - window,
          ),
        ),
        isFalse,
      );
      await sending;

      expect(h.chat.messages, hasLength(3));
      final reply = h.chat.messages.last;
      expect(reply.displayText, contains('goes to the window'));
      expect(reply.displayText, isNot(contains('bolts')));
      expect(reply.thinkingContent, contains('check the window'));
      expect(reply.swipes, hasLength(1), reason: 'the other reply is gone');
      expect(h.chat.compareDesk.pending, isNull);
      expect(h.chat.isGenerating, isFalse);
      expect(
        h.backend.sceneBodies,
        hasLength(1),
        reason: 'the reply is read for the scene once, for the chosen one',
      );

      final record = (await _kept(h.chat)).single;
      expect(record.outcome, ComparisonOutcome.chose);
      expect(record.chosen, window);
      expect(record.strong, isTrue);
      expect(record.candidates[window].visible, contains('window'));
      expect(record.candidates[1 - window].visible, contains('bolts'));
      expect(record.landed, reply.displayText);
      expect(record.sameRequest, isTrue);
      expect(
        jsonEncode(record.requestBody['messages']),
        contains('Lock the door behind us.'),
      );
      expect(record.model, 'smoke-model');
      expect(record.chatId, h.chat.currentSessionId);
      expect(record.position, 2);
      expect(record.regenerate, isFalse);
      expect(record.reasons, ['w.prose']);
      expect(record.note, 'checks the window');
    });

    test('a regenerate compares too, and the choice becomes one more '
        'alternate of that reply', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      var shown = await _shown(h.chat);
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'bolts'),
        ),
      );
      await sending;

      final again = h.chat.regenerateLastMessage();
      shown = await _shown(h.chat);
      expect(h.backend.chatBodies, hasLength(4));
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'pours'),
        ),
      );
      await again;

      expect(h.chat.messages, hasLength(3));
      final reply = h.chat.messages.last;
      expect(reply.swipes, hasLength(2));
      expect(reply.displayText, contains('pours two cups'));
      final records = await _kept(h.chat);
      expect(records.map((r) => r.regenerate), [false, true]);
      expect(records.last.landed, reply.displayText);
    });

    test('"both bad" asks for two more from the same request', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      await _shown(h.chat);
      h.chat.compareDesk.decide(
        const ComparisonDecision(outcome: ComparisonOutcome.bothBad),
      );
      final shown = await _shown(h.chat, round: 2);
      expect(h.backend.chatBodies, hasLength(4));
      expect(
        _asked(h.backend).map(jsonEncode).toSet(),
        hasLength(1),
        reason: 'all four replies answer the one request',
      );
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'fire'),
        ),
      );
      await sending;

      expect(h.chat.messages.last.displayText, contains('sits by the fire'));
      final records = await _kept(h.chat);
      expect(records.map((r) => r.outcome), [
        ComparisonOutcome.bothBad,
        ComparisonOutcome.chose,
      ]);
      expect(records.map((r) => r.round), [1, 2]);
      expect(records.first.landed, isNull);
    });

    test('a corrected reply lands word for word, even with a line that '
        'looks like the next speaker', () async {
      final h = await _rig(thinking: true);
      final sending = h.chat.sendMessage('Lock the door behind us.');
      final shown = await _shown(h.chat);
      final window = _with(shown, 'window');
      const fixed =
          '*Mira tries the handle. It holds.* "Locked, as you left it."\n'
          'User: is still by the fire, and Mira does not move them.';
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.fixed,
          chosen: window,
          corrected: fixed,
          slips: [
            ComparisonSlip(
              candidate: window,
              reason: 'c.thing',
              fact: 'The door is locked.',
            ),
          ],
        ),
      );
      await sending;

      final reply = h.chat.messages.last;
      expect(reply.displayText, fixed);
      expect(
        reply.thinkingContent,
        contains('check the window'),
        reason: 'the corrected reply keeps the thinking it came from',
      );
      final record = (await _kept(h.chat)).single;
      expect(record.outcome, ComparisonOutcome.fixed);
      expect(record.corrected, fixed);
      expect(record.candidates[window].visible, contains('goes to the window'));
      expect(record.landed, fixed);
      expect(record.slips.single.fact, 'The door is locked.');
      expect(
        record.stops.any(fixed.contains),
        isTrue,
        reason:
            'the correction holds one of the chat\'s own stop strings '
            '(${record.stops}); the reply loop would have cut it there',
      );
    });

    test('"no real difference" goes on with the one shown first and is '
        'recorded as a tie', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      final shown = await _shown(h.chat);
      h.chat.compareDesk.decide(
        const ComparisonDecision(outcome: ComparisonOutcome.tie),
      );
      await sending;
      expect(
        h.chat.messages.last.displayText,
        shown.drafts[shown.shownLeft].visible,
      );
      final record = (await _kept(h.chat)).single;
      expect(record.outcome, ComparisonOutcome.tie);
      expect(record.chosen, isNull);
    });
  });

  group('stopped or left while the user chooses', () {
    test('Stop on a send ends the turn like any stopped send, and no choice '
        'is recorded', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      await _shown(h.chat);
      h.chat.stopGeneration();
      await sending.timeout(const Duration(seconds: 10));

      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.compareDesk.pending, isNull);
      expect(h.chat.messages.map((m) => m.isUser), [false, true, false]);
      expect(h.chat.messages.last.displayText, isEmpty);
      expect((await _kept(h.chat)).map((r) => r.outcome), [
        ComparisonOutcome.abandoned,
      ]);

      // And the chat still works: the empty reply can be regenerated.
      final again = h.chat.regenerateLastMessage();
      final shown = await _shown(h.chat);
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'fire'),
        ),
      );
      await again.timeout(const Duration(seconds: 10));
      expect(h.chat.messages.last.displayText, contains('sits by the fire'));
    });

    test('Stop on a regenerate puts the old reply back', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      final shown = await _shown(h.chat);
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'bolts'),
        ),
      );
      await sending;

      final again = h.chat.regenerateLastMessage();
      await _shown(h.chat);
      h.chat.stopGeneration();
      await again.timeout(const Duration(seconds: 10));

      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.messages, hasLength(3));
      final reply = h.chat.messages.last;
      expect(reply.displayText, contains('bolts the door'));
      expect(reply.swipes, hasLength(1));
      expect((await _kept(h.chat)).map((r) => r.outcome), [
        ComparisonOutcome.chose,
        ComparisonOutcome.abandoned,
      ]);
    });

    test(
      'a new chat started mid-choice does not wait for the choice',
      () async {
        final h = await _rig();
        final sending = h.chat.sendMessage('Lock the door behind us.');
        await _shown(h.chat);
        await h.chat.startNewChat().timeout(const Duration(seconds: 10));
        await sending.timeout(const Duration(seconds: 10));
        expect(h.chat.isGenerating, isFalse);
        expect(h.chat.compareDesk.pending, isNull);
        expect(h.chat.messages.single.displayText, _greeting);
      },
    );
  });

  group('turns that are written the usual way', () {
    test('with the switch off: one request, and nothing kept', () async {
      final h = await _rig(compare: false);
      await h.chat.sendMessage('Lock the door behind us.');
      expect(h.backend.chatBodies, hasLength(1));
      expect(h.chat.messages.last.displayText, contains('bolts the door'));
      expect(await _kept(h.chat), isEmpty);
      expect(
        h.storage.directories.datasetsDir.existsSync(),
        isFalse,
        reason: 'no folder appears until something is kept',
      );
    });

    test('a turn started from the phone web app', () async {
      final h = await _rig();
      await withoutCity96Ask(
        () => h.chat.sendMessage('Lock the door behind us.'),
      ).timeout(const Duration(seconds: 10));
      expect(h.backend.chatBodies, hasLength(1));
      expect(h.chat.compareDesk.pending, isNull);
      expect(h.chat.messages.last.displayText, contains('bolts the door'));
    });

    test('Continue', () async {
      final h = await _rig();
      final sending = h.chat.sendMessage('Lock the door behind us.');
      final shown = await _shown(h.chat);
      h.chat.compareDesk.decide(
        ComparisonDecision(
          outcome: ComparisonOutcome.chose,
          chosen: _with(shown, 'bolts'),
        ),
      );
      await sending;
      await h.chat.continueGeneration().timeout(const Duration(seconds: 10));
      expect(h.backend.chatBodies, hasLength(3));
      expect(h.chat.compareDesk.pending, isNull);
      expect(await _kept(h.chat), hasLength(1));
    });
  });

  test('what changed between a reply and its correction, word by word', () {
    const before = 'She goes to the open door and looks out.';
    const after = 'She goes to the locked door and listens.';
    final parts = wordDiff(before, after);
    String side(Set<WordDiffKind> kinds) => [
      for (final part in parts)
        if (kinds.contains(part.kind)) part.text,
    ].join();
    expect(side({WordDiffKind.same, WordDiffKind.removed}), before);
    expect(side({WordDiffKind.same, WordDiffKind.added}), after);
    expect([
      for (final p in parts)
        if (p.kind == WordDiffKind.added) p.text.trim(),
    ], containsAll(['locked', 'listens.']));
    expect(wordDiff('same', 'same'), [
      const WordDiffPart(WordDiffKind.same, 'same'),
    ]);
    expect(wordDiff('', ''), isEmpty);
  });

  group('the card', () {
    late Directory dir;
    late ComparisonLog log;
    late CompareDesk desk;
    late StorageService storage;
    late Future<String> chosen;

    CompareContext turn({List<String> facts = const []}) => CompareContext(
      chatId: 'chat-card',
      position: 2,
      characterId: 'mira',
      characterName: 'Mira',
      regenerate: false,
      model: 'smoke-model',
      backend: 'Remote API',
      thinkingOn: true,
      appVersion: '1.3.1',
      stops: const ['\nAlex:'],
      cancel: LlmRequestCancel(),
      facts: facts,
    );

    /// Mounts the card over a comparison of [_b] (shown first) and [_a].
    Future<void> show(
      WidgetTester tester,
      Size window, {
      List<String> facts = const [],
      List<String> replies = const [_b, _a, _c, _d],
    }) async {
      await tester.binding.setSurfaceSize(window);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        HttpOverrides.global = null;
        SharedPreferences.setMockInitialValues({'update_auto_check': false});
        dir = Directory.systemTemp.createTempSync('fpai_cmp_card_');
        log = ComparisonLog(() => File('${dir.path}/$kComparisonsFileName'));
        desk = CompareDesk(log: log, leftFirst: () => true);
        storage = StorageService();
        await storage.initialized;
        final queue = [...replies];
        chosen = desk.run(
          turn(facts: facts),
          () => Stream.value(queue.removeAt(0)),
        );
        // Not awaited here; a failure must not go unhandled meanwhile.
        chosen.ignore();
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      addTearDown(() async {
        desk.dispose();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      await tester.pumpWidget(
        ChangeNotifierProvider<StorageService>.value(
          value: storage,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: CompareCard(desk: desk)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<List<ComparisonRecord>> landed(WidgetTester tester) async =>
        (await tester.runAsync(() async {
          final text = await chosen;
          await desk.landedAs(text);
          return log.readAll();
        }))!;

    for (final (name, window, sideBySide) in const [
      ('on a narrow phone', Size(360, 740), false),
      ('at 400 wide', Size(400, 800), false),
      ('on a wide phone', Size(412, 915), false),
      ('at 1440 wide', Size(1440, 900), true),
      ('in a short window', Size(1200, 420), true),
    ]) {
      testWidgets('shows both replies $name', (tester) async {
        await show(tester, window);
        expect(tester.takeException(), isNull);
        expect(find.text('Two replies: which is better?'), findsOneWidget);
        final one = tester.getTopLeft(
          find.byKey(const ValueKey('compare-pane-1')),
        );
        final two = tester.getTopLeft(
          find.byKey(const ValueKey('compare-pane-2')),
        );
        if (sideBySide) {
          expect(two.dx, greaterThan(one.dx));
          expect(two.dy, one.dy);
        } else {
          expect(two.dy, greaterThan(one.dy));
          expect(two.dx, one.dx);
        }
        expect(find.textContaining('goes to the window'), findsOneWidget);
        expect(find.textContaining('bolts the door'), findsOneWidget);
        expect(
          find.textContaining('check the window first'),
          findsNothing,
          reason: 'thinking is folded away until asked for',
        );
        await tester.tap(find.byKey(const ValueKey('compare-thought-1')));
        await tester.pump();
        expect(find.textContaining('check the window first'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Prefer decides once, however fast it is tapped', (
      tester,
    ) async {
      await show(tester, const Size(1440, 900));
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('compare-prefer-2')),
      );
      await tester.pump();
      // And the other reply's button, a frame later, decides nothing either.
      final records = await landed(tester);
      expect(records, hasLength(1));
      expect(records.single.outcome, ComparisonOutcome.chose);
      expect(
        records.single.candidates[records.single.chosen!].visible,
        contains('bolts the door'),
      );
      expect(records.single.strong, isFalse);
      expect(records.single.shownLeft, 0);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compare-card')), findsNothing);
    });

    testWidgets('a reason, a note and a slip ride with the choice', (
      tester,
    ) async {
      await show(
        tester,
        const Size(1440, 900),
        facts: const ['The door is closed and locked.'],
      );
      await tester.tap(find.byKey(const ValueKey('compare-slip-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('compare-slip-c.thing')));
      await tester.tap(find.byKey(const ValueKey('compare-fact-0')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('compare-slip-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Slip: The door is closed'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('compare-why')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('compare-reason-c.thing')));
      await tester.enterText(
        find.byKey(const ValueKey('compare-note')),
        'she had locked it herself',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('compare-prefer-strong-2')),
      );
      await tester.tap(find.byKey(const ValueKey('compare-prefer-strong-2')));
      await tester.pump();

      final record = (await landed(tester)).single;
      expect(record.strong, isTrue);
      expect(record.reasons, ['c.thing']);
      expect(record.note, 'she had locked it herself');
      expect(record.slips.single.candidate, 0);
      expect(record.slips.single.reason, 'c.thing');
      expect(record.slips.single.fact, 'The door is closed and locked.');
    });

    testWidgets('Fix it shows what changed and sends the corrected reply', (
      tester,
    ) async {
      await show(tester, const Size(1440, 900));
      await tester.tap(find.byKey(const ValueKey('compare-fix-2')));
      await tester.pumpAndSettle();
      expect(find.text('Nothing changed yet'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('compare-fix-field')),
        '*Mira tries the door.* "Still locked."',
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('compare-fix-diff')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('compare-fix-save')));
      await tester.pumpAndSettle();

      final record = (await landed(tester)).single;
      expect(record.outcome, ComparisonOutcome.fixed);
      expect(record.corrected, '*Mira tries the door.* "Still locked."');
      expect(record.landed, '*Mira tries the door.* "Still locked."');
      expect(record.candidates[record.chosen!].visible, contains('bolts'));
    });

    testWidgets('"Both bad" brings two more', (tester) async {
      await show(tester, const Size(1440, 900));
      await tester.tap(find.byKey(const ValueKey('compare-both-bad')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Two more replies: which is better?'), findsOneWidget);
      expect(find.textContaining('sits by the fire'), findsOneWidget);
      expect(find.textContaining('pours two cups'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('compare-prefer-1')));
      await tester.pump();
      final records = await landed(tester);
      expect(records.map((r) => r.outcome), [
        ComparisonOutcome.bothBad,
        ComparisonOutcome.chose,
      ]);
    });

    testWidgets('two replies that came out the same are shown once', (
      tester,
    ) async {
      await show(tester, const Size(1440, 900), replies: const [_a, _a]);
      expect(find.text('Both replies came out the same'), findsOneWidget);
      expect(find.byKey(const ValueKey('compare-pane-2')), findsNothing);
      expect(find.byKey(const ValueKey('compare-tie')), findsNothing);
    });

    testWidgets('the chat\'s switch turns compare mode on for that chat', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CompareSwitchRow(chatId: 'chat-switch')),
        ),
      );
      expect(CompareSetting.enabledFor('chat-switch'), isFalse);
      await tester.tap(find.byKey(const ValueKey('compare-switch')));
      await tester.pump();
      expect(CompareSetting.enabledFor('chat-switch'), isTrue);
      expect(CompareSetting.enabledFor('another-chat'), isFalse);
      expect(
        tester
            .widget<Switch>(find.byKey(const ValueKey('compare-switch')))
            .value,
        isTrue,
      );
    });

    test('the export is one zip of the three files and a note', () {
      final zip = ZipDecoder().decodeBytes(
        comparisonExportZip(exportComparisons([_record(chatId: 'chat-a')])),
      );
      expect(zip.files.map((f) => f.name), [
        kComparisonPairsFile,
        kComparisonCorrectionsFile,
        kComparisonHeldOutFile,
        'README.txt',
      ]);
      final pairs = utf8.decode(zip.files.first.content as List<int>);
      expect(jsonDecode(pairs.trim())['kind'], 'preference');
    });
  });

  test('Android keeps the comparisons out of its own backup', () {
    // Android backs an app's files up to Google unless told otherwise, and
    // the comparisons hold chats word for word.
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    // The data folder under the app's private files, by both its names,
    // and the folder the app really writes to.
    final folder = AppDirectories(
      rootPath: 'root',
      customModelsPath: null,
    ).datasetsDir.path.replaceAll(r'\', '/').split('/').last;
    final excludes = [
      for (final name in ['FrontPorchAI', 'FrontPorchAI-Beta'])
        '<exclude domain="root" path="app_flutter/$name/$folder" />',
    ];
    final old = File(
      'android/app/src/main/res/xml/backup_rules.xml',
    ).readAsStringSync();
    final current = File(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    ).readAsStringSync();
    for (final exclude in excludes) {
      expect(old, contains(exclude));
      expect(
        exclude.allMatches(current),
        hasLength(2),
        reason: 'once for the backup and once for a move to a new phone',
      );
    }
    // An <include> would switch off the default of backing up the rest.
    expect(old, isNot(contains('<include')));
    expect(current, isNot(contains('<include')));
  });

  test('library sync and a moved data folder treat the comparisons '
      'rightly', () {
    expect(
      kSyncedFolders,
      isNot(contains('datasets')),
      reason: 'the comparisons are never sent to another device',
    );
    expect(
      kRootDirsToMove,
      contains('datasets'),
      reason: 'and they follow the data folder when the user moves it',
    );
    expect(
      kLibraryPrefs,
      isNot(contains(CompareSetting.prefKey)),
      reason: 'a chat compares on the device where it was switched on',
    );
  });

  // Against a real model server, on made-up text. Skipped unless its
  // address is given: COMPARE_LIVE_URL=http://host:port/v1
  final liveUrl = Platform.environment['COMPARE_LIVE_URL'] ?? '';
  test(
    'live: a real server writes two different replies to one request, with '
    'their thinking kept apart',
    tags: 'live',
    skip: liveUrl.isEmpty ? 'set COMPARE_LIVE_URL to a chat server' : false,
    timeout: const Timeout(Duration(minutes: 6)),
    () async {
      HttpOverrides.global = null;
      final http = HttpClient();
      final answer = await (await http.getUrl(
        Uri.parse('$liveUrl/models'),
      )).close();
      final model =
          ((jsonDecode(await utf8.decodeStream(answer)) as Map)['data'] as List)
                  .first['id']
              as String;
      http.close();
      final h = await _rig(thinking: true, liveUrl: liveUrl, liveModel: model);
      final sending = h.chat.sendMessage(
        'I shut the door behind us and turn the key. What do you do?',
      );
      PendingComparison? shown;
      for (var i = 0; i < 900 && shown == null; i++) {
        final pending = h.chat.compareDesk.pending;
        if (pending != null && pending.ready) shown = pending;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final waiting = h.chat.compareDesk.pending;
      expect(
        shown,
        isNotNull,
        reason:
            'both replies were written; generating=${h.chat.isGenerating}, '
            'replies so far: ${waiting?.drafts.map((d) => 'done=${d.done} ended=${d.ended.split(':').first} '
                'text=${d.raw.length}').toList()}, '
            'messages=${h.chat.messages.length}, last is '
            '${_ended(h.chat)}',
      );
      final drafts = shown!.drafts;
      // Lengths only: what a model wrote is not for the log.
      // ignore: avoid_print
      print(
        '[live] $model: replies of ${drafts[0].visible.length} and '
        '${drafts[1].visible.length} characters, thinking of '
        '${drafts[0].thinking.length} and ${drafts[1].thinking.length}',
      );
      expect(drafts.every((d) => !d.failed), isTrue);
      expect(drafts.every((d) => d.visible.isNotEmpty), isTrue);
      expect(drafts[0].visible, isNot(drafts[1].visible));
      expect(drafts.every((d) => d.thinking.isNotEmpty), isTrue);
      expect(drafts.every((d) => !d.visible.contains('<think>')), isTrue);

      h.chat.compareDesk.decide(
        const ComparisonDecision(outcome: ComparisonOutcome.chose, chosen: 1),
      );
      await sending;
      final record = (await _kept(h.chat)).single;
      expect(record.sameRequest, isTrue, reason: 'one request, two replies');
      expect(record.requestBody['model'], model);
      expect(record.model, model);
      expect(record.thinkingOn, isTrue);
      expect(record.landed, h.chat.messages.last.displayText);
      expect(record.candidates[1].visible, isNotEmpty);
      expect(h.chat.messages.last.thinkingContent, isNotEmpty);
    },
  );

  test('the files the export tool shares import no Flutter', () {
    const shared = [
      'comparison_record.dart',
      'comparison_reasons.dart',
      'comparison_export.dart',
      'comparison_log.dart',
    ];
    const dir = 'package:front_porch_ai/services/chat/compare/';
    const also = [
      // Flutter-free themselves: think tags, and the markers they read.
      'package:front_porch_ai/utils/think_tags.dart',
    ];
    for (final name in shared) {
      final imports = RegExp(r'''^import\s+['"]([^'"]+)['"]''', multiLine: true)
          .allMatches(
            File('lib/services/chat/compare/$name').readAsStringSync(),
          )
          .map((m) => m.group(1)!);
      for (final target in imports) {
        expect(
          target.startsWith('dart:') ||
              also.contains(target) ||
              shared.any((other) => target == '$dir$other'),
          isTrue,
          reason: '$name imports $target',
        );
      }
    }
    final thinkTags = File('lib/utils/think_tags.dart').readAsStringSync();
    expect(thinkTags, isNot(contains('package:flutter')));
    expect(
      File('lib/utils/reasoning_markers.dart').readAsStringSync(),
      isNot(contains("import '")),
    );
  });
}
