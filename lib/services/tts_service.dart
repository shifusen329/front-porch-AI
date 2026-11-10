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

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:front_porch_ai/services/storage_service.dart';
import 'package:front_porch_ai/services/voice_manager.dart';
import 'package:front_porch_ai/services/tts_engine.dart';
import 'package:front_porch_ai/services/kokoro_engine.dart';
import 'package:front_porch_ai/services/openai_tts_engine.dart';
import 'package:front_porch_ai/services/elevenlabs_tts_engine.dart';
import 'package:front_porch_ai/services/tts/openai_voice_list.dart';
import 'package:front_porch_ai/services/tts/sherpa_piper_engine.dart';
import 'package:front_porch_ai/services/tts_voice_info.dart';
import 'package:front_porch_ai/services/tts_playback/tts_playback.dart';

/// Text-to-speech service — multi-engine architecture.
///
/// Supports: Kokoro (local, default), Piper (local), OpenAI TTS (cloud),
/// ElevenLabs (cloud). Handles buffered playback, progress tracking, and
/// text sanitization. All local audio is generated in-process by
/// sherpa-onnx (docs/design/sidecar-retirement.md — no Python involved).
class TtsService extends ChangeNotifier {
  final StorageService _storageService;
  final VoiceManager _voiceManager;

  /// In-process sherpa vits engine for Piper voices (phase 4b).
  final SherpaPiperEngine _piperNative = SherpaPiperEngine();
  final TtsWavPlayer _player;
  final TtsReplayCache _cache = TtsReplayCache();
  late final TtsPlaybackState _state = TtsPlaybackState(_notify);
  late final TtsContext _context = TtsContext(
    storage: _storageService,
    voiceManager: _voiceManager,
    state: _state,
    player: _player,
    cache: _cache,
    piper: _piperNative,
    activeEngine: () => activeEngine,
    // The pipelines' own stop silences the player without ending a
    // narration: each narrated line is a speak() that stops the last one.
    stop: _silence,
  );
  late final TtsSpeaker _speaker = TtsSpeaker(_context);
  late final TtsStreamer _streamer = TtsStreamer(_context);
  late final TtsHeadlessGenerator _headless = TtsHeadlessGenerator(_context);

  /// One Narrate All line: [speak] without ending the narration it is part
  /// of ([TtsServiceNarration.narration]), playing [prepared] when given.
  Future<void> speakNarrationLine(
    String text, {
    String? voiceKey,
    String? messageId,
    Future<File?>? prepared,
  }) => _speakPrepared(
    text,
    voiceKey: voiceKey,
    messageId: messageId,
    audio: prepared,
  );

  // Engines
  late final KokoroEngine _kokoroEngine = KokoroEngine(_storageService);
  final OpenAiTtsEngine _openaiEngine = OpenAiTtsEngine();
  final ElevenLabsTtsEngine _elevenlabsEngine = ElevenLabsTtsEngine();

  bool get isSpeaking => _state.isSpeaking;
  bool get isGenerating => _state.isGenerating;
  String? get currentMessageId => _state.currentMessageId;

  /// The exact sentence the streaming (call-mode) playback is voicing now.
  String? get nowSpeaking => _state.nowSpeaking;
  double get generationProgress => _state.generationProgress;
  double get modelDownloadProgress => _state.modelDownloadProgress;
  bool get isDownloadingModel => _state.isDownloadingModel;

  /// Last error message from a TTS engine (e.g. quota exceeded).
  /// The UI should observe this and show a snackbar/alert when non-null.
  String? get lastError => _state.lastError;
  void clearError() {
    _state.lastError = null;
    _notify();
  }

  /// Speak the given text using the active TTS engine.
  ///
  /// Generates audio for the entire message first (buffered), then plays
  /// it back seamlessly. Shows generation progress. Interrupts whatever is
  /// playing, a narration included.
  Future<void> speak(String text, {String? voiceKey, String? messageId}) {
    _overtaken++;
    _narrations[this]?.cancel(silence: false);
    return _speaker.speak(text, voiceKey: voiceKey, messageId: messageId);
  }

