part of 'native_workspace.dart';

const _names = {
  'codex': 'Codex',
  'claude': 'Claude Code',
  'antigravity': 'Antigravity',
  'opencode': 'OpenCode',
  'copilot': 'GitHub Copilot',
};

String _providerName(String id) => _names[AgentTile.normalizeAgent(id)] ?? id;

typedef _Choice = ({String provider, String? profile, String? model});

extension _Picker on _WorkspaceState {
  Future<void> configure() async {
    final profile = pane.profile;
    final driver = chat['driver'];
    final thread = chat['thread'];
    final d = draft;
    final remote = chat['provider_picker'] == true;
    final choice = await panel<_Choice>(
      (current) => _ModelPicker(pane: current, snapshot: ctrl.snapshot),
      height: .59,
    );
    bool valid() =>
        mounted &&
        writable &&
        !applying &&
        driver == chat['driver'] &&
        profile == pane.profile &&
        thread == chat['thread'] &&
        d == draft;
    if (choice == null || !valid() || d == null) return;
    if (choice.provider == pane.agentKey && choice.profile == profile) {
      if (!ready || choice.model == null || choice.model == chat['model']) {
        return;
      }
      final option = rows(
        chat['models'],
      ).where((m) => m['id'] == choice.model).firstOrNull;
      if (option == null) return;
      final effort = chat['effort'];
      await action(
        'configure',
        jsonEncode([
          driver,
          profile,
          choice.model,
          strings(option['efforts']).contains(effort) ? effort : null,
        ]),
      );
      return;
    }
    final target = [
      _providerName(choice.provider),
      ?choice.profile,
      ?choice.model,
    ].join(' · ');
    if (!(await confirm(
          'Switch to ${_providerName(choice.provider)}?',
          'Continue this chat with $target?',
          'Switch',
        )) ||
        !valid()) {
      return;
    }
    d.commitInput();
    if (d.dirty && !d.busy) await d.write('edit');
    if (!valid() || (!ready && pane.rateLimit == null)) return;
    if (d.files.isNotEmpty ||
        d.conflict != null ||
        d.busy ||
        d.dirty ||
        !d.available) {
      notice(
        d.files.isNotEmpty
            ? 'Send or remove phone attachments before switching.'
            : 'Wait for the draft to sync before switching.',
      );
      return;
    }
    applying = true;
    refresh();
    try {
      if (!remote) {
        if (choice.profile != null) {
          await ctrl.switchProfile(
            pane.id,
            choice.profile!,
            model: choice.model,
          );
        }
        return;
      }
      await request('chat/providers', {
        'pane': pane.id,
        'thread': thread,
        'select': {
          'provider': choice.provider,
          'profile': choice.profile,
          'model': choice.model,
          'version': d.version,
        },
      });
    } catch (error) {
      if (mounted &&
          ctrl.snapshot.panes.any(
            (p) => p.id == pane.id && p.chat?['thread'] == thread,
          )) {
        notice(error);
      }
    } finally {
      applying = false;
      refresh();
    }
  }
}

