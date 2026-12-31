import 'package:flutter/material.dart';

import '../models/companion_models.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import 'slate_widgets.dart';

/// The settings list never changes height when accounts are opened.
class AccountSection extends StatelessWidget {
  const AccountSection({super.key, required this.controller});
  final AppController controller;

  void _open(BuildContext context) {
    final epoch = controller.hostEpoch;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.slate.sheet,
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: (MediaQuery.sizeOf(ctx).height * .87).clamp(300, 820),
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => controller.hostEpoch == epoch
                  ? _Accounts(controller.snapshot)
                  : const Center(child: Text('Computer changed')),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final snap = controller.snapshot;
    final profiles = snap.profiles;
    final hasAccounts = profiles.isNotEmpty;
    final agents = profiles.map((p) => p.agentKey).toSet().take(3).toList();
    return SlateCard(
      child: Column(
        children: [
          SlateRow(
            subtitleLines: 3,
            title: Text(
              'Accounts',
              style: SlateTypography.body(c, weight: FontWeight.w600),
            ),
            subtitle:
                !hasAccounts && controller.phase != ConnectionPhase.connected
                ? 'Waiting for the computer'
                : !hasAccounts
                ? 'No accounts configured on this computer'
                : [
                    '${snap.healthyProfileCount} of ${profiles.length} available',
                    if (profiles.any((p) => p.window5h != null))
                      '5h · ${formatTokens(snap.total5hTokens)} tokens',
                  ].join('\n'),
            trailing: hasAccounts
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (MediaQuery.sizeOf(context).width >= 350 &&
                          MediaQuery.textScalerOf(context).scale(12) <= 16)
                        for (final agent in agents)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: AgentTile(agent: agent, size: 23),
                          ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: c.text2,
                        size: 20,
                      ),
                    ],
                  )
                : null,
            onTap: hasAccounts ? () => _open(context) : null,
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
    );
  }
}

class _Accounts extends StatefulWidget {
  const _Accounts(this.snapshot);
  final CompanionSnapshot snapshot;

  @override
  State<_Accounts> createState() => _AccountsState();
}

class _AccountsState extends State<_Accounts> {
  final search = TextEditingController();
  String query = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final profiles = widget.snapshot.profiles;
    final matches = profiles.indexed.where((entry) {
      final p = entry.$2;
      return query.isEmpty ||
          [
            p.id,
            p.name,
            p.provider,
            p.accountHint,
            p.planType,
            p.statusPillLabel,
          ].whereType<String>().any((s) => s.toLowerCase().contains(query));
    }).toList();
    final tiny =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom <
        300;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                'Accounts & usage',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.title(c, size: 18),
              ),
            ),
            Text(
              '${matches.length} / ${profiles.length}',
              style: SlateTypography.data(c, size: 12),
            ),
            IconButton(
              tooltip: 'Close accounts',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (profiles.length > 4 || query.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onChanged: (s) => setState(() => query = s.trim().toLowerCase()),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Account or provider',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => setState(() {
                          search.clear();
                          query = '';
                        }),
                      ),
              ),
            ),
          ),
        if (!tiny)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 6,
              children: [
                const SlateSectionLabel('Failover order'),
                Text(
                  '${widget.snapshot.runningCount} running',
                  style: SlateTypography.data(c),
                ),
              ],
            ),
          ),
        Expanded(
          child: matches.isEmpty
              ? const Center(child: Text('No matching accounts'))
              : ListView.separated(
                  key: ValueKey(query),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  itemCount: matches.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final (index, profile) = matches[i];
                    return _AccountQuotaCard(rank: index + 1, profile: profile);
                  },
                ),
        ),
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
