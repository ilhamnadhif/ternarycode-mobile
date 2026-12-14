import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/slate_widgets.dart';

/// Screen 01 · Welcome & Pair (first-launch entry).
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.onScanQr,
    required this.onManualPair,
    required this.onTryDemo,
  });

  final VoidCallback onScanQr;
  final VoidCallback onManualPair;
  final VoidCallback onTryDemo;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return Scaffold(
      backgroundColor: c.window,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.48),
            radius: 0.86,
            colors: [Color.alphaBlend(c.accentTint, c.window), c.window],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewport) {
              final small = viewport.maxHeight < 700;
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: viewport.maxHeight, maxWidth: 448),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            const TernaryCodeMark(size: 36, radius: 9),
                            const SizedBox(width: 8),
                            Text('TernaryCode', style: SlateTypography.title(c, size: 19)),
                          ],
                        ),
                        SizedBox(height: small ? 12 : 28),
                        ExcludeSemantics(
                          child: TweenAnimationBuilder<double>(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 900),
                            curve: Curves.easeOutCubic,
                            tween: Tween(begin: 0, end: 1),
                            builder: (_, progress, _) => CustomPaint(
                              size: Size.fromHeight(small ? 130 : 214),
                              painter: _PairIllustration(c, progress),
                            ),
                          ),
                        ),
                        SizedBox(height: small ? 14 : 32),
                        Text('Pair with TernaryCode', style: SlateTypography.title(c, size: 28)),
                        const SizedBox(height: 10),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'On your computer, open '),
                              TextSpan(
                                text: 'Settings → Phone',
                                style: TextStyle(color: c.text, fontWeight: FontWeight.w600),
                              ),
                              const TextSpan(
                                text:
                                    ' and scan the code to follow your terminals and answer agents from here.',
                              ),
                            ],
                          ),
                          style: SlateTypography.body(
                            c,
                          ).copyWith(fontSize: 15, color: c.text2, height: 1.5),
                        ),
                        SizedBox(height: small ? 20 : 32),
                        SlateButton(
                          label: 'Scan QR code',
                          icon: PhosphorIconsRegular.qrCode,
                          height: 52,
                          expanded: true,
                          onPressed: onScanQr,
                        ),
                        const SizedBox(height: 10),
                        SlateButton(
                          label: 'Enter address & code',
                          icon: PhosphorIconsRegular.keyboard,
                          height: 50,
                          variant: SlateButtonVariant.secondary,
                          expanded: true,
                          onPressed: onManualPair,
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(PhosphorIconsRegular.shieldCheck, color: c.done, size: 16),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                'Keys stay in Android Keystore',
                                style: SlateTypography.body2(c),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: small ? 8 : 26),
                        TextButton.icon(
                          onPressed: onTryDemo,
                          icon: Icon(
                            PhosphorIconsRegular.playCircle,
                            size: 18,
                            color: c.accentText,
                          ),
                          label: Text(
                            'Preview interactive demo',
                            style: SlateTypography.body(
                              c,
                              weight: FontWeight.w600,
                            ).copyWith(color: c.accentText),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The same command on two displays, connected over the brand's dot lattice.
class _PairIllustration extends CustomPainter {
  _PairIllustration(this.c, this.progress);
  final SlateColors c;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = (size.width / 342).clamp(0.0, size.height / 200);
    canvas.translate((size.width - 342 * scale) / 2, (size.height - 200 * scale) / 2);
    canvas.scale(scale);
    final pen = Paint()..strokeCap = StrokeCap.round;
    void dot(double x, double y, double r, Color color) =>
        canvas.drawCircle(Offset(x, y), r, pen..color = color);
    void line(double x, double y, double length, Color color, [double width = 5]) =>
        canvas.drawLine(
          Offset(x, y),
          Offset(x + length, y),
          pen
            ..color = color
            ..strokeWidth = width,
        );
    void panel(Rect rect, double radius, Color edge, Color fill) {
      final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(shape, pen..color = edge);
      canvas.drawRRect(shape.deflate(1.5), pen..color = fill);
    }

    for (var x = 3.0; x <= 340; x += 16) {
      for (var y = 4.0; y < 200; y += 16) {
        dot(x, y, 1, c.accentText.withValues(alpha: 0.22));
      }
    }
    panel(const Rect.fromLTWH(12, 28, 228, 144), 14, c.lineStrong, c.sheet);
    panel(const Rect.fromLTWH(19, 54, 214, 111), 8, c.lineSubtle, c.inset);
    for (var i = 0; i < 3; i++) {
      dot(30 + i * 10, 42, 2.6, [c.failed, c.input, c.done][i]);
    }
    line(70, 42, 56, c.lineStrong, 3);
    for (final origin in [const Offset(36, 77), const Offset(260, 90)]) {
      if (origin.dx > 200) {
        panel(const Rect.fromLTWH(241, 54, 86, 138), 17, c.hBlue, c.sheet);
        line(274, 65, 20, c.lineStrong, 4);
        line(274, 183, 20, c.text3, 3);
      }
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      if (origin.dx > 200) canvas.scale(0.51);
      canvas.drawPath(
        Path()
          ..moveTo(0, -5)
          ..lineTo(6, 0)
          ..lineTo(0, 5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = c.accentText,
      );
      line(16, 0, 40, c.accentText);
      line(67, 0, 26, c.termCyan);
      line(0, 17, 19, c.termMag);
      line(30, 17, 51, c.text3);
      line(0, 34, 53, c.text3);
      line(65, 34, 13, c.input);
      line(0, 58, 66, c.done);
      line(0, 72, 32, c.lineStrong);
      canvas.restore();
    }
    final route = Path()
      ..moveTo(146, 136)
      ..cubicTo(217, 136, 195, 156, 263, 156);
    final path = route.computeMetrics().first;
    canvas.drawPath(
      path.extractPath(0, path.length * progress),
      Paint()
        ..color = c.hBlue
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
    final end = path.getTangentForOffset(path.length * progress)!.position;
    for (final p in [const Offset(146, 136), end]) {
      dot(p.dx, p.dy, 10, c.focusGlow);
      dot(p.dx, p.dy, 5, c.accentText);
    }
  }

  @override
  bool shouldRepaint(_PairIllustration oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.c != c;
}
