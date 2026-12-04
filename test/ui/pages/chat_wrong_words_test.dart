// Copyright (C) 2026 Front Porch AI
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The wrong-word check before a send: reading the model's answer, the gate
// that holds the message (it must never lose one or send one twice), the
// strip above the message box, and the whole path through the real chat page
// against a listening server.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:front_porch_ai/services/chat/chat.dart';
import 'package:front_porch_ai/services/services.dart';
import 'package:front_porch_ai/ui/pages/chat_page.composer_parts.dart';
import 'package:front_porch_ai/ui/pages/chat_page.dart';
import 'package:front_porch_ai/ui/pages/chat_page.wrong_words.dart';
import 'package:front_porch_ai/ui/widgets/widgets.dart';

import '../../../integration_test/support/fake_backend.dart';
import '../../helpers/double_tap.dart';
import 'home/home_page_harness.dart';

const _typed = 'I look at get with suspicion.';
const _meant = 'I look at her with suspicion.';
const _answer =
    '{"fixes":[{"wrong":"get","right":"her","phrase":"look at get with"}]}';

/// A box, a gate and a count of what went out.
class _Desk {
  _Desk(String text) : box = TextEditingController(text: text);

  final TextEditingController box;
  final gate = WrongWordGate(isMounted: () => true);
  final sent = <String>[];
  int checks = 0;
  Completer<List<WrongWordFix>?>? pending;

  /// A check that answers when the test says so.
  Future<List<WrongWordFix>?> held(String text) {
    checks++;
    return (pending = Completer<List<WrongWordFix>?>()).future;
  }

  void press({WrongWordFinder? check, bool busy = false, bool useHeld = true}) {
    gate.submit(
      check: check ?? (useHeld ? held : null),
      controller: box,
      busy: busy,
      // What the real send does: the message goes out and the box empties.
      sendNow: () {
        sent.add(box.text);
        box.clear();
      },
    );
  }

  Future<void> answer(List<WrongWordFix>? found) async {
    pending!.complete(found);
    await Future<void>.delayed(Duration.zero);
  }

  List<WrongWordFix> get shown => gate.fixesFor(box.text);
}

List<WrongWordFix> _fixesIn(String text) => parseWrongWordReply(_answer, text)!;

