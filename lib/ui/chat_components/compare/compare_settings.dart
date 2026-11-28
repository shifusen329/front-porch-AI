// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';
import 'package:front_porch_ai/utils/utils.dart';

/// Compare mode's switch for one chat, as a row for the chat's settings.
class CompareSwitchRow extends StatelessWidget {
  const CompareSwitchRow({super.key, required this.chatId});

  final String? chatId;

  @override
  Widget build(BuildContext context) {
    final id = chatId;
    return ValueListenableBuilder<int>(
      valueListenable: CompareSetting.revision,
      builder: (context, _, _) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Write two replies and let me choose',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textPrimary(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Each reply in this chat is written twice. You pick the '
                  'better one or fix it, and the choice is saved on this '
                  'device for training a model. Each turn takes about '
                  'twice as long to write.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary(context),
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: const ValueKey('compare-switch'),
            value: CompareSetting.enabledFor(id),
            onChanged: id == null
                ? null
                : (on) => CompareSetting.setFor(id, on),
            activeTrackColor: AppColors.formAccentOf(context),
          ),
        ],
      ),
    );
  }
}

/// The training files as one zip, with a note of what is in them.
Uint8List comparisonExportZip(ComparisonExport export) {
  final archive = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  for (final file in export.files.entries) {
    add(file.key, file.value);
  }
  add(
    'README.txt',
    'Comparisons exported from Side Patio AI.\n\n'
        '$kComparisonPairsFile: prompt / chosen / rejected, for a preference '
        'training pass.\n'
        '$kComparisonCorrectionsFile: a reply, your correction and why.\n'
        '$kComparisonHeldOutFile: pairs from the chats kept out of training, '
        'for testing.\n\n'
        '${export.counts.entries.map((e) => '${e.key}: ${e.value}').join('\n')}'
        '\n',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Settings row: how many comparisons are kept, where, and the export.
class CompareDatasetRow extends StatefulWidget {
  const CompareDatasetRow({super.key, required this.folder});

  /// Where the comparisons are kept.
  final Directory folder;

  @override
  State<CompareDatasetRow> createState() => _CompareDatasetRowState();
}

class _CompareDatasetRowState extends State<CompareDatasetRow> {
  // Its own reader over the same file the chat appends to.
  late final _log = ComparisonLog(
    () => File(path.join(widget.folder.path, kComparisonsFileName)),
  );
  late Future<int> _count = _log.count();
  String? _said;
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final export = exportComparisons(await _log.readAll());
      if (!mounted) return;
      final saved = await GuardedPicker.saveFile(
        context,
        category: PickerPrefs.catExport,
        bytes: comparisonExportZip(export),
        dialogTitle: 'Export comparisons for training',
        fileName: 'side_patio_comparisons.zip',
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (!mounted || saved == null) return;
      final c = export.counts;
      setState(
        () => _said =
            'Exported ${c['pairs']} pairs for training, '
            '${c['held_out_pairs']} held out for testing and '
            '${c['corrections']} corrections.',
      );
    } catch (e) {
      debugPrint('[Compare] export failed: $e');
      if (mounted) setState(() => _said = 'The export failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _count = _log.count();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final faint = AppColors.textSecondary(context);
    return Column(
      key: const ValueKey('compare-dataset'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Comparisons for training',
          style: TextStyle(color: AppColors.textPrimary(context)),
        ),
        const SizedBox(height: 4),
        FutureBuilder<int>(
          future: _count,
          builder: (context, snapshot) => Text(
            'Chats with "Write two replies and let me choose" switched on '
            '(in a chat\'s settings) save each choice you make. '
            '${snapshot.data ?? 0} saved so far. They hold your chats word '
            'for word, stay on this device, and are not part of library '
            'sync or backups.',
            style: TextStyle(fontSize: 12.5, color: faint),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('compare-export'),
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.file_download_outlined, size: 18),
              label: const Text('Export for training'),
            ),
            if (Platform.isWindows)
              TextButton(
                key: const ValueKey('compare-open-folder'),
                onPressed: () async {
                  try {
                    await widget.folder.create(recursive: true);
                    await Process.run('explorer', [widget.folder.path]);
                  } catch (e) {
                    debugPrint('[Compare] the folder would not open: $e');
                    if (mounted) {
                      setState(() => _said = widget.folder.path);
                    }
                  }
                },
                child: const Text('Open folder'),
              ),
          ],
        ),
        if (_said != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_said!, style: TextStyle(fontSize: 12.5, color: faint)),
          ),
      ],
    );
  }
}
