import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/theme/slate_tokens.dart';
import 'package:ternarycode_mobile/widgets/slate_widgets.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance() + .05;
  final second = b.computeLuminance() + .05;
  return first > second ? first / second : second / first;
}

void main() {
  test('desktop canvases and chat surfaces have legible small labels', () {
    for (final c in [SlateColors.dark, SlateColors.light]) {
      expect(c.window.toARGB32(), c.isDark ? 0xff151517 : 0xfff3f2ed);
      expect(c.userBubble.toARGB32(), c.isDark ? 0xff262930 : 0xffe9e8e2);
      expect(c.composer.toARGB32(), c.isDark ? 0xff1b1c20 : 0xfffaf9f5);
      expect(c.accent.toARGB32(), c.isDark ? 0xff2e6be6 : 0xff1d5cbd);
      for (final bg in [
        c.window,
        c.sheet,
        c.raised,
        c.userBubble,
        c.composer,
        c.chrome,
        c.menu,
        c.inset,
      ]) {
        for (final fg in [c.text, c.text2, c.text3, c.accentText]) {
          expect(
            _contrast(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$fg on $bg',
          );
        }
      }
      expect(_contrast(c.onAccent, c.accent), greaterThanOrEqualTo(4.5));
    }
  });

  for (final (width, scale) in [
    (352.0, 1.0),
    (260.0, 1.0),
    (340.0, 1.6),
    (260.0, 2.0),
  ]) {
    testWidgets('quota column stays aligned at width $width, scale $scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SlateTheme.build(Brightness.dark),
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: width,
                  child: const Column(
                    children: [
                      SlateQuotaMeter(
                        label: '5h window',
                        usedPct: 100,
                        tokensLabel: '1.4M',
                        resetLabel: '13m',
                      ),
                      SlateQuotaMeter(
                        label: 'Weekly',
                        usedPct: 64,
                        tokensLabel: '8.9M',
                        resetLabel: '2d 5h',
                      ),
                      SlateQuotaMeter(
                        label: '5h window',
                        usedPct: 9,
                        tokensLabel: '210k',
                      ),
                      SlateQuotaMeter(
                        label: 'Weekly',
                        usedPct: 0,
                        tokensLabel: '0',
                        resetLabel: '23h 59m',
                      ),
                      SlateQuotaMeter(label: '5h window', tokensLabel: '95.0k'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final label in ['100%', '64%', '9%', '0%', '—']) {
        final text = find.text(label);
        final box = tester.widget<Text>(text);
        expect(box.textAlign, TextAlign.end);
        expect(tester.getTopRight(text).dx, closeTo(width, .1));
        expect(tester.getSize(text).height, lessThan(20 * scale));
      }
      final bars = tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bars.map((b) => b.value), [1, .64, .09, 0]);
      expect(
        find.text(width < scale * 165 ? '95.0k' : '95.0k tokens'),
        findsOneWidget,
      );
      expect(find.text('23h 59m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
