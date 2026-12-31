part of 'native_workspace.dart';

extension _Controls on _WorkspaceState {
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

  Widget composer(ChatDraft d, bool compact, bool tiny) {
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
              border: Border.all(
                color: focus.hasFocus ? c.accent : c.lineStrong,
              ),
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
                  readOnly: d.sending || applying,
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
                        tooltip: 'Add files or context',
                        onPressed: d.sending || applying
                            ? null
                            : () => addContext(d),
                        icon: const Icon(Icons.add_rounded, size: 23),
                      ),
                      Expanded(child: modelControls(d)),
                      if (running)
                        IconButton(
                          tooltip: 'Stop turn',
                          icon: Icon(Icons.stop_rounded, color: c.failed),
                          onPressed: () =>
                              ctrl.sendQuickAction(pane.id, 'interrupt'),
                        ),
                      IconButton.filled(
                        tooltip: queue ? 'Queue follow-up' : 'Send prompt',
                        onPressed: d.canSubmit && !applying
                            ? () => submit(d)
                            : null,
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
          if (!tiny || MediaQuery.viewInsetsOf(context).bottom == 0) metadata(),
        ],
      ),
    );
  }
}
