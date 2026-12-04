// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Generation presets: what one holds, saving and deleting, a model's own
// preset loading when that model comes into use, and the two places a
// preset is loaded from (Settings → Generation, and a chat's own settings).
// Everything runs on the real settings store.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/storage/storage.dart';
import 'package:front_porch_ai/ui/dialogs/chat_settings_generation_section.dart';
import 'package:front_porch_ai/ui/settings/tabs/tabs.dart';
import 'package:front_porch_ai/ui/settings/widgets/widgets.dart';

import '../../golden/support/fakes.dart';
import '../../helpers/double_tap.dart';

const _gemma = 'http://127.0.0.1:8007/v1';
const _qwen = 'http://127.0.0.1:8006/v1';

/// The real settings store over [prefs].
Future<StorageService> _store([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues({
    'backend_type': 'openRouter',
    'remote_api_url': _gemma,
    'remote_model_name': 'gemma',
    ...prefs,
  });
  final storage = StorageService();
  await storage.initialized;
  return storage;
}

/// Lets a preset applied in the background finish.
Future<void> _settle() async {
  for (var i = 0; i < 40; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

GenerationPreset _preset(String name, {double temperature = 0.7}) =>
    GenerationPreset(
      name,
      ChatGenerationSettings(
        temperature: temperature,
        minP: 0,
        topP: 0.8,
        topK: 20,
        repeatPenalty: 1.05,
        maxLength: 2048,
        reasoningEnabled: false,
        reasoningEffort: 'low',
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.createTempSync('fpai_gp_').path,
      );

  group('a preset', () {
    test('carries the presence penalty, and one saved before that setting '
        'existed leaves it alone', () async {
      final s = await _store();
      await s.generationSettings.setPresencePenalty(0.6);
      final saved = GenerationPreset('with', captureGenerationPreset(s));
      expect(saved.values.presencePenalty, 0.6);
      expect(saved.values.toJson()['presence_penalty'], 0.6);
      expect(
        GenerationPreset.fromJson(saved.toJson())!.values.presencePenalty,
        0.6,
        reason: 'it survives being saved and read back',
      );

      await s.generationSettings.setPresencePenalty(-1);
      await applyGenerationPreset(s, saved);
      expect(s.generationSettings.presencePenalty, 0.6);

      // _preset() holds no presence penalty, like every preset saved
      // before this setting existed.
      await s.generationSettings.setPresencePenalty(0.3);
      await applyGenerationPreset(s, _preset('older'));
      expect(s.generationSettings.presencePenalty, 0.3);

      final chat = ChatGenerationSettings(presencePenalty: 0.1);
      saved.applyToChat(chat);
      expect(chat.presencePenalty, 0.6);
      _preset('older').applyToChat(chat);
      expect(chat.presencePenalty, 0.6);
    });

    test('holds the samplers, the length and Thinking, and nothing else', () {
      final preset = GenerationPreset(
        'all',
        ChatGenerationSettings(
          temperature: 1.2,
          minP: 0.05,
          topP: 0.9,
          topK: 40,
          dryMultiplier: 0.8,
          repeatPenalty: 1.1,
          repeatPenaltyTokens: 256,
          xtcThreshold: 0.1,
          xtcProbability: 0.5,
          dynamicTempEnabled: true,
          dynamicTempRange: 0.3,
          maxLength: 1024,
          reasoningEnabled: true,
          reasoningEffort: 'high',
          // Not part of a preset:
          minLength: 12,
          contextSize: 8192,
          stopSequences: ['###'],
          bannedPhrases: ['shivers'],
          outputSanitizerEnabled: true,
          systemPromptSource: 'card',
          promptAmendmentsEnabled: false,
        ),
      );
      expect(preset.values.toJson().keys.toSet(), {
        'temperature',
        'min_p',
        'top_p',
        'top_k',
        'dry_multiplier',
        'repeat_penalty',
        'rep_pen_tokens',
        'xtc_threshold',
        'xtc_probability',
        'dynatemp_enabled',
        'dynatemp_range',
        'max_length',
        'reasoning_enabled',
        'reasoning_effort',
      });
    });

    test('survives being saved as text, and a damaged one is no preset', () {
      final back = GenerationPreset.fromJson(_preset('Qwen').toJson())!;
      expect(back.name, 'Qwen');
      expect(back.values.toJson(), _preset('Qwen').values.toJson());
      expect(GenerationPreset.fromJson(null), isNull);
      expect(GenerationPreset.fromJson({'name': '  ', 'values': {}}), isNull);
      expect(GenerationPreset.fromJson({'name': 'x'}), isNull);
    });

    test('written into a chat changes its own values and nothing else', () {
      final chat = ChatGenerationSettings(
        temperature: 1.5,
        contextSize: 4096,
        stopSequences: ['END'],
        minLength: 9,
      );
      _preset('Qwen').applyToChat(chat);
      expect(chat.temperature, 0.7);
      expect(chat.topK, 20);
      expect(chat.reasoningEnabled, isFalse);
      expect(chat.contextSize, 4096);
      expect(chat.stopSequences, ['END']);
      expect(chat.minLength, 9);
    });

    test('matches settings a slider step away from it, not a real change', () {
      final preset = _preset('Qwen');
      expect(
        preset.sameAs(
          ChatGenerationSettings.fromJson({
            ...preset.values.toJson(),
            'temperature': 0.7000000001,
          }),
        ),
        isTrue,
      );
      expect(
        preset.sameAs(
          ChatGenerationSettings.fromJson({
            ...preset.values.toJson(),
            'top_k': 21,
          }),
        ),
        isFalse,
      );
    });
  });

  group('saved in settings', () {
    test('a saved preset, its link and which one is loaded come back after '
        'a restart', () async {
      final first = await _store();
      await first.generationSettings.setTemperature(1.3);
      await first.presetSettings.saveGenerationPreset(
        GenerationPreset('Gemma', captureGenerationPreset(first)),
      );
      await first.presetSettings.linkGenerationPreset(
        generationPresetModelKey(first),
        'Gemma',
      );

      final prefs = await SharedPreferences.getInstance();
      final again = StorageService();
      await again.initialized;
      expect(prefs.getString('generation_presets'), contains('Gemma'));
      expect(again.presetSettings.generationPresets.single.name, 'Gemma');
      expect(
        again.presetSettings.generationPresets.single.values.temperature,
        1.3,
      );
      expect(again.presetSettings.loadedGenerationPreset, 'Gemma');
      expect(
        again.presetSettings.generationPresetLinkedTo(
          generationPresetModelKey(again),
        ),
        'Gemma',
      );
    });

    test('saving under a name already used replaces that preset', () async {
      final s = await _store();
      await s.presetSettings.saveGenerationPreset(_preset('A'));
      await s.presetSettings.saveGenerationPreset(
        _preset('A', temperature: 1.9),
      );
      expect(s.presetSettings.generationPresets, hasLength(1));
      expect(
        s.presetSettings.generationPresetNamed('A')!.values.temperature,
        1.9,
      );
    });

    test('deleting a preset removes every model\'s link to it', () async {
      final s = await _store();
      await s.presetSettings.saveGenerationPreset(_preset('A'));
      await s.presetSettings.saveGenerationPreset(_preset('B'));
      await s.presetSettings.linkGenerationPreset('one|m', 'A');
      await s.presetSettings.linkGenerationPreset('two|m', 'B');
      await s.presetSettings.deleteGenerationPreset('A');
      expect(s.presetSettings.generationPresets.map((p) => p.name), ['B']);
      expect(s.presetSettings.generationPresetLinkedTo('one|m'), isNull);
      expect(s.presetSettings.generationPresetLinkedTo('two|m'), 'B');
    });

    test('a link cannot be made to a preset that does not exist, or to no '
        'model', () async {
      final s = await _store();
      await s.presetSettings.linkGenerationPreset('one|m', 'Missing');
      await s.presetSettings.saveGenerationPreset(_preset('A'));
      await s.presetSettings.linkGenerationPreset('', 'A');
      expect(s.presetSettings.generationPresetLinkedTo('one|m'), isNull);
      expect(s.presetSettings.generationPresetLinkedTo(''), isNull);
    });

    test('a saved list that cannot be read starts empty and the app still '
        'starts', () async {
      final s = await _store({
        'generation_presets': '{not a list',
        'generation_preset_links': '[1, 2]',
        'generation_preset_loaded': 'Gone',
      });
      expect(s.presetSettings.generationPresets, isEmpty);
      expect(s.presetSettings.loadedGenerationPreset, isEmpty);
      expect(s.generationSettings.temperature, isNotNull);
    });

    test('loading one sets exactly what it holds', () async {
      final s = await _store();
      await s.backendSettings.setContextSize(12000);
      await s.generationSettings.setStopSequences(['END']);
      await s.generationSettings.setMinLength(7);
      await s.generationSettings.setOutputSanitizerEnabled(true);
      await s.realismSettings.setBannedPhrases(['shivers']);
      await s.generationSettings.setTemperature(1.6);
      await s.backendSettings.setReasoningEnabled(true);

      await applyGenerationPreset(s, _preset('Qwen'));
      final g = s.generationSettings;
      expect(g.temperature, 0.7);
      expect(g.minP, 0);
      expect(g.topP, 0.8);
      expect(g.topK, 20);
      expect(g.repeatPenalty, 1.05);
      expect(g.maxLength, 2048);
      expect(s.backendSettings.reasoningEnabled, isFalse);
      expect(s.backendSettings.reasoningEffort, 'low');
      expect(s.presetSettings.loadedGenerationPreset, 'Qwen');

      expect(s.backendSettings.contextSize, 12000);
      expect(g.stopSequences, ['END']);
      expect(g.minLength, 7);
      expect(g.outputSanitizerEnabled, isTrue);
      expect(s.realismSettings.bannedPhrases, ['shivers']);
    });
  });

  group('switching model', () {
    test('each server\'s model gets its own preset back, and a model with '
        'none changes nothing', () async {
      final s = await _store();
      final presets = s.presetSettings;
      await presets.saveGenerationPreset(
        _preset('For Gemma', temperature: 1.1),
      );
      await presets.linkGenerationPreset(
        generationPresetModelKey(s),
        'For Gemma',
      );

      await s.backendSettings.setRemoteApiUrl(_qwen);
      await s.backendSettings.setRemoteModelName('qwen');
      await _settle();
      await presets.saveGenerationPreset(_preset('For Qwen', temperature: 0.6));
      await presets.linkGenerationPreset(
        generationPresetModelKey(s),
        'For Qwen',
      );
      expect(generationPresetModelLabel(s), 'qwen on 127.0.0.1:8006');

      // Back to Gemma's server: the app restores its model, and with it
      // the preset linked to that model.
      await s.generationSettings.setTemperature(1.9);
      await s.backendSettings.setRemoteApiUrl(_gemma);
      await _settle();
      expect(s.backendSettings.remoteModelName, 'gemma');
      expect(s.generationSettings.temperature, 1.1);
      expect(presets.loadedGenerationPreset, 'For Gemma');

      await s.backendSettings.setRemoteApiUrl(_qwen);
      await _settle();
      expect(s.generationSettings.temperature, 0.6);
      expect(presets.loadedGenerationPreset, 'For Qwen');

      // A third server, never linked: the settings stay as they are.
      await s.backendSettings.setRemoteApiUrl('http://127.0.0.1:9000/v1');
      await s.backendSettings.setRemoteModelName('other');
      await _settle();
      expect(s.generationSettings.temperature, 0.6);
    });

    test('with no model chosen there is nothing to link to', () async {
      final s = await _store({'remote_model_name': ''});
      expect(generationPresetModelKey(s), isEmpty);
      expect(generationPresetModelLabel(s), isEmpty);
    });
  });

  group('on screen', () {
    Future<StorageService> bar(WidgetTester tester) async {
      late StorageService storage;
      await tester.runAsync(() async => storage = await _store());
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
            child: Scaffold(
              body: SingleChildScrollView(
                child: ListenableBuilder(
                  listenable: storage,
                  builder: (_, _) => GenerationPresetBar(storage: storage),
                ),
              ),
            ),
          ),
        ),
      );
      return storage;
    }

    Future<void> saved(WidgetTester tester) async {
      await tester.runAsync(_settle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('Save asks for a name and writes once however fast it is '
        'pressed; the bar fits a phone at double text size', (tester) async {
      final storage = await bar(tester);
      expect(find.text('No saved presets'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('generation-preset-save')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byKey(const ValueKey('generation-preset-name')),
        'Evening',
      );
      await tester.pump();
      var writes = 0;
      void count() => writes++;
      storage.addListener(count);
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('generation-preset-save-confirm')),
      );
      await saved(tester);
      storage.removeListener(count);
      expect(storage.presetSettings.generationPresets.single.name, 'Evening');
      expect(writes, 1, reason: 'one save, not one for each press');
      expect(find.text('Evening'), findsOneWidget, reason: 'shown as loaded');
      expect(tester.takeException(), isNull);
    });

    testWidgets('loading a preset sets the settings, a later change is '
        'marked, and the switch links it to the model in use', (tester) async {
      final storage = await bar(tester);
      await tester.runAsync(() async {
        await storage.presetSettings.saveGenerationPreset(_preset('Qwen'));
        await storage.presetSettings.saveGenerationPreset(
          _preset('Loose', temperature: 1.4),
        );
      });
      await tester.pump();

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qwen').last);
      await tester.pumpAndSettle();
      await saved(tester);
      expect(storage.generationSettings.temperature, 0.7);
      expect(storage.presetSettings.loadedGenerationPreset, 'Qwen');

      final link = find.byKey(const ValueKey('generation-preset-link'));
      expect(
        find.textContaining('whenever gemma on 127.0.0.1:8007'),
        findsOneWidget,
      );
      await tester.tap(link);
      await saved(tester);
      expect(
        storage.presetSettings.generationPresetLinkedTo(
          generationPresetModelKey(storage),
        ),
        'Qwen',
      );
      await tester.tap(link);
      await saved(tester);
      expect(
        storage.presetSettings.generationPresetLinkedTo(
          generationPresetModelKey(storage),
        ),
        isNull,
      );

      await tester.runAsync(
        () => storage.generationSettings.setTemperature(1.0),
      );
      await tester.pump();
      expect(find.text('Qwen (changed)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Delete lists the presets and removes the one picked', (
      tester,
    ) async {
      final storage = await bar(tester);
      await tester.runAsync(() async {
        await storage.presetSettings.saveGenerationPreset(_preset('Keep'));
        await storage.presetSettings.saveGenerationPreset(_preset('Drop'));
      });
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('generation-preset-delete')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(
        find.byKey(const ValueKey('generation-preset-delete-Drop')),
      );
      await saved(tester);
      expect(storage.presetSettings.generationPresets.map((p) => p.name), [
        'Keep',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a chat\'s own settings load a preset into that chat only', (
      tester,
    ) async {
      late StorageService storage;
      await tester.runAsync(() async {
        storage = await _store();
        await storage.generationSettings.setTemperature(1.5);
        await storage.presetSettings.saveGenerationPreset(_preset('Qwen'));
      });
      final gen = ChatGenerationSettings(contextSize: 4096, maxLength: 512);
      var changes = 0;
      Future<void> show({required bool hideOutput}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChatSettingsGenerationSection(
                gen: gen,
                storage: storage,
                llmProvider: FakeLLMProvider(),
                isRemote: true,
                hideOutputTokenLimits: hideOutput,
                onChanged: () => changes++,
              ),
            ),
          ),
        ),
      );

      await show(hideOutput: true);
      await tester.tap(find.byKey(const ValueKey('chat-generation-preset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qwen').last);
      await tester.pumpAndSettle();
      expect(gen.temperature, 0.7);
      expect(gen.topK, 20);
      expect(gen.contextSize, 4096, reason: 'not part of a preset');
      expect(
        gen.maxLength,
        512,
        reason: 'the length is hidden here, so a preset does not set it',
      );
      expect(changes, 1);
      expect(
        storage.generationSettings.temperature,
        1.5,
        reason: 'the global settings are not touched',
      );

      await show(hideOutput: false);
      await tester.tap(find.byKey(const ValueKey('chat-generation-preset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qwen').last);
      await tester.pumpAndSettle();
      expect(gen.maxLength, 2048);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings, Generation carries the bar above Thinking', (
      tester,
    ) async {
      late StorageService storage;
      await tester.runAsync(() async => storage = await _store());
      final phrases = TextEditingController();
      addTearDown(phrases.dispose);
      await tester.binding.setSurfaceSize(const Size(1400, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<StorageService>.value(value: storage),
            ChangeNotifierProvider<LLMProvider>.value(
              value: FakeLLMProvider(activeBackend: BackendType.openRouter),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: GenerationTab(bannedPhrasesController: phrases),
            ),
          ),
        ),
      );
      await tester.pump();
      final bar = find.byType(GenerationPresetBar);
      expect(bar, findsOneWidget);
      expect(
        tester.getTopLeft(bar).dy,
        lessThan(tester.getTopLeft(find.text('Thinking')).dy),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
