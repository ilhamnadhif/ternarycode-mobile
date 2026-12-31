part of 'native_workspace.dart';

String _effortName(String id, {bool short = false}) =>
    switch (id.toLowerCase()) {
      'low' || 'minimal' => 'Low',
      'medium' || 'balanced' || 'default' || 'med' => short ? 'Med' : 'Medium',
      'high' => 'High',
      'xhigh' || 'extra-high' || 'extra_high' => short ? 'XHigh' : 'Extra High',
      'max' => 'Max',
      'ultra' => 'Ultra',
      'persistent' => 'Persistent',
      _ => id,
    };

class _EffortMeter extends StatelessWidget {
  const _EffortMeter(this.levels, this.value, this.color);
  final List<String> levels;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final count = levels.length.clamp(4, 10);
    final at = levels.indexWhere((v) => v.toLowerCase() == value.toLowerCase());
    final lit = levels.length == 1
        ? count
        : at < 0
        ? switch (_effortName(value)) {
            'Low' => 1,
            'High' => 3,
            'Extra High' => 4,
            'Max' => count,
            _ => 2,
          }
        : 1 + (at * (count - 1) / (levels.length - 1)).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < count; i++)
          Container(
            height: 4 + 10 * i / (count - 1),
            width: count > 7 ? 2 : 2.7,
            margin: const EdgeInsets.only(right: 1.6),
            decoration: BoxDecoration(
              color: i < lit ? color : context.slate.lineStrong,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

class _Context {
  _Context(Json usage)
    : used = usage['used'] ?? 0,
      window = usage['window'] ?? 0,
      total = usage['total'] ?? 0;
  final int used, window, total;

  double get ratio => window > 0 ? (used / window).clamp(0.0, 1.0) : 0;
  String get label => window > 0
      ? '${(100 * ratio).round()}%'
      : used + total > 0
      ? formatTokens(used > total ? used : total)
      : '';
  Color color(SlateColors c) => ratio >= .9
      ? c.failed
      : ratio >= .72
      ? c.input
      : c.accentText;
}

extension _Options on _WorkspaceState {
  Future<void> addContext(ChatDraft d) async {
    final commands = rows(chat['commands']);
    final choice = await sheet<String>(
      'Add files or context',
      (ctx) => [
        for (final (id, label, icon) in [
          ('', 'File or image', Icons.attach_file_rounded),
          ('@', 'Project file', Icons.folder_outlined),
          ('/', 'Command', Icons.terminal_rounded),
          if (commands.any((m) => m['trigger_prefix'] == r'$'))
            (r'$', 'Skill', Icons.extension_outlined),
        ])
          ListTile(
            leading: Icon(icon, size: 21),
            title: Text(label),
            trailing: Text(id, style: SlateTypography.data(c)),
            onTap: () => Navigator.pop(ctx, id),
          ),
      ],
    );
    if (!mounted || choice == null || !writable || draft != d || d.sending) {
      return;
    }
    if (choice.isEmpty) return attach();
    final editor = d.editor;
    final selection = editor.selection;
    final start = selection.isValid ? selection.start : editor.text.length;
    final end = selection.isValid ? selection.end : start;
    final prefix = start > 0 && editor.text[start - 1].trim().isNotEmpty
        ? ' '
        : '';
    editor.value = TextEditingValue(
      text: editor.text.replaceRange(start, end, '$prefix$choice'),
      selection: TextSelection.collapsed(offset: start + prefix.length + 1),
    );
    focus.requestFocus();
    suggest(d);
  }

  List<String> get levels {
    final model = rows(
      chat['models'],
    ).where((m) => m['id'] == chat['model']).firstOrNull;
    return strings(
      model?['efforts'] ?? chat['efforts'],
    ).where((v) => v.isNotEmpty).toList();
  }

  Future<void> effortMenu() async {
    final driver = chat['driver'];
    final profile = pane.profile;
    final model = chat['model'];
    final next = await sheet<String>(
      'Reasoning effort',
      (ctx) => [
        for (final level in levels)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            selected: chat['effort'] == level,
            selectedTileColor: c.accentTint,
            selectedColor: c.accentText,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            leading: _EffortMeter(
              levels,
              level,
              chat['effort'] == level ? c.accentText : c.text2,
            ),
            title: Text(
              _effortName(level),
              style: const TextStyle(fontSize: 15),
            ),
            trailing: chat['effort'] == level
                ? const Icon(Icons.check_rounded, size: 20)
                : null,
            onTap: ready ? () => Navigator.pop(ctx, level) : null,
          ),
      ],
    );
    if (!mounted ||
        next == null ||
        !ready ||
        driver != chat['driver'] ||
        profile != pane.profile ||
        model != chat['model'] ||
        next == chat['effort'] ||
        !levels.contains(next)) {
      return;
    }
    if (model != null &&
        rows(chat['models']).any(
          (m) => m['id'] == model && strings(m['efforts']).contains(next),
        )) {
      await action('configure', jsonEncode([driver, profile, model, next]));
    } else {
      await action('effort', next);
    }
  }

  Future<void> modes({required bool work}) async {
    final driver = chat['driver'];
    final current = chat['mode'];
    final selected = await sheet<Json>(work ? 'Work mode' : 'Permissions', (
      ctx,
    ) {
      final all = rows(chat['modes']);
      final options = work
          ? [
              ?all
                  .where((m) => m['id'] != 'plan' && m['bypass'] != true)
                  .firstOrNull,
              ?all.where((m) => m['id'] == 'plan').firstOrNull,
            ]
          : all.where((m) => m['id'] != 'plan');
      return [
        for (final m in options)
          ListTile(
            leading: Icon(
              work
                  ? (m['id'] == 'plan'
                        ? Icons.checklist
                        : Icons.near_me_outlined)
                  : m['bypass'] == true
                  ? Icons.gpp_maybe_outlined
                  : Icons.gpp_good_outlined,
              color: m['bypass'] == true ? c.input : null,
            ),
            title: Text(
              work
                  ? (m['id'] == 'plan' ? 'Plan' : 'Agent')
                  : _permission(m['id'], m['label']),
            ),
            trailing:
                (work
                    ? (m['id'] == 'plan') == (current == 'plan')
                    : m['id'] == current)
                ? Icon(Icons.check, color: c.accentText)
                : null,
            onTap: () => Navigator.pop(ctx, m),
          ),
      ];
    });
    bool valid() =>
        mounted && ready && driver == chat['driver'] && current == chat['mode'];
    if (!valid() ||
        selected == null ||
        selected['id'] == current ||
        (work && (current == 'plan') == (selected['id'] == 'plan'))) {
      return;
    }
    if (selected['bypass'] == true) {
      if (await confirm(
            'Enable bypass?',
            'The agent can run commands and modify files without asking for approval.',
            'Enable bypass',
          ) &&
          valid()) {
        await action('confirm-bypass', jsonEncode([driver, selected['id']]));
      }
    } else {
      await action('mode', selected['id']);
    }
  }

  String _permission(String? id, String? label) => switch (id) {
    'plan' => 'Read only',
    'on-request' || 'default' => 'Ask first',
    _ => label ?? id ?? 'Permissions',
  };

  void showContext() {
    sheet<void>('Context usage', (ctx) {
      final Json raw = chat['context'] ?? {};
      final u = _Context(raw);
      final number = MaterialLocalizations.of(ctx).formatDecimal;
      Widget metric(String label, String value, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Wrap(
          spacing: 14,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: TextStyle(color: c.text2, fontSize: 14)),
            Text(
              value,
              style: TextStyle(
                fontFamily: SlateTypography.mono,
                fontSize: 13,
                color: color ?? c.text,
              ),
            ),
          ],
        ),
      );
      return [
        if (u.window > 0) ...[
          metric('Context window', '${u.label} used', color: u.color(c)),
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: u.ratio,
            color: u.color(c),
            backgroundColor: c.lineStrong,
            borderRadius: BorderRadius.circular(4),
            minHeight: 6,
          ),
          const SizedBox(height: 8),
          metric('Tokens used', '${number(u.used)} / ${number(u.window)}'),
          metric('Remaining', number((u.window - u.used).clamp(0, u.window))),
        ] else if (u.used > 0)
          metric('Active context', '${number(u.used)} tokens')
        else
          Text(
            'Context size unavailable for this session.',
            style: SlateTypography.body2(c),
          ),
        if (u.total > 0 ||
            (raw['input'] ?? 0) > 0 ||
            (raw['output'] ?? 0) > 0 ||
            raw['cost'] != null) ...[
          Divider(height: 24, color: c.line),
          if (u.total > 0) metric('Session total', '${number(u.total)} tokens'),
          for (final (key, label) in [
            ('input', 'Input'),
            ('cached', 'Cached input'),
            ('output', 'Output'),
          ])
            if ((raw[key] ?? 0) > 0) metric(label, number(raw[key])),
          if (raw['cost'] != null) metric('Session cost', raw['cost']),
        ],
        if (raw['protocol'] case final String protocol when protocol.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${_providerName(pane.agentKey)} · $protocol',
              style: SlateTypography.body2(c),
            ),
          ),
      ];
    });
  }

  Widget _trigger(
    String tip,
    Widget? icon,
    String label,
    VoidCallback? open, {
    bool caret = true,
    Color? color,
    bool strong = false,
  }) {
    final ink = color ?? c.text2;
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 30),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ?icon,
                if (label.isNotEmpty) ...[
                  if (icon != null) const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: strong ? 13 : 12,
                        fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                if (caret && open != null)
                  Icon(Icons.keyboard_arrow_down, color: c.text3, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget modelControls(ChatDraft d) => LayoutBuilder(
    builder: (ctx, box) {
      final name = (chat['model_label'] ?? chat['model'] ?? pane.label)
          .toString()
          .replaceFirst(RegExp('^OpenCode/'), '');
      final options = levels;
      final effort = chat['effort'] as String? ?? options.firstOrNull;
      final scale = MediaQuery.textScalerOf(ctx).scale(13) / 13;
      final width = box.maxWidth / scale;
      final wide = width > 232;
      final showLevel = width >= 150;
      final tiny = box.maxWidth < 140;
      return Row(
        children: [
          if (!tiny)
            Container(
              width: 1,
              height: 16,
              color: c.lineStrong,
              margin: const EdgeInsets.only(right: 4),
            ),
          Flexible(
            child: _trigger(
              'Model & provider',
              AgentTile(agent: pane.agentKey, size: 17, plain: true),
              box.maxWidth < 102 ? '' : name,
              !applying && !d.sending ? configure : null,
              color: c.text,
              strong: true,
              caret: !tiny,
            ),
          ),
          if (options.isNotEmpty && effort != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (box.maxWidth * .46).clamp(50, 150),
              ),
              child: _trigger(
                'Reasoning effort',
                wide || !showLevel
                    ? _EffortMeter(options, effort, c.text2)
                    : null,
                showLevel ? _effortName(effort, short: true) : '',
                ready && !applying && !d.sending ? effortMenu : null,
                caret: wide,
              ),
            ),
        ],
      );
    },
  );

  Widget metadata() => LayoutBuilder(
    builder: (ctx, box) {
      final all = rows(chat['modes']);
      final plan = chat['mode'] == 'plan';
      final bypass = chat['bypass'] == true && !plan;
      final workMode =
          all.any((m) => m['id'] == 'plan') &&
          all.any((m) => m['id'] != 'plan' && m['bypass'] != true);
      final permission = _permission(chat['mode'], chat['mode_label']);
      final u = _Context(chat['context'] ?? {});
      final width =
          box.maxWidth / (MediaQuery.textScalerOf(ctx).scale(12) / 12);
      final ink = plan ? c.accentText : c.text2;
      final shield = bypass ? c.input : c.text2;
      return Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (all.isNotEmpty) ...[
                  Flexible(
                    flex: 3,
                    child: _trigger(
                      'Work mode',
                      Icon(
                        plan ? Icons.checklist_rounded : Icons.near_me_outlined,
                        size: 16,
                        color: ink,
                      ),
                      width < 240
                          ? ''
                          : plan
                          ? 'Plan'
                          : 'Agent',
                      workMode && ready && !applying
                          ? () => modes(work: true)
                          : null,
                      color: ink,
                      caret: width > 335,
                    ),
                  ),
                  Flexible(
                    flex: 4,
                    child: _trigger(
                      permission,
                      Icon(
                        plan
                            ? Icons.lock_outline
                            : bypass
                            ? Icons.gpp_maybe_outlined
                            : Icons.gpp_good_outlined,
                        size: 17,
                        color: shield,
                      ),
                      width < 190 ? '' : permission,
                      !plan && ready && !applying
                          ? () => modes(work: false)
                          : null,
                      color: shield,
                      caret: width > 335,
                    ),
                  ),
                ],
              ],
            ),
          ),
          _trigger(
            'Context usage',
            SizedBox.square(
              dimension: 15,
              child: CircularProgressIndicator(
                value: u.ratio,
                strokeWidth: 2,
                backgroundColor: c.lineStrong,
                color: u.color(c),
              ),
            ),
            width > 570 && u.label.isNotEmpty ? '${u.label} context' : u.label,
            showContext,
            color: c.text3,
            caret: false,
          ),
        ],
      );
    },
  );
}
