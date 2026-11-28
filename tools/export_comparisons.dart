// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Turns the comparisons kept by compare mode into training files, from the
// command line. The app's own Export button (Settings, General) writes the
// same three files; this is for doing it in a script.
//
//   dart run tools/export_comparisons.dart <comparisons.jsonl> [options]
//
//   --out <folder>        Where to write (default: beside the input).
//   --thinking            Put each reply's reasoning in front of it, inside
//                         think tags.
//   --fixed-beats-other   Also say a corrected reply beats the reply that
//                         was not corrected.
//
// Writes pairs.jsonl (prompt / chosen / rejected, for a preference pass),
// corrections.jsonl (a reply, the correction and why) and held_out.jsonl
// (pairs from the chats kept out of training). Prints counts, never text.

import 'dart:io';

import 'package:front_porch_ai/services/chat/compare/comparison_export.dart';
import 'package:front_porch_ai/services/chat/compare/comparison_record.dart';

Future<void> main(List<String> args) async {
  String? input;
  String? out;
  var thinking = false;
  var fixedBeatsOther = false;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--out':
        out = args[++i];
      case '--thinking':
        thinking = true;
      case '--fixed-beats-other':
        fixedBeatsOther = true;
      default:
        input = args[i];
    }
  }
  if (input == null) {
    stderr.writeln(
      'Usage: dart run tools/export_comparisons.dart <comparisons.jsonl> '
      '[--out <folder>] [--thinking] [--fixed-beats-other]',
    );
    exitCode = 64;
    return;
  }
  final file = File(input);
  if (!await file.exists()) {
    stderr.writeln('No such file: $input');
    exitCode = 66;
    return;
  }
  final lines = await file.readAsLines();
  final records = [for (final line in lines) ?ComparisonRecord.fromLine(line)];
  final export = exportComparisons(
    records,
    options: ComparisonExportOptions(
      withThinking: thinking,
      fixedBeatsOther: fixedBeatsOther,
    ),
  );
  final folder = Directory(out ?? file.parent.path);
  await folder.create(recursive: true);
  for (final entry in export.files.entries) {
    await File(
      '${folder.path}${Platform.pathSeparator}${entry.key}',
    ).writeAsString(entry.value);
  }
  final unread =
      lines.where((l) => l.trim().isNotEmpty).length - records.length;
  stdout.writeln('Read ${records.length} comparisons from $input');
  if (unread > 0) stdout.writeln('  lines that could not be read: $unread');
  for (final entry in export.counts.entries) {
    stdout.writeln('  ${entry.key}: ${entry.value}');
  }
  stdout.writeln('Wrote ${export.files.keys.join(', ')} to ${folder.path}');
}
