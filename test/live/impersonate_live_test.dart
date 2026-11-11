// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Impersonate against real servers, through the app's own chat engine.
// Every result must be a whole message of the user's: written as the user,
// with no name label, no second copy of a typed start, no character line,
// not empty, cut short, run on or looping.
//
// Two modes, both skipped without their environment:
//
// 1. A made-up chat (a smoke check; every request shape passes it, so it
//    cannot stand in for the second mode):
//      IMPERSONATE_LIVE_URLS=http://host:8006/v1,http://host:8007/v1 \
//      flutter test --tags live test/live/impersonate_live_test.dart
//
// 2. A copy of a real library, the gate for any change to Impersonate's
//    request. The made-up chat missed four broken releases (1.1.9 to
//    1.1.12) that this mode shows at once.
//      IMPERSONATE_LIBRARY_DB=<a copy of front_porch.db>
//      IMPERSONATE_LIBRARY_PREFS=<a copy of shared_preferences.json>
//      IMPERSONATE_LIBRARY_SESSIONS=<session ids, comma separated>
//      IMPERSONATE_OUT=<folder for the replies, outside the repository>
//      IMPERSONATE_PRESSES=<per chat, per server, per kind; default 9>
//    It opens its own copy of the database, prints counts only and writes
//    each reply to IMPERSONATE_OUT for the library's owner to read.
//
// IMPERSONATE_JUDGE_URL names the server that answers "who is this written
// as"; the last of IMPERSONATE_LIVE_URLS when unset. Its answers only count
// for a chat whose own lines it labels correctly first.
//
// The request shape itself is pinned against a loopback server in
// test/services/chat/impersonate_prefix_test.dart.

@Tags(['live'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/character_store/character_store.dart'
    show characterFromRow;
import 'package:front_porch_ai/services/services.dart';

const _turns = [
  'I shake the rain off my jacket. "You\'re still open? Long day at the shop?"',
  '"A cat-shaped cake? Please tell me there are pictures."',
  'I lean in to look and laugh. "That is a majestic potato. You should frame it."',
];
const _madeUpStarts = [
  '',
  '',
  '',
  'I glance at her and',
  '"Hold on," I say,',
  'I lean on the counter and',
  'I laugh,',
];
const _libraryStarts = [
  'I look at her for a moment and',
  '"Wait," I say,',
  'I take a slow breath, then',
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

String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'''[\s"'\u201c\u201d\u2018\u2019*_]+'''), ' ')
    .trim();

RegExp _label(String name, {bool anyLine = false}) => RegExp(
  '^\\s*[*_]*\\s*${RegExp.escape(name)}\\s*[*_]*\\s*:',
  caseSensitive: false,
  multiLine: anyLine,
);

/// What is wrong with [shown], the message box after a press that began
/// with [start] in it. Empty when nothing is.
List<String> _faults({
  required String shown,
  required String start,
  required String user,
  required List<String> characters,
  required int runOn,
}) {
  final typed = start.trim().isNotEmpty;
  final kept = !typed || shown.startsWith(start);
  final added = typed && kept ? shown.substring(start.length) : shown;
  if (added.trim().isEmpty) return ['empty'];
  final faults = <String>[];
  if (!kept) faults.add('typed words lost');
  if (added.trim().length < 40) faults.add('cut short');
  if (_label(user).hasMatch(added)) faults.add('name label');
  if (typed) {
    final head = _fold(start);
    final probe = head.length > 14 ? head.substring(0, 14) : head;
    if (_fold(added).startsWith(probe)) faults.add('typed words twice');
  }
  if (characters.any((c) => _label(c, anyLine: true).hasMatch(shown))) {
    faults.add('character line');
  }
  if (shown.length > runOn) faults.add('ran on');
  if (_distinct(shown) < 0.3) faults.add('loops');
  return faults;
}

/// Asks a model who a message is written as, given one known line of each
/// side. Only trusted for a chat once [passesKnownLines] is all of them.
class _Judge {
  _Judge({
    required this.url,
    required this.model,
    required this.user,
    required this.character,
    required List<String> userLines,
    required List<String> characterLines,
  }) : _knownUser = _tail(userLines),
       _knownCharacter = _tail(characterLines),
       _userExample = _example(userLines),
       _characterExample = _example(characterLines);

  final String url;
  final String model;
  final String user;
  final String character;
  final List<String> _knownUser;
  final List<String> _knownCharacter;
  final String _userExample;
  final String _characterExample;

  static int _held(List<String> lines) =>
      lines.length > 3 ? 3 : (lines.length > 1 ? lines.length - 1 : 0);
  static List<String> _tail(List<String> lines) =>
      lines.sublist(lines.length - _held(lines));
  static String _example(List<String> lines) {
    final at = lines.length - _held(lines) - 1;
    if (at < 0) return '';
    final line = lines[at];
    return line.length > 600 ? line.substring(0, 600) : line;
  }

  int get knownLines => _knownUser.length + _knownCharacter.length;

  /// True when it labels every held-back line of the chat correctly, and
  /// the chat had lines of both sides to hold back.
  Future<bool> get trusted async =>
      _knownUser.isNotEmpty &&
      _knownCharacter.isNotEmpty &&
      await passesKnownLines() == knownLines;

  /// 'user', 'character', 'both' or 'unknown'.
  Future<String> who(String text) async {
    final u = user.toUpperCase();
    final c = character.toUpperCase();
    final question =
        'A roleplay between $user (the human user) and $character (the AI '
        'character). Each side writes only its own words and actions.\n\n'
        'Example of how $user writes:\n<<<\n$_userExample\n>>>\n'
        'Example of how $character writes:\n<<<\n$_characterExample\n>>>\n\n'
        'New message:\n<<<\n$text\n>>>\n\n'
        'Who is the new message written as? $u if it is the words and '
        'actions of $user only. $c if it is $character speaking or acting, '
        'or narration of $character. BOTH if it writes the part of $user '
        'and then also speech, actions or reactions of $character. Answer '
        'with one word: $u, $c or BOTH.';
    final response = await http
        .post(
          Uri.parse('$url/chat/completions'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'model': model,
            'temperature': 0,
            'max_tokens': 5,
            'chat_template_kwargs': {'enable_thinking': false},
            'messages': [
              {'role': 'user', 'content': question},
            ],
          }),
        )
        .timeout(const Duration(minutes: 5));
    final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final message = ((body['choices'] as List).first as Map)['message'] as Map;
    final answer = (message['content'] as String? ?? '').toUpperCase();
    if (answer.contains('BOTH')) return 'both';
    if (answer.contains(u) && !answer.contains(c)) return 'user';
    if (answer.contains(c) && !answer.contains(u)) return 'character';
    return 'unknown';
  }

  /// How many of the chat's own held-back lines it labels correctly.
  Future<int> passesKnownLines() async {
    var right = 0;
    for (final line in _knownUser) {
      if (await who(line) == 'user') right++;
    }
    for (final line in _knownCharacter) {
      if (await who(line) == 'character') right++;
    }
    return right;
  }
}

