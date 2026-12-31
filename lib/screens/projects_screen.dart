import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/companion_models.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/slate_widgets.dart';
import '../widgets/spawn_agent_sheet.dart';

/// The tree keeps desktop order. Only the shortcuts group sessions by activity.
class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({
    super.key,
    required this.controller,
    required this.onOpenHosts,
  });

  final AppController controller;
  final VoidCallback onOpenHosts;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  late final TextEditingController _searchCtrl;
  bool _activeCollapsed = false;
  bool _idleCollapsed = false;
  final _folded = <int>{};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _searchCtrl = TextEditingController(text: widget.controller.projectQuery);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openSpawn(
    BuildContext context,
    CompanionProject project, {
    CompanionWorktree? worktree,
  }) {
    showSpawnAgentSheet(
      context: context,
      controller: widget.controller,
      project: project,
      initialWorktree: worktree,
    );
  }

  Future<void> _confirmClosePane(
    BuildContext context,
    CompanionPane pane,
  ) async {
    final busy = pane.busy;
    final epoch = widget.controller.hostEpoch;
    if (!busy) {
      await widget.controller.closePane(pane);
      return;
    }
    final c = context.slate;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: c.overlay,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.lineStrong),
        ),
        title: Text(
          'Close ${pane.label}?',
          style: SlateTypography.title(c, size: 16),
        ),
        content: Text(
          'This stops the active session in ${pane.projectName}.',
          style: SlateTypography.body2(c),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(false),
            child: Text(
              'Cancel',
              style: SlateTypography.body(c).copyWith(color: c.text2),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dlgCtx).pop(true),
            child: Text(
              'Close',
              style: SlateTypography.body(
                c,
                weight: FontWeight.w600,
              ).copyWith(color: c.failed),
            ),
          ),
        ],
      ),
    );
    if (ok == true && mounted && epoch == widget.controller.hostEpoch) {
      await widget.controller.closePane(pane);
    }
  }

  _ProjectTree _buildTree(CompanionSnapshot snap, String query) {
    final byId = <int, CompanionProject>{
      for (final p in snap.projects) p.id: p,
    };
    final byNameLower = <String, CompanionProject>{
      for (final p in snap.projects) p.name.toLowerCase(): p,
    };
    final worktreeParentById = <int, (CompanionProject, CompanionWorktree)>{};
    for (final p in snap.projects) {
      for (final w in p.worktrees) {
        if (w.id > 0) {
          worktreeParentById[w.id] = (p, w);
        }
      }
    }

    final directPanes = <int, List<CompanionPane>>{};
    final worktreePanes = <int, Map<(int, String), List<CompanionPane>>>{};
    final orphanNodes = <int, _ActiveProjectNode>{};

    for (final pane in snap.panes) {
      CompanionProject? parent;
      CompanionWorktree? wt;

      // 1. Exact Desktop v0.3.20+ worktree linkage (`parent_project_id` + `worktree.id`).
      if (pane.parentProjectId != null) {
        parent = byId[pane.parentProjectId!];
        if (parent != null) {
          final known = worktreeParentById[pane.projectId];
          if (known?.$1.id == parent.id) wt = known?.$2;
          if (wt == null && pane.projectName.contains(' › ')) {
            final suffix = pane.projectName.split(' › ').last.trim();
            for (final w in parent.worktrees) {
              if (w.name == suffix) {
                wt = w;
                break;
              }
            }
          }
        }
      }

      // 2. Fallback: match by worktree id directly.
      if (parent == null && worktreeParentById.containsKey(pane.projectId)) {
        final pair = worktreeParentById[pane.projectId]!;
        parent = pair.$1;
        wt = pair.$2;
      }

      // 3. Match root project id.
      parent ??= byId[pane.projectId];

      // 4. Fallback for older desktops (<v0.3.20): `"Parent › worktree-name"`.
      if (parent == null && pane.projectName.contains(' › ')) {
        final parts = pane.projectName.split(' › ');
        final pName = parts.first.trim().toLowerCase();
        final wName = parts.last.trim();
        final found = byNameLower[pName];
        if (found != null) {
          parent = found;
          for (final w in found.worktrees) {
            if (w.name == wName) {
              wt = w;
              break;
            }
          }
          wt ??= CompanionWorktree(
            id: pane.projectId,
            name: wName,
            branch: pane.branch ?? '',
            status: pane.effectiveStatus,
          );
        }
      }

      if (parent != null) {
        if (wt != null) {
          worktreePanes
              .putIfAbsent(parent.id, () => {})
              .putIfAbsent((wt.id, wt.name), () => [])
              .add(pane);
        } else {
          directPanes.putIfAbsent(parent.id, () => []).add(pane);
        }
      } else {
        final synthetic = orphanNodes.putIfAbsent(
          pane.projectId,
          () => _ActiveProjectNode(
            project: CompanionProject(
              id: pane.projectId,
              name: pane.projectName,
              branch: pane.branch,
            ),
            directPanes: [],
            worktrees: [],
          ),
        );
        synthetic.directPanes.add(pane);
      }
    }

    bool paneMatches(CompanionPane p) {
      if (query.isEmpty) return true;
      return p.projectName.toLowerCase().contains(query) ||
          p.label.toLowerCase().contains(query) ||
          (p.signal?.label.toLowerCase().contains(query) ?? false) ||
          (p.activity?.model?.toLowerCase().contains(query) ?? false) ||
          (p.provider?.toLowerCase().contains(query) ?? false) ||
          (p.task?.toLowerCase().contains(query) ?? false) ||
          (p.profile?.toLowerCase().contains(query) ?? false) ||
          (p.branch?.toLowerCase().contains(query) ?? false);
    }

    bool worktreeMatches(CompanionWorktree w, List<CompanionPane> panes) {
      if (query.isEmpty) return true;
      return w.name.toLowerCase().contains(query) ||
          w.branch.toLowerCase().contains(query) ||
          panes.any(paneMatches) ||
          w.sessions.any((s) => s.title.toLowerCase().contains(query));
    }

    bool projectMatches(CompanionProject pr) {
      if (query.isEmpty) return true;
      return pr.name.toLowerCase().contains(query) ||
          (pr.branch?.toLowerCase().contains(query) ?? false) ||
          pr.sessions.any((s) => s.title.toLowerCase().contains(query)) ||
          pr.worktrees.any(
            (w) =>
                w.name.toLowerCase().contains(query) ||
                w.branch.toLowerCase().contains(query) ||
                w.sessions.any((s) => s.title.toLowerCase().contains(query)),
          );
    }

    final activeNodes = <_ActiveProjectNode>[];
    final idleProjects = <CompanionProject>[];

    for (final pr in snap.projects) {
      final rootPanes = directPanes[pr.id] ?? const <CompanionPane>[];
      final wtPaneMap =
          worktreePanes[pr.id] ?? const <(int, String), List<CompanionPane>>{};
      final hasAnyLive =
          rootPanes.isNotEmpty || wtPaneMap.values.any((l) => l.isNotEmpty);

      if (hasAnyLive || pr.active) {
        final selfMatch = projectMatches(pr);
        final filteredDirect = selfMatch
            ? rootPanes
            : rootPanes.where(paneMatches).toList();

        // Build worktree entries: known project worktrees + any fallback synthetic ones.
        final seenTrees = <(int, String)>{};
        final wtNodes = <_WorktreeNode>[];
        for (final wt in pr.worktrees) {
          seenTrees.add((wt.id, wt.name));
          final panes = wtPaneMap[(wt.id, wt.name)] ?? const <CompanionPane>[];
          if (query.isEmpty || selfMatch || worktreeMatches(wt, panes)) {
            wtNodes.add(
              _WorktreeNode(
                worktree: wt,
                panes: selfMatch ? panes : panes.where(paneMatches).toList(),
              ),
            );
          }
        }
        for (final entry in wtPaneMap.entries) {
          if (seenTrees.contains(entry.key)) continue;
          final panes = entry.value;
          final wt = CompanionWorktree(
            id: panes.first.projectId,
            name: entry.key.$2,
            branch: panes.first.branch ?? '',
            status: panes.first.effectiveStatus,
          );
          if (query.isEmpty || selfMatch || worktreeMatches(wt, panes)) {
            wtNodes.add(
              _WorktreeNode(
                worktree: wt,
                panes: selfMatch ? panes : panes.where(paneMatches).toList(),
              ),
            );
          }
        }
        if (selfMatch ||
            filteredDirect.isNotEmpty ||
            wtNodes.any((w) => w.panes.isNotEmpty)) {
          activeNodes.add(
            _ActiveProjectNode(
              project: pr,
              directPanes: filteredDirect,
              worktrees: wtNodes,
            ),
          );
        }
      } else if (projectMatches(pr)) {
        idleProjects.add(pr);
      }
    }

    for (final orphan in orphanNodes.values) {
      final matches =
          query.isEmpty ||
          orphan.project.name.toLowerCase().contains(query) ||
          orphan.directPanes.any(paneMatches);
      if (matches) {
        activeNodes.add(orphan);
      }
    }

    return _ProjectTree(activeNodes: activeNodes, idleProjects: idleProjects);
  }

  void _open(int id) {
    FocusManager.instance.primaryFocus?.unfocus();
    widget.controller.focusPane(id);
  }

  void _activity(ProjectSignal kind) {
    final ctrl = widget.controller;
    final epoch = ctrl.hostEpoch;
    final initial = ctrl.snapshot.panes.where((p) => p.signal == kind);
    if (initial.isEmpty) return;
    if (initial.length == 1) {
      _open(initial.first.id);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.slate.overlay,
      builder: (context) =>
          _ActivityList(controller: ctrl, epoch: epoch, kind: kind),
    );
  }

  void _filter(String text) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.controller.setProjectQuery(text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final ctrl = widget.controller;
    final host = ctrl.activeHost;
    final snap = ctrl.snapshot;
    if (_searchCtrl.text != ctrl.projectQuery) {
      _searchCtrl.value = TextEditingValue(
        text: ctrl.projectQuery,
        selection: TextSelection.collapsed(offset: ctrl.projectQuery.length),
      );
    }
    final query = ctrl.projectQuery.trim().toLowerCase();
    final selectedPaneId = ctrl.selectedPane?.id;

    final tree = _buildTree(snap, query);
    final active = tree.activeNodes;
    final idle = tree.idleProjects;
    final searching = query.isNotEmpty;
    final counts = <ProjectSignal, int>{};
    for (final pane in snap.panes) {
      final signal = pane.signal;
      if (signal != null) counts[signal] = (counts[signal] ?? 0) + 1;
    }

    final idleLength = _idleCollapsed && !searching ? 0 : idle.length;
    final empty = active.isEmpty && idle.isEmpty;

    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxHeight < 240;
        final activeLength = _activeCollapsed && !searching && !compact
            ? 0
            : active.length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact) ...[
                const SizedBox(height: 6),
                SlateTopHeader(
                  title: 'Projects',
                  hostName: host?.name ?? 'No host',
                  hostOnline: ctrl.phase == ConnectionPhase.connected,
                  hostReconnecting:
                      ctrl.phase == ConnectionPhase.connecting ||
                      ctrl.phase == ConnectionPhase.reconnecting,
                  onTapHost: widget.onOpenHosts,
                ),
                const SizedBox(height: 6),
              ],
              SlateTextField(
                controller: _searchCtrl,
                hint: 'Filter projects, worktrees & agents…',
                prefixIcon: PhosphorIconsRegular.magnifyingGlass,
                suffixIcon: ctrl.projectQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear filter',
                        onPressed: () {
                          _searchCtrl.clear();
                          _filter('');
                        },
                        icon: Icon(
                          PhosphorIconsRegular.x,
                          size: 15,
                          color: c.text3,
                        ),
                      ),
                compact: true,
                onChanged: _filter,
              ),
              if (!compact && (active.isNotEmpty || counts.isNotEmpty))
                _GroupHeader(
                  label: 'Active · ${active.length}',
                  collapsed: _activeCollapsed && !searching,
                  onToggle: searching || active.isEmpty
                      ? null
                      : () => setState(
                          () => _activeCollapsed = !_activeCollapsed,
                        ),
                  counts: counts,
                  onActivity: _activity,
                ),
              Expanded(
                child: empty
                    ? Center(
                        child: SingleChildScrollView(
                          child: Text(
                            searching
                                ? 'No matches for “${ctrl.projectQuery}”'
                                : 'No projects loaded',
                            style: SlateTypography.body2(c),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.only(bottom: 12),
                        itemCount:
                            activeLength + (idle.isEmpty ? 0 : 1 + idleLength),
                        itemBuilder: (context, index) {
                          if (index == activeLength) {
                            return _GroupHeader(
                              label: 'Idle · ${idle.length}',
                              collapsed: _idleCollapsed && !searching,
                              onToggle: searching
                                  ? null
                                  : () => setState(
                                      () => _idleCollapsed = !_idleCollapsed,
                                    ),
                            );
                          }
                          final node = index < activeLength
                              ? active[index]
                              : null;
                          final project =
                              node?.project ?? idle[index - activeLength - 1];
                          return _ProjectRow(
                            key: ValueKey(project.id),
                            project: project,
                            active: node,
                            folded: !searching && _folded.contains(project.id),
                            toggle: searching
                                ? null
                                : () => setState(() {
                                    if (!_folded.add(project.id)) {
                                      _folded.remove(project.id);
                                    }
                                  }),
                            selectedPaneId: selectedPaneId,
                            onTapPane: _open,
                            onClosePane: (p) => _confirmClosePane(context, p),
                            onSpawnProject: () => _openSpawn(context, project),
                            onSpawnWorktree: (wt) =>
                                _openSpawn(context, project, worktree: wt),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ProjectTree {
  const _ProjectTree({required this.activeNodes, required this.idleProjects});
  final List<_ActiveProjectNode> activeNodes;
  final List<CompanionProject> idleProjects;
}

class _ActiveProjectNode {
  _ActiveProjectNode({
    required this.project,
    required this.directPanes,
    required this.worktrees,
  });

  final CompanionProject project;
  final List<CompanionPane> directPanes;
  final List<_WorktreeNode> worktrees;

  Iterable<CompanionPane> get allPanes sync* {
    yield* directPanes;
    for (final w in worktrees) {
      yield* w.panes;
    }
  }
}

class _WorktreeNode {
  const _WorktreeNode({required this.worktree, required this.panes});

  final CompanionWorktree worktree;
  final List<CompanionPane> panes;
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.label,
    required this.collapsed,
    required this.onToggle,
    this.counts = const {},
    this.onActivity,
  });
  final String label;
  final bool collapsed;
  final VoidCallback? onToggle;
  final Map<ProjectSignal, int> counts;
  final ValueChanged<ProjectSignal>? onActivity;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            expanded: !collapsed,
            child: InkWell(
              onTap: onToggle,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Row(
                  children: [
                    if (onToggle != null)
                      Icon(
                        collapsed
                            ? PhosphorIconsRegular.caretRight
                            : PhosphorIconsRegular.caretDown,
                        size: 13,
                        color: c.text2,
                      ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SlateTypography.section(
                          c,
                        ).copyWith(color: c.text2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        for (final kind in ProjectSignal.values)
          if (counts.containsKey(kind))
            Tooltip(
              message: '${kind.label} · ${counts[kind]}',
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onActivity!(kind),
                child: SizedBox(
                  width: 48,
                  height: 44,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kind == ProjectSignal.running)
                          StatusGlyph(status: kind.status, size: 16)
                        else
                          Icon(
                            switch (kind) {
                              ProjectSignal.unread =>
                                PhosphorIconsRegular.checkCircle,
                              ProjectSignal.failed =>
                                PhosphorIconsRegular.xCircle,
                              _ => PhosphorIconsRegular.warningCircle,
                            },
                            size: 17,
                            color: c.statusTone(kind.status).$1,
                          ),
                        const SizedBox(width: 4),
                        Text(
                          '${counts[kind]}',
                          style: SlateTypography.data(
                            c,
                            size: 12,
                            weight: FontWeight.w600,
                            color: c.statusTone(kind.status).$1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({
    required this.controller,
    required this.epoch,
    required this.kind,
  });
  final AppController controller;
  final int epoch;
  final ProjectSignal kind;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final matches = controller.snapshot.panes
            .where((p) => controller.hostEpoch == epoch && p.signal == kind)
            .toList();
        final markAll =
            kind == ProjectSignal.unread &&
            matches.any(controller.actionableResult);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .72,
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: matches.length + (markAll ? 2 : 1),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return ListTile(
                    leading: StatusGlyph(status: kind.status, size: 19),
                    title: Text(
                      '${kind.label} · ${matches.length}',
                      style: SlateTypography.title(c, size: 16),
                    ),
                    trailing: IconButton(
                      tooltip: 'Close activity',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(PhosphorIconsRegular.x, size: 18),
                    ),
                  );
                }
                if (index > matches.length) {
                  return TextButton.icon(
                    icon: const Icon(PhosphorIconsRegular.checks, size: 18),
                    label: const Text('Mark all as read'),
                    onPressed: () async {
                      Navigator.pop(context);
                      for (final result in matches) {
                        if (controller.hostEpoch != epoch) return;
                        await controller.markSeen(result);
                      }
                    },
                  );
                }
                final p = matches[index - 1];
                return ListTile(
                  leading: AgentTile(agent: p.agentKey, size: 28),
                  title: Text(
                    p.projectName,
                    style: SlateTypography.body(c, weight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    p.displayTitle,
                    style: SlateTypography.body2(c),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    if (controller.hostEpoch == epoch &&
                        controller.snapshot.panes.any(
                          (v) =>
                              v.id == p.id &&
                              v.projectId == p.projectId &&
                              v.chat?['thread'] == p.chat?['thread'] &&
                              v.signal == kind,
                        )) {
                      controller.focusPane(p.id);
                    }
                    Navigator.pop(context);
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    super.key,
    required this.project,
    required this.active,
    required this.folded,
    required this.toggle,
    required this.selectedPaneId,
    required this.onTapPane,
    required this.onClosePane,
    required this.onSpawnProject,
    required this.onSpawnWorktree,
  });
  final CompanionProject project;
  final _ActiveProjectNode? active;
  final bool folded;
  final VoidCallback? toggle;
  final int? selectedPaneId;
  final ValueChanged<int> onTapPane;
  final ValueChanged<CompanionPane> onClosePane;
  final VoidCallback onSpawnProject;
  final ValueChanged<CompanionWorktree> onSpawnWorktree;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final node = active;
    final worktrees =
        node?.worktrees ??
        [
          for (final w in project.worktrees)
            _WorktreeNode(worktree: w, panes: const []),
        ];
    final expandable = (node?.directPanes.isNotEmpty ?? false) || worktrees.isNotEmpty;
    ProjectSignal? signal;
    if (node != null) {
      for (final pane in node.allPanes) {
        final value = pane.signal;
        if (value != null &&
            (signal == null || signal.priority > value.priority)) {
          signal = value;
        }
      }
    }
    Widget leaf(CompanionPane pane) => _SessionRow(
      pane: pane,
      selected: pane.id == selectedPaneId,
      onOpen: () => onTapPane(pane.id),
      onClose: () => onClosePane(pane),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 44,
              height: 44,
              child: InkWell(
                onTap: expandable ? toggle : onSpawnProject,
                child: Semantics(
                  label: project.name,
                  expanded: expandable ? !folded : null,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 16,
                        child: expandable
                            ? Icon(
                                folded
                                    ? PhosphorIconsRegular.caretRight
                                    : PhosphorIconsRegular.caretDown,
                                size: 12,
                                color: c.text3,
                              )
                            : null,
                      ),
                      const SizedBox(width: 3),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            PhosphorIconsFill.folderSimple,
                            size: 19,
                            color: node == null ? c.text3 : c.text2,
                          ),
                          if (signal != null)
                            Positioned(
                              right: -2,
                              bottom: -1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: c.statusTone(signal.status).$1,
                                  border: Border.all(
                                    color: c.window,
                                    width: 1.2,
                                  ),
                                ),
                                child: const SizedBox.square(dimension: 9),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: onSpawnProject,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          project.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SlateTypography.body(
                            c,
                            weight: node == null
                                ? FontWeight.w500
                                : FontWeight.w600,
                          ).copyWith(fontSize: 14),
                        ),
                      ),
                      if (project.branch?.isNotEmpty == true) ...[
                        const SizedBox(width: 6),
                        Icon(
                          PhosphorIconsRegular.gitBranch,
                          size: 13,
                          color: c.text3,
                        ),
                        const SizedBox(width: 3),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth:
                                MediaQuery.sizeOf(context).width.clamp(0, 500) *
                                .22,
                          ),
                          child: Text(
                            project.branch!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SlateTypography.data(c, color: c.text2),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            _ActionIcon(
              icon: PhosphorIconsRegular.plus,
              tooltip: 'New or resume agent in ${project.name}',
              onTap: onSpawnProject,
            ),
          ],
        ),
        if (!folded && expandable)
          _Branch(
            child: Column(
              children: [
                if (node != null)
                  for (final pane in node.directPanes) leaf(pane),
                for (final wt in worktrees) ...[
                  InkWell(
                    onTap: () => onSpawnWorktree(wt.worktree),
                    child: Row(
                      children: [
                        const SizedBox(width: 6),
                        Icon(
                          PhosphorIconsRegular.gitFork,
                          size: 15,
                          color: wt.panes.isNotEmpty ? c.accentText : c.text2,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            wt.worktree.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: SlateTypography.body(
                              c,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (wt.worktree.merged)
                          Text(
                            'merged',
                            style: SlateTypography.data(c, color: c.done),
                          ),
                        _ActionIcon(
                          icon: PhosphorIconsRegular.plus,
                          tooltip: 'New or resume in ${wt.worktree.name}',
                          onTap: () => onSpawnWorktree(wt.worktree),
                        ),
                      ],
                    ),
                  ),
                  if (wt.panes.isNotEmpty)
                    _Branch(
                      nested: true,
                      child: Column(
                        children: [for (final pane in wt.panes) leaf(pane)],
                      ),
                    ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Branch extends StatelessWidget {
  const _Branch({required this.child, this.nested = false});
  final Widget child;
  final bool nested;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(left: nested ? 13 : 27),
    padding: const EdgeInsets.only(left: 8),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: context.slate.line)),
    ),
    child: child,
  );
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    style: const ButtonStyle(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    icon: Icon(icon, size: 16, color: context.slate.text3),
  );
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.pane,
    required this.selected,
    required this.onOpen,
    required this.onClose,
  });
  final CompanionPane pane;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final account =
        pane.profile ??
        (pane.displayTitle == pane.label ? pane.provider : pane.label);
    final signal = pane.signal;
    final status = signal == ProjectSignal.waiting && pane.rateLimit != null
        ? 'Rate limited'
        : signal?.label;
    return Material(
      color: selected ? c.accentTint : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              const SizedBox(width: 6),
              AgentTile(agent: pane.agentKey, size: 23),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        pane.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SlateTypography.body(
                          c,
                          weight: selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      if (account != null || status != null)
                        Row(
                          children: [
                            if (account != null)
                              Flexible(
                                child: Text(
                                  account,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: SlateTypography.data(
                                    c,
                                    color: c.text2,
                                  ),
                                ),
                              ),
                            if (account != null && status != null)
                              Text(' · ', style: SlateTypography.body2(c)),
                            if (status != null)
                              Flexible(
                                child: Text(
                                  status,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: SlateTypography.body2(c).copyWith(
                                    color: c.statusTone(signal!.status).$1,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              if (pane.readOnly)
                const SizedBox(
                  width: 44,
                  child: Icon(Icons.lock_outline, size: 16),
                )
              else
                _ActionIcon(
                  icon: PhosphorIconsRegular.x,
                  tooltip: 'Close pane',
                  onTap: onClose,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
