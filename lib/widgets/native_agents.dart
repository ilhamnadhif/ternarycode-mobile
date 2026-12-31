part of 'native_workspace.dart';

bool _agentRunning(Json task) => task['tone'] == 'live';
bool _agentPending(Json task) =>
    _agentRunning(task) ||
    task['tone'] == 'waiting' ||
    const {
      'asking_parent',
      'needs_input',
      'ready',
      'queued',
      'retrying',
      'paused',
    }.contains(task['state']);

String _agentDuration(int seconds) {
  final h = seconds ~/ 3600;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0
      ? '$h:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}'
      : '${seconds ~/ 60}:${two(seconds % 60)}';
}

String _agentName(Json task) => (task['title'] as String? ?? '').trim().isEmpty
    ? task['kind'] ?? 'Agent'
    : task['title'];

String _agentMeta(Json task) {
  final key = task['key'] as String;
  final id = key.startsWith('worker-') ? key.substring(7) : '';
  return [
    if (id.isNotEmpty) '#$id',
    _providerName(task['provider'] ?? 'Agent'),
    task['workspace'] ?? task['kind'],
    if (task['seconds'] is int) _agentDuration(task['seconds']),
  ].where((s) => s != null && s != '').join(' · ');
}

// Follow the desktop ordering. A parent can be absent, already finished,
// or part of a cycle. Each key still needs exactly one reachable row.
List<Json> _agentOrder(List<Json> all, bool pending) {
  final tasks = all.where((t) => _agentPending(t) == pending);
  final children = <String, List<Json>>{};
  final roots = <Json>[];
  for (final t in tasks) {
    final parent = t['parent_key'];
    if (parent == null) {
      roots.add(t);
    } else {
      (children[parent] ??= []).add(t);
    }
  }
  final stack = [...tasks, ...roots];
  final seen = <String>{};
  final result = <Json>[];
  while (stack.isNotEmpty) {
    final t = stack.removeLast();
    if (!seen.add(t['key'])) continue;
    result.add(t);
    stack.addAll(children.remove(t['key']) ?? const []);
  }
  return result;
}

extension _Agents on _WorkspaceState {
  void showAgents() {
    panel<void>(
      (current) => _AgentsPanel(rows(current.chat?['agents'])),
      height: .87,
    );
  }
}

class _AgentsPanel extends StatefulWidget {
  const _AgentsPanel(this.agents);
  final List<Json> agents;
  @override
  State<_AgentsPanel> createState() => _AgentsPanelState();
}

class _AgentsPanelState extends State<_AgentsPanel> {
  final search = TextEditingController();
  List<String> pages = const [];
  int index = 0;
  SlateColors get c => context.slate;
  final scroller = ScrollController();

  @override
  void dispose() {
    search.dispose();
    scroller.dispose();
    super.dispose();
  }

  void open(List<Json> visible, Json task) {
    FocusScope.of(context).unfocus();
    setState(() {
      pages = visible.map((t) => t['key'] as String).toList();
      index = pages.indexOf(task['key']);
    });
  }

  void back() => setState(() => pages = const []);

  Widget agentRow(Json task, VoidCallback onTap) {
    final depth = (task['depth'] as int? ?? 1) - 1;
    final indent = depth.clamp(task['parent_key'] == null ? 0 : 1, 3);
    final compact =
        MediaQuery.sizeOf(context).width < 380 ||
        MediaQuery.textScalerOf(context).scale(13) > 15;
    final ink = _agentColor(c, task);
    final label = task['label'] as String? ?? 'Unknown';
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16 + 12.0 * indent, 11, 10, 11),
        child: Row(
          children: [
            if (indent > 0)
              Icon(
                Icons.subdirectory_arrow_right_rounded,
                size: 16,
                color: c.text3,
              ),
            AgentTile(agent: task['provider'] ?? '', size: 20, plain: true),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _agentName(task),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: c.text,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (compact) ...[
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: ink),
                          ),
                        ),
                        Text(
                          ' · ',
                          style: TextStyle(fontSize: 12, color: c.text3),
                        ),
                      ],
                      Expanded(
                        child: Text(
                          _agentMeta(task),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.text2),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _statusIcon(c, task['tone']),
            if (!compact) ...[
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 86),
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontSize: 12),
                ),
              ),
            ],
            Icon(Icons.chevron_right_rounded, size: 19, color: c.text3),
          ],
        ),
      ),
    );
  }

  Widget list() {
    final query = search.text.trim().toLowerCase();
    final results = widget.agents
        .where(
          (t) => [
            _agentName(t),
            _agentMeta(t),
            t['label'],
            t['model'],
            t['branch'],
          ].join(' ').toLowerCase().contains(query),
        )
        .toList();
    final active = _agentOrder(results, true);
    final history = _agentOrder(results, false);
    final visible = [...active, ...history];
    final entries = <Object>[
      if (active.isNotEmpty) ...['In progress · ${active.length}', ...active],
      if (history.isNotEmpty) ...['History · ${history.length}', ...history],
    ];
    return LayoutBuilder(
      builder: (ctx, box) => Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'Agents',
                  style: SlateTypography.title(c, size: 18),
                ),
              ),
              IconButton(
                tooltip: 'Close agents',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          if ((widget.agents.length > 5 || query.isNotEmpty) &&
              box.maxHeight > 115)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: TextField(
                controller: search,
                onChanged: (_) {
                  if (scroller.hasClients) scroller.jumpTo(0);
                  setState(() {});
                },
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Find agent, model or status',
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(search.clear),
                        ),
                ),
              ),
            ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Text(
                      query.isEmpty ? 'No agents' : 'No matching agents',
                    ),
                  )
                : ListView.builder(
                    controller: scroller,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: entries.length,
                    itemBuilder: (ctx, i) {
                      final entry = entries[i];
                      if (entry is String) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
                          child: Text(
                            entry,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: c.text2,
                            ),
                          ),
                        );
                      }
                      final task = entry as Json;
                      return agentRow(task, () => open(visible, task));
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = pages.isNotEmpty;
    return PopScope(
      canPop: !detail,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && detail) back();
      },
      child: IndexedStack(
        index: detail ? 1 : 0,
        children: [
          list(),
          if (detail)
            _AgentPages(
              pages: pages,
              initial: index,
              onBack: back,
              agents: widget.agents,
            ),
        ],
      ),
    );
  }
}

