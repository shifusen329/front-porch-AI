// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

// Impersonate's request and what reaches the message box.
//
// A chat sends a system message written for the user's side, with none of
// the chat's own character-side prompt, and ends the user's side with an
// instruction on its own line; a typed start rides that instruction. The
// same request goes to every server. The reply is cleaned before it is
// shown: the user's own `Name:` label goes, a restated typed start goes,
// and a character's line ends it.
//
// 1.1.8 to 1.1.12 sent the card's prompt under a header telling the model
// to ignore it and left a bare `Name:` at the end; on real chats models
// repeated the typed start behind a label, came back empty, or wrote the
// character. The checks against real servers and a real library are in
// test/live/impersonate_live_test.dart.
//
// Proven red, each by breaking the fix: sending the chat's base prompt
// again, ending with the old `Name:` suffix, dropping the typed start from
// the instruction, and showing `prefix + reply` in place of
// impersonateShownText (every "shown text" test through impersonateUser).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';

import '../../../integration_test/support/fake_backend.dart';

void _setupPathProviderMock() {
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (MethodCall call) async {
        if (call.method == 'getApplicationDocumentsDirectory') {
          return Directory.systemTemp.createTempSync('fpai_impersonate_').path;
        }
        return null;
      });
}

Future<({AppDatabase db, ChatService chat})> _buildChat(
  OpenRouterService llm, {
  String name = 'Mara',
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': false,
    ...prefs,
  });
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
        ..testLlmServiceOverride = llm;
  await storage.initialized;
  await chat.setActiveCharacter(
    CharacterCard(
      name: name,
      description: 'A porch regular.',
      firstMessage: 'The porch light hums.',
      systemPrompt:
          'You are Mara. Do not decide for {{user}}. Never write the user\'s lines.',
      frontPorchExtensions: FrontPorchExtensions(
        realismEnabled: false,
        needsSimEnabled: false,
        chaosModeEnabled: false,
      ),
    )..dbId = 'char-impersonate-prefix',
  );
  return (db: db, chat: chat);
}

/// One press against a loopback server that streams [reply]: the request
/// it got, everything the message box was shown, and what it ended on.
Future<
  ({
    FakeBackendServer backend,
    String system,
    String user,
    List<String> shown,
    String seen,
  })
>
_press({
  required List<String> reply,
  String prefix = '',
  String? ownedBy,
  String name = 'Mara',
  Map<String, Object> prefs = const {},
}) async {
  HttpOverrides.global = null;
  final backend = await FakeBackendServer.start(
    replyPieces: ['The porch boards creak.'],
    ownedBy: ownedBy,
  );
  final llm = OpenRouterService(
    apiUrl: '${backend.baseUrl}/v1',
    modelName: 'smoke-model',
  );
  final h = await _buildChat(llm, name: name, prefs: prefs);
  addTearDown(() async {
    h.chat.dispose();
    await backend.close();
    await h.db.close();
  });
  await h.chat.sendMessage('Evening.');
  // The character has answered; from here the server plays the model
  // writing the user's message.
  backend.replyPieces
    ..clear()
    ..addAll(reply);
  final shown = <String>[];
  await h.chat.impersonateUser(prefix: prefix, onToken: shown.add);
  final messages =
      (jsonDecode(backend.lastChatBody) as Map)['messages'] as List;
  return (
    backend: backend,
    system: messages
        .where((m) => m['role'] == 'system')
        .map((m) => m['content'] as String)
        .join('\n'),
    user: messages.last['content'] as String,
    shown: shown,
    seen: shown.isEmpty ? '' : shown.last,
  );
}

