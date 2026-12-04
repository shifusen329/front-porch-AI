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

// Generation presets against the live settings: reading the settings into a
// preset, writing a preset back, naming the model in use, and loading a
// model's own preset when that model becomes the one in use.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/storage_service.dart';

import 'settings/remote_model_memory.dart';

/// The Generation settings as they stand, as a preset's values.
ChatGenerationSettings captureGenerationPreset(StorageService s) {
  final g = s.generationSettings;
  return GenerationPreset.only(
    ChatGenerationSettings(
      temperature: g.temperature,
      minP: g.minP,
      topP: g.topP,
      topK: g.topK,
      dryMultiplier: g.dryMultiplier,
      presencePenalty: g.presencePenalty,
      repeatPenalty: g.repeatPenalty,
      repeatPenaltyTokens: g.repeatPenaltyTokens,
      xtcThreshold: g.xtcThreshold,
      xtcProbability: g.xtcProbability,
      dynamicTempEnabled: g.dynamicTempEnabled,
      dynamicTempRange: g.dynamicTempRange,
      maxLength: g.maxLength,
      reasoningEnabled: s.backendSettings.reasoningEnabled,
      reasoningEffort: s.backendSettings.reasoningEffort,
    ),
  );
}

/// Writes every value [preset] has into the app's settings and marks it as
/// the one loaded.
Future<void> applyGenerationPreset(
  StorageService s,
  GenerationPreset preset,
) async {
  final v = preset.values;
  final g = s.generationSettings;
  if (v.temperature != null) await g.setTemperature(v.temperature!);
  if (v.minP != null) await g.setMinP(v.minP!);
  if (v.topP != null) await g.setTopP(v.topP!);
  if (v.topK != null) await g.setTopK(v.topK!);
  if (v.dryMultiplier != null) await g.setDryMultiplier(v.dryMultiplier!);
  // A preset saved before this setting existed has no value for it and
  // leaves it as it is.
  if (v.presencePenalty != null) {
    await g.setPresencePenalty(v.presencePenalty!);
  }
  if (v.repeatPenalty != null) await g.setRepeatPenalty(v.repeatPenalty!);
  if (v.repeatPenaltyTokens != null) {
    await g.setRepeatPenaltyTokens(v.repeatPenaltyTokens!);
  }
  if (v.xtcThreshold != null) await g.setXtcThreshold(v.xtcThreshold!);
  if (v.xtcProbability != null) await g.setXtcProbability(v.xtcProbability!);
  if (v.dynamicTempEnabled != null) {
    await g.setDynamicTempEnabled(v.dynamicTempEnabled!);
  }
  if (v.dynamicTempRange != null) {
    await g.setDynamicTempRange(v.dynamicTempRange!);
  }
  if (v.maxLength != null) await g.setMaxLength(v.maxLength!);
  final b = s.backendSettings;
  if (v.reasoningEnabled != null) {
    await b.setReasoningEnabled(v.reasoningEnabled!);
  }
  if (v.reasoningEffort != null) await b.setReasoningEffort(v.reasoningEffort!);
  await s.presetSettings.setLoadedGenerationPreset(preset.name);
}

/// The model in use, as the key a preset is linked to: the server's address
/// and the model's name, or the model file for the built-in engine. Empty
/// when no model is chosen, and nothing can be linked to that.
String generationPresetModelKey(StorageService s) {
  final b = s.backendSettings;
  if (b.backendType == 'kobold') {
    final file = b.kcppsModelPath;
    return file == null || file.isEmpty ? '' : 'kobold|$file';
  }
  final slot = remoteModelSlot(backend: b.backendType, url: b.remoteApiUrl);
  final model = b.remoteModelName.trim();
  return slot.isEmpty || model.isEmpty ? '' : '$slot|$model';
}

/// That model as a person reads it: "gemma-4 on 192.168.0.104:8007".
String generationPresetModelLabel(StorageService s) {
  final b = s.backendSettings;
  if (b.backendType == 'kobold') {
    final file = b.kcppsModelPath;
    return file == null || file.isEmpty ? '' : p.basename(file);
  }
  final model = b.remoteModelName.trim();
  if (model.isEmpty) return '';
  final host = Uri.tryParse(b.remoteApiUrl)?.authority ?? '';
  return host.isEmpty ? model : '$model on $host';
}

/// Loads a model's own preset when that model becomes the one in use. A
/// model with no preset linked to it leaves the settings as they are.
class GenerationPresetSwitch {
  GenerationPresetSwitch(this._storage)
    : _key = generationPresetModelKey(_storage) {
    _storage.addListener(_onSettings);
  }

  final StorageService _storage;
  String _key;

  void _onSettings() {
    final now = generationPresetModelKey(_storage);
    if (now == _key) return;
    _key = now;
    final presets = _storage.presetSettings;
    final preset = presets.generationPresetNamed(
      presets.generationPresetLinkedTo(now) ?? '',
    );
    if (preset == null) return;
    debugPrint(
      '[GenPreset] ${generationPresetModelLabel(_storage)} is in use: '
      'loading its preset "${preset.name}"',
    );
    unawaited(applyGenerationPreset(_storage, preset));
  }

  void dispose() => _storage.removeListener(_onSettings);
}
