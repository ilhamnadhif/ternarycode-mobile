import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/models/companion_models.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/widgets/terminal_view.dart';

String numbered(int from, int to) => [for (var i = from; i <= to; i++) 'line $i'].join('\n');

void main() {
  late List<int> asked;
  late PaneHistory? Function(int lines) answer;

  Future<void> pump(WidgetTester tester, {String? output, int paneId = 1}) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      theme: SlateTheme.build(Brightness.dark),
      home: Scaffold(
        body: TerminalOutputView(
          paneId: paneId,
          output: output ?? numbered(156, 200),
          loadHistory: (lines) async {
            asked.add(lines);
            return answer(lines);
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder scroller() => find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical);

  ScrollPosition position(WidgetTester tester) =>
      tester.widget<SingleChildScrollView>(scroller()).controller!.position;

  /// Up until the view asks for earlier output (at most a few drags).
  Future<void> upUntilAsked(WidgetTester tester) async {
    final before = asked.length;
    for (var i = 0; i < 8 && asked.length == before; i++) {
      await tester.drag(scroller(), const Offset(0, 300));
      await tester.pumpAndSettle();
    }
  }

  Future<void> toTop(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.drag(scroller(), const Offset(0, 600));
      await tester.pumpAndSettle();
    }
  }

  setUp(() {
    asked = [];
    answer = (_) => PaneHistory(text: numbered(1, 200), lines: 200, more: false, source: 'terminal');
  });

  testWidgets('the top of the live output reads the earlier lines, in place', (tester) async {
    await pump(tester);
    expect(find.text('line 200'), findsOneWidget, reason: 'starts at the end');
    expect(find.text('line 1'), findsNothing);
    await upUntilAsked(tester);
    expect(asked, [3000]);
    expect(find.text('Earlier output, from the start'), findsOneWidget);
    // Not thrown to the start: the lines read before stay where they were.
    expect(find.text('line 156'), findsOneWidget);
    expect(tester.getTopLeft(find.text('line 156')).dy, lessThan(200));
    expect(position(tester).pixels, greaterThan(155 * 10));
    await toTop(tester);
    expect(find.text('line 1'), findsOneWidget, reason: 'the start of the answer');
    expect(asked, [3000], reason: 'everything was sent: not asked again');

    // Down to the end: the live output again.
    for (var i = 0; i < 12; i++) {
      await tester.drag(scroller(), const Offset(0, -900));
      await tester.pumpAndSettle();
    }
    expect(find.text('Earlier output, from the start'), findsNothing);
    expect(find.text('line 200'), findsOneWidget);
  });

  testWidgets('Live leaves the earlier output', (tester) async {
    await pump(tester);
    await toTop(tester);
    expect(find.text('Live'), findsOneWidget);
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(find.text('Earlier output, from the start'), findsNothing);
    expect(find.text('line 200'), findsOneWidget);
    expect(position(tester).pixels, position(tester).maxScrollExtent);
  });

  testWidgets("a full-screen agent's conversation, and more on the next top", (tester) async {
    answer = (lines) => lines == 3000
        ? PaneHistory(text: numbered(1001, 1200), lines: 200, more: true, source: 'transcript')
        : PaneHistory(text: numbered(1, 1200), lines: 1200, more: false, source: 'transcript');
    await pump(tester);
    await upUntilAsked(tester);
    expect(asked, [3000]);
    expect(find.text('The conversation · scroll up for more'), findsOneWidget);
    await toTop(tester);
    await toTop(tester);
    expect(asked, [3000, 10000]);
    expect(find.text("The conversation, from the agent's own log"), findsOneWidget);
    await toTop(tester);
    for (var i = 0; i < 30 && find.text('line 1').evaluate().isEmpty; i++) {
      await tester.drag(scroller(), const Offset(0, 3000));
      await tester.pumpAndSettle();
    }
    expect(find.text('line 1'), findsOneWidget);
  });

  testWidgets('no scrollback yet: the live output stays', (tester) async {
    answer = (_) => PaneHistory(text: numbered(156, 200), lines: 45, more: false, source: 'terminal');
    await pump(tester);
    await toTop(tester);
    expect(asked, [3000]);
    expect(find.text('Earlier output, from the start'), findsNothing);
    expect(find.text('Loading earlier output…'), findsNothing);
    // Not asked again on every scroll.
    await tester.drag(scroller(), const Offset(0, -300));
    await tester.pumpAndSettle();
    await toTop(tester);
    expect(asked, [3000]);
  });

  testWidgets('another pane starts from its live output', (tester) async {
    await pump(tester);
    await toTop(tester);
    expect(find.text('line 1'), findsOneWidget);
    await pump(tester, paneId: 2, output: numbered(500, 545));
    expect(find.text('line 545'), findsOneWidget);
    expect(find.text('line 1'), findsNothing);
    expect(find.text('Earlier output, from the start'), findsNothing);
  });

  testWidgets('the output shrinking on its own does not open earlier output', (tester) async {
    await pump(tester, output: numbered(1, 30));
    // The agent clears most of its screen: the view moves up, not the user.
    await pump(tester, output: numbered(1, 3));
    await pump(tester, output: numbered(1, 30));
    await pump(tester, output: numbered(1, 2));
    expect(asked, isEmpty);
    expect(find.text('Earlier output, from the start'), findsNothing);
  });

  testWidgets('a short live output: earlier output by a tap', (tester) async {
    await pump(tester, output: numbered(196, 200));
    expect(position(tester).maxScrollExtent, 0, reason: 'nothing to scroll');
    await tester.tap(find.text('Earlier output'));
    await tester.pumpAndSettle();
    expect(asked, [3000]);
    expect(find.text('Earlier output, from the start'), findsOneWidget);
    expect(find.text('line 200'), findsOneWidget, reason: 'at the end, where the live output was');
    expect(find.text('Live'), findsOneWidget, reason: 'the way back shows');
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    expect(find.text('Earlier output, from the start'), findsNothing);
    expect(find.text('Earlier output'), findsOneWidget);
  });
}
