// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// What a message holds besides its words: pictures and videos to show, and
// notes its author hid from the reader. Offsets are into the message, so the
// words between them keep theirs (find highlights). Only http(s) sources
// count, and no markup is ever passed on. The desktop's twin is
// lib/utils/chat_media.dart; keep the two the same.

export type ChatPiece =
  | { kind: 'image'; start: number; end: number; url: string; alt: string; maxWidth?: number }
  | {
      kind: 'video';
      start: number;
      end: number;
      url: string;
      fallbackImage?: string;
      maxWidth?: number;
      autoplay: boolean;
      loop: boolean;
      muted: boolean;
    }
  | { kind: 'note'; start: number; end: number };

const MARKDOWN_IMAGE = /!\[([^\]]*)\]\((https?:\/\/[^)\s]+)\)/g;
// [](#'…') and [](#"…"), [//]: # (…), and <!-- … -->, as SillyTavern cards
// write notes for the model.
const NOTES = [
  /\[\]\(#\s*(?:'[^']*'|"[^"]*")\s*\)/g,
  /^[ \t]*\[\/\/\]:\s*#\s*(?:\([^\n]*\)|"[^"\n]*"|'[^'\n]*')[ \t]*$/gm,
  /<!--[\s\S]*?-->/g,
];
const VIDEO = /<video\b([^>]*)>([\s\S]*?)<\/video\s*>/gi;
const SOURCE = /<source\b([^>]*)>/gi;
const IMG = /<img\b([^>]*)>/gi;
const ATTR = /([a-zA-Z_:][-a-zA-Z0-9_:.]*)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/g;
const MAX_WIDTH_STYLE = /max-width\s*:\s*(\d+(?:\.\d+)?)px/;
const HTTP = /^https?:\/\/\S+$/i;

function attrs(tag: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const m of tag.matchAll(ATTR)) {
    out[m[1].toLowerCase()] = m[2] ?? m[3] ?? m[4] ?? '';
  }
  return out;
}

function url(value?: string): string | undefined {
  const v = value?.trim() ?? '';
  return HTTP.test(v) ? v : undefined;
}

/** The width the author asked for: a style's max-width, else the width attribute. */
function maxWidth(a: Record<string, string>): number | undefined {
  const style = MAX_WIDTH_STYLE.exec(a.style ?? '');
  const n = style ? Number(style[1]) : Number(a.width);
  return Number.isFinite(n) && n > 0 ? n : undefined;
}

/**
 * The pieces of [text], in order and never overlapping (the first to start
 * wins, so a commented-out <img> stays hidden). Notes count with markdown on;
 * <img> and <video> with media on; ![alt](…) always.
 */
export function chatPieces(text: string, opts: { markdown: boolean; media: boolean }): ChatPiece[] {
  const found: ChatPiece[] = [];
  for (const m of text.matchAll(MARKDOWN_IMAGE)) {
    const start = m.index ?? 0;
    found.push({ kind: 'image', start, end: start + m[0].length, url: m[2], alt: m[1] });
  }
  if (opts.markdown) {
    for (const re of NOTES) {
      for (const m of text.matchAll(re)) {
        const start = m.index ?? 0;
        found.push({ kind: 'note', start, end: start + m[0].length });
      }
    }
  }
  if (opts.media) {
    for (const m of text.matchAll(VIDEO)) {
      const a = attrs(m[1]);
      let src = url(a.src);
      for (const s of m[2].matchAll(SOURCE)) src ??= url(attrs(s[1]).src);
      if (!src) continue;
      const fallback = IMG.exec(m[2]);
      IMG.lastIndex = 0;
      const start = m.index ?? 0;
      found.push({
        kind: 'video',
        start,
        end: start + m[0].length,
        url: src,
        fallbackImage: fallback ? url(attrs(fallback[1]).src) : undefined,
        maxWidth: maxWidth(a),
        autoplay: 'autoplay' in a,
        loop: 'loop' in a,
        muted: 'muted' in a,
      });
    }
    for (const m of text.matchAll(IMG)) {
      const a = attrs(m[1]);
      const src = url(a.src);
      if (!src) continue;
      const start = m.index ?? 0;
      found.push({ kind: 'image', start, end: start + m[0].length, url: src, alt: a.alt ?? '', maxWidth: maxWidth(a) });
    }
  }
  found.sort((x, y) => x.start - y.start);
  const pieces: ChatPiece[] = [];
  let end = 0;
  for (const p of found) {
    if (p.start < end) continue;
    pieces.push(p);
    end = p.end;
  }
  return pieces;
}
