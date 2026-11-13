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

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';

import 'reply_check_popup.dart';

/// The reply check's pop-up, collapsed: one line above the message box while
/// a finished reply is checked against the chat or rewritten. Nothing while
/// idle, and nothing while the pop-up is expanded ([ReplyCheckPopup]).
///
/// Skip accepts the reply as it is. A rewrite is an ordinary reply being
/// written, so Stop ends it and no Skip is offered.
class ReplyCheckStrip extends StatelessWidget {
  const ReplyCheckStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final storage = context.watch<StorageService>();
    if (!ReplyCheckSetting.collapsed) return const SizedBox.shrink();
    return ValueListenableBuilder<ReplyCheckPhase>(
      valueListenable: replyCheckPhase,
      builder: (context, phase, _) {
        if (phase.stage == ReplyCheckStage.idle) {
          return const SizedBox.shrink();
        }
        return Container(
          key: const ValueKey('reply-check-strip'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          color: AppColors.surfaceContainerOf(context),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.porchAmberOf(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  replyCheckTitle(phase),
                  style: TextStyle(
                    color: AppColors.textSecondary(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('reply-check-expand'),
                tooltip: 'Show details',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.open_in_full,
                  size: 16,
                  color: AppColors.iconSecondary(context),
                ),
                onPressed: () => storage.updateReplyCheck(
                  () => ReplyCheckSetting.collapsed = false,
                ),
              ),
              if (phase.stage != ReplyCheckStage.rewriting)
                TextButton(
                  key: const ValueKey('reply-check-skip'),
                  onPressed: skipReplyCheck,
                  child: const Text('Skip'),
                ),
            ],
          ),
        );
      },
    );
  }
}
