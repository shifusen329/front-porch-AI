// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// This file is part of Front Porch AI.
//
// Front Porch AI is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Front Porch AI is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with Front Porch AI. If not, see <https://www.gnu.org/licenses/>.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';

/// What each stage of the reply check is called, in the pop-up and in the
/// line it collapses to.
String replyCheckTitle(ReplyCheckPhase phase) => switch (phase.stage) {
  ReplyCheckStage.idle => '',
  ReplyCheckStage.checking => 'Checking the reply against the chat…',
  ReplyCheckStage.confirming => 'Taking a closer look at the reply…',
  ReplyCheckStage.rewriting =>
    'Rewriting the reply (try ${phase.attempt} of ${phase.of})…',
};

/// The reply check's pop-up, over the bottom of the chat while a finished
/// reply is checked or rewritten: which step it is on, what was found, and
/// the model's answer as it arrives. **Minimize** collapses it to one line
/// above the message box ([ReplyCheckStrip]); the choice is remembered.
///
/// A quick check usually ends within a second, so the pop-up waits a moment
/// before it shows: it should not flash over every reply.
class ReplyCheckPopup extends StatefulWidget {
  const ReplyCheckPopup({super.key});

  /// How long a first look runs before the pop-up shows.
  static const showAfter = Duration(milliseconds: 600);

  @override
  State<ReplyCheckPopup> createState() => _ReplyCheckPopupState();
}

class _ReplyCheckPopupState extends State<ReplyCheckPopup> {
  Timer? _wait;
  bool _due = false;

  @override
  void initState() {
    super.initState();
    replyCheckPhase.addListener(_onPhase);
    _onPhase();
  }

  @override
  void dispose() {
    replyCheckPhase.removeListener(_onPhase);
    _wait?.cancel();
    super.dispose();
  }

  void _onPhase() {
    final stage = replyCheckPhase.value.stage;
    if (stage == ReplyCheckStage.idle) {
      _wait?.cancel();
      _wait = null;
      _due = false;
    } else if (stage != ReplyCheckStage.checking) {
      // Past the first look: something was found, so it is worth showing.
      _wait?.cancel();
      _due = true;
    } else if (!_due && _wait == null) {
      _wait = Timer(ReplyCheckPopup.showAfter, () {
        if (mounted) setState(() => _due = true);
      });
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final storage = context.watch<StorageService>();
    final phase = replyCheckPhase.value;
    if (ReplyCheckSetting.collapsed ||
        phase.stage == ReplyCheckStage.idle ||
        !_due) {
      return const SizedBox.shrink();
    }
    final accent = AppColors.porchAmberOf(context);
    final secondary = AppColors.textSecondary(context);
    final rewriting = phase.stage == ReplyCheckStage.rewriting;

    Widget box(String heading, Widget child) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.sunkenSurfaceOf(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            heading,
            style: TextStyle(
              fontSize: 9,
              color: accent,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );

    // Under the title bar, not over the message box: the reply being checked
    // and the Stop button stay in reach, and nothing behind is dimmed.
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            constraints: BoxConstraints(
              maxWidth: 560,
              maxHeight: MediaQuery.sizeOf(context).height * 0.6,
            ),
            margin: const EdgeInsets.fromLTRB(12, 64, 12, 0),
            child: Material(
              key: const ValueKey('reply-check-popup'),
              elevation: 8,
              clipBehavior: Clip.antiAlias,
              color: AppColors.surfaceOf(context),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: accent.withValues(alpha: 0.35)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            replyCheckTitle(phase),
                            style: TextStyle(
                              color: AppColors.textPrimary(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('reply-check-minimize'),
                          tooltip: 'Minimize',
                          icon: Icon(
                            Icons.close_fullscreen,
                            size: 18,
                            color: AppColors.iconSecondary(context),
                          ),
                          onPressed: () => storage.updateReplyCheck(
                            () => ReplyCheckSetting.collapsed = true,
                          ),
                        ),
                      ],
                    ),
                    // Skip sits beside the first lines, never under the
                    // boxes: it stays in reach however long they grow.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              switch (phase.stage) {
                                ReplyCheckStage.confirming =>
                                  'The first look objected. A slower look '
                                      'decides whether the reply is '
                                      'rewritten.',
                                ReplyCheckStage.rewriting =>
                                  'The reply contradicted the chat, so it is '
                                      'being written again. The first reply '
                                      'stays one swipe back. Stop ends the '
                                      'rewrite.',
                                _ =>
                                  'Looking for anything in the reply that '
                                      'contradicts what the chat established.',
                              },
                              style: TextStyle(
                                fontSize: 12.5,
                                color: secondary,
                              ),
                            ),
                          ),
                        ),
                        if (!rewriting)
                          TextButton(
                            key: const ValueKey('reply-check-popup-skip'),
                            onPressed: skipReplyCheck,
                            child: const Text('Skip'),
                          ),
                      ],
                    ),
                    if (phase.finding.isNotEmpty)
                      box(
                        'WHAT IT FOUND',
                        Text(
                          phase.finding,
                          style: TextStyle(fontSize: 12.5, color: secondary),
                        ),
                      ),
                    if (!rewriting)
                      ValueListenableBuilder<String>(
                        valueListenable: replyCheckLive,
                        builder: (context, live, _) {
                          final shown = live
                              .replaceAll(RegExp(r'</?think>'), '')
                              .trim();
                          if (shown.isEmpty) return const SizedBox.shrink();
                          return box(
                            'THE MODEL\'S ANSWER',
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 140),
                              child: SingleChildScrollView(
                                reverse: true,
                                child: Text(
                                  shown,
                                  style: TextStyle(
                                    color: secondary,
                                    fontSize: 11.5,
                                    fontFamily: 'monospace',
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
