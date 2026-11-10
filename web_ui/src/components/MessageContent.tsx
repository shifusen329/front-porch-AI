// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

// Renders chat message text with:
//  - inline markdown images (![alt](https://...)) shown as actual images after
//    session consent (parity with the desktop ExternalImageWidget), and
//  - RP text coloring (parity with the desktop AppColors): "quoted dialogue" →
//    amber, *actions* → blue. With Show markdown formatting on (the default)
//    the marks are hidden and *italics*, **bold** and the rest are rendered
//    (chatMarkdown.tsx); off, the text shows as written, marks and all, with
//    only the colours (the shared renderRpInline, also used by the composer).
// No HTML injection — only https?:// image src/alt are extracted, and the
// colored spans carry plain text content, never markup. img src is never set
// until the user consents (session flag).

import { memo, useEffect, useRef, useState, type ReactNode } from 'react';
import { renderRpInline } from './rpText';
import { CHAT_RULE_RE, chatRuleLabel, renderChatMarkdown } from './chatMarkdown';
import { chatPieces, type ChatPiece } from './chatMedia';
import { useChatMarkdown } from '../hooks/useChatMarkdown';
import { useChatMedia } from '../hooks/useChatMedia';
import { markRanges, type FindSurface } from './chatSearch';

const CONSENT_KEY = 'fpai_external_image_consent';

function readConsent(): boolean {
  try {
    return sessionStorage.getItem(CONSENT_KEY) === '1';
  } catch {
    return false;
  }
}

let sessionConsent = readConsent();
const consentListeners = new Set<() => void>();

function grantExternalImageConsent() {
  sessionConsent = true;
  try {
    sessionStorage.setItem(CONSENT_KEY, '1');
  } catch {
    /* memory flag still covers this tab */
  }
  consentListeners.forEach((l) => l());
}

function useExternalImageConsent() {
  const [allowed, setAllowed] = useState(sessionConsent);
  useEffect(() => {
    const onGrant = () => setAllowed(true);
    consentListeners.add(onGrant);
    return () => {
      consentListeners.delete(onGrant);
    };
  }, []);
  return { allowed, allow: grantExternalImageConsent };
}

/** Placeholder until session consent; never sets img src beforehand. */
function ExternalChatImage({ url, alt, maxWidth }: { url: string; alt: string; maxWidth?: number }) {
  const { allowed, allow } = useExternalImageConsent();
  if (allowed) {
    return (
      <img className="chat-image" src={url} alt={alt} loading="lazy" style={maxWidth ? { maxWidth } : undefined} />
    );
  }
  const label = alt && alt !== 'image' ? ` (${alt})` : '';
  return (
    <div className="chat-image-consent">
      <span>External image{label}</span>
      <button type="button" onClick={allow}>
        Load external image?
      </button>
    </div>
  );
}

type VideoPiece = Extract<ChatPiece, { kind: 'video' }>;

/** A message's <video>, after the same consent as its pictures; its
 *  fallback <img> shows when it cannot play. */
function ExternalChatVideo({ piece }: { piece: VideoPiece }) {
  const { allowed, allow } = useExternalImageConsent();
  const [failed, setFailed] = useState(false);
  const ref = useRef<HTMLVideoElement>(null);
  // React does not set the muted property, and a browser only autoplays a
  // muted video.
  useEffect(() => {
    if (ref.current) ref.current.muted = piece.muted;
  }, [allowed, piece.muted]);
  if (!allowed) {
    return (
      <div className="chat-image-consent">
        <span>External video</span>
        <button type="button" onClick={allow}>
          Load external video?
        </button>
      </div>
    );
  }
  if (failed) {
    return piece.fallbackImage ? (
      <ExternalChatImage url={piece.fallbackImage} alt="" maxWidth={piece.maxWidth} />
    ) : (
      <span className="muted small">The video could not play.</span>
    );
  }
  return (
    <video
      ref={ref}
      className="chat-video"
      src={piece.url}
      autoPlay={piece.autoplay}
      loop={piece.loop}
      muted={piece.muted}
      playsInline
      controls={!piece.autoplay}
      onError={() => setFailed(true)}
      style={piece.maxWidth ? { maxWidth: piece.maxWidth } : undefined}
    />
  );
}

