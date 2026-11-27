// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What a character is wearing as a chat opens
// (lib/services/chat/opening_wardrobe.dart): read from the opening message,
// each alternate greeting for itself; failing that from the card; and when
// neither says, asked of the user.
//
// The turns run the real chat engine against a listening server
// (FakeBackendServer), which records every question it is asked.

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
import 'package:front_porch_ai/ui/chat_components/chat_components.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../helpers/double_tap.dart';

const _greeting = 'The fire is lit. Come in out of the rain.';
const _atNight = 'It is past midnight when the knock comes.';

/// The model's answer to an opening-outfit question.
String _says({List<String> opening = const [], List<String> card = const []}) =>
    jsonEncode({kWearingInOpeningKey: opening, kWearingOnCardKey: card});

typedef _Rig = ({
  ChatService chat,
  FakeBackendServer backend,
  StorageService storage,
  AppDatabase db,
});

/// The real chat engine on a listening server, Pockets switched on through
/// the real settings store, with a made-up character opened as a new chat.
/// [answers] are the model's answers to the outfit questions, in the order
/// asked; once they run out it answers that nothing says.
Future<_Rig> _rig({
  bool pockets = true,
  bool open = true,
  List<String> alternates = const [],
  Map<String, dynamic> listed = const {},
  List<GreetingRealismSeed?> greetingSeeds = const [],
  List<String> answers = const [],
  Duration delay = Duration.zero,
}) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': false,
  });
  final backend = await FakeBackendServer.start(
    replyPieces: const [' *Mira nods.* "Go on."'],
  );
  backend.wardrobeAnswers.addAll(answers);
  backend.wardrobeDelay = delay;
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
        ..setCharacterRepository(CharacterRepository(db, storage))
        ..testLlmServiceOverride = OpenRouterService(
          apiUrl: '${backend.baseUrl}/v1',
          modelName: 'smoke-model',
        );
  await storage.initialized;
  await storage.realismSettings.setPocketsEnabled(pockets);
  addTearDown(() async {
    await chat.wearingSettled();
    chat.dispose();
    await backend.close();
    await db.close();
  });
  if (open) {
    await chat.setActiveCharacter(
      CharacterCard(
        name: 'Mira',
        description: 'Mira keeps the inn at the crossroads.',
        firstMessage: _greeting,
        alternateGreetings: alternates,
        frontPorchExtensions: FrontPorchExtensions(
          realismEnabled: false,
          needsSimEnabled: false,
          chaosModeEnabled: false,
          inventory: listed,
          greetingSeeds: greetingSeeds,
        ),
      )..dbId = 'char-openingwardrobe',
    );
  }
  return (chat: chat, backend: backend, storage: storage, db: db);
}

Pockets? _record(ChatService chat, [String name = 'Mira']) {
  final card = chat.activeGroup == null
      ? chat.activeCharacter!
      : chat.groupCharacters.firstWhere((c) => c.name == name);
  return chat.pocketsFor(chat.characterIdFor(card));
}

List<String> _worn(ChatService chat, [String name = 'Mira']) => [
  for (final item in _record(chat, name)?.worn ?? const <PocketItem>[])
    item.display,
];

