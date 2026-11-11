// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

// Impersonate-from-a-typed-prefix (Discord 2026-08-15): empty box works;
// a start already in the composer looks like a finished user turn and the
// card's "do not decide for {{user}}" wins, so the model writes the
// character. New file — test-integrity blocks edits to existing tests.
//
// Proven red: drop impersonateIdentityBlock from the system prompt →
// the prefix prompt test fails (no IMPERSONATE / SUSPENDED).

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
  OpenRouterService llm,
) async {
  SharedPreferences.setMockInitialValues({
    'update_auto_check': false,
    'realism_default': false,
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
      name: 'Mara',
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

  test(
    'impersonate with a typed prefix puts identity in system and the start in the suffix',
    () async {
      HttpOverrides.global = null;
      final backend = await FakeBackendServer.start(
        replyPieces: [' and sit down on the steps.'],
      );
      final llm = OpenRouterService(
        apiUrl: '${backend.baseUrl}/v1',
        modelName: 'smoke-model',
      );
      final h = await _buildChat(llm);
      addTearDown(() async {
        h.chat.dispose();
        await backend.close();
        await h.db.close();
      });

      await h.chat.sendMessage('Evening.');
      var seen = '';
      await h.chat.impersonateUser(
        prefix: 'I walk toward the rail',
        onToken: (a) => seen = a,
      );

      final body = jsonDecode(backend.lastChatBody) as Map;
      final messages = body['messages'] as List;
      final system = messages
          .where((m) => m['role'] == 'system')
          .map((m) => m['content'] as String)
          .join('\n');
      final user = messages.last['content'] as String;

      expect(system, contains('IMPERSONATE'));
      expect(system, contains('SUSPENDED'));
      expect(system, contains('Do not decide for'));
      expect(user, contains('incomplete message'));
      expect(user, contains('I walk toward the rail'));
      expect(user, isNot(contains('Do not decide for {{user}}')));
      expect(seen, contains('I walk toward the rail'));
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  // A chat request's model writes its own turn, which has been the
  // character's all chat, so a bare `Name:` at the end of the user's side
  // left Impersonate a coin toss. On a vLLM server the reply starts as the
  // user, after the opening the server's template gives a normal reply
  // (continue_final_message dropped Gemma 4's and it looped). Other servers
  // keep the old request.
  group('starting the reply as the user', () {
    Future<
      ({
        FakeBackendServer backend,
        Map<String, dynamic> chat,
        String completionPrompt,
        String seen,
      })
    >
    impersonate({
      required List<String> reply,
      String? ownedBy,
      String prefix = '',
    }) async {
      HttpOverrides.global = null;
      final backend = await FakeBackendServer.start(
        replyPieces: reply,
        ownedBy: ownedBy,
      );
      final llm = OpenRouterService(
        apiUrl: '${backend.baseUrl}/v1',
        modelName: 'smoke-model',
      );
      final h = await _buildChat(llm);
      addTearDown(() async {
        h.chat.dispose();
        await backend.close();
        await h.db.close();
      });
      await h.chat.sendMessage('Evening.');
      var seen = '';
      await h.chat.impersonateUser(prefix: prefix, onToken: (a) => seen = a);
      final completions = backend.lastCompletionsBody.isEmpty
          ? null
          : jsonDecode(backend.lastCompletionsBody) as Map<String, dynamic>;
      return (
        backend: backend,
        chat: jsonDecode(backend.lastChatBody) as Map<String, dynamic>,
        completionPrompt: completions == null
            ? ''
            : String.fromCharCodes((completions['prompt'] as List).cast<int>()),
        seen: seen,
      );
    }

    test(
      'on vLLM a fresh press starts the reply with the label alone',
      () async {
        final r = await impersonate(
          reply: [' I lean on the rail.'],
          ownedBy: 'vllm',
        );
        final render = r.backend.tokenizeBodies.first;
        expect(render['add_generation_prompt'], isTrue);
        expect(render['chat_template_kwargs'], {'enable_thinking': false});
        expect(
          (render['messages'] as List).last['content'] as String,
          isNot(matches(RegExp(r'\n[^\n:]+:\s*$'))),
          reason: 'the label moved into the reply',
        );
        expect(
          ((render['messages'] as List).last['content'] as String).trimRight(),
          matches(
            RegExp(
              r"\[Write [^\n]+'s next message in full, as long as [^\n]+'s "
              r'earlier messages usually are\.\]$',
            ),
          ),
          reason: 'on Qwen the label start alone gave one-line replies',
        );
        expect(
          r.completionPrompt,
          matches(RegExp(r'<gen>[^\n:\]]+:$')),
          reason: 'the label follows the reply\'s normal opening',
        );
        expect(r.seen, 'I lean on the rail.');
      },
      timeout: const Timeout(Duration(minutes: 1)),
    );

    test('on vLLM a typed start keeps the old request', () async {
      // Inside the reply, Qwen finished the typed sentence and ended its
      // turn: empty, or cut off mid-sentence.
      final r = await impersonate(
        reply: [' and sit down on the steps.'],
        ownedBy: 'vllm',
        prefix: 'I walk toward the rail',
      );
      expect(r.backend.tokenizeBodies, isEmpty);
      expect(r.backend.lastCompletionsBody, isEmpty);
      final messages = r.chat['messages'] as List;
      expect(messages.last['role'], 'user');
      expect(
        messages.last['content'] as String,
        matches(RegExp(r'\n[^\n:]+: I walk toward the rail$')),
      );
      expect(messages.last['content'] as String, isNot(contains('in full')));
      expect(r.seen, startsWith('I walk toward the rail and sit down'));
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('any other server gets the request it got before', () async {
      final r = await impersonate(reply: [' I lean on the rail.']);
      expect(r.backend.tokenizeBodies, isEmpty);
      expect(r.backend.lastCompletionsBody, isEmpty);
      final messages = r.chat['messages'] as List;
      expect(messages.last['role'], 'user');
      expect(
        messages.last['content'] as String,
        matches(RegExp(r'\n[^\n:]+:$')),
      );
      expect(messages.last['content'] as String, isNot(contains('in full')));
    }, timeout: const Timeout(Duration(minutes: 1)));
  });
}
