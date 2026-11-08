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

import { memo, useEffect, useState, type ReactNode } from 'react';
import { renderRpInline } from './rpText';
import { CHAT_RULE_RE, chatRuleLabel, renderChatMarkdown } from './chatMarkdown';
import { useChatMarkdown } from '../hooks/useChatMarkdown';
import { markRanges, type FindSurface } from './chatSearch';

// Desktop only matches http(s) — data:/javascript:/relative stay as text.
const IMAGE_RE = /!\[([^\]]*)\]\((https?:\/\/[^)\s]+)\)/g;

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
function ExternalChatImage({ url, alt }: { url: string; alt: string }) {
  const { allowed, allow } = useExternalImageConsent();
  if (allowed) {
    return <img className="chat-image" src={url} alt={alt} loading="lazy" />;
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

  const parts: ReactNode[] = [];
  let last = 0;
  let seg = 0;
  let match: RegExpExecArray | null;
  IMAGE_RE.lastIndex = 0;
  while ((match = IMAGE_RE.exec(text)) !== null) {
    if (match.index > last) {
      parts.push(...blocks(text.slice(last, match.index), `t${seg++}`, last));
    }
    const alt = match[1] || 'image';
    const url = match[2];
    parts.push(
      <ExternalChatImage key={`img-${match.index}-${url}`} url={url} alt={alt} />,
    );
    last = match.index + match[0].length;
  }
  if (last < text.length) parts.push(...blocks(text.slice(last), `t${seg++}`, last));

  return (
    <>
      {parts.map((p, i) => (typeof p === 'string' ? <span key={`s${i}`}>{p}</span> : p))}
    </>
  );
}

export const MessageContent = memo(MessageContentImpl);