/// The chat text of the first reply request: what the model wrote the
/// first reply from. (The Pockets question after it lands on the same
/// route of this server.)
String _wroteFrom(FakeBackendServer backend) =>
    ((jsonDecode(backend.chatBodies.first) as Map)['messages'] as List)
        .map((m) => (m as Map)['content'])
        .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('fpai_wear_').path,
      );

  group('the answer', () {
    test('is read out of whatever surrounds it', () {
      final answer = parseOpeningWardrobe(
        'Here you go:\n```json\n'
        '${_says(opening: ['white  blouse', ' jeans '], card: ['grey suit'])}'
        '\n```',
      )!;
      expect(answer.opening.worn, ['white blouse', 'jeans']);
      expect(answer.card.worn, ['grey suit']);
      expect(parseOpeningWardrobe('I could not tell.'), isNull);
      expect(parseOpeningWardrobe('{"something_else": []}'), isNull);
      expect(parseOpeningWardrobe(null), isNull);
    });

    test('"nothing" is an answer, and an empty list is not', () {
      final bare = WardrobeReading.of(['Nothing']);
      expect(bare.says, isTrue);
      expect(bare.bare, isTrue);
      expect(bare.worn, isEmpty);
      expect(WardrobeReading.of(const []).says, isFalse);
      expect(WardrobeReading.of('a coat').says, isFalse);
    });

    test('the opening wins, then the listed outfit, then the card text', () {
      final both = parseOpeningWardrobe(
        _says(opening: ['silk robe'], card: ['grey suit']),
      );
      final cardOnly = parseOpeningWardrobe(_says(card: ['grey suit']));
      final neither = parseOpeningWardrobe(_says());

      var chosen = chooseOpeningWardrobe(answer: both, listed: ['apron']);
      expect(chosen.from, WardrobeSource.opening);
      expect(chosen.worn, ['silk robe']);
      chosen = chooseOpeningWardrobe(answer: cardOnly, listed: ['apron']);
      expect(chosen.from, WardrobeSource.card);
      expect(chosen.worn, ['apron']);
      chosen = chooseOpeningWardrobe(answer: cardOnly, listed: const []);
      expect(chosen.from, WardrobeSource.card);
      expect(chosen.worn, ['grey suit']);
      chosen = chooseOpeningWardrobe(answer: neither, listed: const []);
      expect(chosen.from, WardrobeSource.none);
      // No answer at all: the listed outfit still stands.
      chosen = chooseOpeningWardrobe(answer: null, listed: ['apron']);
      expect(chosen.from, WardrobeSource.card);
      expect(chosen.worn, ['apron']);
      // An opening that says "nothing on" beats a listed outfit.
      chosen = chooseOpeningWardrobe(
        answer: parseOpeningWardrobe(_says(opening: ['nothing'])),
        listed: ['apron'],
      );
      expect(chosen.from, WardrobeSource.opening);
      expect(chosen.worn, <String>[]);
    });

    test('the question shows only what there is to read', () {
      final full = buildOpeningWardrobePrompt(
        name: 'Mira',
        opening: _greeting,
        cardText: 'Mira keeps the inn.',
        toolsMode: false,
      );
      expect(full, contains(_greeting));
      expect(full, contains('Mira keeps the inn.'));
      expect(full, contains('"$kWearingInOpeningKey"'));
      expect(full, isNot(contains('There is no opening message')));

      final cardOnly = buildOpeningWardrobePrompt(
        name: 'Tom',
        opening: '',
        cardText: 'Tom bakes.',
        toolsMode: true,
      );
      expect(cardOnly, contains('There is no opening message'));
      expect(cardOnly, isNot(contains('The opening message of the story')));
      expect(cardOnly, contains(kOpeningWardrobeToolName));
    });
  });

  group('a new chat', () {
    test('wears what the greeting says, and keeps what the card has them '
        'carry', () async {
      final h = await _rig(
        listed: Pockets.cardJsonFrom(
          worn: const ['apron'],
          carrying: const ['shop keys'],
        ),
        answers: [
          _says(opening: ['silk robe', 'slippers (worn)'], card: ['grey suit']),
        ],
      );
      await h.chat.wearingSettled();

      expect(_worn(h.chat), ['silk robe', 'slippers (worn)']);
      expect(_record(h.chat)!.carrying.single.name, 'shop keys');
      expect(h.chat.wearingQuestion, isNull);
      final asked = h.backend.wardrobeBodies.single;
      expect(asked, contains(_greeting));
      expect(asked, contains('Mira keeps the inn at the crossroads.'));
      final kept =
          (h.chat.messages.first.activeMetadata![kOpeningWardrobeMetaKey]
                  as Map)[h.chat.characterIdFor(h.chat.activeCharacter!)]
              as Map;
      expect(kept['from'], 'opening');
    });

    test('keeps the outfit the card lists when the greeting does not '
        'say', () async {
      final h = await _rig(
        listed: Pockets.cardJsonFrom(worn: const ['apron'], carrying: const []),
        answers: [
          _says(card: ['grey suit']),
        ],
      );
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['apron']);
      expect(h.chat.wearingQuestion, isNull);
    });

    test('wears what the card\'s text says when nothing is listed', () async {
      final h = await _rig(
        answers: [
          _says(card: ['grey suit', 'black boots']),
        ],
      );
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['grey suit', 'black boots']);
      expect(h.chat.wearingQuestion, isNull);
    });

    test('asks the user when nothing says, and takes one answer', () async {
      final h = await _rig();
      await h.chat.wearingSettled();
      expect(_worn(h.chat), isEmpty);
      final asked = h.chat.wearingQuestion!;
      expect(asked.name, 'Mira');

      await h.chat.answerWearing(asked, ['red dress', 'boots (muddy)']);
      expect(_worn(h.chat), ['red dress', 'boots (muddy)']);
      expect(h.chat.wearingQuestion, isNull);

      // The same question answered again changes nothing.
      await h.chat.answerWearing(asked, ['blue coat']);
      expect(_worn(h.chat), ['red dress', 'boots (muddy)']);
    });

    test('a skipped question is closed and dresses nobody', () async {
      final h = await _rig();
      await h.chat.wearingSettled();
      await h.chat.answerWearing(h.chat.wearingQuestion!, const []);
      expect(h.chat.wearingQuestion, isNull);
      expect(_worn(h.chat), isEmpty);
      final kept =
          (h.chat.messages.first.activeMetadata![kOpeningWardrobeMetaKey]
                  as Map)[h.chat.characterIdFor(h.chat.activeCharacter!)]
              as Map;
      expect(kept['skipped'], isTrue);
    });

    test('started over is dressed again with no second call', () async {
      final h = await _rig(
        answers: [
          _says(opening: ['silk robe']),
        ],
      );
      await h.chat.wearingSettled();
      await h.chat.startNewChat();
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['silk robe']);
      expect(h.backend.wardrobeBodies, hasLength(1));
    });

    test('with Pockets off asks the model nothing', () async {
      final h = await _rig(pockets: false);
      await h.chat.wearingSettled();
      expect(h.backend.wardrobeBodies, isEmpty);
      expect(h.chat.wearingQuestion, isNull);
      expect(_record(h.chat), isNull);
    });

    test('a first message sent at once is answered knowing the '
        'outfit', () async {
      final h = await _rig(
        answers: [
          _says(opening: ['silk robe']),
        ],
        delay: const Duration(milliseconds: 400),
      );
      expect(_worn(h.chat), isEmpty, reason: 'the answer is still on its way');
      await h.chat.sendMessage('Thank you. It is foul out there.');
      expect(_wroteFrom(h.backend), contains('wearing silk robe'));
    });

    test('once the chat has moved on, a late answer dresses nobody', () async {
      final h = await _rig(open: false);
      final greeting = ChatMessage(
        text: _greeting,
        sender: 'Mira',
        isUser: false,
      );
      final messages = [greeting];
      Pockets? record;
      final desk = OpeningWardrobe(
        messages: () => messages,
        enabledFor: (_) => true,
        recordFor: (_) => record,
        write: (_, p) => record = p,
        fire: (_) async {
          messages.add(
            ChatMessage(text: 'Hello', sender: 'Alex', isUser: true),
          );
          return _says(opening: ['silk robe']);
        },
        save: () async {},
        notify: () {},
      );
      desk.read(
        characterId: 'm',
        name: 'Mira',
        opening: _greeting,
        cardText: '',
      );
      await desk.settled();
      expect(record, isNull);
      expect(greeting.activeMetadata?[kOpeningWardrobeMetaKey], isNull);
      expect(h.backend.wardrobeBodies, isEmpty);
    });
  });

  group('another greeting', () {
    test('is read for itself, and going back costs no call', () async {
      final h = await _rig(
        alternates: [_atNight],
        answers: [
          _says(opening: ['wool coat']),
          _says(opening: ['nightgown']),
        ],
      );
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['wool coat']);

      await h.chat.selectGreeting(1);
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['nightgown']);
      expect(h.backend.wardrobeBodies, hasLength(2));
      expect(h.backend.wardrobeBodies.last, contains(_atNight));
      expect(h.backend.wardrobeBodies.last, isNot(contains(_greeting)));

      await h.chat.selectGreeting(0);
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['wool coat']);
      expect(h.backend.wardrobeBodies, hasLength(2));
    });

    test('with an outfit its author wrote keeps that outfit', () async {
      final h = await _rig(
        alternates: [_atNight],
        greetingSeeds: [
          GreetingRealismSeed(
            inventory: Pockets.cardJsonFrom(
              worn: const ['ball gown'],
              carrying: const [],
            ),
          ),
        ],
        answers: [
          _says(opening: ['wool coat']),
          _says(opening: ['nightgown']),
        ],
      );
      await h.chat.wearingSettled();
      await h.chat.selectGreeting(1);
      await h.chat.wearingSettled();
      expect(_worn(h.chat), ['ball gown']);
      expect(h.backend.wardrobeBodies, hasLength(1));
    });

    test('whose question is still open drops it when the greeting '
        'changes', () async {
      final h = await _rig(
        alternates: [_atNight],
        answers: [
          _says(),
          _says(opening: ['nightgown']),
        ],
      );
      await h.chat.wearingSettled();
      final stale = h.chat.wearingQuestion!;
      await h.chat.selectGreeting(1);
      await h.chat.wearingSettled();
      expect(h.chat.wearingQuestion, isNull);
      await h.chat.answerWearing(stale, ['red dress']);
      expect(_worn(h.chat), ['nightgown']);
    });
  });

  test('in a group, only whoever wrote the greeting is read from it; the '
      'rest go by their cards, and each is asked for', () async {
    final h = await _rig(open: false);
    await h.db.insertGroup(
      GroupsCompanion.insert(id: 'grp-wear', name: 'The Bakery'),
    );
    await h.db.insertGroupMember(
      GroupMembersCompanion.insert(
        id: 'mem-jen',
        groupId: 'grp-wear',
        name: 'Jennifer',
        description: const Value('Jennifer runs the bakery.'),
        firstMessage: const Value('Jennifer looks up from the oven.'),
      ),
    );
    await h.db.insertGroupMember(
      GroupMembersCompanion.insert(
        id: 'mem-tom',
        groupId: 'grp-wear',
        name: 'Tom',
        description: const Value('Tom delivers the bread.'),
        firstMessage: const Value('Tom waves from the van.'),
      ),
    );
    await h.chat.setActiveGroup(
      GroupChat(id: 'grp-wear', name: 'The Bakery'),
      groupRepo: GroupChatRepository(h.storage, h.db),
    );
    await h.chat.wearingSettled();

    final writer = h.chat.messages.single.sender;
    final other = writer == 'Jennifer' ? 'Tom' : 'Jennifer';
    String askedAbout(String name) => h.backend.wardrobeBodies.singleWhere(
      (body) => body.contains('what $name is wearing'),
    );
    expect(h.backend.wardrobeBodies, hasLength(2));
    expect(askedAbout(writer), contains('The opening message of the story'));
    expect(
      askedAbout(other),
      isNot(contains('The opening message of the story')),
    );

    // Nothing said for either: both are asked for, one at a time.
    final names = <String>{};
    for (var i = 0; i < 2; i++) {
      final asked = h.chat.wearingQuestion!;
      names.add(asked.name);
      await h.chat.answerWearing(asked, ['${asked.name} apron']);
    }
    expect(names, {'Jennifer', 'Tom'});
    expect(h.chat.wearingQuestion, isNull);
    expect(_worn(h.chat, 'Jennifer'), ['Jennifer apron']);
    expect(_worn(h.chat, 'Tom'), ['Tom apron']);
  });

  group('the question on screen', () {
    test('what is typed is split on commas and lines', () {
      expect(wearingItems(' red dress,  boots (muddy)\n\n scarf ,'), [
        'red dress',
        'boots (muddy)',
        'scarf',
      ]);
      expect(wearingItems('  '), isEmpty);
    });

    Future<List<List<String>>> open(WidgetTester tester, Size window) async {
      final answers = <List<String>>[];
      await tester.binding.setSurfaceSize(window);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      // The dialog opens over a page that was itself pushed, as the chat
      // page is: a second close would take that page away with it. (A
      // closing dialog takes no more taps, so nothing in the dialog guards
      // this; the engine's own rule is "takes one answer" above.)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => Scaffold(
                      body: TextButton(
                        onPressed: () async => answers.add(
                          await showWearingDialog(
                            context,
                            characterName: 'Mira',
                          ),
                        ),
                        child: const Text('the chat'),
                      ),
                    ),
                  ),
                ),
                child: const Text('the library'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('the library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('the chat'));
      await tester.pumpAndSettle();
      return answers;
    }

    for (final (name, window) in const [
      ('on a narrow phone', Size(360, 740)),
      ('at 400 wide', Size(400, 800)),
      ('at 1440 wide', Size(1440, 900)),
      ('in a short window', Size(800, 420)),
    ]) {
      testWidgets('fits $name', (tester) async {
        await open(tester, window);
        expect(find.text('What is Mira wearing?'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Save answers once, however fast it is tapped', (tester) async {
      final answers = await open(tester, const Size(400, 800));
      // Nothing typed: Save does nothing.
      await tester.tap(find.byKey(const ValueKey('wearing-save')));
      await tester.pumpAndSettle();
      expect(answers, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('wearing-field')),
        'red dress, boots (muddy)',
      );
      await tester.pump();
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('wearing-save')),
      );
      await tester.pumpAndSettle();
      expect(answers, [
        ['red dress', 'boots (muddy)'],
      ]);
      expect(
        find.text('the chat'),
        findsOneWidget,
        reason: 'a second close would take the page behind with it',
      );
      expect(find.text('What is Mira wearing?'), findsNothing);
    });

    testWidgets('Skip answers with nothing', (tester) async {
      final answers = await open(tester, const Size(400, 800));
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(answers, [<String>[]]);
    });

    testWidgets('the chat screen asks when a new chat cannot tell, and '
        'dresses the character from the answer', (tester) async {
      final h = (await tester.runAsync(() async {
        final rig = await _rig();
        await rig.chat.wearingSettled();
        return rig;
      }))!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const Text('the chat'),
                WearingPrompt(chatService: h.chat),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('What is Mira wearing?'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('wearing-field')),
        'red dress',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('wearing-save')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pumpAndSettle();
      expect(_worn(h.chat), ['red dress']);
      expect(find.text('What is Mira wearing?'), findsNothing);
      expect(find.text('the chat'), findsOneWidget);
    });
  });
}
