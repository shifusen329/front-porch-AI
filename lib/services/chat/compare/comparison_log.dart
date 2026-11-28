// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The file comparisons are kept in: one record a line, appended, never
// rewritten. Pure Dart (dart:io only), so the export tool reads it too.
//
// It lives under the data folder in `datasets/`, which is on none of the
// lists library sync and the automatic backups copy from. It holds chats
// word for word and is the user's to export, never the app's to send.

import 'dart:async';
import 'dart:io';

import 'package:front_porch_ai/services/chat/compare/comparison_record.dart';

const kComparisonsFileName = 'comparisons.jsonl';

class ComparisonLog {
  ComparisonLog(this._file, {void Function(Object error)? onError})
    : _onError = onError;

  /// Asked for on each use: the data folder can move while the app runs.
  final File Function() _file;
  final void Function(Object error)? _onError;

  /// One writer at a time, in the order asked.
  Future<void> _writing = Future<void>.value();

  /// Completes when every append asked for so far is on disk.
  Future<void> get settled => _writing;

  /// Appends [record]. A failure is reported and the chat goes on: losing a
  /// line must never cost the user their turn.
  Future<void> append(ComparisonRecord record) {
    final line = '${record.toLine()}\n';
    return _writing = _writing.then((_) async {
      try {
        final file = _file();
        await file.parent.create(recursive: true);
        await file.writeAsString(line, mode: FileMode.append, flush: true);
      } catch (e) {
        _onError?.call(e);
      }
    });
  }

  /// Every whole record, oldest first. A torn last line is skipped.
  Future<List<ComparisonRecord>> readAll() async {
    await _writing;
    final file = _file();
    if (!await file.exists()) return const [];
    return [
      for (final line in await file.readAsLines())
        ?ComparisonRecord.fromLine(line),
    ];
  }

  /// How many records are kept.
  Future<int> count() async => (await readAll()).length;
}
