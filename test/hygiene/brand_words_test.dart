// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.

// The product is Side Patio AI, and the features that were named for the
// porch are named for the patio: Patio Life, Patio Stories, the Patio tab,
// the Patio theme. This fails when text shown on screen says "porch" again.
//
// It reads the text literals of lib/ui/** and web_ui/src/** (and, in the web
// files, any whole word "Porch" outside a comment, which catches text written
// straight into the markup).
//
// What it leaves alone, because it is not the product's name on screen:
//   * names of things: the Dart package, saved-setting keys, ids, CSS
//     classes and test ids (porch_life, porch-tabs, 'porch');
//   * the .porch and .porchpack file format, and paths such as
//     front-porch-ai/, which existing files and folders depend on;
//   * the files in [_allowed], each for the reason given there;
//   * comments, log lines, and prompts under lib/services/, which a user
//     never reads.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Where "porch" may still be shown, and why.
const _allowed = <String, String>{
  'lib/ui/pages/repository/':
      'The Stoop is upstream\'s hub and keeps its words',
  'web_ui/src/stoop/': 'The Stoop',
  'web_ui/src/components/stoop/': 'The Stoop',
  'web_ui/src/pages/stoop/': 'The Stoop',
  'lib/ui/settings/tabs/general_tab/about_license_card.dart':
      'the credit to Front Porch AI, which the licence requires',
  'web_ui/src/pages/SettingsPage.tsx': 'the same credit',
  'lib/ui/settings/tabs/backend/super_grok_card.dart':
      'xAI\'s own page names upstream\'s registered app',
  'web_ui/src/components/SuperGrokCard.tsx': 'the same xAI step',
  'lib/ui/pages/import_lorebook_page.dart': 'Front Porch as a file format',
  'lib/ui/pages/edit_character_page/edit_character_lore_io.dart':
      'Front Porch as a file format',
  'web_ui/src/components/ImportLorebookWizard.tsx':
      'Front Porch as a file format',
  'lib/ui/dialogs/scene_library/': 'a porch as a place in a scene',
  'web_ui/src/components/SceneManager.tsx': 'a porch as a place in a scene',
};

// "porch" as a word of its own: not part of an identifier, a path or an id.
final _word = RegExp(r'(?<![A-Za-z0-9_./-])[Pp]orch(?![A-Za-z0-9_-])');
final _capital = RegExp(r'(?<![A-Za-z0-9_./-])Porch(?![A-Za-z0-9_-])');
final _literal = RegExp(
  r"""'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\\n]|\\.)*)`""",
);

bool _isComment(String line) {
  final t = line.trim();
  return t.startsWith('//') ||
      t.startsWith('/*') ||
      t.startsWith('*') ||
      t.startsWith('{/*') ||
      t.endsWith('*/}') ||
      t.endsWith('*/');
}

/// The lines of [source] that show the word, as `line: text`.
List<String> brandWordLines(String source, {required bool markup}) {
  final found = <String>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final t = line.trimLeft();
    if (_isComment(line) ||
        line.contains('debugPrint') ||
        t.startsWith('import ') ||
        t.startsWith('export ')) {
      continue;
    }
    var shown = markup && _capital.hasMatch(line);
    for (final m in _literal.allMatches(line)) {
      final text = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
      // A bare 'porch' is an id (the theme, the tab), not wording.
      if (text != 'porch' && _word.hasMatch(text)) shown = true;
    }
    if (shown) found.add('${i + 1}: ${line.trim()}');
  }
  return found;
}

void main() {
  test('nothing shown on screen says porch outside the allowed places', () {
    final offenders = <String>[];
    void scan(String root, List<String> endings, {required bool markup}) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is! File) continue;
        final path = file.path.replaceAll('\\', '/');
        if (!endings.any(path.endsWith) ||
            path.contains('/node_modules/') ||
            path.contains('.test.') ||
            path.endsWith('.g.dart') ||
            _allowed.keys.any(path.startsWith)) {
          continue;
        }
        for (final line in brandWordLines(
          file.readAsStringSync(),
          markup: markup,
        )) {
          offenders.add('$path:$line');
        }
      }
    }

    scan('lib/ui', const ['.dart'], markup: false);
    scan('web_ui/src', const ['.ts', '.tsx'], markup: true);
    expect(
      offenders,
      isEmpty,
      reason:
          'Use Patio (Patio Life, Patio Stories) and Side Patio AI. If the '
          'word is someone else\'s name or a file format, add the file to '
          '_allowed with the reason.',
    );
  });

  test('the scan sees wording and ignores names', () {
    expect(brandWordLines("Text('Porch Life')", markup: false), hasLength(1));
    expect(brandWordLines("Text('on the porch')", markup: false), [
      "1: Text('on the porch')",
    ]);
    expect(brandWordLines('<h3>Porch Life</h3>', markup: true), hasLength(1));
    for (final name in const [
      "import 'package:front_porch_ai/x.dart';",
      "const kPorchDestination = 'porch';",
      "Text('Import .porch / .porchpack')",
      "final c = AppColors.porchAmberOf(context);",
      "key: ValueKey('porch-tabs'),",
      "'~/.cache/front-porch-ai/embeddings/'",
      "// Porch Life moved here.",
      "debugPrint('[porch] failed');",
    ]) {
      expect(brandWordLines(name, markup: false), isEmpty, reason: name);
    }
    expect(
      brandWordLines('const porch = usePorchTransfer();', markup: true),
      isEmpty,
    );
  });

  test('every allowed place still exists', () {
    for (final path in _allowed.keys) {
      expect(
        path.endsWith('/')
            ? Directory(path).existsSync()
            : File(path).existsSync(),
        isTrue,
        reason: '$path is in _allowed but is gone; remove it',
      );
    }
  });
}