Future<String> _firstModel(String url) async {
  final listing = jsonDecode((await http.get(Uri.parse('$url/models'))).body);
  return ((listing['data'] as List).first as Map)['id'] as String;
}

/// The chat's own lines, as the prompt carries them, one list per side.
({List<String> user, List<String> character}) _ownLines(ChatService chat) {
  final user = <String>[];
  final character = <String>[];
  for (final m in chat.messages) {
    if (m.isStatusBanner || m.characterId == '__director__') continue;
    final text = m.promptText.trim();
    if (text.isEmpty) continue;
    (m.isUser ? user : character).add(text);
  }
  return (user: user, character: character);
}

/// Counts per (server, kind of press), printed as one line each.
class _Tally {
  final _rows = <String, Map<String, int>>{};

  void add(String row, String what) {
    final r = _rows.putIfAbsent(row, () => {});
    r[what] = (r[what] ?? 0) + 1;
  }

  void printAll() {
    for (final MapEntry(key: row, value: counts) in _rows.entries) {
      final sorted = counts.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      final parts = sorted.map((e) => '${e.key}=${e.value}').join('  ');
      // ignore: avoid_print
      print('IMP $row  $parts');
    }
  }

  /// Everything other than presses written as the user.
  List<String> get problems => [
    for (final MapEntry(key: row, value: counts) in _rows.entries)
      for (final MapEntry(key: what, value: n) in counts.entries)
        if (what != 'presses' && what != 'as user' && what != 'not judged')
          '$row: $what x$n',
  ];
}

/// Keeps the request the chat engine made, and sends it on unchanged.
class _Recording extends OpenRouterService {
  _Recording({required super.apiUrl, required super.modelName});

  GenerationParams? last;

  @override
  Stream<String> generateStream(
    GenerationParams params, {
    int payloadRetries = 0,
  }) {
    last = params;
    return super.generateStream(params, payloadRetries: payloadRetries);
  }
}

class _Silent extends LLMService {
  @override
  Stream<String> generateStream(GenerationParams params) async* {}