  /// [speak], but played after whatever is playing now has finished, so a
  /// reply does not cut off the user's own line. The speech server is asked
  /// at once; only the playing waits. Lines waiting play in the order they
  /// came, and all of them give up if Stop is pressed or something else is
  /// spoken meanwhile.
  Future<void> speakAfterCurrent(
    String text, {
    String? voiceKey,
    String? messageId,
  }) async {
    final overtaken = _overtaken;
    final ahead = _lineAhead;
    final done = Completer<void>();
    _lineAhead = done.future;
    final audio = isSpeaking ? _audioAhead(text, voiceKey) : null;
    try {
      await ahead;
      while (isSpeaking && !_disposed && _overtaken == overtaken) {
        await (_changed ??= Completer<void>()).future;
      }
      if (_disposed || _overtaken != overtaken) {
        _dropAudio(audio);
        return;
      }
      _narrations[this]?.cancel(silence: false);
      await _speakPrepared(
        text,
        voiceKey: voiceKey,
        messageId: messageId,
        audio: audio,
      );
    } finally {
      if (identical(_lineAhead, done.future)) _lineAhead = null;
      done.complete();
    }
  }

  /// The speaker with [audio] already asked for; audio it does not play
  /// (a replay from the cache, say) is deleted.
  Future<void> _speakPrepared(
    String text, {
    String? voiceKey,
    String? messageId,
    Future<File?>? audio,
  }) async {
    var taken = false;
    try {
      await _speaker.speak(
        text,
        voiceKey: voiceKey,
        messageId: messageId,
        prepared: audio == null
            ? null
            : () {
                taken = true;
                return audio;
              },
      );
    } finally {
      if (!taken) _dropAudio(audio);
    }
  }

  void _dropAudio(Future<File?>? audio) => unawaited(
    audio?.then((file) {
      if (file != null) cleanupTtsFiles([file]);
    }),
  );

  /// Audio for a line that must wait its turn to play. Null when it could
  /// not be made; the line then asks the ordinary way, which can say why.
  Future<File?> _audioAhead(String text, String? voiceKey) async {
    debugPrint('[TtsService] Requesting the next line while this one plays');
    try {
      return await _headless.generateAudioFile(text, voiceKey: voiceKey);
    } catch (e) {
      debugPrint('[TtsService] Early request failed: $e');
      return null;
    }
  }

  /// Speak sentences as they arrive from a stream (for call mode).
  Future<void> speakStreaming(
    Stream<String> sentenceStream, {
    String? voiceKey,
  }) {
    _narrations[this]?.cancel(silence: false);
    return _streamer.speakStreaming(sentenceStream, voiceKey: voiceKey);
  }

  /// Generate audio for the given text and return the WAV file without playing.
  /// Used by the web server to stream audio to the browser.
  Future<File?> generateAudioFile(String text, {String? voiceKey}) =>
      _headless.generateAudioFile(text, voiceKey: voiceKey);

  /// Why the active engine last gave no audio (an OpenAI-compatible
  /// server's reason), for surfaces that only get the missing audio.
  String? get lastEngineFailure {
    final engine = activeEngine;
    return engine is OpenAiTtsEngine ? engine.lastFailure : null;
  }

  /// The currently active TTS engine instance.
  TtsEngine get activeEngine {
    switch (_storageService.ttsSettings.ttsEngine) {
      case 'openai':
        _openaiEngine.apiKey = _storageService.ttsSettings.openaiTtsApiKey;
        _openaiEngine.model = _storageService.ttsSettings.openaiTtsModel;
        _openaiEngine.baseUrl = _storageService.ttsSettings.openaiTtsBaseUrl;
        _openaiEngine.restoreListedVoices(
          _storageService.ttsSettings.openaiTtsVoiceList,
        );
        return _openaiEngine;
      case 'elevenlabs':
        _elevenlabsEngine.apiKey = _storageService.ttsSettings.elevenlabsApiKey;
        _elevenlabsEngine.model = _storageService.ttsSettings.elevenlabsModel;
        _elevenlabsEngine.stability =
            _storageService.ttsSettings.elevenlabsStability;
        _elevenlabsEngine.similarityBoost =
            _storageService.ttsSettings.elevenlabsSimilarity;
        _elevenlabsEngine.style = _storageService.ttsSettings.elevenlabsStyle;
        return _elevenlabsEngine;
      case 'kokoro':
        return _kokoroEngine;
      default:
        return _kokoroEngine; // Piper handled separately for backward compat
    }
  }

