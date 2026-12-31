import 'companion_models.dart';

/// Project once at the snapshot boundary so Projects, Live, the session picker,
/// history and the launch sheet agree on what can be opened independently.
extension ProjectNavigation on CompanionSnapshot {
  CompanionSnapshot forNavigation() {
    final byId = {for (final p in panes) p.id: p};
    final hidden = <int>{};
    final branches = <(int, String)>{};
    final additions = <int, List<Map<String, dynamic>>>{};
    final workerIds = <int>{};
    for (final parent in panes) {
      final agents = parent.chat?['agents'];
      if (agents is! List) continue;
      for (final task in agents.whereType<Map>()) {
        // Desktop sends worker-N even for inline agents omitted from panes.
        // Provider subagent keys and localized workspace labels are not IDs.
        final key = task['key'];
        if (task['native'] == true ||
            key is! String ||
            !key.startsWith('worker-')) {
          continue;
        }
        final id = int.tryParse(key.substring(7));
        if (id == null) continue;
        final child = byId[id];
        if (child != null &&
            (!child.readOnly || child.parentPane != parent.id)) {
          continue;
        }
        workerIds.add(id);
        final branch = task['branch'];
        if (branch is String && branch.isNotEmpty && parent.branch != branch) {
          branches.add((parent.rootProjectId, branch));
        }
      }
    }

    for (final child in panes) {
      final parent = byId[child.parentPane];
      // A writable branch session can also have parent_pane. Terminal
      // parents have no Agents sheet and need their own worker rows.
      if (!child.readOnly ||
          parent == null ||
          parent.chat == null ||
          parent.id == child.id) {
        continue;
      }
      hidden.add(child.id);
      if (workerIds.add(child.id)) {
        // Compatibility for hosts exposing a child pane before its task row.
        (additions[parent.id] ??= []).add({
          'key': 'worker-${child.id}',
          'title': child.displayTitle,
          'provider': child.provider,
          'label': child.effectiveStatusLabel,
          'branch': child.branch,
          'tone': switch (child.effectiveStatus) {
            'running' => 'live',
            'done' => 'done',
            'failed' => 'error',
            'needs_input' || 'rate_limited' => 'waiting',
            _ => 'quiet',
          },
          'response': child.output,
        });
      }
    }
    if (workerIds.isEmpty) return this;

    final occupied = <int>{};
    final delegated = <int>{};
    final visible = <CompanionPane>[];
    for (final pane in panes) {
      if (hidden.contains(pane.id)) {
        delegated.add(pane.projectId);
        continue;
      }
      occupied.add(pane.projectId);
      final extra = additions[pane.id];
      if (extra == null) {
        visible.add(pane);
      } else {
        final tasks = pane.chat?['agents'];
        visible.add(
          pane.copyWith(
            chat: {
              ...?pane.chat,
              'agents': [if (tasks is List) ...tasks, ...extra],
            },
          ),
        );
      }
    }

    bool keepSession(CompanionSession s) => !workerIds.contains(s.livePane);
    Iterable<CompanionWorktree> trees(CompanionProject project) sync* {
      for (final tree in project.worktrees) {
        final sessions = tree.sessions.where(keepSession).toList();
        final managed =
            delegated.contains(tree.id) ||
            sessions.length != tree.sessions.length ||
            branches.contains((project.id, tree.branch));
        // A checkout used for a manual session remains accessible. Never
        // guess ownership from a name like "tc/..." or a matching title.
        if (managed && !occupied.contains(tree.id) && sessions.isEmpty) {
          continue;
        }
        yield CompanionWorktree(
          id: tree.id,
          name: tree.name,
          branch: tree.branch,
          merged: tree.merged,
          status: tree.status,
          sessions: sessions,
        );
      }
    }

    return copyWith(
      panes: visible,
      projects: [
        for (final project in projects)
          CompanionProject(
            id: project.id,
            active: project.active,
            name: project.name,
            branch: project.branch,
            sessions: project.sessions.where(keepSession).toList(),
            worktrees: trees(project).toList(),
          ),
      ],
    );
  }
}