void main() {
  tearDown(() => WrongWordSetting.enabled = false);

  group('reading the answer', () {
    test('places the wrong word in the message', () {
      final fixes = parseWrongWordReply(_answer, _typed)!;
      expect(fixes, hasLength(1));
      expect(_typed.substring(fixes.single.start, fixes.single.end), 'get');
      expect(fixes.single.right, 'her');
      expect(applyWrongWordFixes(_typed, fixes), _meant);
    });

    test('a word typed twice is placed by its phrase, or not at all', () {
      const text = 'I get up and look at get again.';
      final placed = parseWrongWordReply(
        '{"fixes":[{"wrong":"get","right":"her","phrase":"look at get again"}]}',
        text,
      )!;
      expect(
        applyWrongWordFixes(text, placed),
        'I get up and look at her again.',
      );
      expect(
        parseWrongWordReply('{"fixes":[{"wrong":"get","right":"her"}]}', text),
        isEmpty,
        reason: 'no phrase says which "get" is wrong',
      );
    });

    test('keeps the capital, skips macros and words that are not there', () {
      expect(
        applyWrongWordFixes(
          'Shy looks away.',
          parseWrongWordReply(
            '{"fixes":[{"wrong":"Shy","right":"she"}]}',
            'Shy looks away.',
          )!,
        ),
        'She looks away.',
      );
      expect(
        parseWrongWordReply(
          '{"fixes":[{"wrong":"char","right":"chair"}]}',
          'I wave at {{char}} again.',
        ),
        isEmpty,
      );
      expect(
        parseWrongWordReply(
          '{"fixes":[{"wrong":"dog","right":"dig"}]}',
          _typed,
        ),
        isEmpty,
      );
      expect(
        parseWrongWordReply(
          '{"fixes":[{"wrong":"get","right":"Get"}]}',
          _typed,
        ),
        isEmpty,
        reason: 'the same word is not a fix',
      );
    });

    test('an answer that is not the JSON asked for is no answer', () {
      expect(
        parseWrongWordReply('Sure! The word "get" looks odd.', _typed),
        isNull,
      );
      expect(parseWrongWordReply('{"fixes":"none"}', _typed), isNull);
      expect(parseWrongWordReply('', _typed), isNull);
      expect(parseWrongWordReply('{"fixes":[]}', _typed), isEmpty);
      expect(
        parseWrongWordReply('<think>hmm, get?</think>$_answer', _typed),
        hasLength(1),
      );
    });

    test('what a model writes after its answer is not read as the answer', () {
      expect(
        parseWrongWordReply(
          '```json\n$_answer\n```\n\nWait, is "get" {really} wrong? Let me',
          _typed,
        ),
        hasLength(1),
      );
      expect(
        parseWrongWordReply('{"fixes":[{"wrong":"get","right":"h', _typed),
        isNull,
        reason: 'an answer cut off part way is no answer',
      );
    });

    test('an answer naming too many words is not trusted', () {
      const text = 'one two three four five six seven eight';
      final many = [
        for (final w in text.split(' ')) '{"wrong":"$w","right":"${w}s"}',
      ].join(',');
      expect(parseWrongWordReply('{"fixes":[$many]}', text), isEmpty);
    });

    test('which messages are checked', () {
      expect(wrongWordCheckApplies(_typed), isTrue);
      expect(wrongWordCheckApplies('/join Ada now'), isFalse);
      expect(wrongWordCheckApplies('Okay'), isFalse);
      expect(wrongWordCheckApplies('   '), isFalse);
      expect(wrongWordCheckApplies('a b ' * 4000), isFalse);
    });
  });

  group('the gate', () {
    test('setting off: the message goes out at once, unchecked', () {
      final d = _Desk(_typed)..press(useHeld: false);
      expect(d.sent, [_typed]);
      expect(d.checks, 0);
    });

    test('nothing wrong: sent once, after the check', () async {
      final d = _Desk(_typed)..press();
      expect(d.sent, isEmpty, reason: 'held while the check runs');
      await d.answer(const []);
      expect(d.sent, [_typed]);
    });

    test('a check that fails or throws still sends the message', () async {
      final failed = _Desk(_typed)..press();
      await failed.answer(null);
      expect(failed.sent, [_typed]);

      final threw = _Desk(_typed)
        ..press(check: (_) => throw const SocketException('down'));
      await Future<void>.delayed(Duration.zero);
      expect(threw.sent, [_typed]);
    });

    test('a wrong word holds the message; send again sends it as is', () async {
      final d = _Desk(_typed)..press();
      await d.answer(_fixesIn(_typed));
      expect(d.sent, isEmpty);
      expect(d.box.text, _typed, reason: 'the message stays in the box');
      expect(d.shown.single.right, 'her');

      d.press();
      expect(d.sent, [_typed]);
      expect(d.checks, 1, reason: 'not checked a second time');
    });

    test('send pressed twice while checking sends exactly once', () async {
      final d = _Desk(_typed)
        ..press()
        ..press();
      expect(d.sent, [_typed]);
      await d.answer(const []);
      expect(d.sent, [_typed], reason: 'the late answer does not send again');

      final late = _Desk(_typed)
        ..press()
        ..press();
      late.box.text = _typed; // the same words typed again
      await late.answer(_fixesIn(_typed));
      expect(late.shown, isEmpty, reason: 'a retired check shows nothing');
    });

    test(
      'edited while checking: nothing is sent and nothing is shown',
      () async {
        final d = _Desk(_typed)..press();
        d.box.text = '$_typed And more.';
        await d.answer(_fixesIn(_typed));
        expect(d.sent, isEmpty);
        expect(d.shown, isEmpty);

        // "Nothing wrong" was about the old words: the new ones stay put.
        final clean = _Desk(_typed)..press();
        clean.box.text = '$_typed And more.';
        await clean.answer(const []);
        expect(clean.sent, isEmpty, reason: 'send was not pressed on this');
        expect(clean.box.text, '$_typed And more.');
      },
    );

    test('a busy chat is not checked', () {
      final d = _Desk(_typed)..press(busy: true);
      expect(d.checks, 0);
    });

    test('a page that closed mid-check sends nothing', () async {
      var mounted = true;
      final box = TextEditingController(text: _typed);
      final sent = <String>[];
      final answer = Completer<List<WrongWordFix>?>();
      WrongWordGate(isMounted: () => mounted).submit(
        check: (_) => answer.future,
        controller: box,
        busy: false,
        sendNow: () => sent.add(box.text),
      );
      mounted = false;
      answer.complete(const []);
      await Future<void>.delayed(Duration.zero);
      expect(sent, isEmpty);
    });

    test(
      'fixing one word keeps the others in place, then sends unchecked',
      () async {
        const text = 'I look at get and wait fir him.';
        final d = _Desk(text)..press();
        await d.answer(
          parseWrongWordReply(
            '{"fixes":[{"wrong":"get","right":"her"},'
            '{"wrong":"fir","right":"for"}]}',
            text,
          ),
        );
        expect(d.shown, hasLength(2));
        d.gate.applyFix(d.box, d.shown.first);
        expect(d.box.text, 'I look at her and wait fir him.');
        expect(d.shown.single.wrong, 'fir');
        expect(
          d.box.text.substring(d.shown.single.start, d.shown.single.end),
          'fir',
          reason: 'the second fix moved with the text',
        );
        d.gate.applyFix(d.box, d.shown.single);
        expect(d.box.text, 'I look at her and wait for him.');

        d.press();
        expect(d.sent, ['I look at her and wait for him.']);
        expect(d.checks, 1);
      },
    );
  });

  group('the strip', () {
    Future<_Desk> pumpStrip(
      WidgetTester tester,
      String text,
      String reply,
    ) async {
      final d = _Desk(text)..press();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WrongWordStrip(gate: d.gate, controller: d.box),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('wrong-word-strip')), findsNothing);
      d.pending!.complete(parseWrongWordReply(reply, text));
      await tester.pump();
      await tester.pump();
      return d;
    }

    testWidgets('a chip fixes its word; Fix and send sends once', (
      tester,
    ) async {
      final d = await pumpStrip(tester, _typed, _answer);
      expect(find.text('Wrong word?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wrong-word-fix-10')));
      await tester.pump();
      expect(d.box.text, _meant);
      expect(d.sent, isEmpty, reason: 'a chip fixes, it does not send');
      expect(find.byKey(const ValueKey('wrong-word-strip')), findsNothing);

      final again = await pumpStrip(tester, _typed, _answer);
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('wrong-word-fix-send')),
      );
      await tester.pump();
      expect(again.sent, [_meant]);
    });

    testWidgets('Send as is sends the message untouched, once', (tester) async {
      final d = await pumpStrip(tester, _typed, _answer);
      await doubleTapNoFrame(
        tester,
        find.byKey(const ValueKey('wrong-word-send-as-is')),
      );
      await tester.pump();
      expect(d.sent, [_typed]);
    });

    testWidgets('typing in the box takes the strip away', (tester) async {
      final d = await pumpStrip(tester, _typed, _answer);
      d.box.text = '$_typed!';
      await tester.pump();
      expect(find.byKey(const ValueKey('wrong-word-strip')), findsNothing);
    });

    testWidgets('six fixes fit a phone at double text size', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const text = 'alpha bravo charlie delta echo foxtrot';
      final reply = [
        for (final w in text.split(' ')) '{"wrong":"$w","right":"${w}s extra"}',
      ].join(',');
      final d = _Desk(text)..press();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: WrongWordStrip(gate: d.gate, controller: d.box),
            ),
          ),
        ),
      );
      d.pending!.complete(parseWrongWordReply('{"fixes":[$reply]}', text));
      await tester.pump();
      await tester.pump();
      expect(d.shown, hasLength(6));
      expect(tester.takeException(), isNull);
    });
  });

  group('through the chat page', () {
    Future<(HomeRig, FakeBackendServer)> openChat(
      WidgetTester tester,
      List<String> reply,
    ) async {
      final rig = await HomeRig.build(
        tester,
        seed: (db) => seedCharacter(db, 'Ada', 'Ada.png'),
      );
      late FakeBackendServer backend;
      await tester.runAsync(() async {
        backend = await FakeBackendServer.start(replyPieces: reply);
      });
      addTearDown(() => tester.runAsync(backend.close));
      rig.chat.testLlmServiceOverride = OpenRouterService(
        apiUrl: '${backend.baseUrl}/v1',
        modelName: 'smoke-model',
      );
      await rig.pump(tester);
      await tester.tap(find.text('Ada').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 300 && rig.chat.isLoadingSession; i++) {
        await _realWait(tester, 10);
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(ChatPage), findsOneWidget);
      return (rig, backend);
    }

    Finder box() => find.descendant(
      of: find.byType(ChatComposerField),
      matching: find.byType(TextField),
    );
    List<String> mine(HomeRig rig) => [
      for (final m in rig.chat.messages)
        if (m.isUser) m.text,
    ];
    Future<void> until(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 600 && !done(); i++) {
        await _realWait(tester, 10);
      }
    }

    /// Waits for the reply to request number [requests], then for the turn
    /// to finish, then a beat longer so a stray extra request would show.
    Future<void> untilReplied(
      WidgetTester tester,
      HomeRig rig,
      FakeBackendServer backend,
      int requests,
    ) async {
      await until(tester, () => backend.chatRequests >= requests);
      await until(
        tester,
        () => !rig.chat.isGenerating && !rig.chat.isSettlingTurn,
      );
      await _realWait(tester, 300);
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a wrong word holds the message, the chip fixes it, and it '
        'is sent once without a second check', (tester) async {
      final (rig, backend) = await openChat(tester, [_answer]);
      await tester.runAsync(() => rig.storage.setWrongWordCheck(true));
      await tester.enterText(box(), _typed);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      final strip = find.byKey(const ValueKey('wrong-word-strip'));
      await until(tester, () => strip.evaluate().isNotEmpty);
      expect(strip, findsOneWidget);
      expect(mine(rig), isEmpty, reason: 'held, not sent');
      expect(tester.widget<TextField>(box()).controller!.text, _typed);
      expect(backend.chatRequests, 1, reason: 'the check, and no reply yet');

      await tester.tap(find.byKey(const ValueKey('wrong-word-fix-10')));
      await tester.pump();
      expect(tester.widget<TextField>(box()).controller!.text, _meant);
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      await untilReplied(tester, rig, backend, 2);
      expect(mine(rig), [_meant]);
      expect(tester.widget<TextField>(box()).controller!.text, isEmpty);
      expect(backend.chatRequests, 2, reason: 'one check, one reply');
      expect(backend.unexpectedPaths, isEmpty);
    });

    testWidgets('an answer the app cannot read sends the message as typed', (
      tester,
    ) async {
      final (rig, backend) = await openChat(tester, [
        ' I lean',
        ' on the rail.',
      ]);
      await tester.runAsync(() => rig.storage.setWrongWordCheck(true));
      await tester.enterText(box(), _typed);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      await untilReplied(tester, rig, backend, 2);
      expect(mine(rig), [_typed]);
      expect(backend.chatRequests, 2, reason: 'the check, then the reply');
    });

    testWidgets('the built-in local engine is not asked', (tester) async {
      final rig = await HomeRig.build(tester);
      rig.chat.testLlmServiceOverride = rig.kobold;
      expect(rig.chat.wrongWordCheckLlm, isNull);
      rig.chat.testLlmServiceOverride = OpenRouterService(
        apiUrl: 'http://127.0.0.1:9/v1',
        modelName: 'none',
      );
      expect(rig.chat.wrongWordCheckLlm, isNotNull);
    });

    testWidgets('setting off: no check is sent to the model', (tester) async {
      final (rig, backend) = await openChat(tester, [_answer]);
      await tester.enterText(box(), _typed);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();
      await untilReplied(tester, rig, backend, 1);
      expect(mine(rig), [_typed]);
      expect(backend.chatRequests, 1, reason: 'the reply only');
    });
  });

  // Reported 2026-11-28: the chip said "the → undo" over a message with the
  // word "the" in it eleven times. The box now shows which one is meant.
  group('the word in the box', () {
    const typed =
        'She takes the belt as she the buckle with the ease of habit.';
    final wrongAt = typed.indexOf('she the') + 4;
    WrongWordFix fix({String right = 'undoes'}) => WrongWordFix(
      start: wrongAt,
      end: wrongAt + 3,
      wrong: 'the',
      right: right,
    );

    /// A real message box on screen, and the characters it draws marked.
    Future<
      ({
        StyledTextController box,
        WrongWordGate gate,
        List<String> sent,
        List<(int, String)> Function() marked,
      })
    >
    box(WidgetTester tester, {List<WrongWordFix>? found}) async {
      final controller = StyledTextController(text: typed);
      final gate = WrongWordGate(isMounted: () => true);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TextField(controller: controller, maxLines: 4)),
        ),
      );
      final sent = <String>[];
      gate.submit(
        check: (_) async => found ?? [fix()],
        controller: controller,
        busy: false,
        sendNow: () {
          sent.add(controller.text);
          controller.clear();
        },
      );
      await tester.pump();
      List<(int, String)> marked() {
        final span = controller.buildTextSpan(
          context: tester.element(find.byType(TextField)),
          withComposing: false,
        );
        final out = <(int, String)>[];
        var at = 0;
        for (final run in span.children!.cast<TextSpan>()) {
          if (run.style?.backgroundColor != null) out.add((at, run.text!));
          at += run.text!.length;
        }
        // Whatever is marked, the box still reads as it was typed.
        expect(span.toPlainText(), controller.text);
        return out;
      }

      return (box: controller, gate: gate, sent: sent, marked: marked);
    }

    // The box's own spell check waits on a timer; the box goes first.
    Future<void> close(
      WidgetTester tester,
      StyledTextController box,
      WrongWordGate gate,
    ) async {
      await tester.pumpWidget(const SizedBox());
      gate.dispose();
      box.dispose();
    }

    testWidgets('the wrong word is marked where it stands, and no other '
        'copy of it', (tester) async {
      final h = await box(tester);
      expect(h.gate.fixesFor(h.box.text), hasLength(1));
      expect(h.marked(), [(wrongAt, 'the')]);
      expect('the'.allMatches(typed), hasLength(3));
      await close(tester, h.box, h.gate);
    });

    testWidgets('typing in the box takes the mark away', (tester) async {
      final h = await box(tester);
      h.box.text = '$typed More.';
      await tester.pump();
      expect(h.marked(), isEmpty);
      expect(h.box.marks, isEmpty);
      await close(tester, h.box, h.gate);
    });

    testWidgets('fixing one word unmarks it and keeps the next in its new '
        'place', (tester) async {
      final later = typed.indexOf('the ease');
      final h = await box(
        tester,
        found: [
          fix(),
          WrongWordFix(start: later, end: later + 3, wrong: 'the', right: 'an'),
        ],
      );
      expect(h.marked(), [(wrongAt, 'the'), (later, 'the')]);
      h.gate.applyFix(h.box, h.gate.fixesFor(h.box.text).first);
      await tester.pump();
      expect(h.box.text, contains('as she undoes buckle'));
      // "undoes" is three letters longer than "the".
      expect(h.marked(), [(later + 3, 'the')]);
      await close(tester, h.box, h.gate);
    });

    testWidgets('Fix and send, and Send as is, leave nothing marked', (
      tester,
    ) async {
      var h = await box(tester);
      h.gate.fixAllAndSend(h.box);
      await tester.pump();
      expect(h.sent.single, contains('as she undoes buckle'));
      expect(h.box.marks, isEmpty);
      await close(tester, h.box, h.gate);

      h = await box(tester);
      h.gate.sendReviewed(h.box);
      await tester.pump();
      expect(h.sent.single, typed);
      expect(h.box.marks, isEmpty);
      await close(tester, h.box, h.gate);
    });

    test('a mark splits a run of text and keeps its style', () {
      const bold = TextStyle(fontWeight: FontWeight.bold);
      const mark = TextStyle(backgroundColor: Color(0xFFFFCC00));
      final out = markTextSpan(
        const TextSpan(
          children: [
            TextSpan(text: 'one two '),
            TextSpan(text: 'three four', style: bold),
          ],
        ),
        const [TextRange(start: 4, end: 13)],
        mark,
      );
      final runs = out.children!.cast<TextSpan>();
      expect(
        [for (final r in runs) r.text],
        ['one ', 'two ', 'three', ' four'],
      );
      expect(runs[1].style!.backgroundColor, mark.backgroundColor);
      expect(runs[2].style!.backgroundColor, mark.backgroundColor);
      expect(runs[2].style!.fontWeight, FontWeight.bold);
      expect(runs[0].style, isNull);
      expect(runs[3].style, bold);
    });
  });

  group('the setting', () {
    test('is off until switched on, and is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      TestWidgetsFlutterBinding.ensureInitialized();
      final first = StorageService();
      await first.initialized;
      expect(first.wrongWordCheck, isFalse);
      await first.setWrongWordCheck(true);
      expect(WrongWordSetting.enabled, isTrue);

      WrongWordSetting.enabled = false;
      final second = StorageService();
      await second.initialized;
      expect(second.wrongWordCheck, isTrue);
    });

    test('General has the switch', () {
      final tab = File(
        'lib/ui/settings/tabs/general_tab.dart',
      ).readAsStringSync();
      expect(tab.contains("ValueKey('wrong-word-check')"), isTrue);
      expect(tab.contains('storageService.setWrongWordCheck'), isTrue);
    });
  });
}

/// Lets real time pass (the server answers on it) and test time with it (the
/// chat's own timers run on that).
Future<void> _realWait(WidgetTester tester, int ms) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump(Duration(milliseconds: ms));
}
