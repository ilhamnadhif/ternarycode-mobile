import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';

import '../models/companion_models.dart';
import '../services/native_chat.dart';
import '../services/companion_api.dart' show CompanionApiException;
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import 'agent_prompt_card.dart';
import 'conversation_markdown.dart';

part 'native_messages.dart';
part 'native_controls.dart';
part 'native_files.dart';
part 'native_queue.dart';
part 'native_picker.dart';
part 'native_options.dart';
part 'native_agents.dart';

class NativeWorkspace extends StatefulWidget {
  const NativeWorkspace({
    super.key,
    required this.controller,
    required this.pane,
    required this.header,
    this.draft,
  });
  final AppController controller;
  final CompanionPane pane;
  final Widget header;
  final ChatDraft? draft;

  @override
  State<NativeWorkspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<NativeWorkspace> {
  late final int epoch = ctrl.hostEpoch;
  AppController get ctrl => widget.controller;
  CompanionPane get pane => widget.pane;
  Json get chat => pane.chat ?? const {};
  ChatDraft? get draft => widget.draft;
  SlateColors get c => context.slate;
  bool get connected => ctrl.phase == ConnectionPhase.connected;
  bool get writable => connected && !pane.readOnly;
  bool get running =>
      chat['steer'] == true || pane.effectiveStatus == 'running';
  bool get ready => writable && chat['ready'] == true;
  final scroll = ScrollController();
  final focus = FocusNode();
  final history = <int, Json>{};
  List<Json> _livePage = const [];
  bool _hadOlder = false;
  int? _prefetched;
  List<List<Json>>? _groups;
  final _groupIndex = <int, int>{};
  Object? _listKey;
  Widget? _messageList;
  String _groupQuery = '';
  final _markdown = <int, ConversationMarkdown>{};
  // An ExpansionTile with a PageStorageKey shares its bool with the nested
  // scroll positions in selectable targets and diffs, which expect a double.
  // Keep expansion on this thread instead, including when a row is recycled.
  final expandedSteps = <int>{};
  final thumbnails = <Object, Future<ChatFile>>{};
  bool more = false,
      loading = false,
      searching = false,
      away = false,
      applying = false;
  String query = '';
  Timer? hintsTimer;
  int hintsGeneration = 0;
  List<String> hints = [];
  final downloading = <Object>{};

  @override
  void initState() {
    super.initState();
    focus.addListener(refresh);
    _merge();
    scroll.addListener(() {
      final pos = scroll.position;
      final shifted = pos.pixels > 180;
      // A reversed list grows towards maxScrollExtent. Start fetching while
      // there is still a screen to read. Never loop on an offline/failed page.
      if (pos.userScrollDirection == ScrollDirection.reverse &&
          pos.pixels > 32 &&
          pos.extentAfter < pos.viewportDimension * 1.4 &&
          more &&
          !loading &&
          connected &&
          !searching &&
          history.isNotEmpty &&
          _prefetched != history.keys.first) {
        _prefetched = history.keys.first;
        unawaited(earlier());
      }
      if (away != shifted) setState(() => away = shifted);
    });
  }

  @override
  void didUpdateWidget(NativeWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    _merge();
  }

  void _merge() {
    final items = rows(chat['items']);
    final older = chat['older'] == true;
    if (_hadOlder == older &&
        _livePage.length == items.length &&
        _livePage.indexed.every((entry) {
          final (i, previous) = entry;
          final next = items[i];
          return mapEquals(previous, next) ||
              const DeepCollectionEquality().equals(previous, next);
        })) {
      return;
    }
    final previous = _livePage;
    _livePage = items;
    _hadOlder = older;
    _groups = null;
    if (items.isEmpty) {
      _markdown.clear();
      _prefetched = null;
      history.clear();
      expandedSteps.clear();
      more = false;
      return;
    }
    // Keep preceding pages as the desktop window advances. The last
    // message can change on every event, including tool completion.
    final first = items.first['id'];
    if (!older || !history.containsKey(first)) {
      history.clear();
      more = older;
      _prefetched = null;
    } else {
      // Normal streaming updates only touch the bounded live window. The
      // window can grow backwards again when a long response is shortened.
      final from = previous.indexWhere((r) => r['id'] == first);
      if (from >= 0) {
        for (final item in previous.skip(from)) {
          history.remove(item['id']);
        }
      } else {
        final replaced = history.keys.skipWhile((id) => id != first).toList();
        for (final id in replaced) {
          history.remove(id);
        }
      }
    }
    for (final item in items) {
      history[item['id']] = item;
    }
    expandedSteps.removeWhere((id) => history[id]?['role'] != 'tool');
  }

  @override
  void dispose() {
    hintsTimer?.cancel();
    scroll.dispose();
    focus.dispose();
    super.dispose();
  }

  void refresh() {
    if (mounted) setState(() {});
  }

  Future<Json> request(String endpoint, Json body) async {
    if (!mounted) throw StateError('Session closed.');
    return ctrl.workspaceRequest(epoch, pane, endpoint, body);
  }

  void notice(Object message) {
    if (mounted && ctrl.hostEpoch == epoch) ctrl.showToast(message.toString());
  }

  Future<void> earlier() async {
    if (loading || !more || !connected || history.isEmpty) return;
    final anchor = history.keys.first;
    setState(() => loading = true);
    try {
      final data = await request('chat/history', {
        'pane': pane.id,
        'thread': chat['thread'],
        'message': anchor,
      });
      if (!mounted || history.keys.firstOrNull != anchor) return;
      final items = rows(data['items']);
      final merged = {
        for (final item in items) item['id'] as int: item,
        ...history,
      };
      _groups = null;
      more = data['older'] == true && merged.length > history.length;
      history
        ..clear()
        ..addAll(merged);
    } catch (e) {
      notice(e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> action(String name, [String text = '']) async {
    if (!mounted || !writable || applying) return;
    setState(() => applying = true);
    try {
      await request('pane/${pane.id}/input', {
        'action': name,
        'text': text,
        'enter': false,
      });
    } catch (e) {
      notice(e);
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  Future<bool> confirm(String title, String description, String accept) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Text(description)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(accept),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<T?> sheet<T>(
    String title,
    List<Widget> Function(BuildContext) contents,
  ) {
    focus.unfocus();
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.sheet,
      showDragHandle: true,
      builder: (ctx) => ListenableBuilder(
        listenable: ctrl,
        builder: (ctx, _) {
          if (!mounted ||
              ctrl.hostEpoch != epoch ||
              !ctrl.snapshot.panes.any(
                (p) => p.id == pane.id && p.chat?['thread'] == chat['thread'],
              )) {
            return const SafeArea(
              child: ListTile(title: Text('Session closed')),
            );
          }
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * .75,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      title,
                      style: SlateTypography.title(c, size: 19),
                    ),
                  ),
                  ...contents(ctx),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Keep the sheet tied to the exact chat it opened on. The controller
  // can publish a new snapshot before the underlying page rebuilds.
  Future<T?> panel<T>(
    Widget Function(CompanionPane) content, {
    double height = 0.82,
  }) {
    focus.unfocus();
    final host = ctrl;
    final id = pane.id;
    final thread = chat['thread'];
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.sheet,
      clipBehavior: Clip.antiAlias,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: (MediaQuery.sizeOf(ctx).height * height).clamp(300, 760),
            child: ListenableBuilder(
              listenable: host,
              builder: (ctx, _) {
                final current = host.snapshot.panes
                    .where((p) => p.id == id && p.chat?['thread'] == thread)
                    .firstOrNull;
                if (!mounted || host.hostEpoch != epoch || current == null) {
                  return const Center(child: Text('Session closed'));
                }
                return content(current);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget link(
    IconData icon,
    String label,
    VoidCallback? open, {
    Color? color,
    Widget? trailing,
  }) => TextButton.icon(
    onPressed: open,
    style: TextButton.styleFrom(
      foregroundColor: color ?? c.text2,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 42),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(icon, size: 17),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
        ?trailing,
      ],
    ),
  );

  Widget _toolbar() {
    final agents = rows(chat['agents']);
    final active = agents.where(_agentRunning).length;
    final waiting = agents
        .where((a) => _agentPending(a) && !_agentRunning(a))
        .length;
    final agentStatus = active > 0
        ? '$active running'
        : waiting > 0
        ? '$waiting waiting'
        : null;
    final plan = rows(chat['plan']);
    final queue = chat['queued'] ?? 0;
    final width =
        MediaQuery.sizeOf(context).width /
        (MediaQuery.textScalerOf(context).scale(13) / 13);
    final compact =
        width < 380 ||
        (agents.isNotEmpty &&
            (plan.isNotEmpty || chat['proposal'] != null) &&
            queue > 0 &&
            width < 460);
    final planCount =
        "${plan.where((p) => p['status'] == 'done').length}/${plan.length}";
    Widget item(
      IconData icon,
      String label,
      String count,
      VoidCallback callback, {
      Color? color,
    }) {
      if (!compact) return link(icon, label, callback, color: color);
      return Tooltip(
        message: label,
        child: Semantics(
          label: label,
          button: true,
          child: link(icon, count, callback, color: color),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.lineSubtle)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (queue > 0)
                    item(
                      chat['queue_paused'] == true
                          ? Icons.pause_circle_outline
                          : Icons.playlist_play_rounded,
                      chat['queue_paused'] == true
                          ? '$queue paused'
                          : '$queue queued',
                      '$queue',
                      showQueue,
                      color: chat['queue_paused'] == true
                          ? c.input
                          : c.accentText,
                    ),
                  if (agents.isNotEmpty)
                    link(
                      Icons.groups_2_outlined,
                      agentStatus == null
                          ? 'Agents · ${agents.length}'
                          : width < 350
                          ? agentStatus
                          : 'Agents',
                      showAgents,
                      color: agentStatus != null && width < 350
                          ? (active > 0 ? c.running : c.input)
                          : c.text,
                      trailing: agentStatus == null || width < 350
                          ? null
                          : Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: active > 0 ? c.accentTint : c.inputTint,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                agentStatus,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: active > 0 ? c.running : c.input,
                                ),
                              ),
                            ),
                    ),
                  if (plan.isNotEmpty || chat['proposal'] != null)
                    item(
                      Icons.checklist_rounded,
                      plan.isEmpty ? 'Plan' : 'Plan $planCount',
                      plan.isEmpty ? 'Plan' : planCount,
                      showPlan,
                    ),
                  if (agents.isEmpty &&
                      plan.isEmpty &&
                      chat['proposal'] == null &&
                      queue == 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.fork_right_rounded,
                            size: 16,
                            color: c.text3,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            pane.branch ?? pane.projectName,
                            style: TextStyle(
                              color: c.text2,
                              fontSize: 12,
                              fontFamily: SlateTypography.mono,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: searching ? 'Close search' : 'Search conversation',
            icon: Icon(searching ? Icons.close : Icons.search, size: 20),
            onPressed: () => setState(() {
              searching = !searching;
              query = '';
            }),
          ),
          IconButton(
            tooltip: 'Session details',
            icon: const Icon(Icons.more_horiz),
            onPressed: details,
          ),
        ],
      ),
    );
  }

  Widget _dock(bool compact, bool tiny) {
    final prompt = pane.prompt;
    if (pane.readOnly) {
      final parent = pane.parentPane;
      return ListTile(
        leading: const Icon(Icons.lock_outline, size: 18),
        title: const Text('Read-only agent'),
        trailing:
            parent != null && ctrl.snapshot.panes.any((p) => p.id == parent)
            ? TextButton(
                onPressed: () => ctrl.focusPane(parent),
                child: const Text('Open parent'),
              )
            : null,
      );
    }
    if (!connected) {
      return const ListTile(
        title: Text('Reconnecting…'),
        leading: Icon(Icons.cloud_off_outlined),
      );
    }
    if (prompt != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AgentPromptCard(
          key: ValueKey((pane.id, prompt.id)),
          prompt: prompt,
          agentLabel: pane.label,
          answering: ctrl.isAnswering(pane.id, prompt.id),
          compact: compact,
          onAnswer: (a) => ctrl.answerPrompt(
            pane.id,
            prompt,
            option: a.option,
            text: a.text,
            checked: a.checked,
            cancel: a.cancel,
          ),
        ),
      );
    }
    if (draft == null || !draft!.available) {
      return const ListTile(
        title: Text('Check the composer on desktop.'),
        leading: Icon(Icons.desktop_windows_outlined),
      );
    }
    return ListenableBuilder(
      listenable: draft!,
      builder: (context, _) => composer(draft!, compact, tiny),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, bounds) {
        final small = bounds.maxHeight < 420;
        final tiny = bounds.maxHeight < 260;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!small) widget.header,
            if (!tiny && pane.chat != null) _toolbar(),
            if (searching && !tiny)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Search loaded messages',
                    isDense: true,
                  ),
                  onChanged: (s) =>
                      setState(() => query = s.trim().toLowerCase()),
                ),
              ),
            Expanded(
              child: pane.chat == null
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(pane.output),
                    )
                  : messages(),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    bounds.maxHeight *
                    (tiny
                        ? 0.94
                        : small
                        ? 0.64
                        : 0.49),
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 840),
                    child: _dock(small, tiny),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
