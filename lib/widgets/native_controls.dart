part of 'native_workspace.dart';

extension _Controls on _WorkspaceState {
  void showAgents() {
    sheet<void>('Agents', (ctx) {
      final tasks = rows(chat['agents']);
      final grouped = <bool, List<Json>>{true: [], false: []};
      for (final t in tasks) {
        grouped[!['done', 'error'].contains(t['tone'])]!.add(t);
      }
      return [
        for (final group in grouped.entries)
          if (group.value.isNotEmpty) ...[
            Text(
              '${group.key ? 'In progress' : 'History'} · ${group.value.length}',
              style: SlateTypography.body2(c),
            ),
            for (final task in group.value)
              ExpansionTile(
                key: ValueKey(task['key']),
                tilePadding: EdgeInsets.zero,
                leading: _statusIcon(c, task['tone']),
                title: Text(
                  task['title'] ?? '',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  [
                    task['label'],
                    task['provider'],
                    task['model'],
                    if (task['seconds'] != null) '${task['seconds']}s',
                  ].where((v) => v != null && v != '').join(' · '),
                  style: TextStyle(color: c.text2, fontSize: 12),
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                childrenPadding: const EdgeInsets.only(bottom: 16),
                children: [
                  if (task['parent_key'] != null)
                    Text(
                      'Parent · ${tasks.where((a) => a['key'] == task['parent_key']).firstOrNull?['title'] ?? task['parent_key']}',
                    ),
                  for (final k in [
                    'kind',
                    'workspace',
                    'branch',
                    'usage',
                    'visibility',
                  ])
                    if ((task[k] ?? '') != '')
                      Text(task[k], style: SlateTypography.body2(c)),
                  for (final turn in (task['history'] as List? ?? const []))
                    if (turn is List && turn.length == 2) ...[
                      Text(
                        turn[0] == true ? 'Main session' : 'Agent',
                        style: SlateTypography.body2(c),
                      ),
                      rich(turn[1]),
                    ],
                  if ((task['brief'] ?? '') != '') rich(task['brief']),
                  for (final step in rows(task['activity']))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: _statusIcon(
                        c,
                        step['failed'] == true
                            ? 'error'
                            : step['running'] == true
                            ? 'running'
                            : 'done',
                      ),
                      title: Text(step['label'] ?? ''),
                    ),
                  for (final k in ['question', 'answer', 'response', 'report'])
                    if ((task[k] ?? '') != '' &&
                        !(k == 'response' && task[k] == task['report'])) ...[
                      const SizedBox(height: 10),
                      Text(k.toUpperCase(), style: SlateTypography.body2(c)),
                      rich(task[k]),
                    ],
                ],
              ),
          ],
      ];
    });
  }