  /// Whether the current engine is Piper.
  bool get _isPiperEngine => _storageService.ttsSettings.ttsEngine == 'piper';

  /// Cached voices for the currently selected engine.
  /// This is the source of truth used by UI pickers.
  List<TtsVoiceInfo> _currentAvailableVoices = const [];

  /// What [_currentAvailableVoices] was built for — engine switches
  /// invalidate the cache here so no switch site has to remember to refresh.
  String _voicesCacheKey = '';

  /// The engine, plus the endpoint for an OpenAI-compatible server: each
  /// server publishes its own voices.
  String get _voicesKey {
    final settings = _storageService.ttsSettings;
    return settings.ttsEngine == 'openai'
        ? 'openai ${settings.openaiTtsBaseUrl.trim()}'
        : settings.ttsEngine;
  }

  /// Available voices for the currently selected TTS engine.
  ///
  /// When the engine is 'piper', this returns real installed voices
  /// (including manually added custom voices) instead of falling back to Kokoro.
  List<TtsVoiceInfo> get activeVoices {
    if (_voicesCacheKey != _voicesKey) {
      // Stale cache from the previously selected engine (the voice dropdown
      // used to keep showing Piper voices after switching to Kokoro). Serve
      // the new engine's built-ins immediately and refresh asynchronously
      // (scheduled as a new event — refresh notifies, and this getter can
      // run during build).
      unawaited(Future(refreshAvailableVoices));
      return _piperSafeFallback;
    }
    return _currentAvailableVoices.isNotEmpty
        ? _currentAvailableVoices
        : _piperSafeFallback;
  }

  /// Built-in voices to serve when the cache is empty or stale.
  ///
  /// Piper has none: its voices live on disk, and [activeEngine] falls through
  /// to `_kokoroEngine` for Piper (see its `default:` branch), so the old
  /// fallback offered the 53-entry Kokoro catalog under the Piper engine.
  /// Picking one of those produced silence — Piper has no such model and never
  /// can. An empty list is honest, and every picker already handles it.
  List<TtsVoiceInfo> get _piperSafeFallback =>
      _isPiperEngine ? const [] : activeEngine.availableVoices;

  /// Refreshes the voice list for the currently selected engine.
  /// Particularly important for Piper, where voices can be added manually
  /// (custom .onnx files) or via the Voice Browser.
  Future<void> refreshAvailableVoices() async {
    _voicesCacheKey = _voicesKey;
    if (_isPiperEngine) {
      try {
        _currentAvailableVoices = await _voiceManager
            .getInstalledPiperVoicesAsTtsVoiceInfo();
      } catch (e) {
        print('TTS: Failed to refresh Piper voices: $e');
        _currentAvailableVoices = const [];
      }
    } else {
      _currentAvailableVoices = activeEngine.availableVoices;
    }
    _notify();
    _askNewEndpoint();
  }

  /// The OpenAI-compatible endpoint whose voices were last asked for, so a
  /// rebuild does not ask again.
  String _askedEndpoint = '';
  Timer? _askTimer;

  /// Asks a custom server for its voices at startup and whenever its address
  /// changes. Typing an address changes it on every keystroke, so this waits
  /// for the address to settle first.
  void _askNewEndpoint() {
    if (_endpointToAsk() == null) return;
    _askTimer?.cancel();
    _askTimer = Timer(const Duration(milliseconds: 800), () {
      if (!_disposed && _endpointToAsk() != null) {
        unawaited(listEndpointVoices());
      }
    });
  }

  String? _endpointToAsk() {
    final settings = _storageService.ttsSettings;
    final url = settings.openaiTtsBaseUrl.trim();
    return settings.ttsEngine == 'openai' &&
            isCustomOpenAiTtsUrl(url) &&
            url != _askedEndpoint
        ? url
        : null;
  }

  /// The [listEndpointVoices] call in flight, so a double tap asks once.
  Future<List<TtsVoiceInfo>?>? _listing;

  /// Asks the OpenAI-compatible server in Settings for the voices it
  /// publishes and keeps them, saved so the pickers still show them after a
  /// restart. Returns the voices, or null when the server published none or
  /// could not be reached.
  Future<List<TtsVoiceInfo>?> listEndpointVoices() =>
      _listing ??= _listEndpointVoices().whenComplete(() => _listing = null);

