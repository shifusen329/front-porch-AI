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

import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/models/generation_preset.dart';

import 'settings_base.dart';

/// Saved system prompts, kcpps presets, model preset map.
///
/// Lifted Stage 7. Includes _parseKcppsFile (moved here; was private helper
/// in god used by kcpps active path + preset map).
class PresetSettings with SettingsBase {
  static const String defaultSystemPrompt =
      "You are an immersive roleplay partner. Embody {{char}} completely — personality, appearance, thought processes, emotions, behaviors, and speech patterns. You may also roleplay as any side characters introduced.\n\nEngage with {{user}} by depicting {{char}}'s actions, emotions, and dialogue. Develop the plot slowly and organically while driving the scenario forward. Never write {{user}}'s speech, actions, or decisions — allow them full control of their character.\n\nWrite in a vivid, creative, varied, and descriptive style. Use rich sensory detail for the environment, people, and events. Make each reply unique and end with an action or dialogue to keep momentum.\n\nMaintain consistency with established details — clothing, time of day, location, and prior events. Stay in character at all times.";

  List<Map<String, String>> _savedPrompts = [];
  Map<String, String> _modelPresetMap = {};
  Map<String, String> _modelMmprojMap = {};

  List<Map<String, String>> get savedPrompts =>
      List.unmodifiable(_savedPrompts);

  // ── Generation presets ────────────────────────────────────────────────
  List<GenerationPreset> _generationPresets = [];
  Map<String, String> _generationPresetLinks = {};
  String _loadedGenerationPreset = '';

  /// Saved Generation presets, in the order they were saved.
  List<GenerationPreset> get generationPresets =>
      List.unmodifiable(_generationPresets);

  /// The preset last loaded or saved; empty when there is none.
  String get loadedGenerationPreset => _loadedGenerationPreset;

  GenerationPreset? generationPresetNamed(String name) {
    for (final preset in _generationPresets) {
      if (preset.name == name) return preset;
    }
    return null;
  }

  /// The preset linked to the model [modelKey] (generationPresetModelKey),
  /// or null.
  String? generationPresetLinkedTo(String modelKey) =>
      modelKey.isEmpty ? null : _generationPresetLinks[modelKey];

  /// Saves [preset], replacing one of the same name, and marks it loaded.
  Future<void> saveGenerationPreset(GenerationPreset preset) async {
    final at = _generationPresets.indexWhere((p) => p.name == preset.name);
    if (at >= 0) {
      _generationPresets[at] = preset;
    } else {
      _generationPresets.add(preset);
    }
    _loadedGenerationPreset = preset.name;
    await _persistGenerationPresets();
    notify();
  }

  /// Deletes a preset, and with it every model's link to it.
  Future<void> deleteGenerationPreset(String name) async {
    _generationPresets.removeWhere((p) => p.name == name);
    _generationPresetLinks.removeWhere((_, linked) => linked == name);
    if (_loadedGenerationPreset == name) _loadedGenerationPreset = '';
    await _persistGenerationPresets();
    notify();
  }

  /// Links [modelKey] to the preset [name], or with null removes its link.
  Future<void> linkGenerationPreset(String modelKey, String? name) async {
    if (modelKey.isEmpty) return;
    if (name == null) {
      _generationPresetLinks.remove(modelKey);
    } else if (generationPresetNamed(name) != null) {
      _generationPresetLinks[modelKey] = name;
    }
    await _persistGenerationPresets();
    notify();
  }

  Future<void> setLoadedGenerationPreset(String name) async {
    _loadedGenerationPreset = name;
    await prefs?.setString(k('generation_preset_loaded'), name);
    notify();
  }

  Future<void> _persistGenerationPresets() async {
    await prefs?.setString(
      k('generation_presets'),
      jsonEncode([for (final p in _generationPresets) p.toJson()]),
    );
    await prefs?.setString(
      k('generation_preset_links'),
      jsonEncode(_generationPresetLinks),
    );
    await prefs?.setString(
      k('generation_preset_loaded'),
      _loadedGenerationPreset,
    );
  }

  // A value that cannot be read must never throw out of load (see below):
  // the list starts empty, and a link to a preset that is gone is dropped.
  void _loadGenerationPresets() {
    _generationPresets = [];
    _generationPresetLinks = {};
    try {
      final raw = prefs?.getString(k('generation_presets'));
      if (raw != null) {
        for (final item in jsonDecode(raw) as List) {
          final preset = GenerationPreset.fromJson(item);
          if (preset != null && generationPresetNamed(preset.name) == null) {
            _generationPresets.add(preset);
          }
        }
      }
      final links = prefs?.getString(k('generation_preset_links'));
      if (links != null) {
        _generationPresetLinks = Map<String, String>.from(
          jsonDecode(links) as Map,
        )..removeWhere((_, name) => generationPresetNamed(name) == null);
      }
    } catch (e) {
      debugPrint(
        '[Settings] the saved Generation presets are unreadable ($e); '
        'keeping what could be read.',
      );
    }
    final loaded = prefs?.getString(k('generation_preset_loaded')) ?? '';
    _loadedGenerationPreset = generationPresetNamed(loaded) == null
        ? ''
        : loaded;
  }

