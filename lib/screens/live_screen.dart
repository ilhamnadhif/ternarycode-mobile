import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/agent_prompt.dart';
import '../models/companion_models.dart';
import '../services/interactive_prompt_parser.dart';
import '../services/native_chat.dart';
import '../widgets/native_workspace.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/agent_prompt_card.dart';
import '../widgets/host_switcher_sheet.dart';
import '../widgets/session_switcher.dart';
import '../widgets/slate_widgets.dart';
import '../widgets/spawn_agent_sheet.dart';
import '../widgets/terminal_view.dart';
import 'fullscreen_terminal_screen.dart';

/// Screens 05, 06, 07 · Live Raw Terminal.
///
/// Unified slim 1-row header + edge-to-edge polished `TerminalOutputView`
/// (rich ANSI & semantic syntax highlighting, text selection, 1-tap wrap/copy,
/// floating Latest pill) + interactive TUI prompt 1-tap choice dock +
/// collapsible `⌘` quick keys + multiline composer.
class LiveScreen extends StatefulWidget {
  const LiveScreen({
    super.key,
    required this.controller,
    required this.onOpenHosts,
    required this.onOpenFullscreen,
    required this.onOpenProjects,
    required this.onPairAgain,
  });

  final AppController controller;
  final VoidCallback onOpenHosts;
  final ValueChanged<CompanionPane> onOpenFullscreen;
  final VoidCallback onOpenProjects;
  final VoidCallback onPairAgain;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _Draft {
  final editor = TextEditingController();
  bool sending = false;
  String? delivered;
  bool get checkEnter => delivered != null;
}

class _LiveScreenState extends State<LiveScreen> {
  // In memory only. Two computers can both have a pane 1.
  final _nativeDrafts = <(int, int, String?), ChatDraft>{};
  final _drafts = <(String, int), _Draft>{};
  late int _epoch = widget.controller.hostEpoch;
  final _focus = FocusNode();
  bool _showQuickKeys = false;

  @override
  void dispose() {
    for (final draft in _nativeDrafts.values) {
      draft.dispose();
    }
    for (final draft in _drafts.values) {
      draft.editor.dispose();
    }
    _focus.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ctrl = widget.controller;
    if (_epoch != ctrl.hostEpoch) {
      _epoch = ctrl.hostEpoch;
      _focus.unfocus();
      _showQuickKeys = false;
      _cachedPromptOutput = null;
      _cachedPrompt = null;
    }
    final activeId = ctrl.activeHost?.id;
    final panes = ctrl.snapshot.panes;
    _nativeDrafts.removeWhere((key, draft) {
      final pane = panes.where((p) => p.id == key.$2).firstOrNull;
      if (key.$1 == _epoch && ctrl.phase != ConnectionPhase.revoked) {
        if (ctrl.phase != ConnectionPhase.connected) return false;
        if (pane != null && !pane.readOnly && key.$3 == pane.chat?['thread']) {
          draft.receive(pane.chat?['draft']);
          return false;
        }
      }
      draft.dispose();
      return true;
    });
    _drafts.removeWhere((key, draft) {
      final closed =
          activeId == key.$1 &&
          ctrl.phase == ConnectionPhase.connected &&
          !panes.any((p) => p.id == key.$2);
      if (!closed && ctrl.hosts.any((h) => h.id == key.$1)) return false;
      draft.editor.dispose();
      return true;
    });
  }

  void _resolveEnter(_Draft draft) {
    if (draft.editor.text == draft.delivered) draft.editor.clear();
    draft.delivered = null;
  }

  Future<void> _enter(CompanionPane pane, _Draft draft) async {
    if (draft.sending) return;
    final key = (widget.controller.activeHost!.id, pane.id);
    setState(() => draft.sending = true);
    final result = await widget.controller.sendTerminalInput(pane.id, '', toastLabel: 'Sent Enter');
    if (!mounted || _drafts[key] != draft) return;
    setState(() {
      draft.sending = false;
      if (result == TerminalDelivery.sent && draft.checkEnter) _resolveEnter(draft);
    });
  }

