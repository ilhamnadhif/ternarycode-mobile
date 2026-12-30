import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../state/app_controller.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/slate_widgets.dart';

/// Screen 14 · Android Lock Screen & Notification Shade interactive preview.
class NotificationPreviewScreen extends StatelessWidget {
  const NotificationPreviewScreen({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final now = TimeOfDay.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    Widget previewAction(String label) => TextButton(
      onPressed: () => controller.showToast('Preview only — no session was changed.'),
      style: TextButton.styleFrom(foregroundColor: SlateColors.dark.accentText),
      child: Text(label),
    );

    return Scaffold(
      backgroundColor: SlateColors.dark.chrome,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$hh:$mm',
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 38,
                        height: 42 / 38,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -1.1,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: Color(0xFFEDEDF0),
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Android notification preview',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12.5,
                        color: Color(0xFFA1A1AA),
                      ),
                    ),
                  ],
                ),
              ),

              const Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 8),
                child: Text(
                  'Conversations & Alerts',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF97979F),
                  ),
                ),
              ),

              _AndroidNotifCard(
                urgent: true,
                meta: 'TernaryCode · storefront · 12s',
                title: 'Claude Code wants to run a command',
                body: r'$ npm test -- auth',
                actions: [
                  previewAction('Allow once'),
                  previewAction('Reject'),
                  previewAction('Review in app'),
                ],
              ),
              const SizedBox(height: 10),

              _AndroidNotifCard(
                meta: 'TernaryCode · api-gateway · 2m',
                title: 'claude1 hit its 5-hour limit',
                body: 'Resets in 14m · claude2 (12%) is ready',
                actions: [previewAction('Resume on claude2'), previewAction('Review in app')],
              ),

              const Padding(
                padding: EdgeInsets.fromLTRB(4, 14, 4, 8),
                child: Text(
                  'Silent · Background',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF97979F),
                  ),
                ),
              ),

              _AndroidNotifCard(
                quiet: true,
                meta: 'TernaryCode · Connected to ${controller.activeHost?.name ?? 'MacBook Pro'}',
                body:
                    '${controller.snapshot.panes.length} panes · ${controller.snapshot.waitingCount} waiting',
              ),

              const SizedBox(height: 24),
              SlateButton(
                label: 'Send real Android test notification',
                variant: SlateButtonVariant.primary,
                height: 40,
                expanded: true,
                onPressed: controller.sendTestApprovalNotification,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(10),
                    child: Ink(
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                      ),
                      child: const Center(
                        child: Text(
                          'Back to app',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFEDEDF0),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidNotifCard extends StatelessWidget {
  const _AndroidNotifCard({
    required this.meta,
    this.title,
    required this.body,
    this.actions = const [],
    this.urgent = false,
    this.quiet = false,
  });

  final String meta;
  final String? title;
  final String body;
  final List<Widget> actions;
  final bool urgent;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: quiet ? 10 : 13),
      decoration: BoxDecoration(
        color: quiet ? SlateColors.dark.window : SlateColors.dark.raised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: urgent ? SlateColors.dark.input.withValues(alpha: .32) : SlateColors.dark.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SvgPicture.asset('assets/brand/icon.svg', width: 15, height: 15),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    color: Color(0xFFA1A1AA),
                  ),
                ),
              ),
            ],
          ),
          if (title != null) ...[
            const SizedBox(height: 7),
            Text(
              title!,
              style: const TextStyle(
                fontFamily: 'Inter',
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFFF4F4F5),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            body,
            style: SlateTypography.data(
              SlateColors.dark,
              size: 11.5,
              color: const Color(0xFFA1A1AA),
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: actions),
          ],
        ],
      ),
    );
  }
}