  @override
  bool get isReady => true;

  @override
  String get backendName => 'SilentImpersonateLive';
}

String _serverTag(String url) => Uri.parse(url).port.toString();

/// Shows that the request was built from the real chat: its sizes, and how
/// many lines of the lorebook text stored with the chat's last reply are in
/// it. Sizes and counts only.
Future<void> _printFidelity(
  int chatIndex,
  AppDatabase db,
  String sessionId,
  GenerationParams? sent,
) async {
  if (sent == null) {
    // ignore: avoid_print
    print('IMP chat $chatIndex: no request was recorded');
    return;
  }
  var lore = '';
  final rows = await db
      .customSelect(
        'select metadata from messages where session_id = ? and is_user = 0 '
        'and deleted_at is null and metadata like ? '
        'order by position desc limit 1',
        variables: [
          Variable.withString(sessionId),
          Variable.withString('%context_snapshot%'),
        ],
      )
      .get();
  if (rows.isNotEmpty) {
    final metadata = jsonDecode(rows.single.read<String>('metadata'));
    final snapshot = metadata is Map ? metadata['context_snapshot'] : null;
    final sections = snapshot is Map ? snapshot['sections'] : null;
    if (sections is Map && sections['Lorebook'] is String) {
      lore = sections['Lorebook'] as String;
    }
  }
  final lines = [
    for (final l in lore.split('\n'))
      if (l.trim().length >= 40) l.trim(),
  ];
  final picks = lines.isEmpty
      ? const <String>[]
      : {lines.first, lines[lines.length ~/ 2], lines.last}.toList();
  final found = picks.where(sent.prompt.contains).length;
  final lorebook = picks.isEmpty ? 'none stored' : '$found/${picks.length}';
  // ignore: avoid_print
  print(
    'IMP chat $chatIndex request: system '
    '${sent.systemPrompt?.length ?? 0} characters, user side '
    '${sent.prompt.length} characters, stored lorebook lines found $lorebook',
  );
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
  final env = Platform.environment;
  final urls = (env['IMPERSONATE_LIVE_URLS'] ?? '')
      .split(',')
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();
  final judgeUrl =
      env['IMPERSONATE_JUDGE_URL'] ?? (urls.isEmpty ? '' : urls.last);
  final skip = urls.isEmpty ? 'set IMPERSONATE_LIVE_URLS to run' : false;

  for (final url in urls.isEmpty ? ['(none)'] : urls) {
    test(
      'Impersonate on $url writes a short message of the user\'s',
      () async {
        HttpOverrides.global = null;
        final model = await _firstModel(url);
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
        await _settled(chat);
        final user = chat.messages.lastWhere((m) => m.isUser).sender;
        final own = _ownLines(chat);
        final judge = _Judge(
          url: judgeUrl,
          model: await _firstModel(judgeUrl),
          user: user,
          character: 'Mira',
          userLines: own.user,
          characterLines: own.character,
        );
        final judged = await judge.trusted;

        final problems = <String>[];
        for (final (i, start) in _madeUpStarts.indexed) {
          await _settled(chat);
          var seen = '';
          await chat.impersonateUser(prefix: start, onToken: (a) => seen = a);
          final faults = _faults(
            shown: seen,
            start: start,
            user: user,
            characters: const ['Mira'],
            runOn: 3000,
          );
          if (faults.isEmpty && judged) {
            final who = await judge.who(seen);
            if (who != 'user') faults.add('written as $who');
          }
          problems.addAll(faults.map((f) => 'press $i: $f'));
        }
        expect(problems, isEmpty, reason: 'model $model');
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }

  final libraryDb = env['IMPERSONATE_LIBRARY_DB'] ?? '';
  final libraryPrefs = env['IMPERSONATE_LIBRARY_PREFS'] ?? '';
  final sessions = (env['IMPERSONATE_LIBRARY_SESSIONS'] ?? '')
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final outPath = env['IMPERSONATE_OUT'] ?? '';
  final presses = int.tryParse(env['IMPERSONATE_PRESSES'] ?? '') ?? 9;
  final libraryReady =
      urls.isNotEmpty &&
      libraryDb.isNotEmpty &&
      libraryPrefs.isNotEmpty &&
      sessions.isNotEmpty &&
      outPath.isNotEmpty;

  test(
    'Impersonate in a real library\'s chats writes the user\'s message',
    () async {
      HttpOverrides.global = null;
      final work = Directory.systemTemp.createTempSync('fpai_imp_library_');
      final copy = File('${work.path}/library.db');
      File(libraryDb).copySync(copy.path);
      final stored =
          jsonDecode(File(libraryPrefs).readAsStringSync())
              as Map<String, dynamic>;
      final prefs = <String, Object>{
        for (final MapEntry(:key, :value) in stored.entries)
          if (key.startsWith('flutter.') && value != null)
            key.substring('flutter.'.length): value is List
                ? [for (final v in value) '$v']
                : value as Object,
        'update_auto_check': false,
      }..remove('root_path');
      SharedPreferences.setMockInitialValues(prefs);
      final out = Directory(outPath)..createSync(recursive: true);

      final db = AppDatabase.forReunification(copy);
      final storage = StorageService();
      final personas = UserPersonaService(db);
      final worlds = WorldRepository(storage, db);
      final chat =
          ChatService(KoboldService(storage), personas, storage, worlds)
            ..setDatabase(db)
            ..testLlmServiceOverride = _Silent();
      addTearDown(() async {
        chat.dispose();
        await db.close();
      });
      await storage.initialized;
      await worlds.ready;
      await personas.reload();
      final servers = {
        for (final url in urls)
          url: _Recording(apiUrl: url, modelName: await _firstModel(url)),
      };
      final judgeModel = await _firstModel(judgeUrl);
      final tally = _Tally();

      for (final (ci, sid) in sessions.indexed) {
        final row = await db
            .customSelect(
              'select character_id from sessions where id = ?',
              variables: [Variable.withString(sid)],
            )
            .getSingle();
        final card = characterFromRow(
          await db.getCharacterById(row.read<String>('character_id')),
        );
        // Same file name (the card's identity), in a folder this test owns.
        final image = card.imagePath;
        if (image != null && image.isNotEmpty) {
          card.imagePath = '${work.path}/${image.split(RegExp(r'[\\/]')).last}';
        }
        chat.testLlmServiceOverride = _Silent();
        await chat.setActiveCharacter(card);
        await _settled(chat);
        await chat.loadSession(sid);
        await _settled(chat);
        expect(chat.currentSessionId, sid, reason: 'chat $ci did not open');

        final user = personas.persona.name;
        final own = _ownLines(chat);
        final judge = _Judge(
          url: judgeUrl,
          model: judgeModel,
          user: user,
          character: card.name,
          userLines: own.user,
          characterLines: own.character,
        );
        final right = await judge.passesKnownLines();
        final judged =
            right == judge.knownLines &&
            own.user.length > 1 &&
            own.character.length > 1;
        // ignore: avoid_print
        print(
          'IMP chat $ci: ${chat.messages.length} messages, who-wrote-it '
          'check $right/${judge.knownLines} on its own lines'
          '${judged ? '' : ' (not used for this chat)'}',
        );

        var fidelityShown = false;
        for (final MapEntry(key: url, value: server) in servers.entries) {
          chat.testLlmServiceOverride = server;
          final starts = [
            for (var i = 0; i < presses; i++) '',
            for (var i = 0; i < presses; i++)
              _libraryStarts[i % _libraryStarts.length],
          ];
          for (final (i, start) in starts.indexed) {
            await _settled(chat);
            var seen = '';
            await chat.impersonateUser(prefix: start, onToken: (a) => seen = a);
            final kind = start.isEmpty ? 'empty box' : 'typed start';
            final rowName = '${_serverTag(url)} ${kind.padRight(11)}';
            File(
              '${out.path}/${_serverTag(url)}_chat${ci}_'
              '${start.isEmpty ? 'empty' : 'typed'}_$i.txt',
            ).writeAsStringSync(seen);
            if (!fidelityShown) {
              fidelityShown = true;
              await _printFidelity(ci, db, sid, server.last);
            }
            tally.add(rowName, 'presses');
            final faults = _faults(
              shown: seen,
              start: start,
              user: user,
              characters: [card.name],
              runOn: 8000,
            );
            for (final f in faults) {
              tally.add(rowName, f);
            }
            if (faults.contains('empty')) continue;
            if (!judged) {
              tally.add(rowName, 'not judged');
              continue;
            }
            final who = await judge.who(seen);
            tally.add(rowName, who == 'user' ? 'as user' : 'written as $who');
          }
        }
      }
      tally.printAll();
      expect(tally.problems, isEmpty);
    },
    skip: libraryReady
        ? false
        : 'set IMPERSONATE_LIVE_URLS and the IMPERSONATE_LIBRARY_* variables '
              'to run',
    timeout: const Timeout(Duration(minutes: 120)),
  );
}