  Future<void> _send(CompanionPane pane, _Draft draft, {String? command}) async {
    final key = (widget.controller.activeHost!.id, pane.id);
    final original = draft.editor.text;
    final text = command ?? original;
    if (text.trim().isEmpty || draft.sending || draft.checkEnter) return;
    setState(() => draft.sending = true);
    final result = await widget.controller.sendTerminalInput(
      pane.id,
      text,
      silent: command == null,
      toastLabel: command == null ? 'Instruction sent' : 'Sent $command',
    );
    if (!mounted || _drafts[key] != draft) return;
    setState(() {
      draft.sending = false;
      if (result == TerminalDelivery.enterUnconfirmed) draft.delivered = original;
      if (result == TerminalDelivery.sent && draft.editor.text == original) {
        draft.editor.clear();
      }
    });
  }

  void _switchSession() {
    _focus.unfocus();
    final host = widget.controller.activeHost!.id;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => SessionSwitcher(
        controller: widget.controller,
        hasDraft: (id) => (_drafts[(host, id)]?.editor.text.isNotEmpty ?? false) ||
            _nativeDrafts.entries.any((e) => e.key.$2 == id &&
                (e.value.editor.text.isNotEmpty || e.value.files.isNotEmpty)),
      ),
    );
  }

  String? _cachedPromptOutput;
  InteractivePrompt? _cachedPrompt;

  InteractivePrompt? _promptFor(String output) {
    if (_cachedPromptOutput == output) return _cachedPrompt;
    _cachedPromptOutput = output;
    _cachedPrompt = InteractivePromptParser.parse(output);
    return _cachedPrompt;
  }

  (CompanionProject, CompanionWorktree?)? _projectTargetForPane(
    CompanionSnapshot snap,
    CompanionPane pane,
  ) {
    final rootId = pane.rootProjectId;
    for (final pr in snap.projects) {
      if (pr.id == rootId) {
        CompanionWorktree? wt;
        if (pane.parentProjectId != null) {
          for (final w in pr.worktrees) {
            if (w.id == pane.projectId) {
              wt = w;
              break;
            }
          }
        }
        if (pane.parentProjectId != null && wt == null) return null;
        return (pr, wt);
      }
      for (final w in pr.worktrees) {
        if (w.id != 0 && w.id == pane.projectId) {
          return (pr, w);
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final ctrl = widget.controller;
    final host = ctrl.activeHost;
    final snap = ctrl.snapshot;
    final pinned = ctrl.fullscreenPaneId;
    final fullscreen = pinned != null;
    final pane = fullscreen
        ? snap.panes.where((p) => p.id == pinned).firstOrNull
        : ctrl.selectedPane;
    if (fullscreen && (pane == null || ctrl.showOfflineWall)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              pane == null ? 'Session ended' : 'Computer disconnected',
              style: SlateTypography.title(c),
            ),
            TextButton(
              onPressed: () => ctrl.setFullscreen(null),
              child: const Text('Back to Live'),
            ),
          ],
        ),
      );
    }

    final showOfflineWall = ctrl.showOfflineWall;
    final softReconnecting = ctrl.isSoftReconnecting;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100;
    final hostOnline = ctrl.phase == ConnectionPhase.connected;
    final hostReconnecting =
        ctrl.phase == ConnectionPhase.connecting || ctrl.phase == ConnectionPhase.reconnecting;