  Future<void> showPlan() async {
    final approved = await sheet<String>('Plan', (ctx) {
      final plan = rows(chat['plan']);
      final proposal = chat['proposal'] as String?;
      return [
        for (final step in plan)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: _statusIcon(c, step['status']),
            title: Text(step['label']),
          ),
        if (proposal != null) rich(proposal),
        if (ready && chat['can_implement'] == true)
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              proposal ??
                  plan.indexed
                      .map((pair) => '${pair.$1 + 1}. ${pair.$2['label']}')
                      .join('\n'),
            ),
            child: const Text('Implement plan'),
          ),
      ];
    });
    if (mounted && approved != null) await action('implement', approved);
  }

  Future<void> showQueue() async {
    final result = await sheet<(String, String)>('Queue', (ctx) {
      final queue = strings(chat['queue']);
      final keys = chat['queue_keys'] as List? ?? const [];
      final edits = chat['editable_queue'] as List? ?? const [];
      final d = draft;
      return [
        if (queue.isEmpty) const Text('Queue empty'),
        if (chat['queue_paused'] == true) const Text('Paused'),
        for (final (index, text) in queue.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text('${index + 1}', style: SlateTypography.data(c)),
            title: Text(text.isEmpty ? 'Attachment' : text),
            trailing: !writable
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (index < edits.length &&
                          edits[index] == true &&
                          d != null)
                        IconButton(
                          tooltip: 'Edit queued prompt',
                          icon: const Icon(Icons.edit_outlined, size: 19),
                          onPressed: () => Navigator.pop(ctx, (
                            'edit-queue',
                            jsonEncode([index, text]),
                          )),
                        ),
                      if (index < keys.length && keys[index] != null)
                        IconButton(
                          tooltip: 'Remove from queue',
                          icon: const Icon(Icons.close, size: 19),
                          onPressed: () => Navigator.pop(ctx, (
                            'unqueue',
                            jsonEncode([index, keys[index]]),
                          )),
                        ),
                    ],
                  ),
          ),
        if (queue.length < (chat['queued'] ?? 0))
          const Text('Showing the first 10 prompts'),
        if (writable && chat['resume_queue'] != null)
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (
              'resume-queue',
              chat['resume_queue'] as String,
            )),
            child: const Text('Resume queue'),
          ),
      ];
    });
    if (result == null || !mounted) return;
    if (result.$1 == 'edit-queue') {
      final d = draft;
      if (d == null ||
          !d.available ||
          d.busy ||
          d.editor.text.isNotEmpty ||
          d.files.isNotEmpty ||
          d.localFiles > 0 ||
          d.conflict != null ||
          d.dirty) {
        notice(
          'Clear or send the current draft before editing a queued prompt.',
        );
        return;
      }
      await d.write('edit-queue', queued: result.$2);
      if (mounted) focus.requestFocus();
    } else {
      await action(result.$1, result.$2);
    }
  }

  Future<void> details() async {
    final result = await sheet<String>('Session details', (ctx) {
      final usage = chat['context'] as Json? ?? {};
      final used = usage['used'] ?? 0;
      final window = usage['window'] ?? 0;
      return [
        SelectableText(
          pane.displayTitle,
          style: SlateTypography.title(c, size: 16),
        ),
        Text(
          [pane.projectName, ?pane.branch, ?pane.profile].join(' · '),
          style: SlateTypography.body2(c),
        ),
        const SizedBox(height: 16),
        if (window > 0)
          LinearProgressIndicator(value: (used / window).clamp(0.0, 1.0)),
        Text(
          [
            if (window > 0) '$used / $window context',
            if (usage['total'] != null) '${usage['total']} tokens',
          ].join(' · '),
        ),
        if (writable &&
            chat['branch_source'] == true &&
            chat['has_turns'] == true)
          ListTile(
            enabled: ready,
            leading: const Icon(Icons.fork_right),
            title: const Text('New branch session'),
            onTap: () => Navigator.pop(ctx, 'branch'),
          ),
        if (history.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Export loaded messages'),
            onTap: () => Navigator.pop(ctx, 'export'),
          ),
      ];
    });
    if (!mounted) return;
    if (result == 'branch') {
      final before = ctrl.snapshot.panes.map((p) => p.id).toSet();
      await action('branch');
      for (int i = 0; i < 30 && mounted && ctrl.hostEpoch == epoch; i++) {
        final branch = ctrl.snapshot.panes
            .where(
              (p) =>
                  p.parentPane == pane.id &&
                  !p.readOnly &&
                  p.projectId == pane.projectId &&
                  p.agentKey == pane.agentKey &&
                  !before.contains(p.id),
            )
            .firstOrNull;
        if (branch != null) {
          ctrl.focusPane(branch.id);
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    } else if (result == 'export') {
      final data = history.values
          .map((v) => '## ${v['role']}\n\n${v['text']}\n${v['diff'] ?? ''}')
          .join('\n\n');
      try {
        await FilePicker.saveFile(
          fileName: 'session-${pane.id}.md',
          bytes: utf8.encode(data),
        );
      } catch (e) {
        notice(e);
      }
    }
  }

  Future<void> configure() async {
    final driver = chat['driver'];
    final profile = pane.profile;
    final models = rows(chat['models']);
    String? model = chat['model'];
    String? effort = chat['effort'];
    final result = await sheet<(String, String)>(
      'Model & account',
      (ctx) => [
        StatefulBuilder(
          builder: (ctx, update) {
            final selected = models.where((m) => m['id'] == model).firstOrNull;
            final levels = strings(selected?['efforts'] ?? chat['efforts']);
            final profiles = ctrl.snapshot.profiles.where(
              (p) => p.ready && p.agentKey == pane.agentKey,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pane.supportsProfiles && profiles.isNotEmpty) ...[
                  Text('Account', style: SlateTypography.body2(c)),
                  for (final account in profiles)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(account.name),
                      selected: profile == account.id,
                      trailing: profile == account.id
                          ? const Icon(Icons.check)
                          : null,
                      onTap: profile == account.id
                          ? null
                          : () => Navigator.pop(ctx, ('account', account.id)),
                    ),
                  const Divider(),
                ],
                for (final m in models)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(m['label'] ?? m['id']),
                    selected: m['id'] == model,
                    trailing: m['id'] == model ? const Icon(Icons.check) : null,
                    onTap: () => update(() {
                      model = m['id'];
                      final supported = strings(m['efforts']);
                      if (!supported.contains(effort)) effort = null;
                    }),
                  ),
                if (levels.isNotEmpty) ...[
                  Text('Reasoning effort', style: SlateTypography.body2(c)),
                  for (final (index, level) in levels.indexed)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      selected: effort == level,
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (int i = 0; i < levels.length; i++)
                            Container(
                              width: 3,
                              height: 5 + 2.0 * i,
                              margin: const EdgeInsets.only(right: 2),
                              decoration: BoxDecoration(
                                color: i <= index ? c.accentText : c.lineStrong,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                        ],
                      ),
                      title: Text(
                        level == 'xhigh'
                            ? 'Extra High'
                            : '${level[0].toUpperCase()}${level.substring(1)}',
                      ),
                      trailing: effort == level
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => update(() => effort = level),
                    ),
                ],
                if (models.isNotEmpty || levels.isNotEmpty)
                  FilledButton(
                    onPressed:
                        !ready ||
                            (model == chat['model'] && effort == chat['effort'])
                        ? null
                        : () {
                            if (selected == null && effort != null) {
                              Navigator.pop(ctx, ('effort', effort!));
                              return;
                            }
                            if (selected != null) {
                              Navigator.pop(ctx, (
                                'configure',
                                jsonEncode([
                                  driver,
                                  profile,
                                  model,
                                  levels.contains(effort) ? effort : null,
                                ]),
                              ));
                            }
                          },
                    child: const Text('Apply'),
                  ),
              ],
            );
          },
        ),
      ],
    );
    if (!mounted ||
        result == null ||
        !writable ||
        profile != pane.profile ||
        driver != chat['driver']) {
      return;
    }
    if (result.$1 == 'account') {
      if (await confirm(
            'Switch account?',
            'Use ${result.$2} for this session?',
            'Switch',
          ) &&
          mounted &&
          writable &&
          chat['driver'] == driver) {
        await ctrl.switchProfile(pane.id, result.$2);
      }
    } else if (ready) {
      await action(result.$1, result.$2);
    }
  }

  Future<void> modes() async {
    final driver = chat['driver'];
    final mode = await sheet<Json>(
      'Mode & permissions',
      (ctx) => [
        for (final m in rows(chat['modes']))
          ListTile(
            leading: Icon(
              m['bypass'] == true
                  ? Icons.shield_outlined
                  : m['id'] == 'plan'
                  ? Icons.checklist
                  : Icons.verified_user_outlined,
            ),
            selected: m['id'] == chat['mode'],
            title: Text(m['label'] ?? m['id']),
            trailing: m['id'] == chat['mode'] ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, m),
          ),
      ],
    );
    if (!mounted ||
        mode == null ||
        mode['id'] == chat['mode'] ||
        !ready ||
        driver != chat['driver']) {
      return;
    }
    if (mode['bypass'] == true) {
      if (await confirm(
            'Enable bypass?',
            'The agent can run commands and modify files without asking for approval.',
            'Enable bypass',
          ) &&
          mounted &&
          ready) {
        await action('confirm-bypass', jsonEncode([driver, mode['id']]));
      }
    } else {
      await action('mode', mode['id']);
    }
  }

  Future<void> attach() async {
    final d = draft;
    if (d == null || !writable) return;
    try {
      final selected = await FilePicker.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: chatExtensions,
      );
      if (selected == null || !mounted || !writable || d != draft) return;
      final out = <ChatFile>[];
      int size = d.files.fold<int>(0, (n, f) => n + f.bytes.length);
      if (selected.files.length + d.files.length > 8) {
        notice('Up to 8 attachments per prompt.');
        return;
      }
      for (final entry in selected.files) {
        if (entry.path == null || !validChatFile(entry.name)) {
          notice('Unsupported attachment.');
          return;
        }
        final source = File(entry.path!);
        size += await source.length();
        if (size > maxChatBytes) {
          notice('Attachments can total up to 12 MB.');
          return;
        }
        out.add((name: entry.name, bytes: await source.readAsBytes()));
      }
      if (mounted && writable && draft == d) d.attach(out);
    } catch (e) {
      notice(e);
    }
  }

  RegExpMatch? token(ChatDraft d) {
    final end = d.editor.selection.extentOffset;
    if (end < 0 || !d.editor.selection.isCollapsed) return null;
    return RegExp(
      r'(?:^|\s)([@$/])([^\s]*)$',
    ).firstMatch(d.editor.text.substring(0, end));
  }

  void suggest(ChatDraft d) {
    d.changed();
    hintsTimer?.cancel();
    final generation = ++hintsGeneration;
    final match = token(d);
    hints = [];
    if (match == null || d.composing) return;
    final prefix = match[1]!;
    final value = match[2]!.toLowerCase();
    if (prefix != '@') {
      hints = rows(chat['commands'])
          .map((m) => '${m['trigger_prefix'] ?? '/'}${m['name']}')
          .where((v) => v.toLowerCase().startsWith('$prefix$value'))
          .take(12)
          .toList();
      return;
    }
    hintsTimer = Timer(const Duration(milliseconds: 240), () async {
      try {
        for (
          int i = 0;
          i < 4 && mounted && generation == hintsGeneration;
          i++
        ) {
          final result = await request('draft', {
            'pane': pane.id,
            'operation': 'files',
            'text': value,
          });
          if (!mounted || generation != hintsGeneration) return;
          hints = strings(result['files']).map((s) => '@$s').toList();
          refresh();
          if (result['loading'] != true) break;
          await Future<void>.delayed(const Duration(milliseconds: 420));
        }
      } catch (e) {
        if (generation == hintsGeneration) notice(e);
      }
    });
  }

  void insert(ChatDraft d, String choice) {
    final match = token(d);
    if (match == null ||
        !choice.toLowerCase().startsWith(
          '${match[1]}${match[2]}'.toLowerCase(),
        )) {
      return;
    }
    final start = match.end - 1 - match[2]!.length;
    d.editor.value = TextEditingValue(
      text: d.editor.text.replaceRange(start, match.end, '$choice '),
      selection: TextSelection.collapsed(offset: start + choice.length + 1),
    );
    focus.requestFocus();
    suggest(d);
  }

  Future<void> submit(ChatDraft d) async {
    String? operation = 'send';
    if (running && chat['steer'] == true && d.files.isEmpty) {
      operation = await sheet<String>(
        'Follow up',
        (ctx) => [
          ListTile(
            leading: const Icon(Icons.playlist_add),
            title: const Text('Queue after this turn'),
            onTap: () => Navigator.pop(ctx, 'send'),
          ),
          ListTile(
            leading: const Icon(Icons.alt_route),
            title: const Text('Steer current turn'),
            onTap: () => Navigator.pop(ctx, 'steer'),
          ),
        ],
      );
    }
    if (!mounted ||
        operation == null ||
        !writable ||
        d != draft ||
        !d.canSubmit) {
      return;
    }
    hintsGeneration++;
    hints = [];
    await d.write(operation);
  }

  Widget composer(ChatDraft d, bool compact) {
    final model = [
      chat['model_label'] ?? chat['model'] ?? pane.label,
      ?chat['effort'],
    ].join(' · ');
    final modesAvailable = rows(chat['modes']).isNotEmpty;
    final canConfigure =
        rows(chat['models']).isNotEmpty ||
        strings(chat['efforts']).isNotEmpty ||
        pane.supportsProfiles;
    final queue = running || (chat['queued'] ?? 0) > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 2, 8, compact ? 2 : 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (d.conflict != null)
            Container(
              color: c.inputTint,
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Draft changed on desktop'),
                  Text(
                    d.conflict!['text'],
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: SlateTypography.body2(c),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => d.resolve(false),
                        child: const Text('Use desktop'),
                      ),
                      TextButton(
                        onPressed: () => d.resolve(true),
                        child: const Text('Keep mine'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (d.localFiles > 0)
            Text(
              'Send or remove the ${d.localFiles} desktop attachments first.',
              style: TextStyle(color: c.input),
            ),
          if (d.error != null)
            Text(d.error!, style: TextStyle(fontSize: 13, color: c.input)),
          if (chat['error'] != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    chat['error'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.failed),
                  ),
                ),
                TextButton(
                  onPressed: ready ? () => action('retry') : null,
                  child: const Text('Retry turn'),
                ),
              ],
            ),
          if (hints.isNotEmpty && token(d) != null && !d.sending)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 142),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final value in hints)
                    ListTile(
                      dense: true,
                      title: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => insert(d, value),
                    ),
                ],
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: c.composer,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.lineStrong),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.files.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(10, 8, 6, 0),
                    child: Row(
                      children: [
                        for (final f in d.files)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InputChip(
                              label: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 145,
                                ),
                                child: Text(
                                  f.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              avatar: isImage(f.name)
                                  ? Image.memory(
                                      f.bytes,
                                      cacheWidth: 72,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => const Icon(
                                        Icons.image_not_supported_outlined,
                                      ),
                                    )
                                  : const Icon(Icons.description_outlined),
                              onDeleted: d.sending
                                  ? null
                                  : () {
                                      d.files.remove(f);
                                      d.changed();
                                    },
                            ),
                          ),
                      ],
                    ),
                  ),
                TextField(
                  controller: d.editor,
                  textDirection: messageDirection(d.editor.text),
                  focusNode: focus,
                  readOnly: d.sending,
                  keyboardType: TextInputType.multiline,
                  minLines: 1,
                  maxLines: compact ? 2 : 5,
                  onChanged: (_) => suggest(d),
                  style: TextStyle(color: c.text, fontSize: 15, height: 1.35),
                  decoration: InputDecoration(
                    hintText: queue
                        ? 'Add a follow-up…'
                        : 'Ask anything, @ files, / commands',
                    hintStyle: TextStyle(color: c.text3, fontSize: 14),
                    hintMaxLines: 1,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.fromLTRB(12, 9, 12, 4),
                    isDense: true,
                  ),
                ),
                if (d.progress != null)
                  LinearProgressIndicator(value: d.progress),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 0, 6, 3),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Attach files',
                        onPressed: d.sending ? null : attach,
                        icon: const Icon(Icons.add_rounded, size: 22),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: link(
                            Icons.tune_rounded,
                            model,
                            canConfigure && (ready || pane.rateLimit != null)
                                ? configure
                                : null,
                          ),
                        ),
                      ),
                      if (modesAvailable)
                        IconButton(
                          tooltip: chat['mode_label'] ?? 'Mode & permissions',
                          icon: Icon(
                            chat['mode'] == 'plan'
                                ? Icons.checklist
                                : chat['bypass'] == true
                                ? Icons.gpp_maybe_outlined
                                : Icons.gpp_good_outlined,
                            size: 21,
                            color: chat['bypass'] == true ? c.input : null,
                          ),
                          onPressed: ready ? modes : null,
                        ),
                      if (running)
                        IconButton(
                          tooltip: 'Stop turn',
                          icon: Icon(Icons.stop_rounded, color: c.failed),
                          onPressed: () =>
                              ctrl.sendQuickAction(pane.id, 'interrupt'),
                        ),
                      IconButton.filled(
                        tooltip: queue ? 'Queue follow-up' : 'Send prompt',
                        onPressed: d.canSubmit ? () => submit(d) : null,
                        icon: d.sending
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                queue
                                    ? Icons.playlist_add
                                    : Icons.arrow_upward_rounded,
                                size: 20,
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
