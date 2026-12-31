part of 'native_workspace.dart';

/// The phone edits a copy. The desktop validates the row key on save, so an
/// automatic dispatch or desktop edit cannot change a different message.
class _QueuePanel extends StatefulWidget {
  const _QueuePanel({required this.pane, required this.workspace});
  final CompanionPane pane;
  final _WorkspaceState workspace;

  @override
  State<_QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<_QueuePanel> {
  final editor = TextEditingController();
  final added = <ChatFile>[];
  final keep = <int>[];
  Json? editing;
  bool busy = false;
  String? error;
  double? progress;
  int offset = 0;
  List<Json> page = [];
  Json get chat => widget.pane.chat!;
  bool get writable => !widget.pane.readOnly && widget.workspace.writable;
  int get total => chat['queued'] ?? 0;
  List<Json> get entries => offset == 0 ? rows(chat['queue_rows']) : page;

  @override
  void didUpdateWidget(_QueuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.pane.chat;
    if (offset > 0 &&
        (old?['queued'] != total ||
            old?['steer_turn'] != chat['steer_turn'] ||
            old?['steer'] != chat['steer'] ||
            old?['queue_paused'] != chat['queue_paused'])) {
      offset = 0;
      page = [];
    }
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  Future<void> perform(String op, {Json? row, int? start}) async {
    if (busy || !writable) return;
    final turn = chat['steer_turn'];
    final route = ModalRoute.of(context);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = op == 'save'
          ? await uploadChatFiles(
              widget.workspace.request,
              widget.pane.id,
              added,
              cancelled: () =>
                  !mounted || !writable || route?.isActive == false,
              progress: (n) => setState(() => progress = n),
            )
          : <String>[];
      if (!mounted || !writable || route?.isActive == false) return;
      final reply = await widget.workspace.request('chat/queue', {
        'pane': widget.pane.id,
        'thread': chat['thread'],
        'operation': op,
        if (row != null) ...{'index': row['index'], 'key': row['key']},
        'index': ?start,
        if (op == 'steer') 'turn': turn,
        if (op == 'resume') 'key': chat['resume_queue'],
        if (op == 'save') ...{
          'text': editor.text,
          'keep': keep.toList(),
          'files': files,
        },
      });
      if (!mounted || route?.isCurrent != true) return;
      if (op == 'list') {
        if (reply['total'] != total) {
          throw const CompanionApiException('Queue changed. Try again.');
        }
        offset = start!;
        page = rows(reply['rows']);
      } else if (op == 'read') {
        editing = row;
        keep
          ..clear()
          ..addAll(Iterable.generate(rows(row!['files']).length));
        editor.text = reply['text'] as String;
      } else if (reply['ok'] == true) {
        Navigator.pop(context);
      } else {
        throw const CompanionApiException(
          'Check the queue on desktop before trying again.',
        );
      }
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  Future<void> addFiles() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final files = await _pickFiles(added, retained: keep.length);
      if (mounted && editing != null) added.addAll(files);
    } catch (e) {
      error = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget attachment(Json row, Json f, int index) => widget.workspace.fileTile(
    {'id': row['index'], 'role': 'user'},
    index,
    f['name'],
    handle: f['image'] ?? f['upload'],
    queueKey: row['key'],
  );

  Widget item(Json row) {
    final c = context.slate;
    final files = rows(row['files']);
    final pending = row['pending'] == true;
    final index = row['index'] as int;
    final enabled = writable && !busy && !pending;
    return Padding(
      key: ValueKey(row['key']),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${index + 1}', style: SlateTypography.data(c, size: 13)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  (row['text'] as String).isEmpty ? 'Attachment' : row['text'],
                  style: SlateTypography.body(c),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          for (final (i, f) in files.indexed) attachment(row, f, i),
          if ((row['file_count'] ?? 0) > files.length)
            Text(
              'More attachments on desktop',
              style: SlateTypography.body2(c),
            ),
          if (pending)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Waiting for confirmation…'),
            )
          else
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (row['steer'] == true)
                  TextButton.icon(
                    onPressed: enabled
                        ? () => perform('steer', row: row)
                        : null,
                    icon: const Icon(Icons.alt_route_rounded, size: 17),
                    label: const Text('Steer'),
                  ),
                if (row['edit'] == true)
                  IconButton(
                    tooltip: 'Edit queued prompt',
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    onPressed: enabled ? () => perform('read', row: row) : null,
                  ),
                if (row['remove'] == true)
                  IconButton(
                    tooltip: 'Remove from queue',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: enabled
                        ? () => perform('remove', row: row)
                        : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget edit(Json row) {
    final files = rows(row['files']);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        TextField(
          autofocus: true,
          controller: editor,
          minLines: 2,
          maxLines: 6,
          readOnly: busy,
          keyboardType: TextInputType.multiline,
          style: SlateTypography.body(context.slate).copyWith(fontSize: 16),
          decoration: const InputDecoration(hintText: 'Edit queued prompt'),
        ),
        if (progress != null) LinearProgressIndicator(value: progress),
        for (final i in keep)
          Row(
            children: [
              Expanded(child: attachment(row, files[i], i)),
              IconButton(
                tooltip: 'Remove attachment',
                icon: const Icon(Icons.close, size: 18),
                onPressed: busy ? null : () => setState(() => keep.remove(i)),
              ),
            ],
          ),
        for (final file in added)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: isImage(file.name)
                ? Image(
                    image: _chatImage(file, 120),
                    width: 48,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  )
                : const Icon(Icons.description_outlined),
            title: Text(file.name, overflow: TextOverflow.ellipsis),
            onTap: () => _preview(context, file),
            trailing: IconButton(
              tooltip: 'Remove attachment',
              icon: const Icon(Icons.close, size: 18),
              onPressed: busy ? null : () => setState(() => added.remove(file)),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('File or image'),
            onPressed: busy || keep.length + added.length >= 8
                ? null
                : addFiles,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final list = entries;
    final row = editing;
    final hasNext = offset + list.length < total;
    final blocked = !writable || busy;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: row == null ? 'Close queue' : 'Cancel edit',
              icon: Icon(row == null ? Icons.close : Icons.arrow_back),
              onPressed: busy
                  ? null
                  : () {
                      if (row == null) {
                        Navigator.pop(context);
                        return;
                      }
                      setState(() {
                        editing = null;
                        added.clear();
                        error = null;
                      });
                    },
            ),
            Expanded(
              child: Text(
                row != null
                    ? 'Edit #${row['index'] + 1}'
                    : chat['queue_paused'] == true
                    ? 'Paused · $total'
                    : 'Queue · $total',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.title(c, size: 17),
              ),
            ),
            if (row != null)
              ValueListenableBuilder(
                valueListenable: editor,
                builder: (_, value, _) => TextButton(
                  onPressed:
                      blocked ||
                          (value.text.trim().isEmpty &&
                              keep.isEmpty &&
                              added.isEmpty)
                      ? null
                      : () => perform('save', row: row),
                  child: const Text('Save'),
                ),
              )
            else if (chat['resume_queue'] != null)
              Flexible(
                child: TextButton(
                  onPressed: blocked ? null : () => perform('resume'),
                  child: const Text(
                    'Resume queue',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
        if (busy)
          const LinearProgressIndicator(minHeight: 2)
        else
          Divider(height: 1, color: c.line),
        if (error != null || !writable)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              error ?? 'Reconnect to manage queued prompts.',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.failed),
            ),
          ),
        Expanded(
          child: row != null
              ? edit(row)
              : total == 0
              ? const Center(child: Text('Queue empty'))
              : ListView.separated(
                  key: ValueKey(offset),
                  itemBuilder: (_, i) => item(list[i]),
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: c.lineSubtle),
                  itemCount: list.length,
                ),
        ),
        if (row == null && (offset > 0 || hasNext))
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous messages',
                icon: const Icon(Icons.chevron_left),
                onPressed: blocked || offset == 0
                    ? null
                    : () => perform('list', start: offset - 10),
              ),
              Text(
                '${offset + 1}–${offset + list.length} / $total',
                style: SlateTypography.data(c),
              ),
              IconButton(
                tooltip: 'Next messages',
                icon: const Icon(Icons.chevron_right),
                onPressed: blocked || !hasNext
                    ? null
                    : () => perform('list', start: offset + 10),
              ),
            ],
          ),
      ],
    );
  }
}
