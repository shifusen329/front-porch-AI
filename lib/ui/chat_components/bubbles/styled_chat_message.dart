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
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:front_porch_ai/models/models.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/services/storage/settings/user_bubble_dialogue.dart';
import 'package:front_porch_ai/ui/chat_components/chat_find_controller.dart';
import 'package:front_porch_ai/ui/theme/theme.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';
import 'package:front_porch_ai/utils/utils.dart'
    show chatRuleLabel, chatRuleLine;
import 'external_image_widget.dart';
import 'selectable_bubble_body.dart';

/// Applies a font family to a base TextStyle dynamically.
/// Uses Google Fonts for web-hosted fonts, otherwise applies system fonts directly.
TextStyle _applyGoogleFont(String? fontFamily, TextStyle baseStyle) {
  if (fontFamily == null || fontFamily.isEmpty) return baseStyle;

  switch (fontFamily) {
    case 'Roboto':
      return GoogleFonts.roboto(textStyle: baseStyle);
    case 'Open Sans':
      return GoogleFonts.openSans(textStyle: baseStyle);
    case 'Lato':
      return GoogleFonts.lato(textStyle: baseStyle);
    case 'Source Sans 3':
      return GoogleFonts.sourceSans3(textStyle: baseStyle);
    case 'Nunito':
      return GoogleFonts.nunito(textStyle: baseStyle);
    case 'Poppins':
      return GoogleFonts.poppins(textStyle: baseStyle);
    case 'Montserrat':
      return GoogleFonts.montserrat(textStyle: baseStyle);
    case 'Raleway':
      return GoogleFonts.raleway(textStyle: baseStyle);
    case 'Work Sans':
      return GoogleFonts.workSans(textStyle: baseStyle);
    case 'DM Sans':
      return GoogleFonts.dmSans(textStyle: baseStyle);
    case 'Quicksand':
      return GoogleFonts.quicksand(textStyle: baseStyle);
    case 'Rubik':
      return GoogleFonts.rubik(textStyle: baseStyle);
    case 'Karla':
      return GoogleFonts.karla(textStyle: baseStyle);
    case 'Merriweather':
      return GoogleFonts.merriweather(textStyle: baseStyle);
    case 'Playfair Display':
      return GoogleFonts.playfairDisplay(textStyle: baseStyle);
    case 'Roboto Mono':
      return GoogleFonts.robotoMono(textStyle: baseStyle);
    case 'Fira Code':
      return GoogleFonts.firaCode(textStyle: baseStyle);
    case 'Source Code Pro':
      return GoogleFonts.sourceCodePro(textStyle: baseStyle);
    // System fonts — apply as named fontFamily directly
    case 'serif':
      return baseStyle.copyWith(fontFamily: 'Times New Roman');
    case 'sans-serif':
      return baseStyle.copyWith(fontFamily: 'Arial');
    case 'monospace':
      return baseStyle.copyWith(fontFamily: 'Courier New');
    default:
      return baseStyle.copyWith(fontFamily: fontFamily);
  }
}

final _markdownImageRegex = RegExp(r'!\[([^\]]*)\]\((https?://[^)]+)\)');

/// Styled chat message with quote/action coloring and external image support.
///
/// Stateful purely for PARSE CACHING: during streaming the whole visible
/// message list rebuilds many times a second, and re-running the markdown
/// scan + dialogue/action tokenizer + Google-Fonts style resolution for
/// every unchanged message was the dominant UI-thread cost. Parse results
/// are cached keyed on the source text (identical() fast path — unchanged
/// messages keep the same string object; only the streaming bubble re-parses)
/// and the three resolved styles are cached on their inputs. Widgets are
/// still constructed fresh each build (cheap), so callbacks never go stale.
class StyledChatMessage extends StatefulWidget {
  final String text;
  final bool isUser;
  final bool? externalImagesAllowed;
  final Future<bool> Function()? onRequestImagePermission;
  final CharacterCard? character;
  final ChatThemePreset? themePreset;
  final ChatThemeOverrides? themeOverrides;

  /// ⌘F highlight state for THIS message (null = no find or no hits).
  /// Its ranges are offsets into [text]; every leaf passes its own offset.
  final FindLeafState? find;

  /// The text sits on a faint wash over the page, not on a chat-theme
  /// bubble (Director notes). Light mode then takes the page's inks, since
  /// a chat theme's AI text can be white. Dark mode keeps the chat theme's.
  final bool onPage;

  /// The message's `time_passed` chip, for what a `---` line says under it.
  final String? timePassed;

  const StyledChatMessage({
    super.key,
    required this.text,
    required this.isUser,
    this.externalImagesAllowed,
    this.onRequestImagePermission,
    this.character,
    this.themePreset,
    this.themeOverrides,
    this.find,
    this.onPage = false,
    this.timePassed,
  });

  @override
  State<StyledChatMessage> createState() => _StyledChatMessageState();
}