    // Offline wall or empty state keeps classic SlateTopHeader cleanly padded
    if ((showOfflineWall && host != null) || pane == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SlateTopHeader(
              title: 'Live',
              hostName: host?.name ?? 'No host',
              hostOnline: hostOnline,
              hostReconnecting: hostReconnecting,
              onTapHost: widget.onOpenHosts,
            ),
            const SizedBox(height: 10),
            if (showOfflineWall && host != null)
              Expanded(
                child: OfflineHostView(
                  hostName: host.name,
                  baseUrl: host.baseUrl,
                  isRevoked: ctrl.phase == ConnectionPhase.revoked,
                  retrySeconds: ctrl.retryCountdownSec,
                  onRetry: ctrl.retryConnection,
                  onSwitchHost: widget.onOpenHosts,
                  onPairAgain: widget.onPairAgain,
                ),
              )
            else
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: c.hover,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: c.lineSubtle),
                          ),
                          child: Icon(
                            PhosphorIconsRegular.terminalWindow,
                            size: 22,
                            color: c.text2,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          ctrl.phase == ConnectionPhase.connecting
                              ? 'Connecting to ${host?.name ?? 'host'}…'
                              : 'No active agents running',
                          style: SlateTypography.body(c, weight: FontWeight.w500),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Pick a project or spawn a new agent in Projects.',
                          textAlign: TextAlign.center,
                          style: SlateTypography.body2(c),
                        ),
                        const SizedBox(height: 14),
                        SlateButton(
                          label: 'Open Projects',
                          icon: PhosphorIconsRegular.squaresFour,
                          variant: SlateButtonVariant.secondary,
                          height: 38,
                          onPressed: widget.onOpenProjects,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final target = _projectTargetForPane(snap, pane);
    final header = SessionHeader(
      controller: ctrl,
      pane: pane,
      onHosts: widget.onOpenHosts,
      onProjects: widget.onOpenProjects,
      onSwitch: _switchSession,
      onSpawn: target == null || !hostOnline || pane.readOnly
          ? null
          : () => showSpawnAgentSheet(
              context: context,
              controller: ctrl,
              project: target.$1,
              initialWorktree: target.$2,
            ),
    );
    if (pane.chat != null || pane.readOnly) {
      final epoch = _epoch;
      final key = (epoch, pane.id, pane.chat?['thread'] as String?);
      final draft = pane.readOnly ? null : _nativeDrafts.putIfAbsent(key, () =>
          ChatDraft(pane.id, (endpoint, body) => ctrl.workspaceRequest(epoch, pane, endpoint, body))
              ..receive(pane.chat?['draft']));
      return NativeWorkspace(
        key: ValueKey(key), controller: ctrl, pane: pane, header: header, draft: draft,
      );
    }

    // The desktop reads the agent's question (0.3.35+); an older one leaves it to this phone.
    final agentPrompt = pane.prompt;
    final interactivePrompt = agentPrompt == null ? _promptFor(pane.output) : null;
    final status = pane.effectiveStatus;
    final working = status == 'running' && interactivePrompt == null;
    final draft = _drafts.putIfAbsent((host!.id, pane.id), _Draft.new);
    final keysVisible = _showQuickKeys || fullscreen || draft.checkEnter;
    final subBarBottomColor = pane.isUrgent ? c.statusTone(pane.effectiveStatus).$1 : c.line;
    final metaParts = [pane.profile ?? pane.label, ?pane.branch];
    return LayoutBuilder(
      key: ValueKey(_epoch),
      builder: (context, bounds) {
        final compact = bounds.maxHeight < 440;
        final tiny = bounds.maxHeight < 245;
        final showActivity = pane.activity != null && !compact && !fullscreen;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fullscreen && !tiny)
              FullscreenToolbar(ctrl: ctrl, pane: pane)
            else if (!compact)
              header,
            // ── Soft Reconnecting Banner (never wipes terminal during brief drops) ──
            if (softReconnecting && !tiny)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 7),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.inputTint,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: c.input.withValues(alpha: 0.28)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(strokeWidth: 1.6, color: c.input),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ctrl.retryCountdownSec > 0
                              ? 'Reconnecting in ${ctrl.retryCountdownSec}s…'
                              : 'Reconnecting to ${host.name}…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SlateTypography.data(c, color: c.text2),
                        ),
                      ),
                      GestureDetector(
                        onTap: ctrl.retryConnection,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            'Retry',
                            style: SlateTypography.data(c, color: c.input, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // ── Edge-to-Edge Raw Terminal Control Bar (Wrap, Copy, Fullscreen) ──
            if (!fullscreen && !tiny)
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: c.sheet,
                  border: Border(
                    top: BorderSide(color: c.lineSubtle),
                    bottom: BorderSide(color: subBarBottomColor),
                  ),
                ),
                child: Row(
                  children: [
                    AgentTile(agent: pane.agentKey, size: 24),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: bounds.maxWidth * 0.28),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: StatusPill(
                          status: pane.effectiveStatus,
                          label: pane.effectiveStatusLabel,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        compact ? pane.projectName : metaParts.join('\n'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: SlateTypography.data(c, size: 10.5, color: c.text2),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SlateIconButton(
                      icon: PhosphorIconsRegular.arrowUDownLeft,
                      tooltip: 'Toggle line wrap',
                      small: true,
                      active: ctrl.settings.termWrap,
                      onPressed: () => ctrl.updateSettings(
                        ctrl.settings.copyWith(termWrap: !ctrl.settings.termWrap),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SlateIconButton(
                      icon: PhosphorIconsRegular.copy,
                      tooltip: 'Copy terminal output',
                      small: true,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: pane.output));
                        ctrl.showToast('Copied output');
                      },
                    ),
                    const SizedBox(width: 4),
                    SlateIconButton(
                      icon: PhosphorIconsRegular.arrowsOutSimple,
                      tooltip: 'Fullscreen terminal',
                      small: true,
                      onPressed: () => widget.onOpenFullscreen(pane),
                    ),
                  ],
                ),
              ),

            // ── What the agent is doing: working, its mode (tap: next mode) and model ──
            if (showActivity)
              AgentActivityStrip(
                activity: pane.activity!,
                working: working,
                onCycleMode: (pane.agent == 'claude' || pane.agent == 'antigravity')
                    ? () => ctrl.sendTerminalInput(
                        pane.id,
                        '\x1B[Z',
                        enter: false,
                        toastLabel: 'Next mode',
                      )
                    : null,
              ),

            Expanded(
              key: const ValueKey('live-body'),
              child: LayoutBuilder(
                builder: (context, space) {
                  final controls = <Widget>[
                    ..._buildActionBlock(
                      context,
                      ctrl,
                      snap,
                      pane,
                      interactivePrompt: interactivePrompt,
                      agentPrompt: agentPrompt,
                      keyboardOpen: keyboardOpen,
                    ),
                    if (!compact &&
                        !fullscreen &&
                        pane.supportsProfiles &&
                        pane.rateLimit == null &&
                        (working || status == 'active') &&
                        interactivePrompt == null)
                      _AccountShortcuts(pane: pane, controller: ctrl),
                    if (draft.checkEnter) ...[
                      Text(
                        'Text delivered. Check the terminal before sending Enter.',
                        style: SlateTypography.body(c).copyWith(color: c.input),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: draft.sending || !hostOnline
                                ? null
                                : () => _enter(pane, draft),
                            child: const Text('Send Enter only'),
                          ),
                          TextButton(
                            onPressed: draft.sending
                                ? null
                                : () => setState(() => _resolveEnter(draft)),
                            child: const Text('Already submitted'),
                          ),
                        ],
                      ),
                    ],
                  ];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ColoredBox(
                          color: c.window,
                          child: TerminalOutputView(
                            paneId: pane.id,
                            agentLabel: pane.label,
                            isRunning: working && !showActivity,
                            runningMessage: pane.message,
                            output: pane.output,
                            fontSize: ctrl.settings.termFontSize,
                            wrap: ctrl.settings.termWrap,
                            loadHistory: (lines) => ctrl.loadPaneHistory(pane.id, lines: lines),
                          ),
                        ),
                      ),

                      if (controls.isNotEmpty)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            // Reserve a few lines of terminal, not a fixed fraction of a
                            // tall screen that can push the last permission offscreen.
                            maxHeight:
                                space.maxHeight -
                                (space.maxHeight * 0.24).clamp(
                                  0.0,
                                  agentPrompt?.kind == PromptKind.permission ? 48.0 : 76.0,
                                ),
                          ),
                          child: SingleChildScrollView(
                            key: ValueKey((pane.id, pane.prompt?.id)),
                            primary: false,
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: controls,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(10, tiny ? 3 : 8, 10, tiny ? 3 : 10),
              decoration: BoxDecoration(
                color: c.sheet,
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder(
                    valueListenable: draft.editor,
                    builder: (context, value, _) {
                      final commands = slashSuggestions(pane.agent, value.text);
                      if (commands.isEmpty || tiny || draft.sending || draft.checkEnter) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SlashCommandBar(
                          commands: commands,
                          onPick: (cmd) => _send(pane, draft, command: cmd),
                        ),
                      );
                    },
                  ),
                  // Collapsible quick terminal keys strip (auto-shown in Raw or on ⌘ tap)
                  if ((pane.rateLimit == null || draft.checkEnter) &&
                      keysVisible &&
                      (!tiny || _showQuickKeys) &&
                      bounds.maxHeight > 134) ...[
                    QuickKeysStrip(
                      onEnter: () => _enter(pane, draft),
                      onEsc: () => ctrl.sendTerminalInput(
                        pane.id,
                        '\x1B',
                        enter: false,
                        toastLabel: 'Sent Esc',
                      ),
                      onInterrupt: () => ctrl.sendQuickAction(pane.id, 'interrupt'),
                      onTab: () => ctrl.sendTerminalInput(
                        pane.id,
                        '\t',
                        enter: false,
                        toastLabel: 'Sent Tab',
                      ),
                      onUp: () => ctrl.sendTerminalInput(
                        pane.id,
                        '\x1B[A',
                        enter: false,
                        toastLabel: 'Sent Up',
                      ),
                      onDown: () => ctrl.sendTerminalInput(
                        pane.id,
                        '\x1B[B',
                        enter: false,
                        toastLabel: 'Sent Down',
                      ),
                      onCopy: () {
                        Clipboard.setData(ClipboardData(text: pane.output));
                        ctrl.showToast('Copied output');
                      },
                    ),
                    const SizedBox(height: 8),
                  ],

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!fullscreen || tiny)
                        IconButton(
                          tooltip: 'Terminal keys',
                          icon: Icon(
                            PhosphorIconsRegular.keyboard,
                            color: keysVisible ? c.accentText : c.text2,
                          ),
                          onPressed: () => setState(() => _showQuickKeys = !_showQuickKeys),
                        ),
                      if (working && !keysVisible && !tiny)
                        IconButton(
                          tooltip: 'Stop (^C)',
                          icon: Icon(PhosphorIconsFill.stopCircle, color: c.failed),
                          onPressed: () => ctrl.sendQuickAction(pane.id, 'interrupt'),
                        ),
                      Expanded(
                        child: PromptComposer(
                          key: ValueKey(pane.id),
                          controller: draft.editor,
                          focusNode: _focus,
                          maxLines: tiny
                              ? 1
                              : compact
                              ? 2
                              : 5,
                          hint: tiny ? pane.projectName : 'Message ${pane.label}',
                          busy: draft.sending,
                          enabled: hostOnline && !draft.checkEnter,
                          onSend: () => _send(pane, draft),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildActionBlock(
    BuildContext context,
    AppController ctrl,
    CompanionSnapshot snap,
    CompanionPane pane, {
    InteractivePrompt? interactivePrompt,
    AgentPrompt? agentPrompt,
    bool keyboardOpen = false,
  }) {
    if (pane.rateLimit != null) {
      final c = context.slate;
      final rl = pane.rateLimit!;
      final healthy = snap.healthyProfilesFor(pane);
      return [
        SlateNotice(
          status: 'rate_limited',
          leading: const StatusGlyph(status: 'rate_limited', size: 16, animate: false),
          title: '${rl.fromProfile} hit its usage limit · resets in ${rl.resetsInLabel}',
          body: rl.reason,
          trailing: Tooltip(
            message: 'Dismiss rate limit',
            child: InkWell(
              onTap: () => ctrl.dismissRateLimit(pane.id),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.all(17),
                child: Icon(PhosphorIconsRegular.x, size: 14, color: c.text2),
              ),
            ),
          ),
        ),
        if (healthy.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < healthy.length.clamp(0, 2); i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: SlateButton(
                    label: 'Resume ${healthy[i].id}',
                    icon: PhosphorIconsRegular.arrowsLeftRight,
                    height: 38,
                    variant: i == 0 ? SlateButtonVariant.primary : SlateButtonVariant.raised,
                    expanded: true,
                    onPressed: () => ctrl.switchProfile(pane.id, healthy[i].id),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 8),
      ];
    }

    if (agentPrompt != null) {
      return [
        AgentPromptCard(
          key: ValueKey('prompt-${pane.id}'),
          prompt: agentPrompt,
          agentLabel: pane.label,
          answering: ctrl.isAnswering(pane.id, agentPrompt.id),
          compact: keyboardOpen,
          onAnswer: (a) => ctrl.answerPrompt(
            pane.id,
            agentPrompt,
            option: a.option,
            text: a.text,
            checked: a.checked,
            cancel: a.cancel,
          ),
        ),
        const SizedBox(height: 8),
      ];
    }

    if (interactivePrompt != null) {
      return [
        InteractivePromptDock(
          prompt: interactivePrompt,
          compact: keyboardOpen,
          onSelect: (opt) => ctrl.selectInteractiveOption(pane.id, interactivePrompt, opt),
          onCancel: () =>
              ctrl.sendTerminalInput(pane.id, '\x1B', enter: false, toastLabel: 'Sent Esc'),
        ),
        const SizedBox(height: 8),
      ];
    }

    if (pane.effectiveStatus == 'needs_input') {
      return [
        SlateNotice(
          status: 'needs_input',
          leading: const StatusGlyph(status: 'needs_input', size: 16, animate: false),
          title: '${pane.label} wants your input',
          body: pane.message ?? 'Review the terminal and reply below.',
        ),
        const SizedBox(height: 8),
        if (pane.canAnswerLegacyApproval) ...[
          Row(
            children: [
              Expanded(
                child: SlateButton(
                  label: 'Approve',
                  height: 38,
                  variant: SlateButtonVariant.primary,
                  expanded: true,
                  onPressed: () => ctrl.sendQuickAction(pane.id, 'approve'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SlateButton(
                  label: 'Reject',
                  height: 38,
                  variant: SlateButtonVariant.raised,
                  expanded: true,
                  onPressed: () => ctrl.sendQuickAction(pane.id, 'reject'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SlateButton(
                  label: 'Stop',
                  height: 38,
                  variant: SlateButtonVariant.danger,
                  expanded: true,
                  onPressed: () => ctrl.sendQuickAction(pane.id, 'interrupt'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ];
    }

    if (pane.status == 'failed') {
      return [
        SlateNotice(
          status: 'failed',
          leading: const StatusGlyph(status: 'failed', size: 16, animate: false),
          title: pane.statusLabel,
          body: pane.message ?? 'Command exited with a non-zero status',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SlateButton(
                label: 'Edit command',
                height: 36,
                variant: SlateButtonVariant.primary,
                expanded: true,
                onPressed: _focus.requestFocus,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SlateButton(
                label: 'Copy output',
                height: 36,
                variant: SlateButtonVariant.raised,
                expanded: true,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pane.output));
                  ctrl.showToast('Copied output to clipboard');
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ];
    }

    return const [];
  }
}

class _AccountShortcuts extends StatelessWidget {
  const _AccountShortcuts({required this.pane, required this.controller});
  final CompanionPane pane;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final profiles = controller.snapshot.healthyProfilesFor(pane);
    if (profiles.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const SlateSectionLabel('Switch account'),
          const SizedBox(width: 8),
          for (final p in profiles)
            TextButton.icon(
              onPressed: () => controller.switchProfile(pane.id, p.id),
              icon: AgentTile(agent: p.agentKey),
              label: Text(
                [
                  p.id,
                  if (p.window5h?.usedPct != null) '${p.window5h!.usedPct!.round()}%',
                ].join(' '),
                style: SlateTypography.data(c, size: 12, color: c.text),
              ),
            ),
        ],
      ),
    );
  }
}
