// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// Images and videos in messages: a message's <img> and <video> tags, as
// SillyTavern cards write them, show as a picture and a video (Settings →
// Voice & Media). The phone web app's twin is web_ui/src/components/
// chatMedia.test.tsx; the setting over the relay is in
// test/services/web/voice_facade_test.dart. Playing a video needs the
// native player, so these stop where the app asks before loading.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/tts_playback/tts_text.dart'
    show sanitizeTtsText;
import 'package:front_porch_ai/ui/chat_components/chat_components.dart';
import 'package:front_porch_ai/ui/settings/widgets/widgets.dart'
    show ChatMediaSection;
import 'package:front_porch_ai/utils/utils.dart'
    show ChatImagePiece, ChatVideoPiece, chatPieces;

import '../../golden/support/creator_test_support.dart'
    show setupPathProviderMock;

const _video =
    '<video autoplay loop muted playsinline '
    'style="width:100%;max-width:600px;height:auto;">\n'
    '<source src="https://someurl.com/video.webm" type="video/webm">\n'
    '<img src="https://someurl.com/image.webp" width="600">\n'
    '</video>';
const _image = '<img src="https://someurl.com/image.webp" width="400">';

void main() {
  setupPathProviderMock();

  group('reading the tags', () {
    test('a video takes its source, its fallback picture and its switches', () {
      final video =
          chatPieces(_video, markdown: true, media: true).single
              as ChatVideoPiece;
      expect(video.url, 'https://someurl.com/video.webm');
      expect(video.fallbackImage, 'https://someurl.com/image.webp');
      expect(video.maxWidth, 600);
      expect([video.autoplay, video.loop, video.muted], [true, true, true]);
      expect(video.start, 0);
      expect(video.end, _video.length);
    });

    test('a picture takes its source and width', () {
      final image =
          chatPieces(_image, markdown: true, media: true).single
              as ChatImagePiece;
      expect(image.url, 'https://someurl.com/image.webp');
      expect(image.maxWidth, 400);
    });

    test('a video with its own src and no switches', () {
      final video =
          chatPieces(
                "<video src='https://x.example/a.mp4' controls></video>",
                markdown: true,
                media: true,
              ).single
              as ChatVideoPiece;
      expect(video.url, 'https://x.example/a.mp4');
      expect(video.fallbackImage, isNull);
      expect([video.autoplay, video.loop, video.muted], [false, false, false]);
    });

    test('only internet addresses count, and nothing inside a comment', () {
      for (final text in [
        '<img src="data:image/png;base64,AAAA">',
        '<img src="javascript:alert(1)">',
        '<img src="/local/file.png">',
        '<video><source src="file:///c/clip.webm"></video>',
        '<!-- $_image -->',
      ]) {
        expect(
          chatPieces(
            text,
            markdown: true,
            media: true,
          ).whereType<ChatImagePiece>(),
          isEmpty,
          reason: text,
        );
        expect(
          chatPieces(
            text,
            markdown: true,
            media: true,
          ).whereType<ChatVideoPiece>(),
          isEmpty,
          reason: text,
        );
      }
    });

    test('switched off, the tags are not read', () {
      expect(
        chatPieces('$_video\n$_image', markdown: true, media: false),
        isEmpty,
      );
    });

    test('speech reads the words around them, not the tags', () {
      expect(
        sanitizeTtsText(
          'She waves.\n$_video\nThen she smiles. $_image',
          replaceCurlyQuotes: false,
          ignoreAsterisks: false,
          narrateQuotedOnly: false,
        ),
        'She waves. Then she smiles.',
      );
    });
  });

  group('in a chat bubble', () {
    late StorageService storage;

    Future<void> pump(WidgetTester tester, String text, {bool? allowed}) async {
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        storage = StorageService();
        await storage.initialized;
      });
      await tester.pumpWidget(
        ChangeNotifierProvider<StorageService>.value(
          value: storage,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StyledChatMessage(
                  text: text,
                  isUser: false,
                  externalImagesAllowed: allowed,
                ),
              ),
            ),
          ),
        ),
      );
    }

    String shown(WidgetTester tester) => tester
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .join(' | ');

    testWidgets('a video and a picture show in place of their tags', (
      tester,
    ) async {
      await pump(tester, 'She waves.\n$_video\nThen she smiles.\n$_image');

      final video = tester.widget<InlineChatVideo>(
        find.byType(InlineChatVideo),
      );
      expect(video.url, 'https://someurl.com/video.webm');
      expect(video.fallbackImage, 'https://someurl.com/image.webp');
      expect([video.autoplay, video.loop, video.muted], [true, true, true]);
      expect(find.text('External video detected...'), findsOneWidget);

      final image = tester.widget<ExternalImageWidget>(
        find.byType(ExternalImageWidget),
      );
      expect(image.url, 'https://someurl.com/image.webp');
      final widths = [
        for (final w in [InlineChatVideo, ExternalImageWidget])
          tester
              .widget<ConstrainedBox>(
                find
                    .ancestor(
                      of: find.byType(w),
                      matching: find.byType(ConstrainedBox),
                    )
                    .first,
              )
              .constraints
              .maxWidth,
      ];
      expect(widths, [600, 400], reason: 'the widths the tags ask for');

      expect(shown(tester), contains('She waves.'));
      expect(shown(tester), contains('Then she smiles.'));
      expect(shown(tester), isNot(contains('<video')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a blocked video says so and loads nothing', (tester) async {
      await pump(tester, _video, allowed: false);
      expect(find.text('Video blocked'), findsOneWidget);
    });

    testWidgets('switched off, the tags show as written', (tester) async {
      await pump(tester, 'She waves.\n$_video');
      await tester.runAsync(
        () => storage.expressionSettings.setChatMedia(false),
      );
      await tester.pump();
      expect(find.byType(InlineChatVideo), findsNothing);
      expect(shown(tester), contains('<source src="https://someurl.com/'));
    });
  });

  testWidgets('the Voice & Media switch saves the choice', (tester) async {
    late StorageService storage;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      storage = StorageService();
      await storage.initialized;
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<StorageService>.value(
        value: storage,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ChatMediaSection()),
          ),
        ),
      ),
    );
    expect(storage.expressionSettings.chatMedia, isTrue);
    expect(find.text('Show images and videos in messages'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(storage.expressionSettings.chatMedia, isFalse);
    expect(find.text('Shown as written'), findsOneWidget);
    final prefs = await tester.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getBool('chat_media'), isFalse);
  });
}