class _StyledChatMessageState extends State<StyledChatMessage> {
  // Text-derived caches (invalidated when the source string changes).
  String? _parseSource;
  List<RegExpMatch>? _imageMatches;
  final Map<
    String,
    List<({int start, int end, String matchText, StyledTokenType type})>
  >
  _tokenCache = {};
  final Map<String, List<ChatMarkdownRun>> _runCache = {};
  final Map<String, List<RegExpMatch>> _ruleCache = {};
  int _ruleCount = 0;

  /// Settings → Appearance → Show markdown formatting, as of this build.
  bool _markdown = true;

  // Style caches (invalidated when any styling input changes).
  (String?, Color, Color, Color)? _styleKey;
  TextStyle? _plainStyle;
  TextStyle? _dialogueStyle;
  TextStyle? _actionStyle;
  TextStyle? _rootStyle;
  final Map<(StyledTokenType?, bool, bool, bool, bool), TextStyle?> _runStyles =
      {};

  List<({int start, int end, String matchText, StyledTokenType type})>
  _tokensFor(String segment) =>
      _tokenCache.putIfAbsent(segment, () => tokenizeChat(segment).toList());

  List<ChatMarkdownRun> _runsFor(String segment) =>
      _runCache.putIfAbsent(segment, () => chatMarkdownRuns(segment));

  TextStyle? _runStyle(ChatMarkdownRun r) {
    final base = switch (r.colour) {
      StyledTokenType.dialogue => _dialogueStyle,
      StyledTokenType.action => _actionStyle,
      _ => _plainStyle,
    };
    if (!r.bold && !r.italic && !r.strike && !r.code) return base;
    return _runStyles.putIfAbsent(
      (r.colour, r.bold, r.italic, r.strike, r.code),
      () => base?.copyWith(
        fontWeight: r.bold ? FontWeight.w700 : null,
        fontStyle: r.italic ? FontStyle.italic : null,
        decoration: r.strike ? TextDecoration.lineThrough : null,
        fontFamily: r.code ? 'Consolas' : null,
        fontFamilyFallback: r.code
            ? const ['Menlo', 'Courier New', 'monospace']
            : null,
      ),
    );
  }

