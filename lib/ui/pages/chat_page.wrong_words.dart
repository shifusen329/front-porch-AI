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
//
// ChatPage wrong-word check: the gate a send passes through when the setting
// is on, and the strip above the message box that shows what it found.

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/ui/pages/chat_page.input.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';

/// Looks for wrong words in a message. Null: the check could not be done.
typedef WrongWordFinder = Future<List<WrongWordFix>?> Function(String text);

/// Holds a send while the model looks for wrong words in it.
///
/// The message is never lost and never stuck behind the check: a check that
/// fails, times out or finds nothing sends the message, pressing send again
/// while it runs sends at once, and pressing send on a message whose fixes
/// are showing sends it as it is.
class WrongWordGate extends ChangeNotifier {
  WrongWordGate({required this.isMounted});

  /// The owning page's `mounted`: a check can outlive the page.
  final ValueGetter<bool> isMounted;

  List<WrongWordFix> _fixes = const [];

  /// The text [_fixes] were found in, and the text a send lets through
  /// without another check.
  String? _reviewed;
  bool _checking = false;
  bool _slow = false;
  int _run = 0;
  Timer? _slowTimer;
  VoidCallback? _sendNow;
  bool _disposed = false;

  /// The box the last send came from.
  TextEditingController? _box;

  /// Highlights, in the box itself, the words the fixes showing mean: a
  /// chip names a word, and the message may hold that word many times.
  void _mark(TextEditingController? box) {
    if (box is! StyledTextController) return;
    box.mark([
      for (final fix in fixesFor(box.text))
        TextRange(start: fix.start, end: fix.end),
    ]);
  }

  /// The fixes to show for the box's current [text]. Empty once it is edited.
  List<WrongWordFix> fixesFor(String text) =>
      text == _reviewed ? _fixes : const [];

  /// A check that has run long enough to be worth saying so.
  bool get showsChecking => _checking && _slow;

  /// Where the send button and Enter land.
  void send(
    ChatService chatService, {
    required TextEditingController controller,
    required PendingImageSlot pendingImage,
  }) {
    final llm = WrongWordSetting.enabled ? chatService.wrongWordCheckLlm : null;
    submit(
      check: llm == null ? null : (text) => findWrongWords(llm, text),
      controller: controller,
      busy: chatService.sendBusyReason != null,
      sendNow: () => sendComposerMessage(
        chatService,
        controller: controller,
        pendingImage: pendingImage,
      ),
    );
  }

  /// [send] with its inputs spelled out. [check] is null when the setting is
  /// off; [busy] when the chat would refuse the message anyway.
  void submit({
    required WrongWordFinder? check,
    required TextEditingController controller,
    required bool busy,
    required VoidCallback sendNow,
  }) {
    final text = controller.text;
    _sendNow = sendNow;
    _box = controller;
    if (check == null ||
        busy ||
        _checking ||
        text == _reviewed ||
        !wrongWordCheckApplies(text)) {
      _sendUnchecked();
      return;
    }
    final run = ++_run;
    _checking = true;
    _slow = false;
    _fixes = const [];
    _reviewed = null;
    _mark(controller);
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(milliseconds: 600), () {
      if (run != _run || !_checking) return;
      _slow = true;
      _notify();
    });
    _notify();
    Future<List<WrongWordFix>?>.sync(
      () => check(text),
    ).then((found) => found, onError: (Object _) => null).then((found) {
      // A newer press, or a send that already went out, owns the box now.
      if (run != _run || _disposed) return;
      _checking = false;
      _slow = false;
      _slowTimer?.cancel();
      if (!isMounted()) return;
      if (controller.text != text) {
        // Edited while the check ran: the answer is about other words.
        _notify();
        return;
      }
      if (found == null || found.isEmpty) {
        _notify();
        sendNow();
        return;
      }
      _fixes = found;
      _reviewed = text;
      _mark(controller);
      _notify();
    });
  }

  /// Sends the message whose fixes are showing, as it stands. A second tap
  /// finds nothing showing and does nothing.
  void sendReviewed(TextEditingController controller) {
    if (controller.text != _reviewed) return;
    _sendUnchecked();
  }

  /// Replaces every wrong word that is showing, then sends.
  void fixAllAndSend(TextEditingController controller) {
    if (controller.text != _reviewed) return;
    applyAll(controller);
    _sendUnchecked();
  }

  /// Replaces one wrong word in the box and keeps the other fixes in place.
  void applyFix(TextEditingController controller, WrongWordFix fix) {
    final text = controller.text;
    if (text != _reviewed ||
        fix.end > text.length ||
        text.substring(fix.start, fix.end) != fix.wrong) {
      return;
    }
    final next = text.replaceRange(fix.start, fix.end, fix.right);
    final by = fix.right.length - fix.wrong.length;
    _fixes = [
      for (final f in _fixes)
        if (!identical(f, fix)) f.start > fix.start ? f.shifted(by) : f,
    ];
    // Before the box changes: its listeners compare the text with this.
    _reviewed = next;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: fix.start + fix.right.length),
    );
    _mark(controller);
    _notify();
  }

  /// Replaces every wrong word that is showing.
  void applyAll(TextEditingController controller) {
    final text = controller.text;
    if (text != _reviewed) return;
    final next = applyWrongWordFixes(text, _fixes);
    _fixes = const [];
    _reviewed = next;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _mark(controller);
    _notify();
  }

  void _sendUnchecked() {
    // Retires a check still in flight, so its answer cannot send twice.
    _run++;
    _checking = false;
    _slow = false;
    _slowTimer?.cancel();
    _fixes = const [];
    _reviewed = null;
    _mark(_box);
    _notify();
    _sendNow?.call();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _slowTimer?.cancel();
    super.dispose();
  }
}

/// What the check found, above the message box: one chip per wrong word, and
/// the two ways on.
class WrongWordStrip extends StatelessWidget {
  const WrongWordStrip({
    super.key,
    required this.gate,
    required this.controller,
  });

  final WrongWordGate gate;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([gate, controller]),
      builder: (context, _) {
        final fixes = gate.fixesFor(controller.text);
        if (fixes.isEmpty) {
          return gate.showsChecking
              ? const _CheckingLine()
              : const SizedBox.shrink();
        }
        final warn = StatusColors.warningOf(context);
        return Container(
          key: const ValueKey('wrong-word-strip'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          color: StatusColors.warningPanelOf(context),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                fixes.length == 1 ? 'Wrong word?' : 'Wrong words?',
                style: TextStyle(
                  color: warn,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final fix in fixes)
                ActionChip(
                  key: ValueKey('wrong-word-fix-${fix.start}'),
                  tooltip: 'Replace "${fix.wrong}" with "${fix.right}"',
                  label: Text('${fix.wrong} → ${fix.right}'),
                  onPressed: () => gate.applyFix(controller, fix),
                ),
              TextButton(
                key: const ValueKey('wrong-word-fix-send'),
                onPressed: () => gate.fixAllAndSend(controller),
                child: const Text('Fix and send'),
              ),
              TextButton(
                key: const ValueKey('wrong-word-send-as-is'),
                onPressed: () => gate.sendReviewed(controller),
                child: const Text('Send as is'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CheckingLine extends StatelessWidget {
  const _CheckingLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
              'Checking for wrong words. Press send again to skip.',
              style: TextStyle(
                color: AppColors.textSecondary(context),
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
