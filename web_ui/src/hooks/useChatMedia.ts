// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Settings → Voice & Media → Images and videos in messages, shared by every
// message on screen. Read from /api/voice/status when the first message
// mounts (so a change made on the desktop shows on the next chat), and set
// at once by the Voice & Media switch.

import { useEffect, useSyncExternalStore } from 'react';
import { api } from '../api/client';

let on = true;
const listeners = new Set<() => void>();

export function setChatMedia(next: boolean): void {
  if (next === on) return;
  on = next;
  listeners.forEach((l) => l());
}

function subscribe(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

function load(): void {
  api
    .get<{ chatMedia?: boolean }>('/api/voice/status')
    .then((r) => {
      if (typeof r?.chatMedia === 'boolean') setChatMedia(r.chatMedia);
    })
    .catch(() => {
      /* keep the last known value */
    });
}

const snapshot = () => on;
let mounted = 0;

export function useChatMedia(): boolean {
  useEffect(() => {
    if (mounted++ === 0) load();
    return () => {
      mounted--;
    };
  }, []);
  return useSyncExternalStore(subscribe, snapshot, snapshot);
}