class _ModelPicker extends StatefulWidget {
  const _ModelPicker({required this.pane, required this.snapshot});
  final CompanionPane pane;
  final CompanionSnapshot snapshot;

  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<_ModelPicker> {
  final search = TextEditingController();
  late String provider = widget.pane.agentKey;
  final selected = <String, String?>{};
  bool accounts = false;
  SlateColors get c => context.slate;
  CompanionPane get pane => widget.pane;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<Json> get logins => [
    {
      'provider': pane.agentKey,
      'profile': pane.profile,
      'models': pane.chat?['models'],
    },
    // Failover preferences apply to the legacy switch-profile endpoint.
    // Explicit desktop picker choices use all signed-in, available accounts.
    for (final p
        in pane.chat?['provider_picker'] == true
            ? widget.snapshot.profiles.where(
                (p) => p.ready && p.id != pane.profile,
              )
            : widget.snapshot.healthyProfilesFor(pane))
      if (_names.containsKey(p.agentKey))
        {'provider': p.agentKey, 'profile': p.id, 'models': p.models},
    if (pane.chat?['provider_picker'] == true)
      for (final id in const ['opencode', 'copilot'])
        if (pane.agentKey != id) {'provider': id},
  ];

  Json? preferred(String id, List<Json> list) {
    final options = list.where((l) => l['provider'] == id);
    return (selected.containsKey(id)
            ? options.where((l) => l['profile'] == selected[id]).firstOrNull
            : null) ??
        options.firstOrNull;
  }

  void browse(String id) {
    search.clear();
    setState(() {
      provider = id;
      accounts = false;
    });
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(9, 12, 5, 6),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: c.text2,
      ),
    ),
  );

  Widget row(
    String label, {
    required VoidCallback? onTap,
    bool chosen = false,
    bool checked = false,
    Widget? logo,
    String? detail,
    bool border = false,
    Widget? trailing,
  }) {
    final color = checked
        ? c.accentText
        : chosen
        ? c.text
        : c.text2;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: checked
            ? c.accentTint
            : chosen || border
            ? c.hover
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: border ? BorderSide(color: c.lineStrong) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                if (logo != null) ...[logo, const SizedBox(width: 7)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: logo != null || border ? 13 : 14,
                          height: 1.25,
                          fontWeight: logo != null || chosen
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: logo != null || border || checked
                              ? color
                              : c.text,
                        ),
                      ),
                      if (detail != null)
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.text2, fontSize: 12),
                        ),
                    ],
                  ),
                ),
                if (checked)
                  Icon(Icons.check_rounded, size: 17, color: c.accentText),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }

  String? quota(String? id) {
    final p = widget.snapshot.profiles.where((p) => p.id == id).firstOrNull;
    final detail = [
      for (final w in [p?.window5h, p?.windowWeekly])
        if (w?.usedPct != null) '${w!.label} ${w.usedPct!.round()}%',
    ].join('   ');
    return detail.isEmpty ? null : detail;
  }

  @override
  Widget build(BuildContext context) {
    final chat = pane.chat!;
    final list = logins;
    final current = preferred(provider, list);
    final profile = current?['profile'] as String?;
    final active = provider == pane.agentKey && profile == pane.profile;
    final available =
        !pane.readOnly && (chat['ready'] == true || pane.rateLimit != null);
    final query = search.text.trim().toLowerCase();
    final words = query.split(RegExp(r'\s+'));
    final matching = [
      for (final id in (query.isEmpty ? [provider] : _names.keys))
        if (preferred(id, list) case final login?)
          for (final model in rows(login['models']))
            if (words.every(
              (word) => [
                id,
                _names[id],
                model['label'],
                model['id'],
                model['tag'],
              ].join(' ').toLowerCase().contains(word),
            ))
              (login, model),
    ];
    final providersWithoutCatalog = [
      if (query.isNotEmpty)
        for (final id in _names.keys)
          if (words.every(
                (word) => '$id ${_names[id]}'.toLowerCase().contains(word),
              ) &&
              rows(preferred(id, list)?['models']).isEmpty)
            id,
    ];
    final count = matching.length + providersWithoutCatalog.length;
    void pick(Json login, String? model) {
      final _Choice choice = (
        provider: login['provider'],
        profile: login['profile'],
        model: model,
      );
      Navigator.pop(context, choice);
    }

    final managed = !['opencode', 'copilot'].contains(provider);
    final choices = list.where((l) => l['provider'] == provider).toList();
    final rails = {..._names.keys, pane.agentKey};
    final limited = !available || chat['ready'] != true;
    Widget right() {
      if (accounts) {
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          children: [
            heading('Switch account'),
            for (final login in choices)
              row(
                login['profile'] ?? 'Default',
                checked: login['profile'] == profile,
                detail: quota(login['profile']),
                onTap: () {
                  selected[provider] = login['profile'];
                  browse(provider);
                  if (login['profile'] != profile &&
                      rows(login['models']).isEmpty &&
                      available) {
                    pick(login, null);
                  }
                },
              ),
          ],
        );
      }
      return ListView.builder(
        key: ValueKey((provider, profile, query)),
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
        itemCount: count + 2,
        itemBuilder: (context, i) {
          if (i == 0) {
            return heading(
              query.isEmpty
                  ? 'Model   ${matching.length}'
                  : 'Search results   $count',
            );
          }
          if (i > matching.length && i <= count) {
            final id = providersWithoutCatalog[i - matching.length - 1];
            return row(
              _providerName(id),
              logo: AgentTile(agent: id, size: 17, plain: true),
              trailing: const Icon(Icons.chevron_right_rounded, size: 18),
              onTap: () => browse(id),
            );
          }
          if (i == count + 1) {
            if (query.isEmpty && current != null && !active) {
              return TextButton(
                onPressed: available ? () => pick(current, null) : null,
                child: Text(profile == null ? 'Use CLI login' : 'Use $profile'),
              );
            }
            if (count > 0) return const SizedBox.shrink();
            final info = query.isNotEmpty
                ? 'No matching models'
                : active
                ? 'No models reported by this session.'
                : chat['provider_picker'] != true && !managed
                ? 'Update TernaryCode Desktop to switch CLI providers.'
                : 'Sign in to ${_providerName(provider)} on desktop.';
            return Padding(
              padding: const EdgeInsets.all(10),
              child: Text(info, style: SlateTypography.body2(c)),
            );
          }
          final (login, model) = matching[i - 1];
          final same =
              login['provider'] == pane.agentKey &&
              login['profile'] == pane.profile;
          return row(
            model['label'] ?? model['id'],
            checked: same && chat['model'] == model['id'],
            logo: query.isEmpty
                ? null
                : AgentTile(agent: login['provider'], size: 17, plain: true),
            detail: query.isEmpty
                ? null
                : [
                    _providerName(login['provider']),
                    ?login['profile'],
                  ].join(' · '),
            onTap: (same ? !limited : available)
                ? () => pick(login, model['id'])
                : null,
          );
        },
      );
    }

    return LayoutBuilder(
      builder: (ctx, box) {
        final mini = box.maxHeight < 315;
        final narrow =
            box.maxWidth < 370 || MediaQuery.textScalerOf(ctx).scale(13) > 15;
        final account = row(
          managed ? profile ?? 'Default' : 'CLI login',
          chosen: true,
          border: true,
          onTap: managed && choices.isNotEmpty
              ? () => setState(() {
                  search.clear();
                  accounts = !accounts;
                })
              : null,
          trailing: managed && choices.isNotEmpty
              ? Icon(
                  accounts
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 16,
                  color: c.text2,
                )
              : null,
        );
        final providers = [
          heading('Provider'),
          for (final id in rails)
            row(
              narrow && id == 'copilot'
                  ? 'Copilot'
                  : narrow && id == 'claude'
                  ? 'Claude'
                  : _providerName(id),
              chosen: id == provider,
              logo: AgentTile(agent: id, size: 17, plain: true),
              onTap: () => browse(id),
            ),
        ];
        return Column(
          children: [
            if (box.maxHeight > 110) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: search,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => setState(() => accounts = false),
                      decoration: InputDecoration(
                        hintText: 'Search model or provider',
                        hintStyle: TextStyle(fontSize: 14, color: c.text2),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        prefixIcon: const Icon(Icons.search_rounded, size: 22),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: query.isEmpty ? 'Close' : 'Clear search',
                    onPressed: query.isEmpty
                        ? () => Navigator.pop(context)
                        : () => browse(provider),
                    icon: const Icon(Icons.close, size: 19),
                  ),
                ],
              ),
              Divider(height: 1, color: c.line),
              if (limited && box.maxHeight > 200)
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(
                    pane.readOnly
                        ? 'Read-only agent'
                        : pane.rateLimit != null
                        ? 'Choose another account to continue.'
                        : 'Model controls unlock when this turn ends.',
                    style: TextStyle(color: c.text2, fontSize: 12),
                  ),
                ),
            ],
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: box.maxWidth * (narrow ? .39 : .37),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                      child: Column(
                        children: [
                          Expanded(
                            child: ListView(
                              padding: EdgeInsets.zero,
                              children: [
                                ...providers,
                                if (mini) ...[heading('Account'), account],
                              ],
                            ),
                          ),
                          if (!mini) ...[
                            Divider(height: 1, color: c.line),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: heading('Account'),
                            ),
                            account,
                          ],
                        ],
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: c.line),
                  Expanded(child: right()),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
