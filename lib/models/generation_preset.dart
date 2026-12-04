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

import 'package:flutter/foundation.dart';

import 'package:front_porch_ai/models/chat_generation_settings.dart';

/// A named set of Generation settings: the samplers, the reply's length and
/// Thinking. Context Size, Stop Sequences, Banned Phrases and the Output
/// Sanitizer are not part of one, and loading a preset never touches them:
/// they belong to the model, the server or the chat, not to a sampling style.
///
/// The values ride in a [ChatGenerationSettings], the bundle a chat's own
/// settings already save, with only a preset's fields set ([only]).
@immutable
class GenerationPreset {
  GenerationPreset(this.name, ChatGenerationSettings values)
    : values = only(values);

  final String name;
  final ChatGenerationSettings values;

  /// [from] cut down to what a preset carries.
  static ChatGenerationSettings only(ChatGenerationSettings from) =>
      ChatGenerationSettings(
        temperature: from.temperature,
        minP: from.minP,
        topP: from.topP,
        topK: from.topK,
        dryMultiplier: from.dryMultiplier,
        presencePenalty: from.presencePenalty,
        repeatPenalty: from.repeatPenalty,
        repeatPenaltyTokens: from.repeatPenaltyTokens,
        xtcThreshold: from.xtcThreshold,
        xtcProbability: from.xtcProbability,
        dynamicTempEnabled: from.dynamicTempEnabled,
        dynamicTempRange: from.dynamicTempRange,
        maxLength: from.maxLength,
        reasoningEnabled: from.reasoningEnabled,
        reasoningEffort: from.reasoningEffort,
      );

  /// Writes this preset's values into a chat's own settings. What the preset
  /// does not carry (and what it carries no value for) is left as the chat
  /// had it.
  void applyToChat(ChatGenerationSettings chat) {
    final v = values;
    chat
      ..temperature = v.temperature ?? chat.temperature
      ..minP = v.minP ?? chat.minP
      ..topP = v.topP ?? chat.topP
      ..topK = v.topK ?? chat.topK
      ..dryMultiplier = v.dryMultiplier ?? chat.dryMultiplier
      ..presencePenalty = v.presencePenalty ?? chat.presencePenalty
      ..repeatPenalty = v.repeatPenalty ?? chat.repeatPenalty
      ..repeatPenaltyTokens = v.repeatPenaltyTokens ?? chat.repeatPenaltyTokens
      ..xtcThreshold = v.xtcThreshold ?? chat.xtcThreshold
      ..xtcProbability = v.xtcProbability ?? chat.xtcProbability
      ..dynamicTempEnabled = v.dynamicTempEnabled ?? chat.dynamicTempEnabled
      ..dynamicTempRange = v.dynamicTempRange ?? chat.dynamicTempRange
      ..maxLength = v.maxLength ?? chat.maxLength
      ..reasoningEnabled = v.reasoningEnabled ?? chat.reasoningEnabled
      ..reasoningEffort = v.reasoningEffort ?? chat.reasoningEffort;
  }

  /// Whether [other] holds every value this preset would set. Sliders move
  /// in steps, so numbers are compared with a little slack.
  bool sameAs(ChatGenerationSettings other) {
    final mine = values.toJson();
    final theirs = only(other).toJson();
    for (final entry in mine.entries) {
      final a = entry.value, b = theirs[entry.key];
      if (a is num && b is num) {
        if ((a - b).abs() > 1e-6) return false;
      } else if (a != b) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {'name': name, 'values': values.toJson()};

  /// Null when [json] has no usable name.
  static GenerationPreset? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'];
    final values = json['values'];
    if (name is! String || name.trim().isEmpty || values is! Map) return null;
    return GenerationPreset(
      name.trim(),
      ChatGenerationSettings.fromJson(Map<String, dynamic>.from(values)),
    );
  }
}
