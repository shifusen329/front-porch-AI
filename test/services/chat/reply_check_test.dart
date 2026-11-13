// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The reply check: reading the model's verdict, the request it is asked
// with, its settings, and the whole turn through the real chat engine
// against a listening server. Every chat line here is made up.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/chat_components/bubbles/message_bubble.realism.dart';
import 'package:front_porch_ai/ui/chat_components/chat_components.dart';
import 'package:front_porch_ai/ui/pages/chat_page.composer_parts.dart';
import 'package:front_porch_ai/ui/pages/chat_page.dart';
import 'package:front_porch_ai/ui/settings/widgets/widgets.dart';
import 'package:provider/provider.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../golden/support/fakes_services.dart' show FakeVoiceManager;
import '../../helpers/speech_server.dart';
import '../../helpers/tts_test_rig.dart'
    show TestPlayer, mockAudioChannels, untilTrue;
import '../../ui/pages/home/home_page_harness.dart';

const _objects =
    '{"contradicts": true, "earlier": "Alex is bare to the waist.", '
    '"now": "Mira straightens his collar."}';
const _fine = '{"contradicts": false, "earlier": "", "now": ""}';

/// Answers to the second quick question: the objection stands, or the two
/// things quoted can both be true.
const _stands = '{"both_true": false}';
const _agrees = '{"both_true": true}';

const _first = ' *Mira straightens Alex\'s collar and smiles at him.*';
const _second = ' *Mira drapes her shawl over his bare shoulders.*';
const _third = ' *Mira hands him a dry blanket from the chest.*';

/// A model that answers with [answer] after [delay], or throws.
class _Answering extends LLMService {
  _Answering(this.answer, {this.delay = Duration.zero, this.ready = true});

  final Object answer;
  final Duration delay;
  final bool ready;
  final asked = <GenerationParams>[];

  @override
  bool get isReady => ready;

  @override
  String get backendName => 'test';

  @override
  Stream<String> generateStream(GenerationParams params) async* {
    asked.add(params);
    await Future<void>.delayed(delay);
    final a = answer;
    if (a is! String) throw a;
    final half = a.length ~/ 2;
    yield a.substring(0, half);
    yield a.substring(half);
  }
}

GenerationParams _params({bool careful = false}) => replyCheckParams(
  systemText: 'You are Mira.',
  userText: 'Alex: hello\nMira:',
  reply: ' *She waves.*',
  careful: careful,
);

typedef _Rig = ({
  AppDatabase db,
  ChatService chat,
  StorageService storage,
  FakeBackendServer backend,
});

/// The real chat engine on a listening server, with a made-up character
/// whose Realism and Needs are off. The reply check is switched on through
/// the real settings store, as the Settings row does.
Future<_Rig> _rig({
  List<List<String>> replies = const [],
  List<String> verdicts = const [],
  ReplyCheckApproach approach = ReplyCheckApproach.quick,
  int rewrites = 1,
  bool on = true,
  bool realism = false,
}) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': realism,
  });
  final backend = await FakeBackendServer.start(replyPieces: const [_first]);
  backend.chatReplyQueue.addAll(replies);
  backend.replyCheckAnswers.addAll(verdicts);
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
          apiUrl: '${backend.baseUrl}/v1',
          modelName: 'smoke-model',
        );
  await storage.initialized;
  await storage.updateReplyCheck(() {
    ReplyCheckSetting.enabled = on;
    ReplyCheckSetting.approach = approach;
    ReplyCheckSetting.rewrites = rewrites;
  });
  await chat.setActiveCharacter(
    CharacterCard(
      name: 'Mira',
      description: 'Exists only inside the reply-check test.',
      firstMessage: 'The fire is lit. Come in out of the rain.',
      frontPorchExtensions: FrontPorchExtensions(
        realismEnabled: realism,
        needsSimEnabled: false,
        chaosModeEnabled: false,
      ),
    )..dbId = 'char-replycheck',
  );
  addTearDown(() async {
    chat.dispose();
    await backend.close();
    await db.close();
  });
  return (db: db, chat: chat, storage: storage, backend: backend);
}

List<dynamic> _messagesOf(String body) =>
    (jsonDecode(body) as Map<String, dynamic>)['messages'] as List<dynamic>;

