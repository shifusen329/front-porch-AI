// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

// Text-to-speech for the user's own lines and Narrate All, against a real
// loopback speech server (test/helpers/speech_server.dart) through the real
// TtsService and OpenAI-compatible engine. Only the audio device is stood
// in for: the player "finishes" a line when the test says so, as the real
// one does when the clip ends or Stop is pressed.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/database/database.dart';
import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/tts_playback/tts_playback.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../golden/support/fakes.dart' show FakeTtsService;
import '../../helpers/chat_db_teardown.dart';
import '../../helpers/tts_test_rig.dart';

const _global = kRigGlobalVoice;
const _user = kRigUserVoice;
const _riley = kRigCharacterVoice;
const _narrator = kRigNarratorVoice;

typedef _Rig = TtsTestRig;

Future<_Rig> _rig({bool gated = false}) => TtsTestRig.start(gated: gated);

final _rileyCard = CharacterCard(name: 'Riley', ttsVoice: _riley);

ChatMessage _mine(String text) =>
    ChatMessage(text: text, sender: 'Wanderer', isUser: true);

ChatMessage _hers(String text) =>
    ChatMessage(text: text, sender: 'Riley', isUser: false);

/// #1 a System notice, #2 the user, #3 Riley, #4 the narrator, #5 a status
/// banner, #6 a photo with no words.
List<ChatMessage> _chat() => [
  ChatMessage(text: 'Chat started.', sender: 'System', isUser: false),
  _mine('Mind if I sit a spell?'),
  _hers('"Pull up a chair," she says.'),
  ChatMessage(
    text: 'The porch light flickers.',
    sender: 'Narrator',
    isUser: true,
    characterId: kDirectorCharacterId,
  ),
  ChatMessage(
    text: 'The model server did not answer.',
    sender: 'Riley',
    isUser: false,
    metadata: {kStatusBannerMeta: true},
  ),
  ChatMessage(
    text: '',
    sender: 'Wanderer',
    isUser: true,
    metadata: {'is_user_image': true},
  ),
];

List<NarrationLine> _lines(_Rig rig, {int from = 1, CharacterCard? card}) =>
    narrationLines(
      _chat(),
      base: 0,
      voiceOf: (m) =>
          voiceFor(m, tts: rig.settings, activeCharacter: card ?? _rileyCard),
      tts: rig.settings,
      from: from,
    );

Future<void> _until(bool Function() done, String what) => untilTrue(done, what);

/// Records what the chat asks of speech, and calls [onReply] when a line is
/// handed to it.
class _SpeechProbe extends FakeTtsService {
  _SpeechProbe({this.onReply});

  final void Function()? onReply;
  final events = <String>[];

  @override
  Future<void> speakAfterCurrent(
    String text, {
    String? voiceKey,
    String? messageId,
  }) async {
    events.add('speak');
    onReply?.call();
  }

  @override
  Future<void> stop() async => events.add('stop');
}

/// The speech server's audio files on disk, by path.
Set<String> _speechFiles() => Directory.systemTemp
    .listSync()
    .whereType<File>()
    .map((f) => f.path)
    .where((path) => path.contains('openai_tts_'))
    .toSet();