  void _refreshStyles(StorageService storageService) {
    final character = widget.character;
    final fontFamily = storageService.uiSettings.getChatFontFamily(
      character,
      themePreset: widget.themePreset,
      themeOverrides: widget.themeOverrides,
    );
    final textColor = widget.isUser
        ? storageService.uiSettings.getUserTextColor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          )
        : storageService.uiSettings.getAiTextColor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          );
    // Quotes in the user's own bubble must read on that bubble's colour.
    final dialogueColor = widget.isUser
        ? storageService.uiSettings.userBubbleDialogueColorFor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          )
        : storageService.uiSettings.getDialogueColor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          );
    final actionColor = widget.isUser
        ? storageService.uiSettings.userBubbleActionColorFor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          )
        : storageService.uiSettings.getActionColor(
            character,
            themePreset: widget.themePreset,
            themeOverrides: widget.themeOverrides,
          );
    final pageInk = widget.onPage && AppColors.isLight(context);
    final key = (
      fontFamily,
      pageInk ? AppColors.textPrimary(context) : textColor,
      pageInk ? ChatColors.quoteInkOf(context) : dialogueColor,
      pageInk ? ChatColors.narrationInkOf(context) : actionColor,
    );
    if (key == _styleKey) return;
    _styleKey = key;
    _runStyles.clear();
    final (_, ink, quote, narration) = key;
    // fontSize is the shared reading base. The RichText/Text below get
    // StorageService.textScale as textScaler — do not also bake it here.
    _plainStyle = _applyGoogleFont(fontFamily, readingSurfaceStyle(color: ink));
    _dialogueStyle = _applyGoogleFont(
      fontFamily,
      readingSurfaceStyle(color: quote, fontWeight: FontWeight.w500),
    );
    _actionStyle = _applyGoogleFont(
      fontFamily,
      readingSurfaceStyle(color: narration),
    );
    _rootStyle = _applyGoogleFont(
      fontFamily,
      readingSurfaceStyle(color: ink, height: 1.4),
    );
  }

  @override
  Widget build(BuildContext context) {
    final storageService = Provider.of<StorageService>(context);
    final text = widget.text;
    _refreshStyles(storageService);
    _markdown = storageService.expressionSettings.chatMarkdown;
    // Reading Size is this pref. Do not trust ambient MediaQuery — chrome
    // may scale from it while the transcript sits at 1.0 (or the reverse).
    final readingScaler = readingTextScaler(
      storageService.uiSettings.textScale,
    );
    final findSplit = FindLeafSplit(
      widget.find,
      AppColors.porchHoneyOf(context),
    );

    // Check for markdown images (cached per source text).
    if (!identical(text, _parseSource)) {
      _parseSource = text;
      _tokenCache.clear();
      _runCache.clear();
      _ruleCache.clear();
      _imageMatches = _markdownImageRegex.allMatches(text).toList();
      _ruleCount = chatRuleLine.allMatches(text).length;
    }
    final imageMatches = _imageMatches!;
    if (imageMatches.isEmpty) {
      // No images — use existing fast path
      return _buildBlocks(text, 0, readingScaler, findSplit);
    }

    // Split text into segments: [text, image, text, image, text]
    final widgets = <Widget>[];
    int lastEnd = 0;

    for (final match in imageMatches) {
      // Text before this image
      if (match.start > lastEnd) {
        final (textBefore, at) = _trimmed(text, lastEnd, match.start);
        if (textBefore.isNotEmpty) {
          widgets.add(_buildBlocks(textBefore, at, readingScaler, findSplit));
        }
      }

      final altText = match.group(1) ?? '';
      final imageUrl = match.group(2)!;

      // Image placeholder or loaded image
      widgets.add(
        ExternalImageWidget(
          url: imageUrl,
          altText: altText,
          allowed: widget.externalImagesAllowed,
          onRequestPermission: widget.onRequestImagePermission,
        ),
      );

      lastEnd = match.end;
    }

    // Remaining text after last image
    if (lastEnd < text.length) {
      final (textAfter, at) = _trimmed(text, lastEnd, text.length);
      if (textAfter.isNotEmpty) {
        widgets.add(_buildBlocks(textAfter, at, readingScaler, findSplit));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  /// `text.substring(start, end).trim()` plus where the trimmed run starts
  /// in [text], so find ranges (offsets into the whole message) line up.
  (String, int) _trimmed(String text, int start, int end) {
    final raw = text.substring(start, end);
    final lead = raw.length - raw.trimLeft().length;
    return (raw.trim(), start + lead);
  }

  /// [segment] with its `---` lines drawn. With the formatting switch off
  /// the message shows as written, `---` included.
  Widget _buildBlocks(
    String segment,
    int segmentOffset,
    TextScaler readingScaler,
    FindLeafSplit findSplit,
  ) {
    final rules = _markdown
        ? _ruleCache.putIfAbsent(
            segment,
            () => chatRuleLine.allMatches(segment).toList(),
          )
        : const <RegExpMatch>[];
    if (rules.isEmpty) {
      return _buildStyledText(segment, segmentOffset, readingScaler, findSplit);
    }
    // The chip is the whole reply's time; with two lines there is no telling
    // how it divides between them.
    final label = _ruleCount == 1 ? chatRuleLabel(widget.timePassed) : null;
    final blocks = <Widget>[];
    void addText(int start, int end) {
      final (piece, at) = _trimmed(segment, start, end);
      if (piece.isEmpty) return;
      blocks.add(
        _buildStyledText(piece, segmentOffset + at, readingScaler, findSplit),
      );
    }

    var last = 0;
    for (final rule in rules) {
      addText(last, rule.start);
      blocks.add(_rule(label, readingScaler));
      last = rule.end;
    }
    addText(last, segment.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks,
    );
  }

  /// A line across the message, and how much time passed under it when the
  /// story clock knows.
  Widget _rule(String? label, TextScaler readingScaler) {
    final ink = _plainStyle?.color ?? AppColors.textSecondary(context);
    return Unselectable(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Divider(
              height: 1,
              thickness: 1,
              color: ink.withValues(alpha: 0.35),
            ),
            if (label != null) ...[
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                textScaler: readingScaler,
                style: _plainStyle?.copyWith(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: ink.withValues(alpha: 0.7),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStyledText(
    String segment,
    int segmentOffset,
    TextScaler readingScaler,
    FindLeafSplit findSplit,
  ) {
    if (_markdown) {
      return Text.rich(
        TextSpan(
          style: _rootStyle,
          children: [
            for (final r in _runsFor(segment))
              ...findSplit.expand(
                segment.substring(r.start, r.end),
                _runStyle(r),
                offset: segmentOffset + r.start,
              ),
          ],
        ),
        textScaler: readingScaler,
      );
    }
    final tokens = _tokensFor(segment);

    final spans = <TextSpan>[];
    int lastEnd = 0;
    for (final t in tokens) {
      if (t.start > lastEnd) {
        spans.addAll(
          findSplit.expand(
            segment.substring(lastEnd, t.start),
            _plainStyle,
            offset: segmentOffset + lastEnd,
          ),
        );
      }
      spans.addAll(
        findSplit.expand(
          t.matchText,
          t.type == StyledTokenType.dialogue ? _dialogueStyle : _actionStyle,
          offset: segmentOffset + t.start,
        ),
      );
      lastEnd = t.end;
    }
    if (lastEnd < segment.length) {
      spans.addAll(
        findSplit.expand(
          segment.substring(lastEnd),
          _plainStyle,
          offset: segmentOffset + lastEnd,
        ),
      );
    }

    if (spans.isEmpty) {
      return Text(segment, style: _rootStyle, textScaler: readingScaler);
    }

    // Text.rich (not raw RichText) so find.text still sees the words
    // without a nested SelectionArea. textScaler is Reading Size.
    return Text.rich(
      TextSpan(style: _rootStyle, children: spans),
      textScaler: readingScaler,
    );
  }
}
