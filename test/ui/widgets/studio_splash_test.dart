// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The GoFig Studios splash over the app as it starts (lib/main.dart's
// MaterialApp builder): the picture that fits the screen's shape, clicks
// reaching the app while it shows, gone after its time, and off under
// `flutter test` unless asked for.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:front_porch_ai/ui/widgets/studio_splash.dart';

Finder _picture(String asset) => find.byWidgetPredicate(
  (w) =>
      w is Image &&
      w.image is AssetImage &&
      (w.image as AssetImage).assetName == asset,
);

void main() {
  late int taps;

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    bool? enabled = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    taps = 0;
    await tester.pumpWidget(
      StudioSplash(
        enabled: enabled,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => taps++,
                child: const Text('Chat'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'a tall screen gets the portrait picture, a wide one the wide picture',
    (tester) async {
      await pump(tester, const Size(1080, 1920));
      expect(_picture(StudioSplash.portraitImage), findsOneWidget);
      expect(_picture(StudioSplash.landscapeImage), findsNothing);

      await pump(tester, const Size(1600, 900));
      expect(_picture(StudioSplash.landscapeImage), findsOneWidget);
      expect(_picture(StudioSplash.portraitImage), findsNothing);
    },
  );

  testWidgets(
    'clicks reach the app while it shows, and it is gone after its time',
    (tester) async {
      await pump(tester, const Size(1600, 900));
      await tester.tap(find.text('Chat'));
      expect(taps, 1, reason: 'the splash must not hold the app up');

      await tester.pump(StudioSplash.hold - const Duration(milliseconds: 100));
      expect(_picture(StudioSplash.landscapeImage), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      // The fade starts on the next frame; settle runs it to the end.
      await tester.pumpAndSettle();
      expect(_picture(StudioSplash.landscapeImage), findsNothing);
      expect(find.text('Chat'), findsOneWidget);
    },
  );

  testWidgets('off under flutter test unless asked for', (tester) async {
    await pump(tester, const Size(1600, 900), enabled: null);
    expect(_picture(StudioSplash.landscapeImage), findsNothing);
    expect(find.text('Chat'), findsOneWidget);
  });

  testWidgets('closing the app during the splash leaves no timer behind', (
    tester,
  ) async {
    await pump(tester, const Size(1600, 900));
    await tester.pumpWidget(const SizedBox());
    // A pending timer would fail this test when it ends.
  });
}
