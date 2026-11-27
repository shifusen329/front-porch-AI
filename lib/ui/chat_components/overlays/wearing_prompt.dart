// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/chat/chat.dart' show WearingQuestion;
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/theme/app_colors.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';

/// Splits what the user typed into garments: commas and new lines part
/// them, and brackets hold a condition ("boots (muddy)").
List<String> wearingItems(String typed) => [
  for (final part in typed.split(RegExp(r'[,\n]')))
    if (part.trim().isNotEmpty) part.trim(),
];

/// Asks what [characterName] is wearing. The garments typed, or an empty
/// list when the user skips or closes it.
Future<List<String>> showWearingDialog(
  BuildContext context, {
  required String characterName,
}) async =>
    await showWarmDialogOf<List<String>>(
      context,
      builder: (_) => _WearingDialog(characterName: characterName),
    ) ??
    const [];

class _WearingDialog extends StatefulWidget {
  const _WearingDialog({required this.characterName});

  final String characterName;

  @override
  State<_WearingDialog> createState() => _WearingDialogState();
}

class _WearingDialogState extends State<_WearingDialog> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _save() {
    final items = wearingItems(_typed.text);
    if (items.isNotEmpty) Navigator.of(context).pop(items);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.characterName;
    return WarmDialog(
      title: 'What is $name wearing?',
      icon: Icons.checkroom,
      accent: AppColors.porchAmberOf(context),
      width: 420,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Neither the opening message nor $name\'s card says. List what '
            'they have on, with commas between, so replies keep to it. You '
            'can change it later under Pockets & Wardrobe in the side panel.',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary(context),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('wearing-field'),
            controller: _typed,
            autofocus: true,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: const InputDecoration(
              hintText: 'white blouse, jeans, boots (muddy)',
              isDense: true,
            ),
          ),
        ],
      ),
      actions: [
        warmDialogCancel(context, label: 'Skip'),
        warmDialogConfirm(
          context,
          key: const ValueKey('wearing-save'),
          label: 'Save',
          onPressed: wearingItems(_typed.text).isEmpty ? null : _save,
        ),
      ],
    );
  }
}

/// Opens [showWearingDialog] when a new chat finds nothing that says what a
/// character is wearing, one character at a time. Draws nothing itself.
class WearingPrompt extends StatefulWidget {
  const WearingPrompt({super.key, required this.chatService});

  final ChatService chatService;

  @override
  State<WearingPrompt> createState() => _WearingPromptState();
}

class _WearingPromptState extends State<WearingPrompt> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    widget.chatService.addListener(_ask);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  @override
  void didUpdateWidget(WearingPrompt old) {
    super.didUpdateWidget(old);
    if (!identical(old.chatService, widget.chatService)) {
      old.chatService.removeListener(_ask);
      widget.chatService.addListener(_ask);
    }
  }

  @override
  void dispose() {
    widget.chatService.removeListener(_ask);
    super.dispose();
  }

  Future<void> _ask() async {
    if (_asking || !mounted) return;
    final chat = widget.chatService;
    final WearingQuestion? asked = chat.wearingQuestion;
    if (asked == null) return;
    _asking = true;
    try {
      final worn = await showWearingDialog(context, characterName: asked.name);
      await chat.answerWearing(asked, worn);
    } finally {
      _asking = false;
    }
    // The next character, in a group where several have nothing listed.
    if (mounted) await _ask();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
