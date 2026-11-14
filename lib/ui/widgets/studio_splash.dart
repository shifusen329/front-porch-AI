// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:front_porch_ai/ui/theme/theme.dart';

/// The GoFig Studios card over the app as it starts: [hold], then a [fade].
/// The app starts up underneath and pointers pass through, so the card never
/// holds anything up. Off under `flutter test` unless [enabled] says so, so
/// tests and golden images see the app itself.
class StudioSplash extends StatefulWidget {
  const StudioSplash({super.key, required this.child, this.enabled});

  final Widget child;

  /// Null: on, except under `flutter test`.
  final bool? enabled;

  static const hold = Duration(milliseconds: 1500);
  static const fade = Duration(milliseconds: 400);
  static const portraitImage = 'assets/splash/gofig_studios_portrait.jpg';
  static const landscapeImage = 'assets/splash/gofig_studios_landscape.jpg';

  @override
  State<StudioSplash> createState() => _StudioSplashState();
}

class _StudioSplashState extends State<StudioSplash> {
  late bool _showing =
      widget.enabled ?? !Platform.environment.containsKey('FLUTTER_TEST');
  bool _fading = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (_showing) {
      _timer = Timer(StudioSplash.hold, () {
        if (mounted) setState(() => _fading = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showing) return widget.child;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        widget.child,
        IgnorePointer(
          child: ExcludeSemantics(
            child: AnimatedOpacity(
              opacity: _fading ? 0 : 1,
              duration: StudioSplash.fade,
              onEnd: () {
                if (mounted && _fading) setState(() => _showing = false);
              },
              child: LayoutBuilder(
                builder: (context, box) {
                  // Each picture on its own edge colour, never cropped.
                  final portrait = box.maxHeight > box.maxWidth;
                  return ColoredBox(
                    color: portrait
                        ? SplashColors.portrait
                        : SplashColors.landscape,
                    child: Image.asset(
                      portrait
                          ? StudioSplash.portraitImage
                          : StudioSplash.landscapeImage,
                      fit: BoxFit.contain,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
