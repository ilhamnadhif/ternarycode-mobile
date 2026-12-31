import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ternarycode_mobile/services/apk_updater.dart';
import 'package:ternarycode_mobile/theme/slate_theme.dart';
import 'package:ternarycode_mobile/widgets/update_sheet.dart';

void main() {
  testWidgets('show verified status only after a verified download', (t) async {
    final updater = ApkUpdater();
    addTearDown(updater.dispose);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 568);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: SlateTheme.build(Brightness.dark),
        home: const Scaffold(body: SizedBox()),
      ),
    );
    for (final hasManifest in [false, true]) {
      final context = t.element(find.byType(Scaffold));
      showApkUpdateSheet(
        context: context,
        updater: updater,
        release: ApkReleaseInfo(
          hasUpdate: true,
          currentVersion: '0.6.0',
          latestVersion: '0.6.1',
          assetName: 'mobile.apk',
          apkDownloadUrl: 'https://example.invalid/mobile.apk',
          checksumsUrl: hasManifest
              ? 'https://example.invalid/SHA256SUMS.txt'
              : null,
          releaseUrl: 'https://example.invalid/',
        ),
        onToast: (_) {},
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.textContaining('SHA-256 verified'), findsNothing);
      expect(
        find.textContaining('Waiting for release checksums'),
        hasManifest ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Download & Install v0.6.1'),
        hasManifest ? findsOneWidget : findsNothing,
      );
      Navigator.of(t.element(find.byType(Scaffold))).pop();
      await t.pumpAndSettle();
    }
  });
}
