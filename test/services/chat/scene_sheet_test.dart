// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The scene sheet: what is physically true in a chat's scene right now,
// kept so the next reply can be written from it. The sheet itself, what the
// model reports and how it is applied, and whole turns through the real
// chat engine against a listening server. Every chat line here is made up.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/chat_components/sidebar/character_state/character_state.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../helpers/double_tap.dart';

SceneLine _wearing(String who, String state) =>
    SceneLine(SceneKind.wearing, who, state);
SceneLine _thing(String who, String state) =>
    SceneLine(SceneKind.thing, who, state);
SceneLine _pair(String who, String state) =>
    SceneLine(SceneKind.arrangement, who, state);

SceneAnswer _ops(List<List<String>> ops, {bool reset = false}) => SceneAnswer(
  ops: [for (final op in ops) SceneOp(SceneKind.parse(op[0])!, op[1], op[2])],
  reset: reset,
);

const _blockOpens = 'The scene as the last reply left it';
const _locked = [
  ['thing', 'door', 'closed and locked'],
];
const _open = [
  ['thing', 'door', 'wide open'],
];

/// The model's answer to a scene-sheet question.
String _says(List<List<String>> ops, {bool reset = false}) => jsonEncode({
  'scene_ops': [
    for (final op in ops) {'kind': op[0], 'who': op[1], 'state': op[2]},
  ],
  'scene_reset': reset,
});

typedef _Rig = ({
  ChatService chat,
  FakeBackendServer backend,
  StorageService storage,
});

/// The real chat engine on a listening server, with a made-up character
/// whose Realism and Needs are off. The scene sheet is switched on through
/// the real settings store, as the Settings row does. [scene] are the
/// model's answers to the scene-sheet questions, in the order asked.
Future<_Rig> _rig({
  bool on = true,
  List<String?> scene = const [],
  List<List<String>> replies = const [],
}) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': false,
  });
  final backend = await FakeBackendServer.start(
    replyPieces: const [' *Mira nods.* "Go on."'],
  );
  backend.chatReplyQueue.addAll(replies);
  backend.sceneAnswers.addAll(scene);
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
  await storage.setSceneSheet(on);
  await chat.setActiveCharacter(
    CharacterCard(
      name: 'Mira',
      description: 'Exists only inside the scene-sheet test.',
      firstMessage: 'The fire is lit. Come in out of the rain.',
      frontPorchExtensions: FrontPorchExtensions(
        realismEnabled: false,
        needsSimEnabled: false,
        chaosModeEnabled: false,
      ),
    )..dbId = 'char-scenesheet',
  );
  addTearDown(() async {
    chat.dispose();
    await backend.close();
    await db.close();
  });
  return (chat: chat, backend: backend, storage: storage);
}

