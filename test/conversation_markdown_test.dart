import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/widgets/conversation_markdown.dart';
import 'fixtures/rich_reply.dart';

Future<void> _render(
  WidgetTester tester,
  String message, {
  double scale = 1,
  Brightness brightness = Brightness.dark,
  bool compact = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: SlateTheme.build(brightness),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SingleChildScrollView(
            child: SizedBox(
              width: 288,
              child: ConversationMarkdown(message, compact: compact),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('directions follow the first text in the paragraph', () {
    expect(messageDirection('مرحبا بالعالم'), TextDirection.rtl);
    expect(messageDirection('👩🏽‍💻 ١٢. مرحبا'), TextDirection.rtl);
    expect(messageDirection('١٢. Status'), TextDirection.ltr);
    expect(messageDirection('🇮🇩 ✅'), TextDirection.ltr);
    expect(messageDirection('**שלום עולם**'), TextDirection.rtl);
    expect(messageDirection('中文测试'), TextDirection.ltr);
    expect(messageDirection('Status · العربية'), TextDirection.ltr);
  });

  for (final theme in Brightness.values) {
    testWidgets(
      'rich Markdown in $theme preserves scripts, table, symbols and code at 200%',
      (tester) async {
        await _render(
          tester,
          richReply,
          scale: 2,
          brightness: theme,
          compact: theme == Brightness.light,
        );
        expect(find.byType(Table), findsOneWidget);
        expect(find.byTooltip('Copy code'), findsOneWidget);
        final spans = tester
            .widgetList<SelectableText>(find.byType(SelectableText))
            .map((widget) => widget.data ?? widget.textSpan!.toPlainText())
            .join('\n');
        for (final text in [
          '█████████░',
          '✅',
          '项目文件',
          'الصور',
          '文档',
          '日本語',
          '한국어',
          'हिन्दी',
          'ไทย',
          '👩🏽‍💻',
          '🇮🇩',
        ]) {
          expect(spans, contains(text));
        }
        final arabic = find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.data ?? w.textSpan!.toPlainText()).startsWith('تم حفظ'),
        );
        expect(Directionality.of(tester.element(arabic)), TextDirection.rtl);
        final code = find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              (w.data ?? w.textSpan!.toPlainText()).startsWith('final folder'),
        );
        expect(Directionality.of(tester.element(code)), TextDirection.ltr);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('copy code preserves punctuation and non-ASCII characters', (
    tester,
  ) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const snippet = 'if (x < 5 && y > 3) { print("测试 👨‍👩‍👦"); }';
    await _render(tester, '```dart\n$snippet\n```');
    await tester.tap(find.byTooltip('Copy code'));
    await tester.pump();
    expect(copied, snippet);
  });
  testWidgets(
    'streaming a partial fence and an external image does not download anything',
    (tester) async {
      await _render(
        tester,
        '![Diagram](https://example.invalid/a.png)\n\n```unknown\nשלום',
      );
      expect(find.byType(Image), findsNothing);
      expect(find.text('Diagram'), findsOneWidget);
      expect(find.byTooltip('Copy code'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
