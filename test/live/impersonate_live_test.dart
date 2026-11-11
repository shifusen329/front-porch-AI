// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Impersonate against real vLLM servers, through the app's own chat engine:
// a made-up chat, then several presses with an empty box and with a typed
// start. 1.1.9 started the reply with vLLM's continue_final_message, and on
// Gemma 4 the reply looped to the length limit; in 1.1.10 a typed start inside
// the reply made Qwen stop after a few words. Each result must be a whole
// message of the user's that neither loops, stops short nor shows the label.
//
//   IMPERSONATE_LIVE_URLS=http://host:8006/v1,http://host:8007/v1 \
//   flutter test --tags live test/live/impersonate_live_test.dart
//
// Skipped without IMPERSONATE_LIVE_URLS. The request shape itself is pinned
// against a loopback server in test/services/chat/impersonate_prefix_test.dart.

@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/services.dart';

const _turns = [
  'I shake the rain off my jacket. "You\'re still open? Long day at the shop?"',
  '"A cat-shaped cake? Please tell me there are pictures."',
  'I lean in to look and laugh. "That is a majestic potato. You should frame it."',
];
const _starts = [
  '',
  '',
  '',
  'I glance at her and',
  '"Hold on," I say,',
  'I lean on the counter and',
  'I laugh,',
];

/// Waits until the chat takes input, as the app's Send and Impersonate do.
Future<void> _settled(ChatService chat) async {
  final end = DateTime.now().add(const Duration(minutes: 3));
  while (chat.isGenerating ||
      chat.isSettlingTurn ||
      chat.isGuestBusy ||
      chat.isPhotoTurnInFlight ||
      chat.entrancesInFlight) {
    if (DateTime.now().isAfter(end)) fail('the chat never settled');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// The share of distinct words, low when a reply loops on a phrase.
double _distinct(String text) {
  final words = RegExp(
    r"[\w']+",
  ).allMatches(text.toLowerCase()).map((m) => m[0]!).toList();
  return words.length < 40 ? 1 : words.toSet().length / words.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => call.method == 'getApplicationDocumentsDirectory'
            ? Directory.systemTemp.createTempSync('fpai_imp_live_').path
            : null,
      );
  final urls = (Platform.environment['IMPERSONATE_LIVE_URLS'] ?? '')
      .split(',')
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();
  final skip = urls.isEmpty ? 'set IMPERSONATE_LIVE_URLS to run' : false;

  for (final url in urls.isEmpty ? ['(none)'] : urls) {
    test(
      'Impersonate on $url writes a short message of the user\'s',
      () async {
        HttpOverrides.global = null;
        final listing = jsonDecode(
          (await http.get(Uri.parse('$url/models'))).body,
        );
        final model = (listing['data'] as List).first['id'] as String;
        SharedPreferences.setMockInitialValues({
          'update_auto_check': false,
          'realism_default': false,
          // The maintainer's own settings. min_p stays 0: vLLM with
          // speculative decoding refuses it, so the app's default 0.1
          // fails every request there.
          'max_length': 4096,
          'reasoning_enabled': false,
          'temperature': 1.0,
          'top_p': 0.95,
          'min_p': 0.0,
          'repeat_penalty': 1.05,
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
              ..testLlmServiceOverride = OpenRouterService(
                apiUrl: url,
                modelName: model,
              );
        addTearDown(() async {
          chat.dispose();
          await db.close();
        });
        await storage.initialized;
        await chat.setActiveCharacter(
          CharacterCard(
            name: 'Mira',
            description:
                'A cheerful baker in her twenties who runs a small shop on '
                'Elm Street.',
            firstMessage:
                'Mira wipes down the counter as the bell over the door '
                'jingles. "We close in ten minutes, but I saved you the last '
                'cinnamon roll."',
            systemPrompt:
                'Embody {{char}} completely. Never write {{user}}\'s speech, '
                'actions, or decisions. Respond with one to two paragraphs.',
            frontPorchExtensions: FrontPorchExtensions(
              realismEnabled: false,
              needsSimEnabled: false,
              chaosModeEnabled: false,
            ),
          )..dbId = 'char-impersonate-live',
        );
        for (final turn in _turns) {
          await _settled(chat);
          await chat.sendMessage(turn);
        }

        final problems = <String>[];
        for (final (i, start) in _starts.indexed) {
          await _settled(chat);
          var seen = '';
          await chat.impersonateUser(prefix: start, onToken: (a) => seen = a);
          final body = seen.length > start.length
              ? seen.substring(start.length)
              : '';
          if (body.trim().isEmpty) {
            problems.add('press $i: empty');
          } else if (body.trim().length < 40) {
            problems.add(
              'press $i: cut short (${body.trim().length} characters)',
            );
          } else if (RegExp(r'^\s*[^\s:"*]+:').hasMatch(seen)) {
            problems.add('press $i: starts with a name label');
          } else if (seen.length > 3000) {
            problems.add('press $i: ran on (${seen.length} characters)');
          } else if (_distinct(seen) < 0.3) {
            problems.add('press $i: loops');
          }
        }
        expect(problems, isEmpty, reason: 'model $model');
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }
}
