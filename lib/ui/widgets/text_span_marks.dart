// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/painting.dart';

/// [span] with [mark] laid over the characters in [ranges], which count
/// from the start of the whole text. [span]'s children must be plain runs
/// of text (no nesting), as a text box's styled span is; a run a range cuts
/// is split, and every run keeps its own style under the mark.
TextSpan markTextSpan(TextSpan span, List<TextRange> ranges, TextStyle mark) {
  final runs = span.children;
  if (ranges.isEmpty || runs == null) return span;
  final out = <InlineSpan>[];
  var at = 0;
  for (final run in runs) {
    final text = run is TextSpan ? run.text : null;
    if (run is! TextSpan || text == null || run.children != null) {
      // Not a plain run: left as it is, and nothing after it can be placed.
      return span;
    }
    final from = at;
    final to = at + text.length;
    at = to;
    var cursor = from;
    void plain(int until) {
      if (until > cursor) {
        out.add(
          TextSpan(
            text: text.substring(cursor - from, until - from),
            style: run.style,
          ),
        );
        cursor = until;
      }
    }

    for (final range in ranges) {
      final start = range.start < cursor ? cursor : range.start;
      final end = range.end > to ? to : range.end;
      if (start >= end) continue;
      plain(start);
      out.add(
        TextSpan(
          text: text.substring(start - from, end - from),
          style: run.style?.merge(mark) ?? mark,
        ),
      );
      cursor = end;
    }
    plain(to);
  }
  return TextSpan(children: out, style: span.style);
}
