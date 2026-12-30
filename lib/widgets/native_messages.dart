part of 'native_workspace.dart';

extension _Transcript on _WorkspaceState {
  Widget rich(String body) => ConversationMarkdown(body);

  Future<void> copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    notice('Copied');
  }

  Future<void> openFile(
    Json message,
    int index,
    Object key,
    String? handle,
  ) async {
    if (!downloading.add(key)) return;
    refresh();
    try {
      final file = await downloadFile(
        request,
        pane.id,
        chat['thread'],
        message['id'],
        index,
        handle: handle,
      );
      if (!mounted) return;
      final ext = file.name.split('.').last.toLowerCase();
      final save = await sheet<bool>(
        file.name,
        (ctx) => [
          if (isImage(file.name))
            SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .42,
              child: InteractiveViewer(
                child: Image.memory(
                  file.bytes,
                  cacheWidth: 1440,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Text('Preview unavailable'),
                ),
              ),
            )
          else if (['txt', 'md', 'json', 'csv', 'tsv'].contains(ext))
            SelectableText(
              utf8.decode(
                file.bytes.take(16384).toList(),
                allowMalformed: true,
              ),
              style: const TextStyle(
                fontFamily: SlateTypography.mono,
                fontSize: 12,
              ),
            ),
          if (file.bytes.length > 16384 &&
              ['txt', 'md', 'json', 'csv', 'tsv'].contains(ext))
            const Text('Preview limited to 16 KB'),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.save_alt),
            label: Text(
              'Save file · ${(file.bytes.length / 1024).toStringAsFixed(1)} KB',
            ),
          ),
        ],
      );
      if (save == true && mounted) {
        await FilePicker.saveFile(fileName: file.name, bytes: file.bytes);
      }
    } catch (e) {
      notice(e);
    } finally {
      downloading.remove(key);
      refresh();
    }
  }

  Widget fileTile(Json item, int index, String name, {String? handle}) {
    final key = (item['id'], index, handle, name);
    final allowed = handle != null || item['role'] == 'assistant';
    final image = allowed && isImage(name);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: c.inset,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: allowed ? () => openFile(item, index, key, handle) : null,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (image && connected)
                  FutureBuilder<ChatFile>(
                    future: thumbnails.putIfAbsent(key, () {
                      if (thumbnails.length >= 24) {
                        thumbnails.remove(thumbnails.keys.first);
                      }
                      return downloadFile(
                        request,
                        pane.id,
                        chat['thread'],
                        item['id'],
                        index,
                        handle: handle,
                        thumbnail: true,
                      );
                    }),
                    builder: (ctx, s) => s.hasData
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: Image.memory(
                                s.data!.bytes,
                                cacheWidth: 480,
                                height: 132,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      image
                          ? Icons.image_outlined
                          : Icons.insert_drive_file_outlined,
                      size: 16,
                      color: c.text2,
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (allowed) ...[
                      const SizedBox(width: 8),
                      if (downloading.contains(key))
                        const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.download_outlined, size: 16, color: c.text3),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget message(Json item) {
    final text = item['text'] as String? ?? '';
    final files = strings(item['files']);
    final outputs = rows(item['outputs']);
    if (item['role'] == 'user') {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(left: 30),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: c.userBubble,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(16),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (text.isNotEmpty) rich(text),
              for (final (i, name) in files.indexed)
                fileTile(item, i, name, handle: item['images']?['$i']),
            ],
          ),
        ),
      );
    }
    if (item['role'] != 'assistant') {
      final failed = item['role'] == 'error';
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            failed ? Icons.error_outline : Icons.info_outline,
            size: 16,
            color: failed ? c.failed : c.text3,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              text,
              textDirection: messageDirection(text),
              style: TextStyle(
                fontSize: 13,
                color: failed ? c.failed : c.text2,
              ),
            ),
          ),
        ],
      );
    }
    final metrics = [
      item['model'] ?? pane.label,
      if (item['ms'] is num) '${(item['ms'] / 1000).toStringAsFixed(1)}s',
      if (item['tokens'] != null) '${item['tokens']} tokens',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        rich(text),
        for (final (i, file) in outputs.indexed)
          fileTile(item, i, file['name']),
        Row(
          children: [
            Expanded(
              child: Text(
                metrics,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.text3),
              ),
            ),
            IconButton(
              tooltip: 'Copy response',
              icon: Icon(Icons.copy_outlined, size: 16, color: c.text3),
              onPressed: () => copy(text),
            ),
          ],
        ),
      ],
    );
  }

  Widget statusIcon(dynamic status) {
    final (icon, color) = switch (status) {
      'live' || 'running' => (Icons.timelapse_rounded, c.running),
      'done' => (Icons.check_circle_outline_rounded, c.done),
      'error' || 'failed' => (Icons.error_outline, c.failed),
      'waiting' => (Icons.help_outline, c.input),
      _ => (Icons.radio_button_unchecked, c.text3),
    };
    return Icon(icon, size: 17, color: color);
  }

  Widget tools(List<Json> steps) {
    final issues = steps.where((s) => s['state'] == 'failed').length;
    final current = steps.where((s) => s['state'] == 'running').lastOrNull;
    return ExpansionTile(
      key: PageStorageKey(('steps', pane.id, steps.first['id'])),
      leading: statusIcon(
        current == null ? (issues > 0 ? 'failed' : 'done') : 'running',
      ),
      title: Text(
        [
          if (current != null) current['text'],
          '${steps.length} ${steps.length == 1 ? 'step' : 'steps'}',
          if (issues > 0) '$issues failed',
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: c.text2, fontSize: 13),
      ),
      dense: true,
      tilePadding: EdgeInsets.zero,
      children: [
        for (final step in steps)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                statusIcon(step['state']),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        step['text'] ?? '',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if ((step['target'] ?? '') != '')
                        SelectableText(
                          step['target'],
                          style: TextStyle(
                            fontFamily: SlateTypography.mono,
                            fontSize: 12,
                            color: c.text2,
                          ),
                        ),
                      if (step['diff'] is String)
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText.rich(
                            TextSpan(
                              style: TextStyle(
                                fontFamily: SlateTypography.mono,
                                fontSize: 12,
                                color: c.text2,
                              ),
                              children: [
                                for (final line in const LineSplitter().convert(
                                  step['diff'],
                                ))
                                  TextSpan(
                                    text: '$line\n',
                                    style: TextStyle(
                                      color: line.startsWith('+')
                                          ? c.done
                                          : line.startsWith('-')
                                          ? c.failed
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget messages() {
    final groups = <List<Json>>[];
    for (final row in history.values) {
      if (query.isNotEmpty &&
          ![
            row['text'],
            row['target'],
            row['files'],
            row['diff'],
          ].join(' ').toLowerCase().contains(query)) {
        continue;
      }
      if (row['role'] == 'tool' &&
          groups.isNotEmpty &&
          groups.last.first['role'] == 'tool') {
        groups.last.add(row);
      } else {
        groups.add([row]);
      }
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: Stack(
          children: [
            ListView.builder(
              controller: scroll,
              reverse: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              itemCount: groups.length + 1,
              itemBuilder: (ctx, i) {
                if (i == groups.length) {
                  return Column(
                    children: [
                      if (more)
                        TextButton.icon(
                          onPressed: loading || !connected ? null : earlier,
                          icon: const Icon(Icons.expand_less),
                          label: Text(
                            loading ? 'Loading…' : 'Earlier messages',
                          ),
                        ),
                      if (groups.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Text(
                            query.isEmpty
                                ? pane.displayTitle
                                : 'No matching messages',
                            style: SlateTypography.title(c, size: 17),
                          ),
                        ),
                    ],
                  );
                }
                final group = groups[groups.length - 1 - i];
                return Padding(
                  key: ValueKey(group.first['id']),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: group.first['role'] == 'tool'
                      ? tools(group)
                      : message(group.first),
                );
              },
            ),
            if (away)
              Positioned(
                bottom: 8,
                right: 16,
                child: IconButton.filledTonal(
                  tooltip: 'Latest',
                  icon: const Icon(Icons.south, size: 18),
                  onPressed: () => scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