ImpersonateView _view(
  String raw, {
  String typed = '',
  String user = 'User',
  List<String> characters = const ['Mara'],
  bool done = false,
}) => impersonateShownText(
  raw: raw,
  typed: typed,
  userName: user,
  characterNames: characters,
  stops: [for (final c in characters) '\n$c:'],
  done: done,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _setupPathProviderMock();

  test('identity suspends the card rule; prefix is a user-line continue', () {
    final identity = impersonateIdentityBlock(
      userName: 'Alex',
      characterName: 'Mara',
    );
    expect(identity, contains('IMPERSONATE'));
    expect(identity, contains('SUSPENDED'));
    expect(identity, contains('You are Alex'));
    expect(identity, contains('You are NOT Mara'));

    expect(
      impersonatePrefixRule(
        userName: 'Alex',
        characterName: 'Mara',
        prefix: '',
      ),
      isEmpty,
    );
    final rule = impersonatePrefixRule(
      userName: 'Alex',
      characterName: 'Mara',
      prefix: 'I walk toward the rail',
    );
    expect(rule, contains('incomplete message'));
    expect(rule, contains('NEVER write'));
    expect(rule, contains('Mara'));

    expect(impersonateSuffix(userName: 'Alex', prefix: ''), '\nAlex:');
    expect(
      impersonateSuffix(userName: 'Alex', prefix: 'I walk toward the rail'),
      '\nAlex: I walk toward the rail',
    );
  });

  test('trimAtFirstStop cuts a character-label bleed', () {
    expect(
      trimAtFirstStop('I open the door.\nMara: she smiles', ['\nMara:']),
      'I open the door.',
    );
    expect(trimAtFirstStop('just me', ['\nMara:']), 'just me');
  });

  test('the head and the instruction name who is written and who is not', () {
    final head = impersonateSystemHead(
      userName: 'Alex',
      characterNames: const ['Mara'],
    );
    expect(head, startsWith('You are writing Alex\'s side'));
    expect(head, contains('never write what Mara says, does, thinks or feels'));
    expect(
      impersonateSystemHead(
        userName: 'Alex',
        characterNames: const ['Ana', 'Bea', 'Cy'],
      ),
      contains(
        'Ana, Bea and Cy are the other people in the scene: never write '
        'what they say, do, think or feel.',
      ),
    );

    final fresh = impersonateInstruction(
      userName: 'Alex',
      characterNames: const ['Ana', 'Bea'],
      lastSpeaker: 'Bea',
      prefix: '',
    );
    expect(fresh, startsWith('\n\n[Write Alex\'s next message: '));
    expect(fresh, contains('Alex\'s reply to Bea\'s last message above'));
    expect(fresh, contains('nothing Ana and Bea say, do or think.'));
    expect(fresh, endsWith(']'));

    // Nobody has spoken yet: there is no last message to reply to.
    final opening = impersonateInstruction(
      userName: 'Alex',
      characterNames: const ['Mara'],
      lastSpeaker: null,
      prefix: '   ',
    );
    expect(opening, isNot(contains('last message')));
    expect(opening, endsWith('nothing Mara says, does or thinks.]'));

    final typed = impersonateInstruction(
      userName: 'Alex',
      characterNames: const ['Mara'],
      lastSpeaker: 'Mara',
      prefix: 'I walk toward the rail',
    );
    expect(
      typed,
      endsWith(
        'Begin your reply with exactly these words and carry on from '
        'them:]\nI walk toward the rail',
      ),
    );
  });

  test(
    'a typed start rides the closing instruction, and no character-side prompt is sent',
    () async {
      final r = await _press(
        reply: [' and sit down on the steps.'],
        prefix: 'I walk toward the rail',
      );

      expect(
        r.system,
        startsWith(
          'You are writing User\'s side of an ongoing roleplay with Mara.',
        ),
      );
      expect(r.system, contains(impersonateReferenceHeader));
      // The card's own prompt is written for Mara's side.
      expect(r.system, isNot(contains('Do not decide for')));
      expect(r.system, isNot(contains('You are Mara.')));
      expect(r.system, isNot(contains('IMPERSONATE')));

      expect(
        r.user,
        matches(
          RegExp(
            r"\n\n\[Write User's next message: User's reply to Mara's last "
            r'message above,[^\n]+ Begin your reply with exactly these words '
            r'and carry on from them:\]\nI walk toward the rail$',
          ),
        ),
        reason: 'the instruction ends the request, on its own line',
      );
      expect(r.user, isNot(contains('incomplete message')));
      expect(
        r.user,
        isNot(endsWith('\nUser: I walk toward the rail')),
        reason: 'no dangling label',
      );
      // The model did not restate the start: one space joins them.
      expect(r.seen, 'I walk toward the rail and sit down on the steps.');
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  // 1.1.9 to 1.1.12 asked a vLLM server to carry on a reply the app had
  // started with `Name:`. Each model took that its own way (a loop, a single
  // line, an empty box), so every server now gets one request.
  test(
    'a server that says it is vLLM gets the same request as any other',
    () async {
      final vllm = await _press(
        reply: [' I lean on the rail.'],
        ownedBy: 'vllm',
      );
      final other = await _press(reply: [' I lean on the rail.']);

      expect(vllm.system, other.system);
      expect(vllm.user, other.user);
      expect(vllm.backend.unexpectedPaths, isEmpty);
      expect(other.backend.unexpectedPaths, isEmpty);
      expect(
        vllm.user,
        matches(
          RegExp(
            r"\n\n\[Write User's next message: User's reply to Mara's last "
            r'message above,[^\n]+nothing Mara says, does or thinks\.\]$',
          ),
        ),
      );
      expect(vllm.seen, 'I lean on the rail.');
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  group('shown text, through impersonateUser', () {
    test('a label and a restated start are never shown', () async {
      final r = await _press(
        reply: ['User: I walk', ' toward the rail', ' and sit down.'],
        prefix: 'I walk toward the rail',
      );
      expect(r.seen, 'I walk toward the rail and sit down.');
      expect(r.shown, isNotEmpty);
      for (final text in r.shown) {
        expect(text, startsWith('I walk toward the rail'));
        expect(text, isNot(contains('User:')));
        expect('I walk'.allMatches(text).length, 1, reason: text);
      }
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('a start that ends in an opening quote keeps one quote', () async {
      final r = await _press(
        reply: ['I say, "Hello', ' there."'],
        prefix: 'I say, "',
      );
      expect(r.seen, 'I say, "Hello there."');
    }, timeout: const Timeout(Duration(minutes: 1)));

    test(
      'an empty box drops the label and stops at a character line',
      () async {
        final r = await _press(
          reply: ['User:', ' I lean on the rail.', '\n**Mara:** She smiles.'],
        );
        expect(r.seen, 'I lean on the rail.');
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test(
      'a name with pattern characters still cuts, and nothing throws',
      () async {
        final r = await _press(
          reply: ['I lean on the rail.', '\nC++ (dev): hello'],
          name: 'C++ (dev)',
        );
        expect(r.seen, 'I lean on the rail.');
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test(
      'the punctuation tidy-up runs after the restated start is taken out',
      () async {
        // The default rule turns a long dash into " - ". Run first, it
        // would change the reply's copy of the start so it no longer
        // matched, and the start would show twice.
        final r = await _press(
          reply: ['I wait — then', ' I go.'],
          prefix: 'I wait — then',
          prefs: const {'output_sanitizer_enabled': true},
        );
        expect(r.seen, 'I wait  -  then I go.');
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );
  });

  group('impersonateShownText', () {
    test('holds at the typed start while a label or restatement arrives', () {
      expect(_view('Us'), (text: '', cut: false));
      expect(_view('User: I wal', typed: 'I walk'), (
        text: 'I walk',
        cut: false,
      ));
      expect(_view('User: I walk on', typed: 'I walk'), (
        text: 'I walk on',
        cut: false,
      ));
    });

    test('settles held text when the reply has ended', () {
      // A reply that stopped partway through restating adds nothing.
      expect(
        _view('I wal', typed: 'I walk toward', done: true).text,
        'I walk toward',
      );
      // A reply that is only the user's name in prose is text, not a label.
      expect(_view('User', done: true).text, 'User');
    });

    test('compares a restated start without case, spacing or styling', () {
      expect(
        _view('“Wait,”  i say, softly.', typed: '"Wait," I say').text,
        '"Wait," I say, softly.',
      );
      expect(
        _view('*I look at her and smile.*', typed: 'I look at her and').text,
        'I look at her and smile.*',
      );
      expect(
        _view('I wait - then go', typed: 'I wait — then').text,
        'I wait — then go',
      );
      expect(
        _view('I look and smile', typed: 'I look and ').text,
        'I look and smile',
      );
      // The typed words began with the user's own label.
      expect(
        _view('User: I look away', typed: 'User: I look').text,
        'User: I look away',
      );
    });

    test('joins a start the reply did not restate', () {
      expect(
        _view('smile.', typed: 'I look at her and').text,
        'I look at her and smile.',
      );
      expect(_view(', then leave.', typed: 'I nod').text, 'I nod, then leave.');
      expect(_view('Hello."', typed: 'I say, "').text, 'I say, "Hello."');
      expect(_view('grin*', typed: '*I').text, '*I grin*');
      expect(_view('grin', typed: '"Fine." *I').text, '"Fine." *I grin');
    });

    test('cuts at a character line, never inside the typed words', () {
      expect(_view('I wave.\nMara: hi'), (text: 'I wave.', cut: true));
      expect(_view('I wave.\n  *Mara*: hi').cut, isTrue);
      expect(_view('Mara: I answer for her'), (text: '', cut: true));
      // Mid-line, a name and a colon are the user's own words.
      expect(_view('I tell her, Mara: listen.').cut, isFalse);
      expect(
        _view('Mara: listen.', typed: 'I say to').text,
        'I say to Mara: listen.',
      );
      expect(_view('I turn.\nMara: what?', typed: 'Mara: wait.\nThen'), (
        text: 'Mara: wait.\nThen I turn.',
        cut: true,
      ));
    });

    test('tells names apart and survives odd ones', () {
      // "Anna" must not strip or cut on "Annabel".
      expect(
        _view('Annabel: hi\nAnna: yo', user: 'Annabel', characters: ['Anna']),
        (text: 'hi', cut: true),
      );
      expect(
        _view('Annabel waves.', user: 'Anna', characters: ['Annabel']).text,
        'Annabel waves.',
      );
      expect(_view('User smiles at her.').text, 'User smiles at her.');
      expect(_view(': odd start', user: ' ', characters: ['', ' ']), (
        text: ': odd start',
        cut: false,
      ));
      expect(
        _view('J.D.: hi there', user: 'J.D.', characters: ['C++']).text,
        'hi there',
      );
    });
  });
}