  Map<String, String> get modelPresetMap => Map.unmodifiable(_modelPresetMap);

  /// Per-local-model mmproj (vision projector) file overrides. Keyed by the
  /// model's GGUF path → the mmproj file to pass to KoboldCpp so a
  /// multimodal-but-no-embedded-projector model can actually see images.
  Map<String, String> get modelMmprojMap => Map.unmodifiable(_modelMmprojMap);

  void load() {
    // Load saved prompts. A malformed value (hand-edited prefs file, a torn
    // write) must never escape: StorageService._init is fire-and-forget, so a
    // throw here leaves its `initialized` completer unresolved forever and the
    // app comes up half-booted (no web server, no groups/worlds) with no way
    // for the user to recover. Fall back to the default set, exactly like the
    // two map decodes below.
    final promptsJson = prefs?.getString(k('saved_prompts'));
    if (promptsJson != null) {
      try {
        final decoded = jsonDecode(promptsJson) as List;
        _savedPrompts = decoded
            .map((e) => Map<String, String>.from(e as Map))
            .toList();
      } catch (e) {
        debugPrint(
          '[Settings] saved_prompts is unreadable ($e) — starting from the '
          'default prompt set.',
        );
        _savedPrompts = [];
      }
    }
    // Default "Immersive Roleplay" ensure/persist now handled in thin god _init (after load of persisted list)
    // so that first-run case always persists (was mem-only insert here causing god any() on unmodifiable to skip savePrompt).

    _loadGenerationPresets();

    final presetMapJson = prefs?.getString(k('model_preset_map'));
    if (presetMapJson != null) {
      try {
        _modelPresetMap = Map<String, String>.from(
          jsonDecode(presetMapJson) as Map,
        );
      } catch (_) {
        _modelPresetMap = {};
      }
    }

    final mmprojMapJson = prefs?.getString(k('model_mmproj_map'));
    if (mmprojMapJson != null) {
      try {
        _modelMmprojMap = Map<String, String>.from(
          jsonDecode(mmprojMapJson) as Map,
        );
      } catch (_) {
        _modelMmprojMap = {};
      }
    }
  }

  Future<void> savePrompt(String name, String content) async {
    _savedPrompts.removeWhere((p) => p['name'] == name);
    _savedPrompts.add({'name': name, 'content': content});
    await _persistPrompts();
    notify();
  }

  Future<void> deleteSavedPrompt(String name) async {
    _savedPrompts.removeWhere((p) => p['name'] == name);
    await _persistPrompts();
    notify();
  }

  void loadSavedPrompt(String name, void Function(String) setSystemPromptCb) {
    final prompt = _savedPrompts.firstWhere(
      (p) => p['name'] == name,
      orElse: () => {},
    );
    if (prompt.containsKey('content')) {
      setSystemPromptCb(prompt['content']!);
    }
  }

  Future<void> _persistPrompts() async {
    await prefs?.setString(k('saved_prompts'), jsonEncode(_savedPrompts));
  }

  Future<void> setModelPreset(String modelPath, String? kcppsPath) async {
    if (kcppsPath != null) {
      _modelPresetMap[modelPath] = kcppsPath;
    } else {
      _modelPresetMap.remove(modelPath);
    }
    await prefs?.setString(k('model_preset_map'), jsonEncode(_modelPresetMap));
    notify();
  }

  Future<void> setModelMmproj(String modelPath, String? mmprojPath) async {
    if (mmprojPath != null && mmprojPath.isNotEmpty) {
      _modelMmprojMap[modelPath] = mmprojPath;
    } else {
      _modelMmprojMap.remove(modelPath);
    }
    await prefs?.setString(k('model_mmproj_map'), jsonEncode(_modelMmprojMap));
    notify();
  }

  /// Parse a .kcpps JSON file and return the parsed map.
  /// Returns null if the path is invalid or parsing fails.
  /// (Moved here from god; used by active kcpps + preset logic.)
  static Map<String, dynamic>? parseKcppsFile(String? kcppsPath) {
    if (kcppsPath == null || kcppsPath.isEmpty) return null;
    try {
      final file = File(kcppsPath);
      if (!file.existsSync()) return null;
      return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
