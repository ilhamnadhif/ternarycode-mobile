import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../state/app_controller.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/account_section.dart';
import '../widgets/slate_widgets.dart';
import '../widgets/update_sheet.dart';

/// Computer accounts and phone preferences share one scrollable tab.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.onOpenHosts,
    required this.onOpenShadePreview,
  });

  final AppController controller;
  final VoidCallback onOpenHosts;
  final VoidCallback onOpenShadePreview;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _checkingUpdate = false;

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final info = await widget.controller.checkForApkUpdates(silent: true);
    if (!mounted) return;
    setState(() => _checkingUpdate = false);
    await showApkUpdateSheet(
      context: context,
      updater: widget.controller.updater,
      release: info,
      onToast: widget.controller.showToast,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final ctrl = widget.controller;
    final host = ctrl.activeHost;
    final s = ctrl.settings;
    final pendingUpdate = ctrl.availableUpdate;
    final hasUpdate = pendingUpdate?.hasUpdate ?? false;
    final titleStyle = SlateTypography.body(c, weight: FontWeight.w500);

    Widget toggle(
      String label,
      String description,
      bool value,
      ValueChanged<bool> change, {
      bool first = false,
    }) => SlateRow(
      showTopDivider: !first,
      title: Text(label, style: titleStyle),
      subtitle: description,
      subtitleLines: 3,
      trailing: SlateSwitch(value: value, onChanged: change),
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Semantics(
              header: true,
              child: Text(
                'Settings',
                style: SlateTypography.title(c, size: 24),
              ),
            ),
            const SizedBox(height: 14),
            SlateCard(
              child: SlateRow(
                leading: Icon(
                  PhosphorIconsRegular.desktop,
                  size: 22,
                  color: c.text2,
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        host?.name ?? 'No paired computer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Icon(
                      Icons.circle,
                      size: 7,
                      color: ctrl.phase == ConnectionPhase.connected
                          ? c.done
                          : ctrl.showOfflineWall
                          ? c.failed
                          : c.input,
                    ),
                  ],
                ),
                subtitleLines: 3,
                monoSubtitle: host == null
                    ? 'Tap to pair'
                    : '${host.baseUrl} · ${host.via}',
                trailing: Icon(
                  PhosphorIconsRegular.caretDown,
                  size: 16,
                  color: c.text2,
                ),
                onTap: widget.onOpenHosts,
              ),
            ),
            const SizedBox(height: 10),
            AccountSection(controller: ctrl),
            const SizedBox(height: 20),
            const SlateSectionLabel('Appearance'),
            const SizedBox(height: 8),
            SlateSegmented<ThemeMode>(
              value: s.themeMode,
              items: const [
                (ThemeMode.dark, 'Dark', null),
                (ThemeMode.light, 'Light', null),
                (ThemeMode.system, 'System', null),
              ],
              onChanged: (mode) =>
                  ctrl.updateSettings(s.copyWith(themeMode: mode)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(child: SlateSectionLabel('Notifications')),
                TextButton(
                  onPressed: widget.onOpenShadePreview,
                  child: const Text('Preview'),
                ),
              ],
            ),
            SlateCard(
              child: Column(
                children: [
                  toggle(
                    'Agent requests',
                    'Review questions and approvals',
                    s.notifInput,
                    (v) => ctrl.updateSettings(s.copyWith(notifInput: v)),
                    first: true,
                  ),
                  toggle(
                    'Rate limit & failover',
                    'Get alerted when an account hits its limit',
                    s.notifLimit,
                    (v) => ctrl.updateSettings(s.copyWith(notifLimit: v)),
                  ),
                  toggle(
                    'Command failed',
                    'Non-zero exits and agent errors',
                    s.notifFailed,
                    (v) => ctrl.updateSettings(s.copyWith(notifFailed: v)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SlateSectionLabel('App & security'),
            const SizedBox(height: 8),
            SlateCard(
              child: Column(
                children: [
                  toggle(
                    'Background keep-alive',
                    'Stay connected while Android allows it',
                    s.keepAlive,
                    (v) => ctrl.updateSettings(s.copyWith(keepAlive: v)),
                    first: true,
                  ),
                  toggle(
                    'Haptic feedback',
                    'Vibrate on approval and stop',
                    s.haptics,
                    (v) => ctrl.updateSettings(s.copyWith(haptics: v)),
                  ),
                  toggle(
                    'Biometric unlock',
                    'Verify your identity before approval',
                    s.biometric,
                    (v) => ctrl.updateSettings(s.copyWith(biometric: v)),
                  ),
                  SlateRow(
                    showTopDivider: true,
                    title: Text('TernaryCode Mobile', style: titleStyle),
                    subtitleLines: 2,
                    monoSubtitle: hasUpdate
                        ? 'v${ctrl.appVersion} → v${pendingUpdate!.latestVersion}'
                        : 'v${ctrl.appVersion}',
                    trailing: SlateTag(
                      label: _checkingUpdate
                          ? 'Checking…'
                          : hasUpdate
                          ? 'Update'
                          : 'Check',
                    ),
                    onTap: hasUpdate
                        ? () => showApkUpdateSheet(
                            context: context,
                            updater: ctrl.updater,
                            release: pendingUpdate!,
                            onToast: ctrl.showToast,
                          )
                        : _checkUpdates,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (ctrl.isDemoMode) ...[
              SlateButton(
                label: 'Exit demo',
                icon: PhosphorIconsRegular.arrowLeft,
                variant: SlateButtonVariant.secondary,
                expanded: true,
                onPressed: ctrl.exitDemoMode,
              ),
              const SizedBox(height: 12),
            ],
            SlateButton(
              label: 'Unpair this device',
              icon: PhosphorIconsRegular.signOut,
              variant: SlateButtonVariant.danger,
              expanded: true,
              onPressed: ctrl.unpairActiveHost,
            ),
          ],
        ),
      ),
    );
  }
}