/// Long enough for a request that should not happen to have happened.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 300));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(mockAudioChannels);

  group('Narrate All', () {
    test('reads each line in its speaker\'s voice, in chat order, and skips '
        'what is not story', () async {
      final rig = await _rig();
      final lines = _lines(rig);
      expect([for (final l in lines) l.number], [2, 3, 4]);

      await rig.tts.narration.start(lines);

      expect(rig.voicesAsked, [_user, _riley, _narrator]);
      expect(rig.player.played, 3);
      expect(rig.tts.narration.isRunning, isFalse);
      expect(rig.tts.narration.done, 3);
    });

    test('unset voices fall back to the global voice', () async {
      final rig = await _rig();
      await rig.settings.setTtsUserVoice('');
      await rig.settings.setTtsNarratorVoice('');

      await rig.tts.narration.start(
        _lines(rig, card: CharacterCard(name: 'Riley')),
      );

      expect(rig.voicesAsked, [_global, _global, _global]);
    });

    test('Starting at skips earlier lines; quoted-only drops lines with no '
        'quotes from the count', () async {
      final rig = await _rig();
      expect([for (final l in _lines(rig, from: 3)) l.number], [3, 4]);

      await rig.settings.setTtsNarrateQuotedOnly(true);
      expect([for (final l in _lines(rig)) l.number], [3]);
    });

    test('a group reads each member in their own voice', () async {
      final rig = await _rig();
      final sam = CharacterCard(name: 'Sam', ttsVoice: 'sam');
      MessageVoice of(ChatMessage m) => voiceFor(
        m,
        tts: rig.settings,
        groupCharacters: [_rileyCard, sam],
        isGroup: true,
      );
      expect(of(_hers('Hi.')).voiceKey, _riley);
      expect(
        of(ChatMessage(text: 'Hey.', sender: 'Sam', isUser: false)).voiceKey,
        'sam',
      );
      expect(of(_mine('Hello both.')).voiceKey, _user);
    });

    test('each line is asked for while the one before it plays', () async {
      final rig = await _rig(gated: true);
      unawaited(rig.tts.narration.start(_lines(rig)));
      await _until(() => rig.player.playing, 'the first line');
      await _until(() => rig.server.requests.length == 2, 'the second line');
      expect(rig.player.played, 1, reason: 'the first line is still playing');

      rig.player.finishLine();
      await _until(() => rig.player.played == 2, 'the second line playing');
      await _until(() => rig.server.requests.length == 3, 'the third line');

      rig.player.finishLine();
      await _until(() => rig.player.played == 3, 'the third line playing');
      rig.player.finishLine();
      await _until(() => !rig.tts.narration.isRunning, 'the narration ending');
      expect(rig.voicesAsked, [_user, _riley, _narrator], reason: 'once each');
      expect(rig.tts.narration.done, 3);
    });

    // The next line is asked for while the first plays, so each way of
    // ending the narration below has asked for two lines and played one.
    Future<_Rig> firstLinePlaying({bool Function()? stillCurrent}) async {
      final rig = await _rig(gated: true);
      unawaited(
        rig.tts.narration.start(_lines(rig), stillCurrent: stillCurrent),
      );
      await _until(() => rig.player.playing, 'the first line');
      await _until(() => rig.server.requests.length == 2, 'the next line');
      return rig;
    }

    test('Stop ends it, and the line asked for ahead is thrown away', () async {
      final before = _speechFiles();
      final rig = await firstLinePlaying();

      await rig.tts.stop();
      await _settle();

      expect(rig.tts.narration.isRunning, isFalse);
      expect(rig.voicesAsked, [_user, _riley]);
      expect(rig.player.played, 1);
      expect(
        _speechFiles().difference(before),
        hasLength(1),
        reason: 'only the line that played is kept, for replay',
      );
    });

    test('a Speak button pressed meanwhile ends it', () async {
      final rig = await firstLinePlaying();

      unawaited(rig.tts.speak('Something else.', voiceKey: _global));
      await _until(() => rig.server.requests.length == 3, 'the other line');
      rig.player.finishLine();
      await _settle();

      expect(rig.tts.narration.isRunning, isFalse);
      expect(rig.voicesAsked, [_user, _riley, _global]);
    });

    test('leaving the chat ends it', () async {
      var open = true;
      final rig = await firstLinePlaying(stillCurrent: () => open);

      open = false;
      rig.player.finishLine();
      await _until(() => !rig.tts.narration.isRunning, 'the narration to end');
      await _settle();

      expect(rig.voicesAsked, [_user, _riley]);
      expect(rig.player.played, 1);
    });

    test('sending a message ends it', () async {
      final rig = await firstLinePlaying();

      final sent = _mine('Never mind that.');
      autoPlaySentLine(
        rig.tts,
        rig.settings,
        line: sent,
        index: 6,
        voice: voiceFor(sent, tts: rig.settings),
        inCall: false,
      );
      await _settle();

      expect(rig.tts.narration.isRunning, isFalse);
      expect(rig.voicesAsked, [_user, _riley]);
    });

    test('a line just heard replays from the cache, and the copy asked for '
        'ahead is deleted', () async {
      final rig = await _rig();
      final lines = _lines(rig);
      final before = _speechFiles();
      await rig.tts.speak(
        lines.first.text,
        voiceKey: lines.first.voiceKey,
        messageId: 'msg_${lines.first.index}',
      );

      await rig.tts.narration.start(lines);
      await _settle();

      expect(rig.player.played, 4);
      expect(
        _speechFiles().difference(before),
        hasLength(1),
        reason: 'only the last line read is kept, for replay',
      );
    });

    test('a line the speech server refuses ends it there', () async {
      final rig = await _rig();
      final lines = _lines(
        rig,
        card: CharacterCard(name: 'Riley', ttsVoice: 'nobody'),
      );

      await rig.tts.narration.start(lines);

      // Asked for ahead, then once more the ordinary way, which learns why.
      expect(rig.voicesAsked, [_user, 'nobody', 'nobody']);
      expect(rig.tts.lastError, contains('not found'));
      expect(rig.tts.narration.done, 1);
    });
  });

  // Real turns through ChatService against a real loopback model server.
  group('a chat turn', () {
    /// A chat with Auto-Play on and [tts] attached, its character open.
    Future<(ChatService, FakeBackendServer)> openChat(TtsService tts) async {
      HttpOverrides.global = null;
      final sandbox = await Directory.systemTemp.createTemp('fpai_tts_turn_');
      addTearDown(() => sandbox.delete(recursive: true));
      SharedPreferences.setMockInitialValues({'update_auto_check': false});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => sandbox.path,
          );
      final storage = StorageService();
      await storage.initialized;
      await storage.ttsSettings.setTtsEnabled(true);
      await storage.ttsSettings.setTtsAutoPlay(true);
      await storage.ttsSettings.setTtsVoiceModel(_global);

      final backend = await FakeBackendServer.start(
        replyPieces: ['The garden is peaceful.'],
      );
      final db = AppDatabase.forTesting();
      final chat =
          ChatService(
              KoboldService(storage)..setBaseUrl(backend.baseUrl),
              UserPersonaService(db),
              storage,
              WorldRepository(storage, db),
            )
            ..setDatabase(db)
            ..testLlmServiceOverride = OpenRouterService(
              apiUrl: '${backend.baseUrl}/v1',
              modelName: 'smoke-model',
            );
      addTearDown(() async {
        await disposeChatThenCloseDb(chat, db);
        await backend.close();
        await AppDatabase.closeAndReset();
      });
      chat.setTtsService(tts);
      await chat.setActiveCharacter(
        CharacterCard(name: 'Wren', firstMessage: 'Welcome.')
          ..dbId = 'tts-turn',
      );
      return (chat, backend);
    }

    // The checks after a reply can take many seconds; speech does not wait.
    test(
      'a finished reply goes to speech before the checks that follow it',
      () async {
        int? evalsWhenSpoken;
        late FakeBackendServer backend;
        final probe = _SpeechProbe(
          onReply: () => evalsWhenSpoken = backend.evalRequests,
        );
        final (chat, server) = await openChat(probe);
        backend = server;

        await chat.sendMessage('Hello there.');

        expect(
          evalsWhenSpoken,
          isNotNull,
          reason: 'the reply was never spoken',
        );
        expect(
          backend.evalRequests,
          greaterThan(evalsWhenSpoken!),
          reason: 'speech waited for the checks after the reply',
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'regenerating a reply stops its speech before the new one is read',
      () async {
        final probe = _SpeechProbe();
        final (chat, _) = await openChat(probe);
        await chat.sendMessage('Hello there.');
        expect(probe.events, ['speak']);

        await chat.regenerateLastMessage();
        expect(probe.events, ['speak', 'stop', 'speak']);

        // Swiping past the newest version writes another, so it stops too.
        await chat.swipeMessage(chat.messages.length - 1, 1);
        expect(probe.events, ['speak', 'stop', 'speak', 'stop', 'speak']);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });

  group('Speak my messages', () {
    void send(_Rig rig, ChatMessage line, {bool inCall = false}) =>
        autoPlaySentLine(
          rig.tts,
          rig.settings,
          line: line,
          index: 1,
          voice: voiceFor(line, tts: rig.settings),
          inCall: inCall,
        );

    void finish(_Rig rig, ChatMessage line, {int index = 2}) =>
        autoPlayFinishedLine(
          rig.tts,
          rig.settings,
          line: line,
          index: index,
          voice: voiceFor(line, tts: rig.settings, activeCharacter: _rileyCard),
          inCall: false,
        );

    /// The user's line is playing and both Auto-Play switches are on.
    Future<_Rig> userLinePlaying() async {
      final rig = await _rig(gated: true);
      await rig.settings.setTtsAutoPlayUser(true);
      await rig.settings.setTtsAutoPlay(true);
      send(rig, _mine('Evening.'));
      await _until(() => rig.player.playing, 'the user line');
      return rig;
    }

    test('reads the sent line in the user\'s voice, only when on and never '
        'in a voice call', () async {
      final rig = await _rig();
      send(rig, _mine('Evening.'));
      await _settle();
      expect(rig.server.requests, isEmpty, reason: 'off by default');

      await rig.settings.setTtsAutoPlayUser(true);
      send(rig, _mine('Evening.'), inCall: true);
      await _settle();
      expect(rig.server.requests, isEmpty, reason: 'a call speaks itself');

      send(rig, _mine('Evening.'));
      await _until(() => rig.server.requests.isNotEmpty, 'the user line');
      expect(rig.voicesAsked, [_user]);
    });

    test('a finished reply is asked for at once and played after the '
        'user\'s own line, which it does not cut off', () async {
      final rig = await userLinePlaying();
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.server.requests.length == 2, 'the reply');
      expect(rig.voicesAsked, [_user, _riley]);
      await _settle();
      expect(rig.player.played, 1, reason: 'the user line is still playing');

      rig.player.finishLine();
      await _until(() => rig.player.played == 2, 'the reply playing');
      expect(rig.server.requests, hasLength(2), reason: 'asked for once');
      expect(rig.tts.currentMessageId, 'msg_2');

      // Its audio is the message's, for the Speak button's instant replay.
      rig.player.finishLine();
      await _until(() => !rig.tts.isSpeaking, 'the reply ending');
      unawaited(
        rig.tts.speak(
          '"Evening yourself."',
          voiceKey: _riley,
          messageId: 'msg_2',
        ),
      );
      await _until(() => rig.player.played == 3, 'the replay');
      expect(rig.server.requests, hasLength(2));
    });

    test('a reply still being made when the user\'s line ends plays when '
        'it arrives', () async {
      final rig = await userLinePlaying();
      final server = Completer<void>();
      rig.server.holdAnswers = server.future;
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.server.requests.length == 2, 'the reply');

      rig.player.finishLine();
      await _until(() => rig.tts.isGenerating, 'the wait showing');
      expect(rig.tts.isSpeaking, isTrue);
      expect(rig.tts.currentMessageId, 'msg_2');
      expect(rig.player.played, 1);

      server.complete();
      await _until(() => rig.player.played == 2, 'the reply playing');
      expect(rig.tts.isGenerating, isFalse);
      expect(rig.server.requests, hasLength(2));
    });

    test('Stop while a reply waits its turn: the reply is not played, and '
        'its audio is thrown away', () async {
      final rig = await userLinePlaying();
      final before = _speechFiles();
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.server.requests.length == 2, 'the reply');
      await _settle();
      await rig.tts.stop();
      await _settle();

      expect(rig.player.played, 1);
      expect(rig.tts.isSpeaking, isFalse);
      expect(_speechFiles(), before);
    });

    test('Stop while the reply is still arriving: it is not played', () async {
      final rig = await userLinePlaying();
      final server = Completer<void>();
      rig.server.holdAnswers = server.future;
      final before = _speechFiles();
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.server.requests.length == 2, 'the reply');
      rig.player.finishLine();
      await _until(() => rig.tts.isGenerating, 'the wait showing');

      await rig.tts.stop();
      server.complete();
      await _settle();

      expect(rig.player.played, 1);
      expect(_speechFiles().difference(before), isEmpty);
    });

    test('a line the user sends while a reply waits plays after it', () async {
      final rig = await userLinePlaying();
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.server.requests.length == 2, 'the reply');

      send(rig, _mine('One more thing.'));
      await _until(() => rig.server.requests.length == 3, 'the new line');
      rig.player.finishLine();
      await _until(() => rig.player.played == 2, 'the reply playing');
      expect(rig.tts.currentMessageId, 'msg_2');

      rig.player.finishLine();
      await _until(() => rig.player.played == 3, 'the new line playing');
      expect(rig.tts.currentMessageId, 'msg_1');
    });

    test('a line the user sends while a reply is being read lets it '
        'finish', () async {
      final rig = await _rig(gated: true);
      await rig.settings.setTtsAutoPlayUser(true);
      await rig.settings.setTtsAutoPlay(true);
      finish(rig, _hers('"Evening yourself."'));
      await _until(() => rig.player.playing, 'the reply');

      send(rig, _mine('One more thing.'));
      await _until(() => rig.server.requests.length == 2, 'the new line');
      await _settle();
      expect(rig.player.played, 1);
      expect(rig.tts.currentMessageId, 'msg_2', reason: 'still being read');

      rig.player.finishLine();
      await _until(() => rig.player.played == 2, 'the new line playing');
      expect(rig.tts.currentMessageId, 'msg_1');
    });

    test('replies waiting their turn play in the order they came', () async {
      final rig = await userLinePlaying();
      finish(rig, _hers('"First."'), index: 2);
      finish(rig, _hers('"Second."'), index: 3);
      await _until(() => rig.server.requests.length == 3, 'both replies');

      rig.player.finishLine();
      await _until(() => rig.player.played == 2, 'the first reply');
      expect(rig.tts.currentMessageId, 'msg_2');

      rig.player.finishLine();
      await _until(() => rig.player.played == 3, 'the second reply');
      expect(rig.tts.currentMessageId, 'msg_3');
      expect(rig.server.requests, hasLength(3));
    });

    test('a line written for the user follows Speak my messages; a narrator '
        'beat follows Auto-Play', () async {
      final rig = await _rig();
      await rig.settings.setTtsAutoPlay(true);

      finish(rig, _mine('I lean on the rail.'));
      await _settle();
      expect(rig.server.requests, isEmpty, reason: 'Speak my messages is off');

      finish(
        rig,
        ChatMessage(
          text: 'Crickets start up.',
          sender: 'Narrator',
          isUser: true,
          characterId: kDirectorCharacterId,
        ),
      );
      await _until(() => rig.server.requests.isNotEmpty, 'the narrator beat');
      expect(rig.voicesAsked, [_narrator]);
    });
  });
}