/** A `---` line, and how much time passed under it when the clock knows. */
function ChatRule({ label }: { label: string | null }) {
  return (
    <div className="chat-rule">
      <hr />
      {label && <span className="chat-rule-label">{label}</span>}
    </div>
  );
}

// Memoised: the chat refreshes its whole state on every WS event (token / done /
// chat_updated / realism processing), which re-renders the message list. Skipping
// re-render for messages whose text is unchanged stops the transcript re-parsing
// every bubble. ExternalChatImage owns consent state so a grant still updates
// already-mounted placeholders without busting this memo.
//
// ⌘F parity with the desktop: each colored run paints the slice of the
// server's hit ranges that falls inside it, by its offset into [text].
function MessageContentImpl({
  text,
  find,
  msgIndex,
  timePassed,
}: {
  text: string;
  find?: FindSurface | null;
  msgIndex?: number;
  timePassed?: string;
}) {
  const hits = find && msgIndex != null ? find.byMessage.get(msgIndex) : undefined;
  const active = find?.active;
  const activeStart =
    active && active.messageIndex === msgIndex && active.region === 'body' ? active.start : null;
  const mark = hits?.body.length
    ? (plain: string, key: string, offset: number): ReactNode =>
        markRanges(plain, offset, hits.body, activeStart, key)
    : undefined;

  const markdown = useChatMarkdown();
  const media = useChatMedia();
  const inline = (part: string, key: string, offset: number): ReactNode[] =>
    markdown
      ? renderChatMarkdown(part, key, mark, offset)
      : [<span key={key} className="md-off">{renderRpInline(part, key, false, mark, offset)}</span>];

  // With the formatting switch off the message shows as written, `---` included.
  const ruleCount = markdown ? [...text.matchAll(CHAT_RULE_RE)].length : 0;
  // The chip is the whole reply's time; with two lines there is no telling
  // how it divides between them.
  const ruleLabel = ruleCount === 1 ? chatRuleLabel(timePassed) : null;
  const blocks = (part: string, key: string, offset: number): ReactNode[] => {
    if (!ruleCount) return inline(part, key, offset);
    const out: ReactNode[] = [];
    let at = 0;
    const addText = (end: number) => {
      const raw = part.slice(at, end);
      const body = raw.trim();
      if (body) out.push(...inline(body, `${key}-${at}`, offset + at + raw.indexOf(body)));
    };
    for (const m of part.matchAll(CHAT_RULE_RE)) {
      const start = m.index ?? 0;
      addText(start);
      out.push(<ChatRule key={`${key}-r${start}`} label={ruleLabel} />);
      at = start + m[0].length;
    }
    addText(part.length);
    return out;
  };

  // Pictures, videos and hidden notes; the words between keep their offsets.
  const pieces = chatPieces(text, { markdown, media });
  if (!pieces.length) return <>{blocks(text, 't0', 0)}</>;
  const parts: ReactNode[] = [];
  let last = 0;
  let seg = 0;
  const addText = (end: number) => {
    const raw = text.slice(last, end);
    const body = raw.trim();
    if (body) parts.push(...blocks(body, `t${seg++}`, last + raw.indexOf(body)));
  };
  for (const p of pieces) {
    addText(p.start);
    if (p.kind === 'image') {
      parts.push(<ExternalChatImage key={`img-${p.start}-${p.url}`} url={p.url} alt={p.alt || 'image'} maxWidth={p.maxWidth} />);
    } else if (p.kind === 'video') {
      parts.push(<ExternalChatVideo key={`video-${p.start}-${p.url}`} piece={p} />);
    }
    last = p.end;
  }
  addText(text.length);

  return (
    <>
      {parts.map((p, i) => (typeof p === 'string' ? <span key={`s${i}`}>{p}</span> : p))}
    </>
  );
}

export const MessageContent = memo(MessageContentImpl);
