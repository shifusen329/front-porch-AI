// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/painting.dart';

/// The GoFig Studios splash (StudioSplash): the edge colour of each picture,
/// so the bands around a picture fitted to the screen don't show. Brand
/// artwork, the same under every theme.
abstract final class SplashColors {
  /// assets/splash/gofig_studios_portrait.jpg
  static const portrait = Color(0xFF000000);

  /// assets/splash/gofig_studios_landscape.jpg
  static const landscape = Color(0xFF020202);
}
