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

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/storage/storage.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';

/// Asks for a name and saves the Generation settings as they stand under it.
Future<void> showSaveGenerationPresetDialog(
  BuildContext context,
  StorageService storage,
) => showWarmDialogOf<void>(
  context,
  builder: (_) => _SaveGenerationPreset(storage: storage),
);

class _SaveGenerationPreset extends StatefulWidget {
  const _SaveGenerationPreset({required this.storage});
  final StorageService storage;

  @override
  State<_SaveGenerationPreset> createState() => _SaveGenerationPresetState();
}

class _SaveGenerationPresetState extends State<_SaveGenerationPreset> {
  late final _name = TextEditingController(
    text: widget.storage.presetSettings.loadedGenerationPreset,
  );
  bool _saved = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  // One write however fast the button is pressed twice: the dialog is gone
  // and the flag is set before the first write is awaited.
  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty || _saved) return;
    _saved = true;
    final storage = widget.storage;
    Navigator.of(context).pop();
    storage.presetSettings.saveGenerationPreset(
      GenerationPreset(name, captureGenerationPreset(storage)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    final replaces =
        widget.storage.presetSettings.generationPresetNamed(name) != null;
    return WarmDialog(
      title: 'Save preset',
      icon: Icons.save_outlined,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const ValueKey('generation-preset-name'),
            controller: _name,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            style: TextStyle(color: AppColors.textPrimary(context)),
            decoration: const InputDecoration(hintText: 'Preset name'),
          ),
          const SizedBox(height: 10),
          Text(
            replaces
                ? '"$name" is already saved. Saving replaces it with the '
                      'settings as they are now.'
                : 'Saves the sampler settings, Max Output Tokens and '
                      'Thinking as they are now.',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondary(context),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('generation-preset-save-confirm'),
          onPressed: name.isEmpty ? null : _save,
          child: Text(replaces ? 'Replace' : 'Save'),
        ),
      ],
    );
  }
}

/// Lists the saved presets, each with a button that deletes it.
Future<void> showDeleteGenerationPresetDialog(
  BuildContext context,
  StorageService storage,
) => showWarmDialog<void>(
  context,
  title: 'Delete a preset',
  icon: Icons.delete_outline,
  destructive: true,
  content: Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'A model that was set to use a deleted preset keeps the settings '
          'it has now.',
          style: TextStyle(
            fontSize: 12.5,
            color: AppColors.textSecondary(context),
          ),
        ),
        const SizedBox(height: 6),
        for (final preset in storage.presetSettings.generationPresets)
          Row(
            children: [
              Expanded(
                child: Text(
                  preset.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textPrimary(context)),
                ),
              ),
              IconButton(
                key: ValueKey('generation-preset-delete-${preset.name}'),
                tooltip: 'Delete "${preset.name}"',
                icon: Icon(
                  Icons.delete_outline,
                  color: StatusColors.dangerOf(context),
                ),
                onPressed: () {
                  Navigator.of(context).pop();
                  storage.presetSettings.deleteGenerationPreset(preset.name);
                },
              ),
            ],
          ),
      ],
    ),
  ),
  actions: [
    Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
    ),
  ],
);
