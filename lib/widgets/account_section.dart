import 'package:flutter/material.dart';

import '../models/companion_models.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import 'slate_widgets.dart';

/// Account details expand in place so long profile lists don't bury phone settings.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key, required this.controller});

  final AppController controller;

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final controller = widget.controller;
    final snap = controller.snapshot;
    final profiles = snap.profiles;
    final hasAccounts = profiles.isNotEmpty;
    final expanded = hasAccounts && _expanded;
    final agents = profiles.map((p) => p.agentKey).toSet().take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlateCard(
          child: Column(
            children: [
              Semantics(
                expanded: hasAccounts ? expanded : null,
                child: SlateRow(
                  subtitleLines: 3,
                  title: Text(
                    'Accounts',
                    style: SlateTypography.body(c, weight: FontWeight.w600),
                  ),
                  subtitle:
                      !hasAccounts &&
                          controller.phase != ConnectionPhase.connected
                      ? 'Waiting for the computer'
                      : !hasAccounts
                      ? 'No accounts configured on this computer'
                      : [
                          '${snap.healthyProfileCount} of ${profiles.length} available',
                          if (profiles.any((p) => p.window5h != null))
                            '${formatTokens(snap.total5hTokens)} tokens in 5h',
                        ].join(' · '),
                  trailing: hasAccounts
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (MediaQuery.sizeOf(context).width >= 350 &&
                                MediaQuery.textScalerOf(context).scale(12) <=
                                    16)
                              for (final agent in agents)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: AgentTile(agent: agent, size: 23),
                                ),
                            Icon(
                              expanded ? Icons.expand_less : Icons.expand_more,
                              color: c.text2,
                              size: 20,
                            ),
                          ],
                        )
                      : null,
                  onTap: hasAccounts
                      ? () => setState(() => _expanded = !_expanded)
                      : null,
                ),
              ),
              if (hasAccounts)
                SlateRow(
                  showTopDivider: true,
                  title: Text(
                    'Failover mode',
                    style: SlateTypography.body(c, weight: FontWeight.w500),
                  ),
                  subtitle: snap.crossProvider
                      ? 'Across providers'
                      : 'Same provider only',
                  subtitleLines: 2,
                  trailing: SlateTag(
                    label: snap.failoverMode == 'auto' ? 'Automatic' : 'Ask me',
                  ),
                  onTap: controller.isDemoMode
                      ? controller.toggleDemoFailoverMode
                      : null,
                ),
            ],
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              const SlateSectionLabel('Failover order'),
              Text(
                '${snap.runningCount} running',
                style: SlateTypography.data(c),
              ),
            ],
          ),
          for (final (i, profile) in profiles.indexed) ...[
            const SizedBox(height: 8),
            _AccountQuotaCard(rank: i + 1, profile: profile),
          ],
        ],
      ],
    );
  }
}

class _AccountQuotaCard extends StatelessWidget {
  const _AccountQuotaCard({required this.rank, required this.profile});

  final int rank;
  final CompanionProfile profile;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final w5 = profile.window5h;
    final wk = profile.windowWeekly;

    return SlateCard(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, bounds) {
              // Android scales small fonts more than large ones. Measure at
              // the profile label's actual font size, not at the card width.
              final stacked =
                  bounds.maxWidth <
                  17 * MediaQuery.textScalerOf(context).scale(12.5);
              final details = [
                profile.provider,
                ?profile.planType?.toUpperCase(),
                ?profile.accountHint,
              ].where((s) => s.isNotEmpty).join(' · ');
              final summary = Text(
                details,
                maxLines: stacked ? 4 : 2,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.body2(c),
              );
              final status = StatusPill(
                status: profile.statusPillKey,
                label: profile.statusPillLabel,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AgentTile(agent: profile.agentKey, size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text('#$rank', style: SlateTypography.data(c)),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    profile.id,
                                    maxLines: stacked ? 2 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: SlateTypography.data(
                                      c,
                                      size: 12.5,
                                      weight: FontWeight.w600,
                                      color: c.text,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (!stacked && details.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              summary,
                            ],
                          ],
                        ),
                      ),
                      if (!stacked) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: bounds.maxWidth * .32,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: status,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (stacked) ...[
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      summary,
                    ],
                    const SizedBox(height: 6),
                    status,
                  ],
                ],
              );
            },
          ),
          if (w5 != null) ...[
            const SizedBox(height: 11),
            SlateQuotaMeter(
              label: w5.label,
              usedPct: w5.usedPct,
              tokensLabel: formatTokens(w5.tokens),
              resetLabel: formatResetCountdown(w5.resetsAtUnix),
            ),
          ],
          if (wk != null) ...[
            const SizedBox(height: 10),
            SlateQuotaMeter(
              label: wk.label,
              usedPct: wk.usedPct,
              tokensLabel: formatTokens(wk.tokens),
              resetLabel: formatResetCountdown(wk.resetsAtUnix),
            ),
          ],
          if (w5 == null && wk == null) ...[
            const SizedBox(height: 10),
            Text(
              'Usage: ${formatTokens(profile.tokensIn + profile.tokensOut)} tokens',
              style: SlateTypography.data(c),
            ),
          ],
        ],
      ),
    );
  }
}
