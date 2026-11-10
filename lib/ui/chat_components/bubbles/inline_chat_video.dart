// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;

import 'package:front_porch_ai/ui/theme/theme.dart';
import 'external_image_widget.dart';

/// A message's `<video>` (ChatVideoPiece), played with media_kit. It asks
/// before loading from the internet the way [ExternalImageWidget] does, and
/// shows the tag's fallback picture when the video cannot play.
class InlineChatVideo extends StatefulWidget {
  const InlineChatVideo({
    super.key,
    required this.url,
    this.fallbackImage,
    this.autoplay = false,
    this.loop = false,
    this.muted = false,
    required this.allowed,
    required this.onRequestPermission,
  });

  final String url;
  final String? fallbackImage;
  final bool autoplay;
  final bool loop;
  final bool muted;
  final bool? allowed;
  final Future<bool> Function()? onRequestPermission;

  @override
  State<InlineChatVideo> createState() => _InlineChatVideoState();
}

class _InlineChatVideoState extends State<InlineChatVideo> {
  static bool _mediaKitReady = false;

  mk.Player? _player;
  mkv.VideoController? _controller;
  double _aspect = 16 / 9;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.allowed == null && widget.onRequestPermission != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.onRequestPermission!.call(),
      );
    } else if (widget.allowed == true) {
      _open();
    }
  }

  @override
  void didUpdateWidget(covariant InlineChatVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.allowed == true && _player == null && !_failed) _open();
  }

  void _open() {
    try {
      if (!_mediaKitReady) {
        mk.MediaKit.ensureInitialized();
        _mediaKitReady = true;
      }
      final player = _player = mk.Player();
      _controller = mkv.VideoController(player);
      player.stream.error.listen((e) {
        debugPrint('[InlineVideo] ${widget.url}: $e');
        if (mounted) setState(() => _failed = true);
      });
      player.stream.videoParams.listen((p) {
        final aspect = p.aspect;
        if (aspect != null && aspect > 0 && mounted) {
          setState(() => _aspect = aspect);
        }
      });
      if (widget.muted) player.setVolume(0);
      if (widget.loop) player.setPlaylistMode(mk.PlaylistMode.single);
      player.open(mk.Media(widget.url), play: widget.autoplay);
    } catch (e) {
      debugPrint('[InlineVideo] could not start the player: $e');
      _failed = true;
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.allowed == false) return _note(context, 'Video blocked');
    if (widget.allowed != true) {
      return _note(context, 'External video detected...');
    }
    final fallback = widget.fallbackImage;
    if (_failed) {
      return fallback != null
          ? ExternalImageWidget(
              url: fallback,
              altText: '',
              allowed: true,
              onRequestPermission: null,
            )
          : _note(context, 'The video could not play');
    }
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: AspectRatio(
          aspectRatio: _aspect,
          child: mkv.Video(
            controller: controller,
            controls: widget.autoplay
                ? mkv.NoVideoControls
                : mkv.AdaptiveVideoControls,
          ),
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.videocam_off_outlined,
          size: 14,
          color: AppColors.textTertiary(context),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              color: AppColors.textTertiary(context),
              fontSize: 11,
            ),
          ),
        ),
      ],
    ),
  );
}
