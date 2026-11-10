// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/settings/widgets/section_header.dart';

/// Settings → Voice & Media → Images and videos in messages: a message's
/// `<img>` and `<video>` tags, as SillyTavern cards write them, show as a
/// picture and a video instead of as typed.
class ChatMediaSection extends StatelessWidget {
  const ChatMediaSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<StorageService>(
      builder: (context, storage, _) {
        final on = storage.expressionSettings.chatMedia;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Images and Videos in Messages'),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardOf(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    on ? Icons.movie_outlined : Icons.code,
                    color: on
                        ? AppColors.porchAmberOf(context)
                        : AppColors.textTertiary(context),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Show images and videos in messages',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          on
                              ? 'A message\'s <img> and <video> tags show as '
                                    'a picture and a video. One from an '
                                    'outside server asks first.'
                              : 'Shown as written',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: on,
                    onChanged: storage.expressionSettings.setChatMedia,
                    activeTrackColor: AppColors.porchAmberOf(context),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
