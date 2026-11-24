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

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/storage/storage.dart';
import 'package:front_porch_ai/ui/settings/dialogs/generation_preset_dialogs.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';

/// Saved Generation presets, at the top of Settings → Generation: load one,
/// save the settings as they stand, delete one, and choose whether the
/// loaded preset is the one the model in use always gets.
///
/// A preset holds the samplers, Max Output Tokens and Thinking. The loaded
/// preset's name gains "(changed)" once the settings no longer match it.
class GenerationPresetBar extends StatelessWidget {
  const GenerationPresetBar({super.key, required this.storage});

  final StorageService storage;

  @override
  Widget build(BuildContext context) {
    final presets = storage.presetSettings;
    final saved = presets.generationPresets;
    final loaded = presets.generationPresetNamed(
      presets.loadedGenerationPreset,
    );
    final changed =
        loaded != null && !loaded.sameAs(captureGenerationPreset(storage));
    final modelKey = generationPresetModelKey(storage);
    final model = generationPresetModelLabel(storage);
    final linked = presets.generationPresetLinkedTo(modelKey);
    final secondary = AppColors.textSecondary(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                // Re-seeded when another preset is loaded or the settings
                // drift from it, so the name on show is never a stale pick.
                key: ValueKey('generation-preset-${loaded?.name}-$changed'),
                initialValue: loaded?.name,
                isExpanded: true,
                hint: Text(
                  saved.isEmpty ? 'No saved presets' : 'Load preset…',
                  style: const TextStyle(fontSize: 13),
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.cardOf(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                items: [
                  for (final preset in saved)
                    DropdownMenuItem<String>(
                      value: preset.name,
                      child: Text(
                        preset.name == loaded?.name && changed
                            ? '${preset.name} (changed)'
                            : preset.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: saved.isEmpty
                    ? null
                    : (name) {
                        final preset = presets.generationPresetNamed(
                          name ?? '',
                        );
                        if (preset != null) {
                          applyGenerationPreset(storage, preset);
                        }
                      },
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const ValueKey('generation-preset-save'),
              tooltip: 'Save these settings as a preset',
              icon: Icon(
                Icons.save_outlined,
                color: AppColors.formAccentOf(context),
              ),
              onPressed: () => showSaveGenerationPresetDialog(context, storage),
            ),
            IconButton(
              key: const ValueKey('generation-preset-delete'),
              tooltip: 'Delete a preset',
              icon: Icon(
                Icons.delete_outline,
                color: saved.isEmpty ? null : StatusColors.dangerOf(context),
              ),
              onPressed: saved.isEmpty
                  ? null
                  : () => showDeleteGenerationPresetDialog(context, storage),
            ),
          ],
        ),
        if (loaded != null && model.isNotEmpty)
          Row(
            children: [
              Switch(
                key: const ValueKey('generation-preset-link'),
                value: linked == loaded.name,
                onChanged: (on) => presets.linkGenerationPreset(
                  modelKey,
                  on ? loaded.name : null,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Load "${loaded.name}" whenever $model is the model in use',
                  style: TextStyle(fontSize: 12.5, color: secondary),
                ),
              ),
            ],
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'A preset holds the sampler settings, Max Output Tokens and '
              'Thinking. Load one, then choose whether this model always '
              'gets it.',
              style: TextStyle(fontSize: 12.5, color: secondary),
            ),
          ),
        if (linked != null && linked != loaded?.name && model.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '$model is set to load "$linked".',
              style: TextStyle(fontSize: 12.5, color: secondary),
            ),
          ),
      ],
    );
  }
}
