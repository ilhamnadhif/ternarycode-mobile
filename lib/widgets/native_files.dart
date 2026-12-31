part of 'native_workspace.dart';

Future<List<ChatFile>> _pickFiles(
  List<ChatFile> files, {
  int retained = 0,
}) async {
  final selected = await FilePicker.pickFiles(
    allowMultiple: true,
    type: FileType.custom,
    allowedExtensions: chatExtensions,
  );
  if (selected == null) return [];
  final out = <ChatFile>[];
  int size = files.fold<int>(0, (n, f) => n + f.bytes.length);
  if (selected.files.length + files.length + retained > 8) {
    throw const CompanionApiException('Up to 8 attachments per prompt.');
  }
  for (final entry in selected.files) {
    if (entry.path == null || !validChatFile(entry.name)) {
      throw const CompanionApiException('Unsupported attachment.');
    }
    final source = File(entry.path!);
    size += await source.length();
    if (size > maxChatBytes) {
      throw const CompanionApiException('Attachments can total up to 12 MB.');
    }
    final bytes = await source.readAsBytes();
    if (bytes.isEmpty || bytes.length != entry.size) {
      throw const CompanionApiException('Empty or incomplete file.');
    }
    out.add((name: entry.name, bytes: bytes));
  }
  return out;
}

// Cap both dimensions without stretching or upscaling long screenshots.
// Keep the original bytes for saving and sending.
ImageProvider _chatImage(ChatFile file, int edge) => ResizeImage(
  MemoryImage(file.bytes),
  width: edge,
  height: edge,
  policy: ResizeImagePolicy.fit,
);

Future<void> _preview(
  BuildContext context,
  ChatFile file, {
  bool save = false,
}) async {
  final ext = file.name.split('.').last.toLowerCase();
  final image = isImage(file.name);
  const readable = {'txt', 'md', 'csv', 'tsv', 'json', 'html', 'svg'};
  final size = file.bytes.length;
  final label = size < 1024
      ? '$size B'
      : size < 1024 * 1024
      ? '${(size / 1024).ceil()} KB'
      : '${(size / 1048576).toStringAsFixed(1)} MB';
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (ctx) {
        final c = ctx.slate;
        return Scaffold(
          backgroundColor: c.window,
          appBar: AppBar(
            backgroundColor: c.chrome,
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SlateTypography.body(c, weight: FontWeight.w600),
                ),
                Text(label, style: SlateTypography.body2(c)),
              ],
            ),
            actions: [
              if (save)
                IconButton(
                  tooltip: 'Save file',
                  icon: const Icon(Icons.download_outlined),
                  onPressed: () async {
                    try {
                      await FilePicker.saveFile(
                        fileName: file.name,
                        bytes: file.bytes,
                      );
                    } catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text('Could not save file. $e')),
                        );
                      }
                    }
                  },
                ),
            ],
          ),
          body: SafeArea(
            child: image
                ? SizedBox.expand(
                    child: InteractiveViewer(
                      maxScale: 6,
                      child: Image(
                        image: _chatImage(file, 2048),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Center(
                          child: Text('Image preview unavailable'),
                        ),
                      ),
                    ),
                  )
                : readable.contains(ext)
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (size > 65536)
                        const Text('Previewing the first 64 KB'),
                      SelectableText(
                        utf8.decode(
                          file.bytes.take(65536).toList(),
                          allowMalformed: true,
                        ),
                        style: SlateTypography.data(c, size: 14, color: c.text),
                      ),
                    ],
                  )
                : Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.description_outlined,
                            color: c.text2,
                            size: 40,
                          ),
                          const SizedBox(height: 12),
                          Text(file.name, textAlign: TextAlign.center),
                          const SizedBox(height: 6),
                          Text(
                            save
                                ? 'Save to open this file in another app.'
                                : 'Preview unavailable for this format.',
                            style: SlateTypography.body2(c),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    ),
  );
}
