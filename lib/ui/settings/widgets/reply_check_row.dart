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

import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';

/// Settings, General: the reply check. A switch, and under it while it is
/// on: how many times a reply may be rewritten, how it is judged, and which
/// model does the judging.
class ReplyCheckRow extends StatefulWidget {
  const ReplyCheckRow({super.key});

  @override
  State<ReplyCheckRow> createState() => _ReplyCheckRowState();
}

class _ReplyCheckRowState extends State<ReplyCheckRow> {
  late final _url = TextEditingController(text: ReplyCheckSetting.ownUrl);
  late final _model = TextEditingController(text: ReplyCheckSetting.ownModel);

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    super.dispose();
  }

  static String _approachLabel(ReplyCheckApproach a) => switch (a) {
    ReplyCheckApproach.twoStep => 'Quick check, then a second quick check',
    ReplyCheckApproach.thinking =>
      'Quick check, then a closer look with thinking',
    ReplyCheckApproach.quick => 'Quick check only',
    ReplyCheckApproach.careful => 'A closer look at every reply',
  };

  static String _approachNote(ReplyCheckApproach a) => switch (a) {
    ReplyCheckApproach.twoStep =>
      'About a second on each reply, and a moment more when the first '
          'check objects. A reply is only rewritten when both object. No '
          'thinking, so it works on any model.',
    ReplyCheckApproach.thinking =>
      'About a second on each reply. When the first check objects, a '
          'slower look with the model\'s thinking on decides. It catches '
          'more and takes several seconds; a model that thinks at length '
          'may never answer.',
    ReplyCheckApproach.quick =>
      'About a second on each reply. Catches the most, and now and then '
          'rewrites a reply that was fine.',
    ReplyCheckApproach.careful =>
      'Several seconds on every reply. The fewest needless rewrites.',
  };

  static String _serverLabel(ReplyCheckServer s) => switch (s) {
    ReplyCheckServer.chatModel => 'The chat model',
    ReplyCheckServer.helperModel => 'The helper model',
    ReplyCheckServer.own => 'A server of its own',
  };

  static String _serverNote(ReplyCheckServer s) => switch (s) {
    ReplyCheckServer.chatModel =>
      'Fastest: its server has just read the chat. Skipped on the '
          'built-in local engine.',
    ReplyCheckServer.helperModel =>
      'The model set under Backend. It reads the whole chat for each '
          'check, so long chats take longer.',
    ReplyCheckServer.own =>
      'Any OpenAI-compatible server. It reads the whole chat for each '
          'check, so long chats take longer.',
  };

  @override
  Widget build(BuildContext context) {
    final storage = context.watch<StorageService>();
    final note = TextStyle(
      fontSize: 12.5,
      color: AppColors.textSecondary(context),
    );
    final label = TextStyle(color: AppColors.textPrimary(context));

    Widget picker<T>({
      required String title,
      required Key key,
      required T value,
      required List<T> values,
      required String Function(T) name,
      required String hint,
      required void Function(T) pick,
    }) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: label),
          DropdownButton<T>(
            key: key,
            isExpanded: true,
            value: value,
            items: [
              for (final v in values)
                DropdownMenuItem(
                  value: v,
                  child: Text(name(v), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) storage.updateReplyCheck(() => pick(v));
            },
          ),
          Text(hint, style: note),
        ],
      ),
    );

    Widget field({
      required Key key,
      required TextEditingController controller,
      required String title,
      required String hint,
      required void Function(String) save,
    }) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        key: key,
        controller: controller,
        autocorrect: false,
        style: label,
        decoration: InputDecoration(
          labelText: title,
          hintText: hint,
          isDense: true,
        ),
        onChanged: (v) => storage.updateReplyCheck(() => save(v.trim())),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const ValueKey('reply-check'),
          contentPadding: EdgeInsets.zero,
          title: Text('Check replies against the chat', style: label),
          subtitle: Text(
            'After a reply is written, a model checks whether it contradicts '
            'what the chat has established. If it does, the reply is '
            'written again with the reason, and the first one stays one '
            'swipe back.',
            style: note,
          ),
          value: ReplyCheckSetting.enabled,
          onChanged: (v) =>
              storage.updateReplyCheck(() => ReplyCheckSetting.enabled = v),
        ),
        if (ReplyCheckSetting.enabled)
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rewrite attempts: ${ReplyCheckSetting.rewrites}',
                  style: label,
                ),
                Slider(
                  key: const ValueKey('reply-check-rewrites'),
                  min: 1,
                  max: ReplyCheckSetting.mostRewrites.toDouble(),
                  divisions: ReplyCheckSetting.mostRewrites - 1,
                  value: ReplyCheckSetting.rewrites.toDouble(),
                  label: '${ReplyCheckSetting.rewrites}',
                  onChanged: (v) => storage.updateReplyCheck(
                    () => ReplyCheckSetting.rewrites = v.round(),
                  ),
                ),
                Text(
                  'After the last attempt the reply is shown as it is, '
                  'marked if the check still objects.',
                  style: note,
                ),
                picker<ReplyCheckApproach>(
                  title: 'How it checks',
                  key: const ValueKey('reply-check-approach'),
                  value: ReplyCheckSetting.approach,
                  values: ReplyCheckApproach.values,
                  name: _approachLabel,
                  hint: _approachNote(ReplyCheckSetting.approach),
                  pick: (v) => ReplyCheckSetting.approach = v,
                ),
                picker<ReplyCheckServer>(
                  title: 'Checked by',
                  key: const ValueKey('reply-check-server'),
                  value: ReplyCheckSetting.server,
                  values: ReplyCheckServer.values,
                  name: _serverLabel,
                  hint: _serverNote(ReplyCheckSetting.server),
                  pick: (v) => ReplyCheckSetting.server = v,
                ),
                if (ReplyCheckSetting.server == ReplyCheckServer.own) ...[
                  field(
                    key: const ValueKey('reply-check-own-url'),
                    controller: _url,
                    title: 'Server address',
                    hint: 'http://192.168.0.10:8000/v1',
                    save: (v) => ReplyCheckSetting.ownUrl = v,
                  ),
                  field(
                    key: const ValueKey('reply-check-own-model'),
                    controller: _model,
                    title: 'Model name',
                    hint: 'as the server lists it',
                    save: (v) => ReplyCheckSetting.ownModel = v,
                  ),
                  if (!ReplyCheckSetting.ownIsSet)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Until both are filled in, replies are not checked.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: StatusColors.warningOf(context),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
