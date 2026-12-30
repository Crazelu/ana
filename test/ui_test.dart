import 'dart:async';

import 'package:ana/companion.dart';
import 'package:ana/speech/ctc_decoder.dart';
import 'package:ana/speech/grammar.dart';
import 'package:ana/ui/ana_face.dart';
import 'package:ana/ui/home_page.dart';
import 'package:ana/ui/theme.dart';
import 'package:flutter/material.dart' hide Intent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const phone = Size(400, 860);
const smallPhone = Size(320, 568);

/// What most screens are tested on: the usual, and the tightest fit.
const screens = [
  ('a phone', phone, 1.0),
  ('a small phone with huge text', smallPhone, 2.0),
];

/// A test of the app, which has to be off the screen before the test ends.
void testApp(String description, Future<void> Function(WidgetTester) body) =>
    testWidgets(description, (tester) async {
      await body(tester);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

void main() {
  /// Lets Ana finish, and the screen catch up with her.
  Future<void> settle(WidgetTester tester, Bench bench) async {
    await tester.runAsync(bench.settle);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  /// The app is open and Ana is listening.
  Future<Bench> openApp(
    WidgetTester tester, {
    Size size = phone,
    double text = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final bench = (await tester.runAsync(Bench.open))!;
    addTearDown(() => tester.runAsync(bench.close));
    await tester.pumpWidget(
      MaterialApp(
        theme: anaTheme(Brightness.light),
        home: HomePage(companion: bench.companion),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    return bench;
  }

  Future<void> hear(
    WidgetTester tester,
    Bench bench,
    Intent intent, [
    List<String> words = const [],
  ]) async {
    await tester.runAsync(() => bench.hear(intent, words));
    await settle(tester, bench);
  }

  for (final (name, size, text) in [
    ('a small phone with huge text', smallPhone, 2.0),
    ('a phone on its side', const Size(860, 400), 1.0),
  ]) {
    testApp('Given $name, '
        'When Ana opens, '
        'Then her invitation fits', (tester) async {
      // Given
      final (screen, scale) = (size, text);

      // When
      await openApp(tester, size: screen, text: scale);

      // Then
      expect(find.text('Met a new word?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testApp('Given $name, '
        'When Ana defines a long word, '
        'Then her answer fits', (tester) async {
      // Given
      final bench = await openApp(tester, size: size, text: text);

      // When
      await hear(tester, bench, Intent.define, [
        'incomprehensibility',
        'gaunt',
      ]);

      // Then
      expect(find.bySemanticsLabel('incomprehensibility'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('Given Ana may not use the microphone,', () {
    /// She is paused, so she hasn't asked for it yet.
    Future<Bench> openWithoutMicrophone(
      WidgetTester tester, {
      Size size = phone,
    }) async {
      final bench = await openApp(tester, size: size);
      bench.ears.allowed = false;
      await tester.runAsync(bench.companion.pause);
      await settle(tester, bench);
      return bench;
    }

    Future<void> wake(WidgetTester tester, Bench bench) async {
      await tester.runAsync(bench.companion.wake);
      await settle(tester, bench);
    }

    final allow = find.widgetWithText(FilledButton, 'Allow microphone');

    /// Whether all of [button] is in view, without scrolling.
    bool inView(WidgetTester tester, Finder button) {
      final page = tester.getRect(
        find.ancestor(of: button, matching: find.byType(Scrollable)),
      );
      final it = tester.getRect(button);
      return it.top >= page.top && it.bottom <= page.bottom;
    }

    double faceHeight(WidgetTester tester) =>
        tester.getSize(find.byType(AnaFace)).height;

    testApp('and the text is large for the screen, '
        'When she asks for it, '
        'Then her face makes room for the button', (tester) async {
      // Given
      // The letters of the tests' font are as wide as those of larger text.
      const size = Size(384, 769);
      final bench = await openWithoutMicrophone(tester, size: size);
      final before = faceHeight(tester);

      // When
      await wake(tester, bench);

      // Then
      expect(inView(tester, allow), isTrue);
      expect(faceHeight(tester), lessThan(before));
    });

    testApp('and there is room to spare, '
        'When she asks for it, '
        'Then her face stays as big as it was', (tester) async {
      // Given
      const size = Size(800, 1280);
      final bench = await openWithoutMicrophone(tester, size: size);
      final before = faceHeight(tester);

      // When
      await wake(tester, bench);

      // Then
      expect(inView(tester, allow), isTrue);
      expect(faceHeight(tester), moreOrLessEquals(before, epsilon: 1));
    });

    testApp('and has asked for it, '
        'When the reader refuses, '
        'Then the way to the settings is in view too', (tester) async {
      // Given
      final bench = await openWithoutMicrophone(tester);
      await wake(tester, bench);

      // When
      await tester.tap(allow);
      await settle(tester, bench);

      // Then
      final settings = find.widgetWithText(TextButton, 'Open Settings');
      expect(inView(tester, allow), isTrue);
      expect(inView(tester, settings), isTrue);
    });

    testApp('and her face has made room to ask for it, '
        'When the reader agrees, '
        'Then it grows back', (tester) async {
      // Given
      final bench = await openWithoutMicrophone(tester);
      await wake(tester, bench);
      final before = faceHeight(tester);
      bench.ears.allowed = true;

      // When
      await tester.tap(allow);
      await settle(tester, bench);

      // Then
      expect(bench.phase, Phase.listening);
      expect(faceHeight(tester), greaterThan(before));
    });
  });

  testApp('Given Ana is listening, '
      'When she defines a word, '
      'Then its meaning and synonyms are shown', (tester) async {
    // Given
    final bench = await openApp(tester);

    // When
    await hear(tester, bench, Intent.define, ['wry', 'rye']);

    // Then
    expect(find.text('humorously sarcastic or mocking'), findsOneWidget);
    expect(find.text('ironic'), findsOneWidget);
    expect(find.text('Listening'), findsOneWidget);
  });

  testApp('Given a word has been asked for, '
      'When the history is opened, '
      'Then the word is under today', (tester) async {
    // Given
    final bench = await openApp(tester);
    await hear(tester, bench, Intent.define, ['wry']);

    // When
    await tester.tap(find.bySemanticsLabel('Your words: 1'));
    await settle(tester, bench);

    // Then
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('wry'), findsOneWidget);
  });

  testApp('Given Ana is listening, '
      'When she speaks, '
      'Then the screen says how to stop her', (tester) async {
    // Given
    final bench = await openApp(tester);
    bench.mouth.hold = Completer();

    // When
    await hear(tester, bench, Intent.define, ['wry']);

    // Then
    expect(find.text('Say “stop” or tap me'), findsOneWidget);
  });

  testApp('Given Ana is speaking, '
      'When she is tapped, '
      'Then she stops', (tester) async {
    // Given
    final bench = await openApp(tester);
    bench.mouth.hold = Completer();
    await hear(tester, bench, Intent.define, ['wry']);

    // When
    await tester.tap(find.bySemanticsLabel('Stop talking'));
    await settle(tester, bench);

    // Then
    expect(bench.phase, Phase.listening);
  });

  group('Search:', () {
    Future<void> openSearch(WidgetTester tester, Bench bench) async {
      await tester.tap(find.byTooltip('Type a word'));
      await settle(tester, bench);
    }

    Future<void> type(WidgetTester tester, Bench bench, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await settle(tester, bench);
    }

    final match = find.text('incredulous', findRichText: true);

    for (final (name, size, text) in screens) {
      testApp('Given search is open on $name, '
          'When an unknown word is submitted, '
          'Then Ana says she lacks it', (tester) async {
        // Given
        final bench = await openApp(tester, size: size, text: text);
        await openSearch(tester, bench);

        // When
        await tester.enterText(find.byType(TextField), 'qwertz');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester, bench);

        // Then
        expect(find.textContaining('I don’t have “qwertz”'), findsOneWidget);
      });

      testApp('Given an unknown word was submitted on $name, '
          'When another is typed, '
          'Then matches take the place of the message', (tester) async {
        // Given
        final bench = await openApp(tester, size: size, text: text);
        await openSearch(tester, bench);
        await tester.enterText(find.byType(TextField), 'qwertz');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle(tester, bench);

        // When
        await type(tester, bench, 'incredul');

        // Then
        expect(find.textContaining('I don’t have'), findsNothing);
        expect(
          tester.getSemantics(match),
          isSemantics(label: 'incredulous', isButton: true, hasTapAction: true),
        );
      });

      testApp('Given a match is showing on $name, '
          'When it is tapped, '
          'Then the word is shown without reading it out', (tester) async {
        // Given
        final bench = await openApp(tester, size: size, text: text);
        await openSearch(tester, bench);
        await type(tester, bench, 'incredul');

        // When
        await tester.tap(match);
        await settle(tester, bench);

        // Then
        expect(find.byType(TextField), findsNothing);
        expect(find.bySemanticsLabel('incredulous'), findsOneWidget);
        expect(bench.said, isEmpty);
      });

      testApp('Given a typed word is showing on $name, '
          'When the reader asks for it out loud, '
          'Then Ana reads it', (tester) async {
        // Given
        final bench = await openApp(tester, size: size, text: text);
        await openSearch(tester, bench);
        await type(tester, bench, 'incredul');
        await tester.tap(match);
        await settle(tester, bench);

        // When
        await tester.tap(find.byTooltip('Read it out loud'));
        await settle(tester, bench);

        // Then
        expect(bench.said.single, startsWith('Incredulous'));
      });
    }

    testApp('Given the home page, '
        'When search is opened, '
        'Then it grows over the page without a hitch', (tester) async {
      // Given
      await openApp(tester);

      // When
      await tester.tap(find.byTooltip('Type a word'));
      await tester.pump();
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.takeException(), isNull);
      }

      // Then
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Met a new word?'), findsOneWidget);
      expect(find.semantics.byLabel('Pause listening'), findsNothing);
    });

    testApp('Given search is open, '
        'When Escape is pressed, '
        'Then it makes way for the page', (tester) async {
      // Given
      final bench = await openApp(tester);
      await openSearch(tester, bench);

      // When
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, bench);

      // Then
      expect(find.byType(TextField), findsNothing);
      expect(find.semantics.byLabel('Pause listening'), findsOne);
    });

    testApp('Given search has been closed, '
        'When ⌘F is pressed, '
        'Then it opens again', (tester) async {
      // Given
      final bench = await openApp(tester);
      await openSearch(tester, bench);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, bench);

      // When
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle(tester, bench);

      // Then
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  group('Sliding a word aside:', () {
    /// The history is open, with "wry" above "gaunt".
    Future<Bench> openHistory(
      WidgetTester tester, {
      required Size size,
      required double text,
    }) async {
      final bench = await openApp(tester, size: size, text: text);
      await tester.runAsync(() async {
        await bench.companion.history.add('gaunt', 'thin and bony');
        await bench.companion.history.add('wry', 'dryly funny');
      });
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.bySemanticsLabel('Your words: 2'));
      await settle(tester, bench);
      await tester.pump(const Duration(seconds: 1));
      return bench;
    }

    /// Drags "wry" over [share] of the screen, where [bin] is to be in view,
    /// and lets go. Meanwhile nothing may break or flicker.
    Future<void> slide(
      WidgetTester tester, {
      required double share,
      required IconData bin,
    }) async {
      final width = tester.view.physicalSize.width;
      final hand = await tester.startGesture(
        tester.getCenter(find.text('wry')).translate(120, 0),
      );
      for (var i = 0; i < 20; i++) {
        await hand.moveBy(Offset(-width * share / 20, 0));
        await tester.pump(const Duration(milliseconds: 40));
        expect(tester.takeException(), isNull);
      }
      // Resting, so that it isn't taken for a flick.
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopRight(find.byIcon(bin)).dx, lessThan(width - 20));
      await hand.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull);
        // The others stay as they are, instead of arriving anew.
        final around = find.ancestor(
          of: find.text('gaunt'),
          matching: find.byType(Opacity),
        );
        expect(tester.widget<Opacity>(around.first).opacity, 1);
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    for (final (name, size, text) in screens) {
      testApp('Given the history on $name, '
          'When a word is slid a little, '
          'Then it goes back', (tester) async {
        // Given
        await openHistory(tester, size: size, text: text);

        // When
        await slide(tester, share: 0.25, bin: Icons.delete_outline);

        // Then
        expect(find.text('wry'), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsNothing);
      });

      testApp('Given the history on $name, '
          'When a word is slid far, '
          'Then it is removed', (tester) async {
        // Given
        await openHistory(tester, size: size, text: text);

        // When
        await slide(tester, share: 0.6, bin: Icons.delete);

        // Then
        expect(find.text('wry'), findsNothing);
        expect(find.text('gaunt'), findsOneWidget);
        expect(find.text('Removed “wry”'), findsOneWidget);
      });
    }
  });

  for (final (count, label) in [
    (0, '0'),
    (48, '48'),
    (999, '999'),
    (1000, '1k'),
    (1099, '1k'),
    (1100, '1.1k'),
    (1999, '1.9k'),
    (9999, '9.9k'),
    (10500, '10k'),
    (999999, '999k'),
    (2500000, '2.5m'),
  ]) {
    test('Given $count words, '
        'When the count is shortened, '
        'Then it is $label', () {
      // Given
      final words = count;

      // When
      final short = shortCount(words);

      // Then
      expect(short, label);
    });
  }

  for (final (width, text) in [(320.0, 2.0), (320.0, 1.0), (430.0, 1.0)]) {
    testApp('Given a page $width wide with text at ${text}x, '
        'When the words pile up, '
        'Then their count always fits', (tester) async {
      // Given
      final bench = await openApp(tester, size: Size(width, 800), text: text);
      final history = bench.companion.history;

      for (final count in [9, 995, 1230]) {
        // When
        await tester.runAsync(() async {
          for (var i = history.words.length; i < count; i++) {
            await history.add('word $i', 'gloss');
          }
        });
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        // Then
        expect(tester.takeException(), isNull);
        final label = find.textContaining(shortCount(count));
        expect(label, findsOneWidget);
        expect(
          tester.getRect(label).left,
          greaterThan(tester.getRect(find.text('Ana')).right),
        );
        expect(
          tester.getRect(label).right,
          lessThan(tester.getRect(find.byTooltip('Ana’s voice')).left),
        );
      }
    });
  }

  group('Voices:', () {
    Future<Bench> openVoices(
      WidgetTester tester, {
      Size size = const Size(360, 640),
      double text = 1,
    }) async {
      final bench = await openApp(tester, size: size, text: text);
      await tester.tap(find.byTooltip('Ana’s voice'));
      await settle(tester, bench);
      return bench;
    }

    Future<void> scrollDown(WidgetTester tester) async {
      await tester.drag(find.byType(ListView).last, const Offset(0, -300));
      await tester.pump(const Duration(seconds: 1));
    }

    /// Scrolls to [label] and taps it.
    Future<void> tapOn(WidgetTester tester, Bench bench, String label) async {
      await tester.scrollUntilVisible(
        find.text(label),
        80,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await settle(tester, bench);
    }

    testApp('Given the voices are open, '
        'When the reader scrolls down, '
        'Then the close button stays in reach', (tester) async {
      // Given
      await openVoices(tester);

      // When
      await scrollDown(tester);

      // Then
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
    });

    for (final (action, close)
        in <(String, Future<void> Function(WidgetTester))>[
          ('Close is tapped', (tester) => tester.tap(find.byTooltip('Close'))),
          (
            'the title is dragged down',
            (tester) =>
                tester.drag(find.text('Ana’s voice'), const Offset(0, 500)),
          ),
        ]) {
      testApp('Given the voices are open and scrolled, '
          'When $action, '
          'Then they close', (tester) async {
        // Given
        final bench = await openVoices(tester);
        await scrollDown(tester);

        // When
        await close(tester);
        await settle(tester, bench);

        // Then
        expect(find.text('Best available'), findsNothing);
        expect(find.byTooltip('Close'), findsNothing);
      });
    }

    for (final (name, size, text) in screens) {
      testApp('Given no voice has been picked on $name, '
          'When the voices are opened, '
          'Then they name the one in use', (tester) async {
        // Given
        final bench = await openApp(tester, size: size, text: text);

        // When
        await tester.tap(find.byTooltip('Ana’s voice'));
        await settle(tester, bench);

        // Then
        expect(find.text('Right now that’s Ava'), findsOneWidget);
      });

      testApp('Given the voices are open on $name, '
          'When one is picked, '
          'Then Ana introduces herself with it', (tester) async {
        // Given
        final bench = await openVoices(tester, size: size, text: text);

        // When
        await tapOn(tester, bench, 'Daniel');

        // Then
        expect(bench.mouth.choice, 'Daniel');
        expect(bench.said.single, contains('I’m Ana'));
        expect(bench.phase, Phase.listening);
      });

      testApp('Given the voices are open on $name, '
          'When the reader wants more of them, '
          'Then the settings open', (tester) async {
        // Given
        final bench = await openVoices(tester, size: size, text: text);

        // When
        await tapOn(tester, bench, 'Open settings');

        // Then
        expect(bench.mouth.settingsOpened, 1);
      });
    }
  });

  testApp('Given Ana is listening, '
      'When the reader says "let me spell it", '
      'Then she asks for the letters', (tester) async {
    // Given
    final bench = await openApp(tester, size: smallPhone, text: 2);

    // When
    await hear(tester, bench, Intent.dictate);

    // Then
    expect(find.text('Spell it for me, letter by letter'), findsOneWidget);
  });

  testApp('Given the start of a word has been spelled, '
      'When many letters follow, '
      'Then they all fit', (tester) async {
    // Given
    final bench = await openApp(tester, size: smallPhone, text: 2);
    await hear(tester, bench, Intent.dictate);
    await tester.runAsync(
      () => bench.hearLetters(
        const Decoding([], '', 9, spelling: Spelling('en', 0)),
      ),
    );

    // When
    await tester.runAsync(
      () => bench.hearLetters(
        const Decoding([], '', 9),
        const Decoding([], '', 9, spelling: Spelling('incomprehensibilit', 0)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Then
    expect(find.text('Keep spelling'), findsOneWidget);
    expect(find.text('i'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });
}