Color _agentColor(SlateColors c, Json task) => switch (task['tone']) {
  'live' => c.running,
  'error' => c.failed,
  'done' => c.done,
  'waiting' => c.input,
  _ => c.text2,
};

class _AgentPages extends StatefulWidget {
  const _AgentPages({
    required this.pages,
    required this.initial,
    required this.onBack,
    required this.agents,
  });
  final List<String> pages;
  final int initial;
  final VoidCallback onBack;
  final List<Json> agents;
  @override
  State<_AgentPages> createState() => _AgentPagesState();
}

class _AgentPagesState extends State<_AgentPages> {
  late int index = widget.initial;
  late final PageController controller = PageController(
    initialPage: index,
    keepPage: false,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void go(int i) => controller.animateToPage(
    i,
    duration: const Duration(milliseconds: 230),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final tasks = {for (final t in widget.agents) t['key']: t};
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'All agents',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back_rounded, size: 21),
            ),
            Expanded(
              child: Text(
                '${index + 1} / ${widget.pages.length}',
                maxLines: 1,
                style: TextStyle(
                  color: c.text2,
                  fontSize: 13,
                  fontFamily: SlateTypography.mono,
                ),
              ),
            ),
            if (widget.pages.length > 1) ...[
              IconButton(
                tooltip: 'Previous agent',
                onPressed: index > 0 ? () => go(index - 1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next agent',
                onPressed: index < widget.pages.length - 1
                    ? () => go(index + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
            IconButton(
              tooltip: 'Close agents',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, size: 20),
            ),
          ],
        ),
        Expanded(
          child: PageView.builder(
            controller: controller,
            itemCount: widget.pages.length,
            onPageChanged: (i) => setState(() => index = i),
            itemBuilder: (ctx, i) {
              final task = tasks[widget.pages[i]];
              if (task == null) {
                return const Center(child: Text('Agent no longer available'));
              }
              return _AgentReport(
                task: task,
                parent: tasks[task['parent_key']],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AgentReport extends StatelessWidget {
  const _AgentReport({required this.task, required this.parent});
  final Json task;
  final Json? parent;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final String report = task['report'] ?? '';
    final activity = rows(task['activity']);
    final history = task['history'] as List? ?? const [];
    final subtitle = [
      _agentMeta(task),
      if (task['model'] != '') ?task['model'],
      if (task['tokens'] != null)
        '${formatTokens(task['tokens'])} tokens'
      else
        ?task['usage'],
    ].join(' · ');
    Widget section(String name) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 7),
      child: Text(
        name,
        style: TextStyle(
          color: c.text2,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    List<Widget> message(String name, String? body) =>
        body == null || body.trim().isEmpty
        ? []
        : [section(name), ConversationMarkdown(body)];
    final content = <Widget>[
      if (parent != null || task['branch'] != null)
        Text(
          [
            if (parent != null) 'Parent · ${_agentName(parent!)}',
            ?task['branch'],
          ].join('   /   '),
          style: SlateTypography.body2(c),
        ),
      if (task['visibility'] != null)
        Text(task['visibility'], style: TextStyle(color: c.input)),
      if (task['partial'] == true)
        Text(
          'Partial report. Open the main session on desktop for more.',
          style: TextStyle(color: c.input),
        ),
      ...message('Question for main agent', task['question']),
      ...message('Main agent', task['answer']),
      if (report.trim().isNotEmpty) ...[
        Row(
          children: [
            Expanded(child: section('Report')),
            IconButton(
              tooltip: 'Copy report',
              icon: const Icon(Icons.copy_outlined, size: 17),
              color: c.text2,
              onPressed: () => Clipboard.setData(ClipboardData(text: report)),
            ),
          ],
        ),
        ConversationMarkdown(report),
      ],
      if (report != task['response']) ...message('Response', task['response']),
      if (activity.isNotEmpty) ...[
        section('Activity'),
        for (final step in activity.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _statusIcon(
                  c,
                  step['failed'] == true
                      ? 'error'
                      : step['running'] == true
                      ? 'live'
                      : 'done',
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    step['label'] ?? '',
                    style: TextStyle(color: c.text, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
      ],
      ...message('Assignment', task['brief']),
      for (final turn in history)
        if (turn is List && turn.length == 2)
          ...message(turn[0] == true ? 'Main session' : 'Agent', turn[1]),
    ];
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: _agentName(task),
                child: Text(
                  _agentName(task),
                  style: SlateTypography.title(c, size: 18),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _statusIcon(c, task['tone']),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      task['label'] ?? 'Unknown',
                      style: TextStyle(
                        color: _agentColor(c, task),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: SlateTypography.body2(c),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        );
        final pin =
            constraints.maxHeight >
            280 * MediaQuery.textScalerOf(ctx).scale(14) / 14;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (pin) ...[header, Divider(height: 1, color: c.line)],
            Expanded(
              child: ListView(
                key: PageStorageKey(task['key']),
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (!pin) header,
                  for (final block in content)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: block,
                    ),
                  if (content.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _agentPending(task)
                            ? 'Waiting for the first update…'
                            : 'No report was provided.',
                        style: SlateTypography.body2(c),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
