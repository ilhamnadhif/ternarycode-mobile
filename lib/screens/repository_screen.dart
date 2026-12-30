import 'dart:async';
import 'package:flutter/material.dart';

import '../models/companion_models.dart';
import '../services/native_chat.dart';
import '../state/app_controller.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';

/// A request always refers to the session that opened this route, even when
/// another desktop or conversation is selected while a job is loading.
class RepositoryScreen extends StatefulWidget {
  const RepositoryScreen({
    super.key,
    required this.controller,
    required this.pane,
    required this.epoch,
    this.run,
  });
  final AppController controller;
  final CompanionPane pane;
  final int epoch;
  final Json? run;

  @override
  State<RepositoryScreen> createState() => _RepositoryState();
}

class _RepositoryState extends State<RepositoryScreen>
    with WidgetsBindingObserver {
  static const tabs = {
    'changes': 'Changes',
    'commits': 'Commits',
    'requests': 'PR / MR',
    'issues': 'Issues',
    'runs': 'CI/CD',
  };
  String page = 'changes', filter = '';
  final search = TextEditingController();
  int generation = 0;
  Json? data;
  String? error;
  bool loading = false;
  Timer? polling;
  SlateColors get c => context.slate;
  bool get current =>
      widget.controller.hostEpoch == widget.epoch &&
      widget.controller.snapshot.panes.any(
        (p) =>
            p.id == widget.pane.id &&
            p.chat?['thread'] == widget.pane.chat?['thread'],
      );
  bool get online => widget.controller.phase == ConnectionPhase.connected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.run != null) page = 'jobs';
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    polling?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      polling?.cancel();
    } else if ((page == 'runs' || page == 'jobs') &&
        !loading &&
        ModalRoute.of(context)?.isCurrent == true) {
      load();
    }
  }

  bool active(Object? status) => const {
    'running',
    'in_progress',
    'created',
    'pending',
    'queued',
    'waiting',
    'requested',
    'preparing',
    'waiting_for_resource',
    'canceling',
  }.contains(status);

  Future<void> load([String? target]) async {
    if (!current || !online) return;
    polling?.cancel();
    final ticket = ++generation;
    setState(() {
      if (target != null) {
        page = target;
        data = null;
        filter = '';
        search.clear();
      }
      error = null;
      loading = true;
    });
    try {
      final result = await widget.controller.workspaceRequest(
        widget.epoch,
        widget.pane,
        'project/history',
        {
          'pane': widget.pane.id,
          'view': widget.run == null ? page : {'jobs': widget.run!['id']},
        },
      );
      if (!mounted || ticket != generation || !current) return;
      data = result;
      if ((page == 'runs' || page == 'jobs') &&
          (rows(result['rows']).any((r) => active(r['status'])) ||
              (page == 'jobs' &&
                  rows(result['rows']).isEmpty &&
                  active(widget.run?['status'])))) {
        polling = Timer(const Duration(seconds: 20), () {
          if (mounted &&
              ModalRoute.of(context)?.isCurrent == true &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed) {
            load();
          }
        });
      }
    } catch (e) {
      if (ticket == generation) error = e.toString();
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Color tone(String status) {
    if (active(status)) return c.running;
    return switch (status.toLowerCase()) {
      'passed' || 'success' || 'succeeded' || 'a' || '??' => c.done,
      'failed' || 'failure' || 'timed_out' || 'd' || 'uu' => c.failed,
      'm' || 'mm' || 'manual' => c.input,
      _ => c.text2,
    };
  }

  String date(dynamic value) {
    final time = value is int
        ? DateTime.fromMillisecondsSinceEpoch(value * 1000)
        : DateTime.tryParse(value.toString())?.toLocal();
    if (time == null) return '';
    String digits(int n) => n.toString().padLeft(2, '0');
    return '${time.year}-${digits(time.month)}-${digits(time.day)}  ${digits(time.hour)}:${digits(time.minute)}';
  }

  String stateLabel(String value) => switch (value) {
    'success' || 'passed' || 'succeeded' => 'Passed',
    'failure' || 'failed' => 'Failed',
    'running' || 'in_progress' => 'Running',
    'timed_out' => 'Timed out',
    '??' => 'Untracked',
    'M' => 'Modified',
    'A' => 'Added',
    'D' => 'Deleted',
    'UU' => 'Conflict',
    '' => '',
    _ => value[0].toUpperCase() + value.substring(1).replaceAll('_', ' '),
  };

  Widget statusGlyph(String status) {
    final icon = switch (stateLabel(status)) {
      'Passed' => Icons.check_circle_outline_rounded,
      'Failed' || 'Timed out' => Icons.cancel_outlined,
      'Running' => Icons.timelapse,
      'Skipped' => Icons.skip_next,
      _ => Icons.schedule_outlined,
    };
    return Icon(icon, size: 19, color: tone(status));
  }

  Widget entry(Json row) {
    final sha = row['sha'] as String? ?? '';
    final status = row['status'] as String? ?? '';
    final checks = row['checks'];
    final summary = [
      if (row['number'] != null) '#${row['number']}',
      if (row['branch'] != row['title']) row['branch'],
      if (sha.isNotEmpty) sha.substring(0, sha.length.clamp(0, 8)),
      row['stage'],
      row['author'],
      row['labels'],
      if (checks != null && checks != 'None') checks,
      date(row['time'] ?? row['created'] ?? row['started']),
    ].where((s) => s != null && s != '').join(' · ');
    final title = row['title'] as String? ?? '';
    final steps = row['steps'] as List? ?? [];
    final body = row['body'] as String? ?? '';
    final children = <Widget>[
      if (body.isNotEmpty) SelectableText(body),
      for (final step in steps)
        if (step is List && step.length == 2)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(step.first),
            subtitle: Text(
              stateLabel(step.last),
              style: TextStyle(color: tone(step.last)),
            ),
          ),
    ];
    final label = Text(
      title.isEmpty ? 'Run #${row['number']}' : title,
      style: TextStyle(
        color: c.text,
        fontWeight: FontWeight.w500,
        fontSize: 14,
        height: 1.4,
        fontFamily: page == 'changes' ? SlateTypography.mono : null,
      ),
    );
    final subtitle = summary.isEmpty && status.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(
              TextSpan(
                children: [
                  if (status.isNotEmpty)
                    TextSpan(
                      text: stateLabel(status),
                      style: TextStyle(
                        color: tone(status),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (status.isNotEmpty && summary.isNotEmpty)
                    const TextSpan(text: ' · '),
                  TextSpan(text: summary),
                ],
              ),
              style: SlateTypography.body2(c),
            ),
          );
    if (children.isNotEmpty) {
      return ExpansionTile(
        leading: page == 'jobs' ? statusGlyph(status) : null,
        title: label,
        subtitle: subtitle,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        children: children,
      );
    }
    return ListTile(
      leading: page == 'runs' || page == 'jobs' ? statusGlyph(status) : null,
      minLeadingWidth: 20,
      title: label,
      subtitle: subtitle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      trailing: page == 'runs'
          ? const Icon(Icons.chevron_right, size: 20)
          : null,
      onTap: page != 'runs'
          ? null
          : () async {
              polling?.cancel();
              await Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => RepositoryScreen(
                    controller: widget.controller,
                    pane: widget.pane,
                    epoch: widget.epoch,
                    run: row,
                  ),
                ),
              );
              if (mounted && current && page == 'runs') load();
            },
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (ctx, _) {
      if (!current) {
        return const Scaffold(
          body: SafeArea(
            child: Column(children: [BackButton(), Text('Session closed')]),
          ),
        );
      }
      final all = rows(data?['rows']);
      final visible = all
          .where(
            (r) =>
                filter.isEmpty ||
                r.values.join(' ').toLowerCase().contains(filter),
          )
          .toList();
      return Scaffold(
        backgroundColor: c.window,
        appBar: AppBar(
          backgroundColor: c.window,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.run == null
                    ? widget.pane.projectName
                    : 'Jobs · #${widget.run!['number']}',
                style: SlateTypography.title(c, size: 17),
              ),
              Text(
                [
                  widget.run?['title'] ?? widget.pane.branch,
                  data?['forge'],
                ].whereType<String>().join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.body2(c),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: loading || !online ? null : () => load(),
              icon: const Icon(Icons.refresh, size: 21),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.run == null)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          for (final tab in tabs.entries)
                            TextButton(
                              onPressed: () => load(tab.key),
                              style: TextButton.styleFrom(
                                foregroundColor: tab.key == page
                                    ? c.accentText
                                    : c.text2,
                                minimumSize: const Size(0, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                backgroundColor: page == tab.key
                                    ? c.accentTint
                                    : null,
                              ),
                              child: Text(tab.value),
                            ),
                        ],
                      ),
                    ),
                  if (loading)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    Divider(height: 2, color: c.lineSubtle),
                  if (!online)
                    const ListTile(title: Text('Reconnecting…'))
                  else if (error != null)
                    ListTile(
                      leading: Icon(Icons.error_outline, color: c.input),
                      title: Text(error!),
                    ),
                  if ((page == 'jobs' || page == 'runs') &&
                      all.length > 1 &&
                      MediaQuery.sizeOf(context).height > 450)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${all.length} ${page == 'jobs' ? 'jobs' : 'recent runs'}',
                            style: SlateTypography.body(
                              c,
                              weight: FontWeight.w600,
                            ),
                          ),
                          for (final state in ['success', 'failed', 'running'])
                            if (all.any(
                              (row) =>
                                  stateLabel(row['status']) ==
                                  stateLabel(state),
                            ))
                              Text(
                                '${all.where((row) => stateLabel(row['status']) == stateLabel(state)).length} ${stateLabel(state).toLowerCase()}',
                                style: SlateTypography.body2(
                                  c,
                                ).copyWith(color: tone(state)),
                              ),
                        ],
                      ),
                    ),
                  if (all.length > 5 || filter.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: TextField(
                        controller: search,
                        onChanged: (text) =>
                            setState(() => filter = text.toLowerCase().trim()),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Filter ${all.length} results',
                          prefixIcon: const Icon(Icons.search, size: 18),
                        ),
                      ),
                    ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () => load(),
                      child: ListView.separated(
                        key: ValueKey(page),
                        physics: const AlwaysScrollableScrollPhysics(),
                        separatorBuilder: (_, _) =>
                            Divider(height: 1, indent: 16, color: c.lineSubtle),
                        itemCount: visible.length + 1,
                        itemBuilder: (ctx, i) {
                          if (i < visible.length) return entry(visible[i]);
                          if (error != null || loading) {
                            return const SizedBox.shrink();
                          }
                          if (visible.isNotEmpty && data?['more'] != true) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.all(28),
                            child: Text(
                              filter.isNotEmpty && visible.isEmpty
                                  ? 'No matching results'
                                  : visible.isNotEmpty
                                  ? 'Showing the first ${all.length} entries'
                                  : page == 'changes'
                                  ? 'Working tree clean'
                                  : 'No results yet',
                              textAlign: TextAlign.center,
                              style: SlateTypography.body2(c),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
