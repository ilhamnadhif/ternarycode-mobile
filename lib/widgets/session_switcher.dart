import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/companion_models.dart';
import '../screens/repository_screen.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import 'slate_widgets.dart';

class SessionHeader extends StatelessWidget {
  const SessionHeader({
    super.key,
    required this.controller,
    required this.pane,
    required this.onHosts,
    required this.onProjects,
    required this.onSwitch,
    this.onSpawn,
  });

  final AppController controller;
  final CompanionPane pane;
  final VoidCallback onHosts, onProjects, onSwitch;
  final VoidCallback? onSpawn;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final online = controller.phase == ConnectionPhase.connected;
    final host = controller.activeHost;
    final latency = host?.latencyMs;
    final name = host?.name ?? 'No host';
    final prefix = '${host?.hostOs} · ';
    final narrow = MediaQuery.sizeOf(context).width < 365;
    final chat = pane.chat != null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: chat ? 2 : 4),
      child: Row(
        children: [
          if (pane.chat?['repository'] == true && !pane.readOnly)
            IconButton(
              tooltip: 'Git history and CI/CD',
              onPressed: () {
                final epoch = controller.hostEpoch;
                Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => RepositoryScreen(controller: controller, pane: pane, epoch: epoch),
                ));
              },
              icon: Icon(PhosphorIconsRegular.gitBranch, color: c.text2, size: 22),
            )
          else Tooltip(
            message: 'Open projects',
            child: InkWell(
              onTap: onProjects,
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 56,
                height: 56,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ProjectAvatar(name: pane.projectName, size: 30),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${controller.snapshot.panes.length} active',
                        style: SlateTypography.data(c, size: 10.5, color: c.accentText),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: 'Switch session',
              child: InkWell(
                onTap: onSwitch,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    pane.projectName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: SlateTypography.title(c, size: 16),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Icon(PhosphorIconsRegular.caretDown, color: c.accentText, size: 13),
                              ],
                            ),
                            Text(
                              pane.displayTitle,
                              maxLines: chat ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: SlateTypography.body2(c),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          Tooltip(
            message: 'Switch computer: $name',
            child: InkWell(
              onTap: onHosts,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                width: narrow ? 48 : (MediaQuery.sizeOf(context).width * 0.25).clamp(90, 148),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(PhosphorIconsFill.circle, size: 7, color: online ? c.done : c.input),
                        const SizedBox(width: 4),
                        if (narrow)
                          Icon(PhosphorIconsRegular.desktop, size: 20, color: c.text2)
                        else
                          Flexible(
                            child: Text(
                              name.startsWith(prefix) ? name.substring(prefix.length) : name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: SlateTypography.data(c, size: 10.5, color: c.text2),
                            ),
                          ),
                      ],
                    ),
                    if (!narrow)
                      Text(
                        !online
                            ? 'Reconnecting'
                            : latency == null
                            ? host?.via ?? 'Online'
                            : '${host?.hostOs ?? 'Host'} · $latency ms',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SlateTypography.data(c, size: 10, color: c.text3),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (onSpawn != null)
            IconButton(
              tooltip: 'New or resume agent',
              onPressed: onSpawn,
              icon: Icon(PhosphorIconsRegular.plusCircle, size: 24, color: c.accentText),
            ),
        ],
      ),
    );
  }
}

/// A live list, not a snapshot: a closed pane can't be selected from stale results.
class SessionSwitcher extends StatefulWidget {
  const SessionSwitcher({super.key, required this.controller, required this.hasDraft});
  final AppController controller;
  final bool Function(int id) hasDraft;

  @override
  State<SessionSwitcher> createState() => _SessionSwitcherState();
}

class _SessionSwitcherState extends State<SessionSwitcher> {
  final _query = TextEditingController();
  bool _urgentOnly = false;
  late final _hostEpoch = widget.controller.hostEpoch;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final ctrl = widget.controller;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: inset > 0 ? 1 : 0.78,
          child: ListenableBuilder(
            listenable: ctrl,
            builder: (context, _) {
              final query = _query.text.toLowerCase().trim();
              final snap = ctrl.snapshot;
              final panes = snap.panes.where((p) {
                if (ctrl.hostEpoch != _hostEpoch || (_urgentOnly && !p.isUrgent)) return false;
                return query.isEmpty ||
                    [
                      p.projectName,
                      p.displayTitle,
                      p.label,
                      p.branch,
                      p.profile,
                      p.provider,
                      p.activity?.model,
                      p.effectiveStatusLabel,
                      p.signal?.label,
                    ].whereType<String>().any((s) => s.toLowerCase().contains(query));
              }).toList();
              return CustomScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    sliver: SliverList.list(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Switch session',
                                style: SlateTypography.title(c, size: 20),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close session list',
                              icon: const Icon(PhosphorIconsRegular.x),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                        SlateTextField(
                          controller: _query,
                          hint: 'Project, task, model or branch',
                          prefixIcon: PhosphorIconsRegular.magnifyingGlass,
                          onChanged: (_) => setState(() {}),
                          suffixIcon: query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(PhosphorIconsRegular.x, size: 16),
                                  onPressed: () => setState(_query.clear),
                                ),
                        ),
                        const SizedBox(height: 12),
                        SlateSegmented<bool>(
                          value: _urgentOnly,
                          items: [
                            (false, 'All', snap.panes.length),
                            (true, 'Needs you', snap.urgentSessionCount),
                          ],
                          onChanged: (value) => setState(() => _urgentOnly = value),
                        ),
                      ],
                    ),
                  ),
                  if (panes.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          query.isEmpty ? 'Nothing waiting for you' : 'No matching sessions',
                          style: SlateTypography.body(c),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: panes.length,
                    itemBuilder: (context, index) {
                      final p = panes[index];
                      final selected = ctrl.selectedPane?.id == p.id;
                      return Semantics(
                        selected: selected,
                        button: true,
                        child: Material(
                          color: selected ? c.accentTint : Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              if (ctrl.hostEpoch == _hostEpoch &&
                                  ctrl.snapshot.panes.any((v) => v.id == p.id)) {
                                ctrl.focusPane(p.id);
                              }
                              Navigator.pop(context);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                              child: Row(
                                children: [
                                  AgentTile(agent: p.agentKey, size: 34),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                p.projectName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: SlateTypography.title(c, size: 14),
                                              ),
                                            ),
                                            if (widget.hasDraft(p.id))
                                              Text(
                                                'Draft',
                                                style: SlateTypography.data(c, color: c.accentText),
                                              ),
                                            const SizedBox(width: 8),
                                            StatusGlyph(status: p.effectiveStatus),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          p.displayTitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: SlateTypography.body(c).copyWith(color: c.text2),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          [
                                            p.signal == ProjectSignal.unread ? 'Unread' : p.effectiveStatusLabel,
                                            ?p.profile,
                                            ?p.activity?.model,
                                            ?p.branch,
                                          ].join(' · '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: SlateTypography.data(c),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