/// The chat text of the last reply request: what the model wrote from.
String _wroteFrom(FakeBackendServer backend) =>
    ((jsonDecode(backend.lastChatBody) as Map)['messages'] as List)
        .map((m) => (m as Map)['content'])
        .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('fpai_scene_').path,
      );
  tearDown(SceneSheetSetting.reset);

  group('the sheet', () {
    test('a stamp comes back as it was written', () {
      final sheet = SceneSheet([
        _pair('Mira & Alex', 'Mira stands behind Alex'),
        _wearing('Alex', 'nothing'),
        _thing('bedroom door', 'closed and locked'),
      ]);
      final back = SceneSheet.fromJson(jsonDecode(jsonEncode(sheet.toJson())));
      expect(back, sheet);
    });

    test('an empty sheet is still a stamp, and a missing one is not', () {
      expect(SceneSheet.fromJson(SceneSheet.empty.toJson()), SceneSheet.empty);
      expect(SceneSheet.fromJson(null), isNull);
      expect(SceneSheet.fromJson('nothing'), isNull);
      expect(SceneSheet.fromJson({'v': 1}), isNull);
    });

    test('text from a model cannot close the prompt block or run long', () {
      expect(sceneText('the [door] {is}\n <open>.'), 'the door is open');
      expect(sceneText('x' * 200).length, kSceneMaxChars);
    });

    test('a stamp holds no more than the most lines, the newest kept', () {
      final back = SceneSheet.fromJson({
        'lines': [
          for (var i = 0; i < kSceneMaxLines + 3; i++)
            {'kind': 'thing', 'who': 'lamp $i', 'state': 'lit'},
        ],
      })!;
      expect(back.lines.length, kSceneMaxLines);
      expect(back.lines.last.who, 'lamp ${kSceneMaxLines + 2}');
    });
  });

  group('applying what the model reports', () {
    test('a new subject is added and a known one is replaced in place', () {
      final base = SceneSheet([
        _thing('bedroom door', 'closed and locked'),
        _wearing('Alex', 'no shirt'),
      ]);
      final after = applySceneOps(
        base,
        _ops([
          ['thing', 'door', 'wide open'],
          ['wearing', 'Mira', 'only a towel'],
        ]),
      );
      expect(after.lines, [
        _thing('bedroom door', 'wide open'),
        _wearing('Alex', 'no shirt'),
        _wearing('Mira', 'only a towel'),
      ]);
    });

    test('two different doors stay two lines', () {
      final after = applySceneOps(
        SceneSheet([_thing('front door', 'locked')]),
        _ops([
          ['thing', 'back door', 'open'],
        ]),
      );
      expect(after.lines.length, 2);
    });

    test('two people hold one arrangement, however they are named', () {
      final after = applySceneOps(
        SceneSheet([_pair('Mira & Alex', 'Mira stands behind Alex')]),
        _ops([
          ['arrangement', 'Alex and Mira', 'face to face'],
        ]),
      );
      expect(after.lines, [_pair('Mira & Alex', 'face to face')]);
    });

    test('"none" takes the line off, and clears nothing it does not name', () {
      final base = SceneSheet([
        _pair('Mira & Alex', 'side by side'),
        _thing('door', 'locked'),
      ]);
      final after = applySceneOps(
        base,
        _ops([
          ['arrangement', 'Mira & Alex', 'none'],
          ['thing', 'window', 'none'],
        ]),
      );
      expect(after.lines, [_thing('door', 'locked')]);
    });

    test('a scene that moved on starts from nothing', () {
      final after = applySceneOps(
        SceneSheet([_wearing('Alex', 'nothing'), _thing('door', 'locked')]),
        _ops([
          ['wearing', 'Mira', 'a market apron'],
        ], reset: true),
      );
      expect(after.lines, [_wearing('Mira', 'a market apron')]);
    });

    test('clothing another record owns is left to that record', () {
      final after = applySceneOps(
        SceneSheet.empty,
        _ops([
          ['wearing', "Mira's", 'nothing'],
          ['wearing', 'Alex', 'nothing'],
        ]),
        wardrobeOwned: {'Mira'},
      );
      expect(after.lines, [_wearing('Alex', 'nothing')]);
    });

    test('a line about someone who is not in the scene is dropped', () {
      final after = applySceneOps(
        SceneSheet.empty,
        _ops([
          ['wearing', 'Wren', 'only a shift'],
          ['arrangement', 'Pell & Wren', 'Pell stands behind Wren'],
          ['arrangement', 'Mira & Wren', 'arm in arm'],
          ['wearing', 'Mira', 'a wet coat'],
          ['arrangement', 'Alex & Mira', 'side by side'],
          ['thing', 'lantern', 'lit'],
        ]),
        people: const ['Mira Valen', 'Alex'],
      );
      expect(after.lines, [
        _wearing('Mira', 'a wet coat'),
        _pair('Alex & Mira', 'side by side'),
        _thing('lantern', 'lit'),
      ]);
    });

    test('a full sheet lets its oldest line go', () {
      final base = SceneSheet([
        for (var i = 0; i < kSceneMaxLines; i++) _thing('lamp $i', 'lit'),
      ]);
      final after = applySceneOps(
        base,
        _ops([
          ['thing', 'hearth', 'banked'],
        ]),
      );
      expect(after.lines.length, kSceneMaxLines);
      expect(after.lines.first.who, 'lamp 1');
      expect(after.lines.last.who, 'hearth');
    });
  });

  group('reading the answer', () {
    test('a tool call, a fenced answer and loose kinds all read', () {
      final answer = parseSceneAnswer(
        '```json\n{"scene_ops": [{"kind": "clothing", "who": "Alex", '
        '"state": "no shirt."}, {"kind": "weather", "who": "sky", "state": '
        '"grey"}], "scene_reset": "true"}\n```',
      )!;
      expect(answer.reset, isTrue);
      expect(answer.ops.length, 1);
      expect(answer.ops.single.kind, SceneKind.wearing);
      expect(answer.ops.single.state, 'no shirt');
    });

    test('no change is an answer; no answer is not', () {
      final none = parseSceneAnswer('{"scene_ops": [], "scene_reset": false}')!;
      expect(none.ops, isEmpty);
      expect(none.reset, isFalse);
      expect(parseSceneAnswer(''), isNull);
      expect(parseSceneAnswer('I could not tell.'), isNull);
      expect(parseSceneAnswer('{"posture": "standing"}'), isNull);
    });
  });

  group('the prompt block', () {
    test('an empty sheet says nothing', () {
      expect(buildSceneBlock(SceneSheet.empty), '');
    });

    test('it states the lines as fact and claims no more than that', () {
      final block = buildSceneBlock(
        SceneSheet([
          _pair('Mira & Alex', 'Mira stands behind Alex'),
          _wearing('Alex', 'nothing'),
          _wearing('Mira', 'only a towel'),
          _thing('bedroom door', 'closed and locked'),
        ]),
        nothingOn: ['Wren'],
      );
      expect(
        block,
        '[The scene as the last reply left it:\n'
        '- Mira & Alex: Mira stands behind Alex.\n'
        '- Alex has nothing on.\n'
        '- Mira has on: only a towel.\n'
        '- bedroom door: closed and locked.\n'
        '- Wren has nothing on.\n'
        'These were true when that reply ended. The newest message, below, '
        'comes after them: where it changes one of them, go by the message. '
        'Everything it does not touch still holds.]',
      );
      expect(block.toLowerCase(), isNot(contains('overrid')));
      expect(block.toLowerCase(), isNot(contains('must')));
    });

    test('it keeps under its ceiling', () {
      final block = buildSceneBlock(
        SceneSheet([
          for (var i = 0; i < kSceneMaxLines; i++)
            _thing('t' * kSceneMaxChars, 's' * kSceneMaxChars),
        ]),
      );
      expect(block.length, lessThanOrEqualTo(kSceneBlockMaxChars + 2));
      expect(block, endsWith(']'));
    });
  });

  group('the question', () {
    test('it shows the sheet, names the people and asks for one answer', () {
      final prompt = buildScenePrompt(
        current: SceneSheet([_thing('door', 'locked')]),
        people: const ['Mira', 'Alex'],
        before: 'Alex: THE MESSAGE',
        reply: 'Mira: THE REPLY',
        earlier: 'EARLIER',
        toolsMode: true,
        wardrobeOwned: {'Mira'},
      );
      expect(prompt, contains('- thing | door | locked'));
      expect(prompt, contains('Name people exactly as: Mira, Alex.'));
      expect(prompt, contains('Do not report what Mira is wearing'));
      // The user's message first and on its own: its changes count as much.
      expect(
        prompt,
        contains(
          'Earlier, for context only:\nEARLIER\n\n'
          'The message before the reply:\nAlex: THE MESSAGE\n\n'
          'The reply:\nMira: THE REPLY\n\n',
        ),
      );
      expect(prompt, endsWith('no plain-text reply.'));
      final text = buildScenePrompt(
        current: SceneSheet.empty,
        people: const ['Mira', 'Alex'],
        before: '',
        reply: 'r',
        toolsMode: false,
      );
      expect(text, contains('The sheet is empty so far.'));
      expect(text, isNot(contains('The message before the reply')));
      expect(text, isNot(contains('Earlier, for context')));
      expect(text, isNot(contains('tracked elsewhere')));
      expect(text, contains('"$kSceneOpsKey"'));
      expect(text, contains('"$kSceneResetKey"'));
    });

    test('the tool asks for both fields', () {
      final parameters =
          (kSceneEvalTools.single['function'] as Map)['parameters'] as Map;
      expect(parameters['required'], [kSceneOpsKey, kSceneResetKey]);
      expect((parameters['properties'] as Map).keys, [
        kSceneOpsKey,
        kSceneResetKey,
      ]);
    });
  });

  group('stamping', () {
    // A swipe with no metadata of its own reads the message's, which is
    // also the first swipe's. A stamp written into that map would change
    // the first swipe's sheet as well.
    test('a stamp never reaches another swipe', () async {
      final mine = ChatMessage(
        text: 'I come in.',
        sender: 'Alex',
        isUser: true,
      );
      final reply = ChatMessage(
        text: 'first',
        sender: 'Mira',
        isUser: false,
        swipes: ['first', 'second'],
        metadata: {
          kSceneAfterKey: sceneStamp(
            SceneSheet([_thing('door', 'closed and locked')]),
          ),
        },
      )..swipeIndex = 1;
      final desk = SceneDesk(
        messages: () => [mine, reply],
        enabled: () => true,
        people: () => const ['Mira', 'Alex'],
        wardrobeOwned: () => const {},
        nothingOn: () => const [],
        fire: (_) async => _says(_open),
      );
      await desk.readReply(reply, newText: 'second', isContinue: false);
      expect(sceneStampOf(reply)!.lines, [_thing('door', 'wide open')]);
      reply.swipeIndex = 0;
      expect(sceneStampOf(reply)!.lines, [_thing('door', 'closed and locked')]);
    });
  });

  group('a whole turn', () {
    const cameIn = 'I come in and shut the door behind me.';
    const sat = 'I sit down by the fire and ask how her day went.';

    test('switched off: nothing is asked, stamped or sent', () async {
      final h = await _rig(on: false, scene: [_says(_locked)]);
      await h.chat.sendMessage(cameIn);
      expect(h.backend.sceneRequests, 0);
      expect(sceneStampOf(h.chat.messages.last), isNull);
      expect(h.chat.sceneSheet.isEmpty, isTrue);
      expect(_wroteFrom(h.backend), isNot(contains(_blockOpens)));
    });

    test('the reply is read once it is written, and the next reply is '
        'written from the sheet', () async {
      final h = await _rig(scene: [_says(_locked)]);
      await h.chat.sendMessage(cameIn);
      expect(
        h.backend.sceneRequests,
        1,
        reason: 'an empty sheet has nothing to go stale: no call first',
      );
      final asked = h.backend.sceneBodies.single;
      expect(asked, contains('The message before the reply:\n'));
      expect(asked, contains(cameIn));
      expect(asked, contains('The reply:\nMira: '));
      expect(_wroteFrom(h.backend), isNot(contains(_blockOpens)));
      expect(h.chat.sceneSheet.lines, [_thing('door', 'closed and locked')]);
      expect(sceneStampOf(h.chat.messages.last), h.chat.sceneSheet);

      await h.chat.sendMessage(sat);
      expect(h.backend.sceneRequests, 3);
      final before = h.backend.sceneBodies[1];
      expect(before, contains('The newest message:\n'));
      expect(before, contains(sat));
      expect(before, isNot(contains('The reply:')));
      expect(before, contains('- thing | door | closed and locked'));
      // After the chat, before the message being answered.
      final wrote = _wroteFrom(h.backend);
      expect(wrote, contains('- door: closed and locked.'));
      // Under the notes' own heading, which says the app wrote them and
      // that the conversation wins where they are behind.
      expect(wrote, contains('[Story state'));
      expect(
        wrote.indexOf('[Story state'),
        lessThan(wrote.indexOf(_blockOpens)),
      );
      expect(wrote.indexOf(cameIn), lessThan(wrote.indexOf(_blockOpens)));
      expect(wrote.indexOf(_blockOpens), lessThan(wrote.indexOf(sat)));
      expect(h.chat.isSettlingTurn, isFalse);
    });

    test('what the user\'s message changes reaches the reply being '
        'written', () async {
      final h = await _rig(scene: [_says(_locked), _says(_open)]);
      await h.chat.sendMessage(cameIn);
      await h.chat.sendMessage('I unlock the door and prop it wide open.');
      final wrote = _wroteFrom(h.backend);
      expect(wrote, contains('- door: wide open.'));
      expect(wrote, isNot(contains('closed and locked')));
      final mine = h.chat.messages[h.chat.messages.length - 2];
      expect(mine.isUser, isTrue);
      expect(sceneStampOf(mine)!.lines, [_thing('door', 'wide open')]);
    });

    test('a scene break in the user\'s message empties the sheet before '
        'the reply is written', () async {
      final h = await _rig(scene: [_says(_locked)]);
      await h.chat.sendMessage(cameIn);
      expect(h.chat.sceneSheet.isEmpty, isFalse);
      await h.chat.sendMessage(
        '---\nThe following weekend we meet at the restaurant.',
      );
      expect(_wroteFrom(h.backend), isNot(contains(_blockOpens)));
      expect(
        h.backend.sceneBodies.where((b) => b.contains('The newest message:')),
        isEmpty,
        reason: 'the sheet is gone: nothing on it can be stale',
      );
      expect(h.backend.sceneBodies.last, contains('The sheet is empty so far'));
      expect(h.chat.sceneSheet.isEmpty, isTrue);
    });

    test('regenerate and swipe: each swipe keeps the sheet read from '
        'it', () async {
      final h = await _rig(
        scene: [_says(_locked), _says(_open)],
        replies: [
          [' *Mira turns the key.* "There."'],
          [' *Mira throws the door wide.* "Let the air in."'],
        ],
      );
      await h.chat.sendMessage(cameIn);
      await h.chat.regenerateLastMessage();
      final at = h.chat.messages.length - 1;
      expect(h.chat.messages[at].swipes, hasLength(2));
      expect(h.chat.sceneSheet.lines, [_thing('door', 'wide open')]);
      await h.chat.swipeMessage(at, -1);
      expect(h.chat.sceneSheet.lines, [_thing('door', 'closed and locked')]);
      await h.chat.swipeMessage(at, 1);
      expect(h.chat.sceneSheet.lines, [_thing('door', 'wide open')]);
    });

    test('deleting the last reply goes back to the sheet before it', () async {
      final h = await _rig(
        scene: [_says(_locked), _says(const []), _says(_open)],
      );
      await h.chat.sendMessage(cameIn);
      await h.chat.sendMessage(sat);
      expect(h.chat.sceneSheet.lines, [_thing('door', 'wide open')]);
      h.chat.deleteMessage(h.chat.messages.length - 1);
      await pumpEventQueue();
      expect(h.chat.sceneSheet.lines, [_thing('door', 'closed and locked')]);
    });

    test('a call that gives no answer keeps the sheet once, then lets it '
        'go', () async {
      final h = await _rig(
        scene: [_says(_locked), for (var i = 0; i < 12; i++) null],
      );
      await h.chat.sendMessage(cameIn);
      await h.chat.sendMessage(sat);
      expect(h.chat.sceneSheet.lines, [
        _thing('door', 'closed and locked'),
      ], reason: 'one missed reply does not lose the scene');
      await h.chat.sendMessage('I ask what she is reading.');
      expect(
        h.chat.sceneSheet.isEmpty,
        isTrue,
        reason: 'a sheet nothing is reading must not go on steering',
      );
    });

    test('Continue reads only what was added, against the reply\'s own '
        'sheet, and sends no sheet', () async {
      final h = await _rig(
        scene: [
          _says(_locked),
          _says([
            ['wearing', 'Mira', 'a wet coat'],
          ]),
        ],
        replies: [
          [' *Mira turns the key.* "There."'],
          [' *She shrugs into her wet coat.*'],
        ],
      );
      await h.chat.sendMessage(cameIn);
      await h.chat.continueGeneration();
      expect(_wroteFrom(h.backend), isNot(contains(_blockOpens)));
      final asked = h.backend.sceneBodies.last;
      expect(asked, contains('- thing | door | closed and locked'));
      expect(asked, isNot(contains('The message before the reply:')));
      expect(asked, contains('wet coat'));
      expect(asked, isNot(contains('turns the key')));
      expect(h.chat.sceneSheet.lines, [
        _thing('door', 'closed and locked'),
        _wearing('Mira', 'a wet coat'),
      ]);
    });

    test('a line taken off by hand stays off when the reply is '
        'regenerated', () async {
      final h = await _rig(scene: [_says(_locked)]);
      await h.chat.sendMessage(cameIn);
      await h.chat.sendMessage(sat);
      final line = h.chat.sceneSheet.lines.single;
      await h.chat.removeSceneLine(line);
      expect(h.chat.sceneSheet.isEmpty, isTrue);
      await h.chat.regenerateLastMessage();
      expect(_wroteFrom(h.backend), isNot(contains(_blockOpens)));
      expect(h.chat.sceneSheet.isEmpty, isTrue);
    });

    test('editing a reply drops what was read from it', () async {
      final h = await _rig(scene: [_says(_locked)]);
      await h.chat.sendMessage(cameIn);
      final at = h.chat.messages.length - 1;
      h.chat.editMessage(at, '*Mira leaves the door on the latch.*');
      await pumpEventQueue();
      expect(sceneStampOf(h.chat.messages[at]), isNull);
      expect(h.chat.sceneSheet.isEmpty, isTrue);
    });
  });

  group('on screen', () {
    final sheet = SceneSheet([
      _pair(
        'Mira & Alex',
        'Mira stands behind Alex with both arms around his waist, and both '
            'of them face',
      ),
      _wearing('Alex', 'nothing'),
      _thing('bedroom door', 'closed and locked'),
    ]);

    Future<void> show(
      WidgetTester tester, {
      required Size window,
      double textScale = 1,
      required SceneSheet sheet,
      void Function(SceneLine?)? onRemove,
    }) async {
      await tester.binding.setSurfaceSize(window);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: window,
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SceneRow(sheet: sheet, onRemove: onRemove),
              ),
            ),
          ),
        ),
      );
    }

    // A sidebar column, the phone's panel, and the phone at twice the text
    // size: a long line wraps, and nothing runs off the edge.
    for (final (name, window, scale) in const [
      ('a narrow sidebar', Size(260, 600), 1.0),
      ('a wide window', Size(1440, 900), 1.0),
      ('a short window', Size(400, 260), 1.0),
      ('a phone', Size(360, 740), 1.0),
      ('a phone at twice the text size', Size(412, 915), 2.0),
    ]) {
      testWidgets('the lines fit $name', (tester) async {
        await show(tester, window: window, textScale: scale, sheet: sheet);
        expect(tester.takeException(), isNull);
        expect(find.text('Alex has nothing on'), findsOneWidget);
        expect(find.text('bedroom door: closed and locked'), findsOneWidget);
      });
    }

    // Drawn only when it held a line, the block was missing most of the
    // time (a reply often changes nothing) and nothing showed the feature
    // was on. An empty sheet now says that it is empty.
    testWidgets('an empty sheet says so, and offers nothing to clear', (
      tester,
    ) async {
      await show(
        tester,
        window: const Size(300, 400),
        sheet: SceneSheet.empty,
        onRemove: (_) {},
      );
      expect(find.text('Scene'), findsOneWidget);
      expect(find.byKey(const ValueKey('scene-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('scene-clear')), findsNothing);
    });

    testWidgets('someone Pockets shows undressed is listed, with no cross', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(300, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SceneRow(
              sheet: SceneSheet.empty,
              nothingOn: const ['Mira'],
              onRemove: (_) {},
            ),
          ),
        ),
      );
      expect(find.text('Mira has nothing on (from Pockets)'), findsOneWidget);
      expect(find.byKey(const ValueKey('scene-empty')), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('the side panel shows the block whenever the switch is on, '
        'an empty sheet included', (tester) async {
      final h = (await tester.runAsync(_rig))!;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<StorageService>.value(value: h.storage),
            ChangeNotifierProvider<ChatService>.value(value: h.chat),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: CharacterStateGroup(
                  chat: h.chat,
                  isGroup: false,
                  initiallyExpanded: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(h.chat.sceneSheet.isEmpty, isTrue);
      expect(find.byKey(const ValueKey('scene-row')), findsOneWidget);
      expect(find.byKey(const ValueKey('scene-empty')), findsOneWidget);

      await tester.runAsync(() => h.storage.setSceneSheet(false));
      await tester.pump();
      expect(find.byKey(const ValueKey('scene-row')), findsNothing);
    });

    testWidgets('a cross takes its line off once, however fast it is '
        'tapped', (tester) async {
      final reply = ChatMessage(
        text: 'x',
        sender: 'Mira',
        isUser: false,
        metadata: {kSceneAfterKey: sceneStamp(sheet)},
      );
      final desk = SceneDesk(
        messages: () => [reply],
        enabled: () => true,
        people: () => const ['Mira', 'Alex'],
        wardrobeOwned: () => const {},
        nothingOn: () => const [],
        fire: (_) async => null,
      );
      var writes = 0;
      await show(
        tester,
        window: const Size(300, 400),
        sheet: sheet,
        onRemove: (line) {
          if (line == null ? desk.clear() : desk.removeLine(line)) writes++;
        },
      );
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('scene-remove-1')),
      );
      expect(writes, 1);
      expect(desk.current().lines, [sheet.lines[0], sheet.lines[2]]);
      await doubleTapNoFrame(tester, find.byKey(const ValueKey('scene-clear')));
      expect(writes, 2);
      expect(desk.current().isEmpty, isTrue);
    });
  });

  group('the switch', () {
    test('off for a new install; on for someone who had the reply check '
        'on', () async {
      Future<bool> loaded(Map<String, Object> stored) async {
        SharedPreferences.setMockInitialValues(stored);
        SceneSheetSetting.load(await SharedPreferences.getInstance(), (k) => k);
        return SceneSheetSetting.enabled;
      }

      expect(await loaded({}), isFalse);
      expect(await loaded({'reply_check': true}), isTrue);
      expect(
        await loaded({'reply_check': true, 'scene_sheet': false}),
        isFalse,
      );
      expect(await loaded({'scene_sheet': true}), isTrue);
    });
  });

  // tools/consistency_harness.dart is a plain `dart run` tool. It measures
  // with these files, so that what it measures is the app's own wording;
  // one Flutter import here and the tool no longer starts.
  test('the files the measuring tool shares import no Flutter', () {
    const dir = 'package:front_porch_ai/services/chat/scene_sheet/';
    const shared = [
      'scene_lines.dart',
      'scene_ops.dart',
      'scene_prompt.dart',
      'scene_block.dart',
    ];
    for (final name in shared) {
      final file = File('lib/services/chat/scene_sheet/$name');
      final imports = RegExp(
        r'''^import\s+['"]([^'"]+)['"]''',
        multiLine: true,
      ).allMatches(file.readAsStringSync()).map((m) => m.group(1)!);
      for (final target in imports) {
        expect(
          target.startsWith('dart:') ||
              shared.any((other) => target == '$dir$other'),
          isTrue,
          reason: '$name imports $target',
        );
      }
    }
    // And the tool takes them by name, never through the barrel.
    for (final tool in ['steer.dart', 'scene_cases.dart']) {
      final source = File('tools/consistency_harness/$tool').readAsStringSync();
      expect(source, isNot(contains('${dir}scene_sheet.dart')), reason: tool);
    }
  });
}