  Future<List<TtsVoiceInfo>?> _listEndpointVoices() async {
    if (activeEngine != _openaiEngine) return null;
    _askedEndpoint = _openaiEngine.baseUrl.trim();
    final voices = await _openaiEngine.fetchVoices();
    if (voices != null) {
      await _storageService.ttsSettings.setOpenaiTtsVoiceList(
        _openaiEngine.savedVoiceList,
      );
    }
    await refreshAvailableVoices();
    return voices;
  }

  /// Manually download / ensure the model for the active engine is ready.
  /// Returns true if the model is ready after this call.
  Future<bool> downloadModel() async {
    if (_state.isDownloadingModel) return false; // already downloading
    _state.isDownloadingModel = true;
    _state.modelDownloadProgress = 0.0;
    _notify();

    try {
      final ready = await activeEngine.ensureModelReady(
        onProgress: (p) {
          _state.modelDownloadProgress = p;
          _notify();
        },
      );
      return ready;
    } catch (e) {
      print('TTS downloadModel error: $e');
      return false;
    } finally {
      _state.isDownloadingModel = false;
      _notify();
    }
  }

  /// Whether the active engine's model files are already downloaded.
  Future<bool> isModelDownloaded() => activeEngine.isAvailable;

  /// [player] stands in for the audio device in tests.
  TtsService(this._storageService, this._voiceManager, {TtsWavPlayer? player})
    : _player = player ?? TtsWavPlayer() {
    // Prime the voice list for the current engine (important for Piper + custom voices)
    unawaited(refreshAvailableVoices());
  }

  /// Set before teardown begins: dispose() fires stop() un-awaited (dispose
  /// must stay synchronous), and stop() resumes after an async gap — by then
  /// the notifier is disposed and notifyListeners() would assert in debug.
  bool _disposed = false;

  /// Drop the ~380MB Kokoro isolate when TTS is switched off (dispose only
  /// ran on app quit, so disable left the worker alive).
  void releaseLocalEngine() {
    _kokoroEngine.shutdown();
    _piperNative.shutdown();
  }

  @override
  void dispose() {
    _disposed = true;
    _askTimer?.cancel();
    stop();
    _cache.clear();
    releaseLocalEngine();
    _player.dispose();
    _narrations[this]?.dispose();
    super.dispose();
  }

  // The pipelines' state writes are heard through this (handed to
  // TtsPlaybackState); notifyListeners() itself is @protected.
  //
  // Disposed-guarded: dispose() fires stop() un-awaited (it must stay
  // synchronous), and speak()'s own tail resumes after async gaps — on a
  // slow machine either can land after teardown and notifyListeners() on a
  // disposed ChangeNotifier asserts in debug (Linux CI caught it; the dev
  // Mac never lost the race).
  void _notify() {
    if (!_disposed) notifyListeners();
    final changed = _changed;
    _changed = null;
    changed?.complete();
  }

  /// Completes at the next playback state change ([speakAfterCurrent]).
  Completer<void>? _changed;

  /// Counts what ends a line waiting its turn in [speakAfterCurrent]: a Stop,
  /// or a [speak] that takes over.
  int _overtaken = 0;

  /// The newest line waiting its turn, while any is.
  Future<void>? _lineAhead;

  /// Stop any active speech, a narration included.
  Future<void> stop() {
    _overtaken++;
    _narrations[this]?.cancel(silence: false);
    return _silence();
  }

  Future<void> _silence() async {
    _state.isSpeaking = false;
    _state.isGenerating = false;
    _state.generationProgress = 0.0;
    _state.currentMessageId = null;
    _state.nowSpeaking = null;

    await _player.stop();
    if (_disposed) return;
    _notify();
  }
}

/// Narrate All's state, one per service. An extension rather than a member
/// so a [TtsService] test double, which implements the class, still answers
/// it (sending a message cancels any narration).
extension TtsServiceNarration on TtsService {
  /// Narrate All: the chat read back line by line, each in its own voice.
  TtsNarration get narration => _narrations[this] ??= TtsNarration(
    speak: speakNarrationLine,
    prepare: generateAudioFile,
    silence: stop,
    failed: () => lastError != null,
  );
}

final _narrations = Expando<TtsNarration>('narration');
