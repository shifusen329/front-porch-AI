// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

/// What a message holds besides its words: pictures and videos to show, and
/// notes its author hid from the reader. Offsets are into the message, so
/// the words between them keep theirs (find highlights). Only http(s)
/// sources count, and no markup is ever passed on. The phone web app's twin
/// is `web_ui/src/components/chatMedia.ts`; keep the two the same.
sealed class ChatPiece {
  const ChatPiece(this.start, this.end);

  final int start;
  final int end;
}

/// `![alt](https://…)`, or `<img src="https://…">` with Images and videos
/// in messages on.
class ChatImagePiece extends ChatPiece {
  const ChatImagePiece(
    super.start,
    super.end, {
    required this.url,
    this.alt = '',
    this.maxWidth,
  });

  final String url;
  final String alt;
  final double? maxWidth;
}

/// `<video>` with its `<source>` (or its own `src`), with Images and videos
/// in messages on. [fallbackImage] is the `<img>` inside it, shown when the
/// video cannot play.
class ChatVideoPiece extends ChatPiece {
  const ChatVideoPiece(
    super.start,
    super.end, {
    required this.url,
    this.fallbackImage,
    this.maxWidth,
    this.autoplay = false,
    this.loop = false,
    this.muted = false,
  });

  final String url;
  final String? fallbackImage;
  final double? maxWidth;
  final bool autoplay;
  final bool loop;
  final bool muted;
}

/// A note for the model that the reader is not meant to see, the way
/// SillyTavern cards write them: `[](#'…')`, `[](#"…")`, `[//]: # (…)` or
/// `<!-- … -->`. Hidden with markdown formatting on; the prompt keeps it.
class ChatHiddenNote extends ChatPiece {
  const ChatHiddenNote(super.start, super.end);
}

final _markdownImage = RegExp(r'!\[([^\]]*)\]\((https?://[^)\s]+)\)');
final _notes = [
  RegExp(r'''\[\]\(#\s*(?:'[^']*'|"[^"]*")\s*\)'''),
  RegExp(
    r'''^[ \t]*\[//\]:\s*#\s*(?:\([^\n]*\)|"[^"\n]*"|'[^'\n]*')[ \t]*$''',
    multiLine: true,
  ),
  RegExp(r'<!--[\s\S]*?-->'),
];
final _video = RegExp(
  r'<video\b([^>]*)>([\s\S]*?)</video\s*>',
  caseSensitive: false,
);
final _source = RegExp(r'<source\b([^>]*)>', caseSensitive: false);
final _img = RegExp(r'<img\b([^>]*)>', caseSensitive: false);
final _attr = RegExp(
  r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?''',
);
final _maxWidthStyle = RegExp(r'max-width\s*:\s*(\d+(?:\.\d+)?)px');
final _http = RegExp(r'^https?://\S+$', caseSensitive: false);

Map<String, String> _attrs(String tag) => {
  for (final m in _attr.allMatches(tag))
    m.group(1)!.toLowerCase(): (m.group(2) ?? m.group(3) ?? m.group(4) ?? ''),
};

String? _url(String? value) {
  final v = value?.trim() ?? '';
  return _http.hasMatch(v) ? v : null;
}

/// The width the author asked for, in pixels: a style's `max-width`, else
/// the `width` attribute.
double? _maxWidth(Map<String, String> attrs) {
  final style = _maxWidthStyle.firstMatch(attrs['style'] ?? '');
  if (style != null) return double.tryParse(style.group(1)!);
  return double.tryParse(attrs['width'] ?? '');
}

/// The pieces of [text], in order and never overlapping (the first to
/// start wins, so a commented-out `<img>` stays hidden). Notes count with
/// [markdown] on; `<img>` and `<video>` with [media] on; `![alt](…)` always.
List<ChatPiece> chatPieces(
  String text, {
  required bool markdown,
  required bool media,
}) {
  final found = <ChatPiece>[
    for (final m in _markdownImage.allMatches(text))
      ChatImagePiece(m.start, m.end, url: m.group(2)!, alt: m.group(1)!),
    if (markdown)
      for (final note in _notes)
        for (final m in note.allMatches(text)) ChatHiddenNote(m.start, m.end),
    if (media) ...[
      for (final m in _video.allMatches(text)) ?_videoPiece(m),
      for (final m in _img.allMatches(text)) ?_imagePiece(m),
    ],
  ]..sort((a, b) => a.start.compareTo(b.start));
  final pieces = <ChatPiece>[];
  var end = 0;
  for (final piece in found) {
    if (piece.start < end) continue;
    pieces.add(piece);
    end = piece.end;
  }
  return pieces;
}

ChatVideoPiece? _videoPiece(RegExpMatch m) {
  final attrs = _attrs(m.group(1)!);
  final inner = m.group(2)!;
  final url =
      _url(attrs['src']) ??
      _source
          .allMatches(inner)
          .map((s) => _url(_attrs(s.group(1)!)['src']))
          .whereType<String>()
          .firstOrNull;
  if (url == null) return null;
  final fallback = _img.firstMatch(inner);
  return ChatVideoPiece(
    m.start,
    m.end,
    url: url,
    fallbackImage: fallback == null
        ? null
        : _url(_attrs(fallback.group(1)!)['src']),
    maxWidth: _maxWidth(attrs),
    autoplay: attrs.containsKey('autoplay'),
    loop: attrs.containsKey('loop'),
    muted: attrs.containsKey('muted'),
  );
}

ChatImagePiece? _imagePiece(RegExpMatch m) {
  final attrs = _attrs(m.group(1)!);
  final url = _url(attrs['src']);
  if (url == null) return null;
  return ChatImagePiece(
    m.start,
    m.end,
    url: url,
    alt: attrs['alt'] ?? '',
    maxWidth: _maxWidth(attrs),
  );
}

/// [text] without its hidden notes and media tags, for speech: none of it
/// is meant to be read out.
String withoutChatPieces(String text) {
  final pieces = chatPieces(
    text,
    markdown: true,
    media: true,
  ).where((p) => p is! ChatImagePiece || text.startsWith('<', p.start));
  final out = StringBuffer();
  var at = 0;
  for (final piece in pieces) {
    out
      ..write(text.substring(at, piece.start))
      ..write(' ');
    at = piece.end;
  }
  return (out..write(text.substring(at))).toString();
}
