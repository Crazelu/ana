import 'package:ana/ui/credits_page.dart';
import 'package:ana/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const project =
      'https://github.com/CloudBytes-Academy/English-Dictionary-Open-Source';

  Future<void> openCredits(WidgetTester tester, {double text = 1}) async {
    // A file kept from an earlier test never arrives in the next.
    rootBundle.clear();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(theme: anaTheme(Brightness.light), home: const CreditsPage()),
    );
  }

  Future<void> open(WidgetTester tester, String row) async {
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
    // The text comes from a file.
    while (find.byType(Markdown).evaluate().isEmpty) {
      await tester.runAsync(() => Future<void>.delayed(Durations.short1));
      await tester.pumpAndSettle();
    }
  }

  /// Returns the addresses that a pretend browser is asked to open.
  List<Object?> pretendBrowser(WidgetTester tester, {bool works = true}) {
    final opened = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        opened.add((call.arguments as Map)['url']);
        return works;
      },
    );
    return opened;
  }

  Future<void> scrollToRelativeLink(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.textContaining('The code in this repository'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  /// All of the page's text, read by scrolling through it.
  Future<String> read(WidgetTester tester) async {
    final seen = <String>{};
    final list = find.byType(Scrollable).first;
    for (var before = -1.0; ;) {
      for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
        seen.add(w.text.toPlainText());
      }
      final at = tester.state<ScrollableState>(list).position.pixels;
      if (at == before) return seen.join('\n');
      before = at;
      await tester.drag(list, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
  }

  for (final (row, scale, credits) in [
    (
      'Dictionary',
      1.0,
      [
        'v2.1.1 by CloudBytes Academy',
        'Copyright (c) 2021 UberPython',
        'Project Gutenberg',
        'OPTED',
        'The Open English WordNet Team',
        'WordNet 3.1 Copyright 2011 by Princeton University',
        'OF MERCHANTABILITY OR FITNESS',
      ],
    ),
    ('Dictionary', 2.0, ['v2.1.1 by CloudBytes Academy']),
    (
      'Speech',
      1.0,
      [
        'NVIDIA NeMo',
        'sherpa-onnx',
        'Copyright (c) 2020-present Silero Team',
        'Copyright (c) Microsoft Corporation',
        'Permission is hereby granted',
      ],
    ),
  ]) {
    testWidgets('Given the credits with text at ${scale}x, '
        'When the reader opens $row, '
        'Then all are credited and no markdown shows', (tester) async {
      // Given
      await openCredits(tester, text: scale);

      // When
      await open(tester, row);
      final text = await read(tester);

      // Then
      for (final credit in credits) {
        expect(text, contains(credit));
      }
      expect(
        text,
        isNot(matches(RegExp(r'^#|\]\(|\| ---|`|^> ', multiLine: true))),
      );
    });
  }

  testWidgets('Given the dictionary’s credits, '
      'When the link to its project is tapped, '
      'Then that opens in the browser', (tester) async {
    // Given
    final opened = pretendBrowser(tester);
    await openCredits(tester);
    await open(tester, 'Dictionary');

    // When
    final link = find.textRange.ofSubstring('English-Dictionary-Open-Source');
    await tester.tapOnText(link.last);
    await tester.pumpAndSettle();

    // Then
    expect(opened, [project]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Given the project’s own license file, '
      'When a link relative to it is tapped, '
      'Then it opens where the project has it', (tester) async {
    // Given
    final opened = pretendBrowser(tester);
    await openCredits(tester);
    await open(tester, 'Dictionary');
    await scrollToRelativeLink(tester);

    // When
    await tester.tapOnText(find.textRange.ofSubstring('LICENSE').last);
    await tester.pumpAndSettle();

    // Then
    expect(opened, ['$project/blob/main/LICENSE']);
  });

  testWidgets('Given a phone that opens no links, '
      'When one is tapped, '
      'Then the reader is told', (tester) async {
    // Given
    pretendBrowser(tester, works: false);
    await openCredits(tester);
    await open(tester, 'Dictionary');
    await scrollToRelativeLink(tester);

    // When
    await tester.tapOnText(find.textRange.ofSubstring('LICENSE').last);
    await tester.pumpAndSettle();

    // Then
    expect(find.text("The link didn't open."), findsOneWidget);
  });
}
