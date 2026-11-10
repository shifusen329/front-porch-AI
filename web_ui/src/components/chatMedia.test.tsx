// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Images and videos in messages, and notes a card hid from the reader, in
// the phone web app: the same reading of the tags as the desktop's
// test/ui/chat_components/chat_media_test.dart and the hidden-note group in
// test/ui/widgets/chat_markdown_test.dart, a message before and after the
// reader allows outside pictures, and the Voice & Media switch.

import { act } from 'react-dom/test-utils';
import { createRoot, type Root } from 'react-dom/client';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const { get, post } = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn() }));
vi.mock('../api/client', () => ({ api: { get, post }, ApiError: class extends Error {} }));

import { chatPieces, type ChatPiece } from './chatMedia';
import { MessageContent } from './MessageContent';
import { VoiceMediaSettings } from './VoiceMediaSettings';
import { setChatMarkdown } from '../hooks/useChatMarkdown';
import { setChatMedia } from '../hooks/useChatMedia';

const VIDEO =
  '<video autoplay loop muted playsinline style="width:100%;max-width:600px;height:auto;">\n' +
  '<source src="https://someurl.com/video.webm" type="video/webm">\n' +
  '<img src="https://someurl.com/image.webp" width="600">\n' +
  '</video>';
const IMAGE = '<img src="https://someurl.com/image.webp" width="400">';
const NOTE = "[](#'{{user}} and Iris just spent their final vacation night together.')";

const on = { markdown: true, media: true };
type Video = Extract<ChatPiece, { kind: 'video' }>;

describe('reading the tags, as on the desktop', () => {
  it('a video takes its source, its fallback picture and its switches', () => {
    const [video] = chatPieces(VIDEO, on) as Video[];
    expect(video).toMatchObject({
      kind: 'video',
      url: 'https://someurl.com/video.webm',
      fallbackImage: 'https://someurl.com/image.webp',
      maxWidth: 600,
      autoplay: true,
      loop: true,
      muted: true,
      start: 0,
      end: VIDEO.length,
    });
  });

  it('a picture takes its source and width', () => {
    expect(chatPieces(IMAGE, on)).toMatchObject([
      { kind: 'image', url: 'https://someurl.com/image.webp', maxWidth: 400 },
    ]);
  });

  it('a video with its own src and no switches', () => {
    expect(chatPieces("<video src='https://x.example/a.mp4' controls></video>", on)).toMatchObject([
      { kind: 'video', url: 'https://x.example/a.mp4', autoplay: false, loop: false, muted: false },
    ]);
  });

  it('only internet addresses count, and nothing inside a comment', () => {
    for (const text of [
      '<img src="data:image/png;base64,AAAA">',
      '<img src="javascript:alert(1)">',
      '<img src="/local/file.png">',
      '<video><source src="file:///c/clip.webm"></video>',
      `<!-- ${IMAGE} -->`,
    ]) {
      expect(chatPieces(text, on).filter((p) => p.kind !== 'note'), text).toEqual([]);
    }
  });

  it('the four ways a card hides a note, and what is not one', () => {
    for (const text of [NOTE, `[](#"a note")`, '[//]: # (a note)', '<!-- a note -->']) {
      expect(chatPieces(`Hi.\n${text}\nBye.`, on).map((p) => p.kind), text).toEqual(['note']);
    }
    for (const text of ['[a link](#top)', '[](https://x.example)', 'a [//]: # (b) inline']) {
      expect(chatPieces(text, on), text).toEqual([]);
    }
  });

  it('switched off, nothing is read; markdown off keeps the notes', () => {
    expect(chatPieces(`${VIDEO}\n${IMAGE}`, { markdown: true, media: false })).toEqual([]);
    expect(chatPieces(NOTE, { markdown: false, media: true })).toEqual([]);
  });
});

describe('a message', () => {
  let container: HTMLDivElement;
  let root: Root;

  beforeEach(() => {
    (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
    get.mockReset();
    post.mockReset();
    get.mockResolvedValue({});
    setChatMarkdown(true);
    setChatMedia(true);
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
  });

  afterEach(() => {
    act(() => root.unmount());
    container.remove();
  });

  async function render(el: JSX.Element) {
    await act(async () => {
      root.render(el);
    });
  }

  const bubble = () => container.querySelector('.bubble')!;
  const message = (text: string) => (
    <div className="bubble ai">
      <MessageContent text={text} />
    </div>
  );

  it('hides a note, and shows it as written with formatting off', async () => {
    await render(message(`${NOTE}\nShe *waves*.`));
    expect(bubble().textContent).toBe('She waves.');

    await act(async () => setChatMarkdown(false));
    expect(bubble().textContent).toContain("[](#'{{user}} and Iris");
  });

  // Runs before any test allows outside pictures: the grant lasts the session.
  it('asks before loading a picture or a video, and loads nothing until then', async () => {
    await render(message(`She waves.\n${VIDEO}\nThen she smiles.\n${IMAGE}`));
    expect(bubble().querySelector('video')).toBeNull();
    expect(bubble().querySelector('img')).toBeNull();
    const asks = [...bubble().querySelectorAll('.chat-image-consent button')].map((b) => b.textContent);
    expect(asks).toEqual(['Load external video?', 'Load external image?']);
    expect(bubble().textContent).toContain('She waves.');
    expect(bubble().textContent).toContain('Then she smiles.');
    expect(bubble().textContent).not.toContain('<video');
  });

  it('once allowed, plays the video as the card asked and shows the picture', async () => {
    await render(message(`She waves.\n${VIDEO}\n${IMAGE}`));
    await act(async () => {
      bubble().querySelector<HTMLButtonElement>('.chat-image-consent button')!.click();
    });

    const video = bubble().querySelector('video')!;
    expect(video.getAttribute('src')).toBe('https://someurl.com/video.webm');
    expect([video.autoplay, video.loop, video.muted, video.controls]).toEqual([true, true, true, false]);
    expect(video.style.maxWidth).toBe('600px');
    const img = bubble().querySelector('img')!;
    expect(img.getAttribute('src')).toBe('https://someurl.com/image.webp');
    expect(img.style.maxWidth).toBe('400px');
  });

  it('a video that cannot play shows its fallback picture', async () => {
    await render(message(VIDEO));
    await act(async () => {
      bubble().querySelector('video')!.dispatchEvent(new Event('error'));
    });
    expect(bubble().querySelector('video')).toBeNull();
    expect(bubble().querySelector('img')?.getAttribute('src')).toBe('https://someurl.com/image.webp');
  });

  it('the Voice & Media switch saves the choice and messages show the tags as written', async () => {
    let status: Record<string, unknown> = { ttsEnabled: false, chatMedia: true };
    get.mockImplementation(() => Promise.resolve(status));
    post.mockImplementation((_path: string, body: Record<string, unknown>) => {
      status = { ...status, ...body };
      return Promise.resolve(status);
    });
    await render(
      <div>
        <VoiceMediaSettings />
        {message(VIDEO)}
      </div>,
    );
    const box = container.querySelector<HTMLInputElement>('[data-testid="chat-media"]')!;
    expect(box.checked).toBe(true);
    expect(bubble().querySelector('video')).not.toBeNull();

    await act(async () => {
      box.click();
    });
    expect(post).toHaveBeenCalledTimes(1);
    expect(post).toHaveBeenCalledWith('/api/voice/settings', { chatMedia: false });
    expect(box.checked).toBe(false);
    expect(bubble().querySelector('video')).toBeNull();
    expect(bubble().textContent).toContain('<source src="https://someurl.com/video.webm"');
  });
});