Map<String, dynamic>? _marker(ChatMessage m) =>
    (m.activeMetadata?[kReplyCheckMetaKey] as Map?)?.cast<String, dynamic>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('fpai_rc_').path,
      );

  tearDown(() {
    ReplyCheckSetting.reset();
    replyCheckPhase.value = kReplyCheckIdle;
    replyCheckLive.value = '';
  });

  group('reading the verdict', () {
    test('an objection carries what was established and what conflicts', () {
      final v = parseReplyCheckAnswer(_objects)!;
      expect(v.contradicts, isTrue);
      expect(v.earlier, 'Alex is bare to the waist.');
      expect(v.now, 'Mira straightens his collar.');
      expect(v.note, contains('bare to the waist'));
      expect(v.note, contains('straightens his collar'));
    });

    test('no objection', () {
      expect(parseReplyCheckAnswer(_fine)!.contradicts, isFalse);
    });

    test('a code fence, thinking and words after the answer are ignored', () {
      expect(
        parseReplyCheckAnswer(
          '<think>collar… but no shirt</think>```json\n$_objects\n```\n\n'
          'Wait, is {that} right?',
        )!.contradicts,
        isTrue,
      );
    });

    test('JSON that does not quite parse still gives its verdict', () {
      final v = parseReplyCheckAnswer(
        '{"contradicts": true, "earlier": "she said "never"", "now": "x"}',
      )!;
      expect(v.contradicts, isTrue);
      expect(v.note, isNotEmpty, reason: 'a note even with no usable quotes');
    });

    // Seen on a long real reply: the quick answer quoted so much of it that
    // it reached its length limit, and the objection arrived with no reason.
    test('an answer cut off part-way through a quote keeps what it had', () {
      final v = parseReplyCheckAnswer(
        '{"contradicts": true, "earlier": "Alex is bare to the waist.", '
        '"now": "Mira straightens his col',
      )!;
      expect(v.contradicts, isTrue);
      expect(v.earlier, 'Alex is bare to the waist.');
      expect(v.now, 'Mira straightens his col…');
      expect(v.note, contains('bare to the waist'));

      final early = parseReplyCheckAnswer('{"contradicts": false, "earl')!;
      expect(early.contradicts, isFalse);
      expect(early.earlier, isEmpty);
    });

    test('anything else is no verdict', () {
      expect(parseReplyCheckAnswer(''), isNull);
      expect(parseReplyCheckAnswer('I think the reply is fine.'), isNull);
      expect(parseReplyCheckAnswer('{"contradicts": "maybe"}'), isNull);
      expect(parseReplyCheckAnswer('{"contradicts": tr'), isNull);
    });

    test('a long reason is cut to fit a regeneration note', () {
      final v = ReplyCheckVerdict(contradicts: true, earlier: 'x' * 900);
      expect(v.note.length, lessThanOrEqualTo(kReplyCheckNoteChars + 1));
    });
  });

  group('the request', () {
    test('repeats what the reply was written from, then asks', () {
      final p = _params();
      expect(p.openAiMessages.map((m) => m['role']), [
        'system',
        'user',
        'assistant',
        'user',
      ]);
      expect(p.openAiMessages[0]['content'], 'You are Mira.');
      expect(p.openAiMessages[1]['content'], 'Alex: hello\nMira:');
      expect(p.openAiMessages[2]['content'], ' *She waves.*');
      expect(p.openAiMessages[3]['content'], kReplyCheckTask);
    });

    test('the measuring tool asks the same question, word for word', () {
      // tools/consistency_harness.dart is plain Dart and cannot import the
      // app, so it carries a copy. What was measured must be what is asked.
      final tool = File('tools/consistency_harness.dart').readAsStringSync();
      String constant(String name) {
        final body = tool.split('const $name =')[1].split(';\n').first;
        return RegExp(r"'((?:[^'\\]|\\.)*)'")
            .allMatches(body)
            .map(
              (m) => m
                  .group(1)!
                  .replaceAll(r"\'", "'")
                  .replaceAll(r'\"', '"')
                  .replaceAll(r'\n', '\n'),
            )
            .join();
      }

      expect(
        '${constant('_appTask')}\n${constant('_verdictFirstAnswer')}',
        kReplyCheckTask,
      );
      expect(constant('_suspiciousNote'), kReplyCheckSuspiciousNote);
      expect(constant('_pairCheck'), kReplyCheckPairTask);
    });

    test('the second quick answer: the objection stands only when the two '
        'cannot both be true', () {
      expect(parseReplyCheckPairAnswer(_stands), isTrue);
      expect(parseReplyCheckPairAnswer(_agrees), isFalse);
      expect(
        parseReplyCheckPairAnswer('```json\n{ "both_true" : false }\n```'),
        isTrue,
      );
      expect(parseReplyCheckPairAnswer('They agree.'), isNull);
    });

    test('quick has thinking off; careful has it on with room to think', () {
      final quick = _params();
      expect(quick.reasoningEnabled, isFalse);
      expect(quick.reasoningMaxTokens, 0);
      final careful = _params(careful: true);
      expect(careful.reasoningEnabled, isTrue);
      expect(careful.reasoningMaxTokens, isNull);
      expect(careful.maxLength, greaterThan(quick.maxLength * 5));
    });
  });

  group('asking', () {
    test('a readable answer is the verdict', () async {
      final llm = _Answering(_objects);
      final v = await askReplyCheck(
        llm,
        _params(),
        timeout: const Duration(seconds: 2),
      );
      expect(v!.contradicts, isTrue);
      expect(llm.asked, hasLength(1));
    });

    test('the answer is handed on as it arrives', () async {
      final heard = <String>[];
      await askReplyCheck(
        _Answering(_objects),
        _params(),
        timeout: const Duration(seconds: 2),
        onText: heard.add,
      );
      expect(heard, hasLength(2));
      expect(_objects, startsWith(heard.first));
      expect(heard.last, _objects);
    });

    test('a server that is not ready is not asked', () async {
      final llm = _Answering(_objects, ready: false);
      expect(
        await askReplyCheck(
          llm,
          _params(),
          timeout: const Duration(seconds: 2),
        ),
        isNull,
      );
      expect(llm.asked, isEmpty);
    });

    test(
      'no verdict from an error, an unreadable answer or a slow one',
      () async {
        Future<ReplyCheckVerdict?> ask(_Answering llm) => askReplyCheck(
          llm,
          _params(),
          timeout: const Duration(milliseconds: 60),
        );
        expect(await ask(_Answering(StateError('down'))), isNull);
        expect(await ask(_Answering('Looks fine to me.')), isNull);
        expect(
          await ask(
            _Answering(_objects, delay: const Duration(milliseconds: 400)),
          ),
          isNull,
        );
      },
    );

    test('skipping ends the wait at once', () async {
      final clock = Stopwatch()..start();
      final pending = askReplyCheck(
        _Answering(_objects, delay: const Duration(seconds: 3)),
        _params(),
        timeout: const Duration(seconds: 5),
        skipped: beginReplyCheckWait(),
      );
      skipReplyCheck();
      expect(await pending, isNull);
      expect(clock.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  group('the settings', () {
    test('start off, with one rewrite, two-step, on the chat model', () {
      expect(ReplyCheckSetting.enabled, isFalse);
      expect(ReplyCheckSetting.rewrites, 1);
      expect(ReplyCheckSetting.approach, ReplyCheckApproach.twoStep);
      expect(ReplyCheckSetting.server, ReplyCheckServer.chatModel);
      expect(ReplyCheckSetting.collapsed, isFalse, reason: 'pop-up open');
    });

    test('are remembered, and a bad stored value falls back', () async {
      String key(String k) => k;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ReplyCheckSetting.enabled = true;
      ReplyCheckSetting.rewrites = 3;
      ReplyCheckSetting.approach = ReplyCheckApproach.careful;
      ReplyCheckSetting.server = ReplyCheckServer.own;
      ReplyCheckSetting.ownUrl = 'http://127.0.0.1:9/v1';
      ReplyCheckSetting.ownModel = 'some-model';
      ReplyCheckSetting.collapsed = true;
      await ReplyCheckSetting.save(prefs, key);

      ReplyCheckSetting.reset();
      ReplyCheckSetting.load(prefs, key);
      expect(ReplyCheckSetting.enabled, isTrue);
      expect(ReplyCheckSetting.rewrites, 3);
      expect(ReplyCheckSetting.approach, ReplyCheckApproach.careful);
      expect(ReplyCheckSetting.server, ReplyCheckServer.own);
      expect(ReplyCheckSetting.ownIsSet, isTrue);
      expect(ReplyCheckSetting.collapsed, isTrue);

      await prefs.setInt('reply_check_rewrites', 40);
      await prefs.setString('reply_check_approach', 'no-such-approach');
      ReplyCheckSetting.load(prefs, key);
      expect(ReplyCheckSetting.rewrites, ReplyCheckSetting.mostRewrites);
      expect(ReplyCheckSetting.approach, ReplyCheckApproach.twoStep);
    });
  });

  group('a whole turn', () {
    const said = 'I shake the rain off and sit down by the fire with her.';

    test('setting off: one request, and the reply is untouched', () async {
      final h = await _rig(on: false, verdicts: [_objects]);
      await h.chat.sendMessage(said);
      expect(h.backend.replyCheckRequests, 0);
      expect(h.backend.chatRequests, 1);
      expect(h.chat.messages.last.swipes, hasLength(1));
      expect(_marker(h.chat.messages.last), isNull);
    });

    test('a reply that passes is checked once, with the request it was '
        'written from, and is left alone', () async {
      final h = await _rig(verdicts: [_fine]);
      await h.chat.sendMessage(said);
      final reply = h.chat.messages.last;
      expect(h.backend.replyCheckRequests, 1);
      expect(h.backend.chatRequests, 1);
      expect(reply.swipes, hasLength(1));
      expect(_marker(reply), {
        'status': 'passed',
        'rewrites': 0,
      }, reason: 'a checked reply says so on its bubble');
      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.isSettlingTurn, isFalse);

      final wrote = _messagesOf(h.backend.lastChatBody);
      final asked = _messagesOf(h.backend.replyCheckBodies.single);
      expect(
        asked.take(wrote.length).toList(),
        wrote,
        reason: 'the same system and chat text, so the server reuses its read',
      );
      expect((asked[wrote.length] as Map)['role'], 'assistant');
      expect(
        (asked[wrote.length] as Map)['content'],
        contains('straightens Alex'),
      );
      expect((asked.last as Map)['content'], kReplyCheckTask);
    });

    test('a reply that contradicts is rewritten with the reason; the first '
        'reply is the earlier swipe', () async {
      final h = await _rig(
        replies: [
          [_first],
          [_second],
        ],
        verdicts: [_objects, _fine],
      );
      await h.chat.sendMessage(said);
      final reply = h.chat.messages.last;
      expect(reply.isUser, isFalse);
      expect(reply.swipes.map((s) => s.trim()), [
        _first.trim(),
        _second.trim(),
      ]);
      expect(reply.swipeIndex, 1);
      expect(
        h.chat.messages.where((m) => !m.isUser),
        hasLength(2),
        reason: 'the greeting and one reply, not two replies',
      );
      expect(h.backend.chatRequests, 2);
      expect(h.backend.replyCheckRequests, 2);
      expect(h.backend.lastChatBody, contains('bare to the waist'));
      expect(h.backend.lastChatBody, contains('straightens his collar'));
      expect(_marker(reply), {
        'status': 'rewritten',
        'rewrites': 1,
        'reason': contains('bare to the waist'),
      });
      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.isSettlingTurn, isFalse);
      expect(replyCheckPhase.value, kReplyCheckIdle);
      expect(h.backend.unexpectedPaths, isEmpty);
    });

    test('the tries are respected, and a reply that still fails is kept and '
        'marked', () async {
      final h = await _rig(
        replies: [
          [_first],
          [_second],
        ],
        verdicts: [_objects, _objects, _objects],
      );
      await h.chat.sendMessage(said);
      final reply = h.chat.messages.last;
      expect(h.backend.chatRequests, 2, reason: 'one rewrite, not two');
      expect(reply.swipes, hasLength(2));
      expect(reply.text.trim(), _second.trim());
      expect(_marker(reply)?['status'], 'unresolved');
      expect(_marker(reply)?['reason'], contains('bare to the waist'));
    });

    test(
      'with two tries, only the first and the last reply are kept',
      () async {
        final h = await _rig(
          rewrites: 2,
          replies: [
            [_first],
            [_second],
            [_third],
          ],
          verdicts: [_objects, _objects, _fine],
        );
        await h.chat.sendMessage(said);
        final reply = h.chat.messages.last;
        expect(h.backend.chatRequests, 3);
        expect(reply.swipes.map((s) => s.trim()), [
          _first.trim(),
          _third.trim(),
        ]);
        expect(_marker(reply)?['status'], 'rewritten');
        expect(_marker(reply)?['rewrites'], 2);
      },
    );

    test('two quick questions: the second is put after the model\'s own '
        'objection, with thinking off, and decides', () async {
      final h = await _rig(
        approach: ReplyCheckApproach.twoStep,
        verdicts: [_objects, _agrees],
      );
      await h.chat.sendMessage(said);
      expect(h.backend.chatRequests, 1, reason: 'not confirmed: no rewrite');
      expect(h.backend.replyCheckRequests, 2);
      expect(h.chat.messages.last.swipes, hasLength(1));
      final first = jsonDecode(h.backend.replyCheckBodies[0]) as Map;
      final second = jsonDecode(h.backend.replyCheckBodies[1]) as Map;
      expect(
        second['chat_template_kwargs'],
        {'enable_thinking': false},
        reason:
            'a model whose thinking runs long never finished the old '
            'second look',
      );
      expect(second['max_tokens'], 60);
      final asked = second['messages'] as List;
      final before = first['messages'] as List;
      expect(
        asked.take(before.length).toList(),
        before,
        reason: 'the same request so far, so the server reuses its read',
      );
      expect((asked[before.length] as Map)['role'], 'assistant');
      expect(
        (asked[before.length] as Map)['content'],
        contains('bare to the waist'),
        reason: 'its own objection, as it wrote it',
      );
      expect((asked.last as Map)['content'], kReplyCheckPairTask);
      expect(_marker(h.chat.messages.last), {
        'status': 'cleared',
        'rewrites': 0,
        'reason': contains('bare to the waist'),
      });
    });

    test('with thinking: a quick objection the closer look does not confirm '
        'changes nothing', () async {
      final h = await _rig(
        approach: ReplyCheckApproach.thinking,
        verdicts: [_objects, _fine],
      );
      await h.chat.sendMessage(said);
      expect(h.backend.chatRequests, 1);
      expect(h.backend.replyCheckRequests, 2);
      expect(h.chat.messages.last.swipes, hasLength(1));
      final quick = jsonDecode(h.backend.replyCheckBodies[0]) as Map;
      final careful = jsonDecode(h.backend.replyCheckBodies[1]) as Map;
      expect(quick['chat_template_kwargs'], {'enable_thinking': false});
      expect(careful['chat_template_kwargs'], {'enable_thinking': true});
      String asked(Map body) =>
          ((body['messages'] as List).last as Map)['content'] as String;
      expect(
        asked(quick),
        contains(kReplyCheckSuspiciousNote),
        reason: 'the quick answer leans toward objecting',
      );
      expect(
        asked(careful),
        kReplyCheckTask,
        reason: 'the answer that decides is asked the plain question',
      );
      expect(_marker(h.chat.messages.last), {
        'status': 'cleared',
        'rewrites': 0,
        'reason': contains('bare to the waist'),
      }, reason: 'what the first look doubted is kept for the bubble');
    });

    test('two-step: a closer look that gives no answer keeps the reply and '
        'says it was not settled', () async {
      final h = await _rig(
        approach: ReplyCheckApproach.twoStep,
        verdicts: [_objects, 'I could not decide.'],
      );
      await h.chat.sendMessage(said);
      expect(h.backend.chatRequests, 1, reason: 'no rewrite');
      expect(h.chat.messages.last.swipes, hasLength(1));
      expect(_marker(h.chat.messages.last), {
        'status': 'unchecked',
        'rewrites': 0,
        'reason': contains('bare to the waist'),
      });
    });

    // Leaving the tracked state out was tried and taken back the same day:
    // without it the check took a scene from before a time skip as how
    // things still stood.
    test('the check sees the app\'s tracked state, as the reply did', () async {
      final h = await _rig(realism: true, verdicts: [_fine]);
      await h.chat.sendMessage(said);
      expect(h.backend.replyCheckRequests, 1);
      final wrote = _messagesOf(h.backend.lastChatBody);
      final asked = _messagesOf(h.backend.replyCheckBodies.single);
      expect(
        (wrote.last as Map)['content'],
        contains('[Story state'),
        reason: 'the reply was written with the tracked state in view',
      );
      expect(
        asked.take(wrote.length).toList(),
        wrote,
        reason: 'the check is put over that same request, state and all',
      );
    });

    test('two-step: a long reply is asked the plain quick question', () async {
      final long =
          ' ${List.filled(12, 'Mira banks the fire and listens to '
          'the rain on the shutters.').join(' ')}';
      final h = await _rig(
        approach: ReplyCheckApproach.twoStep,
        replies: [
          [long],
        ],
        verdicts: [_fine],
      );
      await h.chat.sendMessage(said);
      final quick = _messagesOf(h.backend.replyCheckBodies.single);
      expect(
        (quick.last as Map)['content'],
        kReplyCheckTask,
        reason:
            'leaning toward objecting sent nine good long replies in '
            'ten to the closer look, and caught nothing more',
      );
      expect(replyCheckLeansToObject('one two three'), isTrue);
      expect(
        replyCheckLeansToObject(
          List.filled(kReplyCheckLeanWords, 'w').join(' '),
        ),
        isTrue,
      );
      expect(
        replyCheckLeansToObject(
          List.filled(kReplyCheckLeanWords + 1, 'w').join(' '),
        ),
        isFalse,
      );
    });

    test('two-step: an objection confirmed is rewritten', () async {
      final h = await _rig(
        approach: ReplyCheckApproach.twoStep,
        replies: [
          [_first],
          [_second],
        ],
        verdicts: [_objects, _stands, _fine],
      );
      final seen = <ReplyCheckPhase>[];
      void record() => seen.add(replyCheckPhase.value);
      replyCheckPhase.addListener(record);
      addTearDown(() => replyCheckPhase.removeListener(record));
      await h.chat.sendMessage(said);
      expect(h.backend.chatRequests, 2);
      expect(h.chat.messages.last.swipes, hasLength(2));

      // What the pop-up is given to show at each step.
      expect(seen.first.stage, ReplyCheckStage.checking);
      expect(seen.first.finding, isEmpty);
      final closer = seen.firstWhere(
        (p) => p.stage == ReplyCheckStage.confirming,
      );
      expect(closer.finding, contains('bare to the waist'));
      final rewrite = seen.firstWhere(
        (p) => p.stage == ReplyCheckStage.rewriting,
      );
      expect(rewrite.finding, contains('straightens his collar'));
      expect((rewrite.attempt, rewrite.of), (1, 1));
      expect(seen.last, kReplyCheckIdle);
      expect(replyCheckLive.value, isEmpty);
    });

    test('an answer that cannot be read leaves the reply as written', () async {
      final h = await _rig(verdicts: ['It all looks consistent to me.']);
      await h.chat.sendMessage(said);
      expect(h.backend.chatRequests, 1);
      expect(h.chat.messages.last.swipes, hasLength(1));
      expect(h.chat.messages.last.text.trim(), _first.trim());
      expect(_marker(h.chat.messages.last), {
        'status': 'unchecked',
        'rewrites': 0,
      });
    });

    test('Skip accepts the reply while the check is still waiting', () async {
      final h = await _rig(verdicts: [_objects]);
      h.backend.holdReplyCheck = Completer<void>();
      final turn = h.chat.sendMessage(said);
      for (var i = 0; i < 4000 && h.backend.replyCheckRequests == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(replyCheckPhase.value.stage, ReplyCheckStage.checking);
      skipReplyCheck();
      await turn;
      h.backend.holdReplyCheck!.complete();
      expect(h.backend.chatRequests, 1);
      expect(h.chat.messages.last.swipes, hasLength(1));
      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.isSettlingTurn, isFalse);
    });

    test('Stop during the check keeps the reply', () async {
      final h = await _rig(verdicts: [_objects]);
      h.backend.holdReplyCheck = Completer<void>();
      final turn = h.chat.sendMessage(said);
      for (var i = 0; i < 4000 && h.backend.replyCheckRequests == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(h.chat.isGenerating, isTrue, reason: 'Stop is on screen');
      h.chat.stopGeneration();
      await turn;
      h.backend.holdReplyCheck!.complete();
      expect(h.backend.chatRequests, 1, reason: 'no rewrite was started');
      expect(h.chat.messages.last.text.trim(), _first.trim());
      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.isSettlingTurn, isFalse);
    });

    test('a rewrite the server refuses leaves the first reply in the '
        'chat', () async {
      final h = await _rig(verdicts: [_objects]);
      h.backend.failChatCompletionContaining = 'Critique:';
      await h.chat.sendMessage(said);
      final replies = h.chat.messages
          .where((m) => !m.isUser && m.sender != 'System')
          .toList();
      expect(replies.last.text.trim(), _first.trim());
      expect(replies.last.swipes, hasLength(1));
      expect(h.chat.isGenerating, isFalse);
      expect(h.chat.isSettlingTurn, isFalse);
    });

    test('a manual regenerate is checked too, and keeps its own earlier '
        'swipe', () async {
      final h = await _rig(
        replies: [
          [_first],
          [_second],
          [_third],
        ],
        verdicts: [_fine, _objects, _fine],
      );
      await h.chat.sendMessage(said);
      await h.chat.regenerateLastMessage();
      final reply = h.chat.messages.last;
      expect(h.backend.chatRequests, 3);
      expect(reply.swipes.map((s) => s.trim()), [
        _first.trim(),
        _third.trim(),
      ], reason: 'the accepted first reply, then the regenerate that passed');
      expect(h.chat.isSettlingTurn, isFalse);
    });

    test('the after-reply work runs for the reply that stands, once', () async {
      final passed = await _rig(verdicts: [_fine]);
      await passed.chat.sendMessage(said);
      final rewritten = await _rig(
        replies: [
          [_first],
          [_second],
        ],
        verdicts: [_objects, _fine],
      );
      await rewritten.chat.sendMessage(said);
      expect(
        rewritten.backend.evalRequests,
        passed.backend.evalRequests,
        reason: 'the rejected reply is never scored or clocked',
      );
    });

    test('the debug log says what the check did, and why a turn was not '
        'checked', () async {
      final lines = <String>[];
      final printed = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null && message.startsWith('[ReplyCheck]')) {
          lines.add(message);
        }
      };
      addTearDown(() => debugPrint = printed);

      final h = await _rig(
        approach: ReplyCheckApproach.twoStep,
        replies: [
          [_first],
          [_second],
          [' Come in.'],
        ],
        verdicts: [_objects, _stands, _fine],
      );
      await h.chat.sendMessage(said);
      expect(lines, [
        allOf(
          startsWith('[ReplyCheck] quick look ('),
          contains(' ms): objects. '),
          contains('bare to the waist'),
        ),
        allOf(
          startsWith('[ReplyCheck] second look ('),
          contains(' ms): objects. '),
        ),
        '[ReplyCheck] rewriting, try 1 of 1',
        allOf(
          startsWith('[ReplyCheck] quick look ('),
          endsWith(' ms): no objection'),
        ),
      ]);

      lines.clear();
      await h.chat.sendMessage('I nod.');
      expect(lines, ['[ReplyCheck] not checked: under six words']);
    });

    test('a rejected reply is never sent to speech; the one that stands '
        'is', () async {
      mockAudioChannels();
      final speech = await SpeechServer.start();
      final h = await _rig(
        replies: [
          [' Mira straightens the collar of his shirt.'],
          [' Mira drapes her shawl over his shoulders.'],
        ],
        verdicts: [_objects, _fine],
      );
      final voice = h.storage.ttsSettings;
      await voice.setTtsEnabled(true);
      await voice.setTtsEngine('openai');
      await voice.setOpenaiTtsBaseUrl(speech.baseUrl);
      await voice.setOpenaiTtsModel(SpeechServer.model);
      await voice.setTtsVoiceModel(speech.voices.first);
      await voice.setTtsAutoPlay(true);
      final tts = TtsService(
        h.storage,
        FakeVoiceManager(),
        player: TestPlayer(),
      );
      addTearDown(tts.dispose);
      h.chat.setTtsService(tts);

      await h.chat.sendMessage(said);
      expect(h.chat.messages.last.swipes, hasLength(2));
      await untilTrue(
        () => speech.requests.isNotEmpty,
        'the reply that stands to be spoken',
      );
      // Long enough for a stray request for the first reply to arrive.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final spoken = [
        for (final r in speech.requests) '${r.body['input']}',
      ].join(' ');
      expect(spoken, contains('shawl'));
      expect(
        spoken,
        isNot(contains('collar')),
        reason: 'the rejected reply was read aloud',
      );
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('in a group, the member is rewritten as themselves and the turn '
        'order moves once', () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({
        'update_auto_check': false,
        'realism_default': false,
      });
      final backend = await FakeBackendServer.start(
        replyPieces: const [_first],
      );
      backend.chatReplyQueue.addAll([
        [_first],
        [_second],
        [_third],
      ]);
      backend.replyCheckAnswers.addAll([_objects, _fine, _fine]);
      final db = AppDatabase.forTesting();
      final storage = StorageService();
      final groups = GroupChatRepository(storage, db);
      final chat =
          ChatService(
              KoboldService(storage),
              UserPersonaService(db),
              storage,
              WorldRepository(storage, db),
            )
            ..setDatabase(db)
            ..setCharacterRepository(CharacterRepository(db, storage))
            ..testLlmServiceOverride = OpenRouterService(
              apiUrl: '${backend.baseUrl}/v1',
              modelName: 'smoke-model',
            );
      addTearDown(() async {
        chat.dispose();
        await backend.close();
        await db.close();
      });
      await storage.initialized;
      await storage.updateReplyCheck(() {
        ReplyCheckSetting.enabled = true;
        ReplyCheckSetting.approach = ReplyCheckApproach.quick;
      });
      await db.insertGroup(
        GroupsCompanion.insert(id: 'grp-check', name: 'Fireside'),
      );
      for (final name in ['Ada', 'Bea', 'Cy']) {
        await db.insertGroupMember(
          GroupMembersCompanion.insert(
            id: 'mem-${name.toLowerCase()}',
            groupId: 'grp-check',
            name: name,
            personality: Value('$name sits by the fire.'),
            avatarFilename: Value('${name.toLowerCase()}.png'),
          ),
        );
      }
      await chat.setActiveGroup(
        GroupChat(id: 'grp-check', name: 'Fireside'),
        groupRepo: groups,
      );
      expect(chat.nextCharacter?.name, 'Ada', reason: 'baseline: Ada first');
      final before = chat.messages.length;

      await chat.sendMessage(said);
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final reply = chat.messages.last;
      expect(reply.sender, 'Ada');
      expect(reply.swipes.map((s) => s.trim()), [
        _first.trim(),
        _second.trim(),
      ]);
      expect(
        chat.messages.length,
        before + 2,
        reason: 'what was said and one reply, not two replies',
      );
      expect(_marker(reply)?['status'], 'rewritten');
      expect(backend.chatRequests, 2);
      expect(
        chat.nextCharacter?.name,
        'Bea',
        reason: 'the rewrite did not use up a turn',
      );
      expect(chat.isGenerating, isFalse);
      expect(chat.isSettlingTurn, isFalse);

      await chat.triggerNextCharacter();
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(chat.messages.last.sender, 'Bea');
      expect(chat.messages.last.text.trim(), _third.trim());
      expect(chat.messages.last.swipes, hasLength(1));
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('on screen', () {
    Future<void> phone(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 900),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
    }

    /// The pop-up and the line it collapses to, as the chat page lays them
    /// out: the line in the page, the pop-up over it.
    Future<StorageService> chat(
      WidgetTester tester, {
      Size size = const Size(400, 900),
      bool collapsed = false,
    }) async {
      SharedPreferences.setMockInitialValues({});
      late StorageService storage;
      await tester.runAsync(() async {
        storage = StorageService();
        await storage.initialized;
        await storage.updateReplyCheck(
          () => ReplyCheckSetting.collapsed = collapsed,
        );
      });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<StorageService>.value(
          value: storage,
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: const TextScaler.linear(2),
              ),
              child: const Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    Column(children: [Spacer(), ReplyCheckStrip()]),
                    ReplyCheckPopup(),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return storage;
    }

    Future<void> saved(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }

    final popup = find.byKey(const ValueKey('reply-check-popup'));
    final strip = find.byKey(const ValueKey('reply-check-strip'));
    const found =
        'The chat established: Alex is bare to the waist. The reply had: '
        'Mira straightens his collar.';

    testWidgets('the pop-up waits out a quick check, then shows the step, '
        'the finding and the answer as it arrives', (tester) async {
      await chat(tester);
      expect(popup, findsNothing);

      replyCheckPhase.value = (
        stage: ReplyCheckStage.checking,
        attempt: 0,
        of: 2,
        finding: '',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(popup, findsNothing, reason: 'a quick check does not flash it');
      replyCheckPhase.value = kReplyCheckIdle;
      await tester.pump(const Duration(seconds: 2));
      expect(popup, findsNothing, reason: 'that check ended; nothing to show');

      replyCheckPhase.value = (
        stage: ReplyCheckStage.checking,
        attempt: 0,
        of: 2,
        finding: '',
      );
      await tester.pump();
      await tester.pump(ReplyCheckPopup.showAfter);
      expect(popup, findsOneWidget);
      expect(find.text('Checking the reply against the chat…'), findsOneWidget);
      expect(find.text('WHAT IT FOUND'), findsNothing);
      expect(strip, findsNothing, reason: 'one or the other, never both');

      replyCheckPhase.value = kReplyCheckIdle;
      await tester.pump();
      replyCheckPhase.value = (
        stage: ReplyCheckStage.confirming,
        attempt: 0,
        of: 2,
        finding: found,
      );
      await tester.pump();
      expect(popup, findsOneWidget, reason: 'an objection shows at once');
      expect(find.text('Taking a closer look at the reply…'), findsOneWidget);
      expect(find.text(found), findsOneWidget);
      replyCheckLive.value = '<think>Alex took his shirt off earlier';
      await tester.pump();
      expect(find.text('Alex took his shirt off earlier'), findsOneWidget);

      var skipped = false;
      unawaited(beginReplyCheckWait().then((_) => skipped = true));
      await tester.tap(find.byKey(const ValueKey('reply-check-popup-skip')));
      await tester.pump();
      expect(skipped, isTrue);

      replyCheckLive.value = '';
      replyCheckPhase.value = (
        stage: ReplyCheckStage.rewriting,
        attempt: 1,
        of: 2,
        finding: found,
      );
      await tester.pump();
      expect(find.text('Rewriting the reply (try 1 of 2)…'), findsOneWidget);
      expect(find.text(found), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reply-check-popup-skip')),
        findsNothing,
        reason: 'a rewrite is a reply being written: Stop ends it',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Minimize collapses it to one line, Show details opens it '
        'again, and the choice is remembered', (tester) async {
      await chat(tester);
      replyCheckPhase.value = (
        stage: ReplyCheckStage.confirming,
        attempt: 0,
        of: 2,
        finding: found,
      );
      await tester.pump();
      expect(popup, findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('reply-check-minimize')));
      await saved(tester);
      expect(popup, findsNothing);
      expect(strip, findsOneWidget);
      expect(find.text('Taking a closer look at the reply…'), findsOneWidget);
      expect(find.text(found), findsNothing, reason: 'one line, no details');
      expect(tester.getSize(strip).height, lessThan(140));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('reply_check_collapsed'), isTrue);

      await tester.tap(find.byKey(const ValueKey('reply-check-expand')));
      await saved(tester);
      expect(popup, findsOneWidget);
      expect(strip, findsNothing);
      expect(prefs.getBool('reply_check_collapsed'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('collapsed, the line says what is happening and Skip '
        'skips', (tester) async {
      await chat(tester, collapsed: true);
      expect(strip, findsNothing);

      var skipped = false;
      unawaited(beginReplyCheckWait().then((_) => skipped = true));
      replyCheckPhase.value = (
        stage: ReplyCheckStage.checking,
        attempt: 0,
        of: 2,
        finding: '',
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(popup, findsNothing, reason: 'collapsed stays collapsed');
      expect(find.text('Checking the reply against the chat…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('reply-check-skip')));
      await tester.pump();
      expect(skipped, isTrue);

      replyCheckPhase.value = (
        stage: ReplyCheckStage.rewriting,
        attempt: 1,
        of: 2,
        finding: found,
      );
      await tester.pump();
      expect(find.text('Rewriting the reply (try 1 of 2)…'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reply-check-skip')),
        findsNothing,
        reason: 'a rewrite is a reply being written: Stop ends it',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the pop-up fits a short window and a wide one', (
      tester,
    ) async {
      for (final size in const [Size(400, 420), Size(1440, 900)]) {
        await chat(tester, size: size);
        replyCheckPhase.value = (
          stage: ReplyCheckStage.confirming,
          attempt: 0,
          of: 3,
          finding: found * 3,
        );
        replyCheckLive.value = List.filled(40, 'thinking it over').join('\n');
        await tester.pump();
        expect(popup, findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$size');
        expect(
          tester.getRect(popup).bottom,
          lessThanOrEqualTo(size.height),
          reason: 'it scrolls inside itself rather than run off $size',
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey('reply-check-popup-skip')))
              .bottom,
          lessThanOrEqualTo(tester.getRect(popup).bottom),
          reason: 'Skip is in reach without scrolling at $size',
        );
        replyCheckPhase.value = kReplyCheckIdle;
        replyCheckLive.value = '';
        await tester.pump();
      }
    });

    testWidgets('every checked reply gets a chip saying how the check '
        'came out, with the reason', (tester) async {
      Future<void> show(String status) => phone(
        tester,
        MessageRealismIndicator(
          metadata: {
            kReplyCheckMetaKey: {
              'status': status,
              'rewrites': 1,
              'reason': 'The chat established: Alex is bare to the waist.',
            },
          },
          message: ChatMessage(text: 'x', sender: 'Mira', isUser: false),
          index: 1,
          chatService: null,
          onReprocess: () {},
        ),
      );

      await show('rewritten');
      expect(find.text('Rewritten to fit the chat'), findsOneWidget);
      expect(
        find.byTooltip('The chat established: Alex is bare to the waist.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Bond'),
        findsNothing,
        reason: 'the marker alone does not mean Realism scored the reply',
      );
      await show('unresolved');
      expect(find.text('May contradict the chat'), findsOneWidget);

      await show('passed');
      expect(find.text('✓ Fits the chat'), findsOneWidget);
      await show('cleared');
      expect(find.text('✓ Fits the chat (second look)'), findsOneWidget);
      expect(
        find.byTooltip(
          'A first look objected and a closer look found no contradiction. '
          'The first look said: The chat established: Alex is bare to the '
          'waist.',
        ),
        findsOneWidget,
      );
      await show('unchecked');
      expect(find.text('Chat check: no answer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Settings row switches it on, saves each choice, and '
        'fits a phone', (tester) async {
      SharedPreferences.setMockInitialValues({});
      late StorageService storage;
      await tester.runAsync(() async {
        storage = StorageService();
        await storage.initialized;
      });
      await phone(
        tester,
        ChangeNotifierProvider<StorageService>.value(
          value: storage,
          child: const ReplyCheckRow(),
        ),
      );
      expect(find.byKey(const ValueKey('reply-check-rewrites')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('reply-check')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(ReplyCheckSetting.enabled, isTrue);
      expect(find.text('Rewrite attempts: 1'), findsOneWidget);
      expect(
        find.text('Quick check, then a second quick check'),
        findsOneWidget,
        reason: 'two-step is what a new install starts with',
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('reply-check-server')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('reply-check-server')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A server of its own').last);
      await tester.pumpAndSettle();
      expect(ReplyCheckSetting.server, ReplyCheckServer.own);
      expect(
        find.text('Until both are filled in, replies are not checked.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('reply-check-own-url')),
        'http://127.0.0.1:9/v1',
      );
      await tester.enterText(
        find.byKey(const ValueKey('reply-check-own-model')),
        'some-model',
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(ReplyCheckSetting.ownIsSet, isTrue);
      expect(
        find.text('Until both are filled in, replies are not checked.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('reply_check'), isTrue);
      expect(prefs.getString('reply_check_server'), 'own');
      expect(prefs.getString('reply_check_own_model'), 'some-model');
    });
  });

  group('on the chat page', () {
    testWidgets('the pop-up opens over the chat while a reply is checked, '
        'collapses to a line above the message box, opens again, and Skip '
        'keeps the reply', (tester) async {
      final rig = await HomeRig.build(
        tester,
        seed: (db) => seedCharacter(db, 'Mira', 'Mira.png'),
      );
      late FakeBackendServer backend;
      await tester.runAsync(() async {
        backend = await FakeBackendServer.start(replyPieces: const [_first]);
        backend.replyCheckAnswers.add(_objects);
        backend.holdReplyCheck = Completer<void>();
        await rig.storage.updateReplyCheck(() {
          ReplyCheckSetting.enabled = true;
          ReplyCheckSetting.approach = ReplyCheckApproach.quick;
        });
      });
      addTearDown(() => tester.runAsync(backend.close));
      rig.chat.testLlmServiceOverride = OpenRouterService(
        apiUrl: '${backend.baseUrl}/v1',
        modelName: 'smoke-model',
      );
      Future<void> until(bool Function() done) async {
        for (var i = 0; i < 600 && !done(); i++) {
          await _realWait(tester, 10);
        }
      }

      await rig.pump(tester);
      await tester.tap(find.text('Mira').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await until(() => !rig.chat.isLoadingSession);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ChatPage), findsOneWidget);

      final box = find.descendant(
        of: find.byType(ChatComposerField),
        matching: find.byType(TextField),
      );
      final popup = find.byKey(const ValueKey('reply-check-popup'));
      final strip = find.byKey(const ValueKey('reply-check-strip'));
      await tester.enterText(box, 'I shake the rain off and sit down.');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      await until(() => backend.replyCheckRequests > 0);
      expect(backend.replyCheckRequests, 1, reason: 'the check was asked');
      await tester.pump(ReplyCheckPopup.showAfter);
      await tester.pump();
      expect(popup.hitTestable(), findsOneWidget);
      expect(strip, findsNothing);
      expect(
        tester.getRect(popup).bottom,
        lessThanOrEqualTo(tester.getRect(box).top),
        reason: 'it does not cover the message box or Stop',
      );

      await tester.tap(find.byKey(const ValueKey('reply-check-minimize')));
      await _realWait(tester, 20);
      await tester.pump();
      expect(popup, findsNothing);
      expect(strip.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(strip).bottom,
        lessThanOrEqualTo(tester.getRect(box).top),
        reason: 'the line sits above the message box',
      );

      await tester.tap(find.byKey(const ValueKey('reply-check-expand')));
      await _realWait(tester, 20);
      await tester.pump();
      expect(popup.hitTestable(), findsOneWidget);
      expect(strip, findsNothing);

      await tester.tap(find.byKey(const ValueKey('reply-check-popup-skip')));
      await tester.pump();
      await until(() => !rig.chat.isGenerating && !rig.chat.isSettlingTurn);
      backend.holdReplyCheck!.complete();
      await _realWait(tester, 100);
      await tester.pump(const Duration(seconds: 1));
      expect(popup, findsNothing);
      expect(strip, findsNothing);
      final reply = rig.chat.messages.last;
      expect(reply.text.trim(), _first.trim());
      expect(reply.swipes, hasLength(1), reason: 'skipped: no rewrite');
      expect(backend.chatRequests, 1);
      expect(tester.takeException(), isNull);
    });

    // The phone's message box cannot be built with this suite's stand-in
    // services, so its one mount line is read instead of tapped. The pop-up
    // itself is the same page-level layer on both.
    test('the phone layout carries the collapsed line too', () {
      final chrome = File(
        'lib/ui/mobile/chat/phone_chat_chrome.dart',
      ).readAsStringSync();
      expect(chrome, contains('const ReplyCheckStrip(),'));
    });
  });
}

/// Lets real time pass (the server answers on it) and test time with it (the
/// chat's own timers run on that).
Future<void> _realWait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump(Duration(milliseconds: ms));
}
