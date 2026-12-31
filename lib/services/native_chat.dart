import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

import 'companion_api.dart';

typedef Json = Map<String, dynamic>;
typedef ChatRequest = Future<Json> Function(String endpoint, Json body);
typedef ChatFile = ({String name, Uint8List bytes});
const maxChatBytes = 12 * 1024 * 1024;
const chatExtensions = [
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'pdf',
  'csv',
  'tsv',
  'txt',
  'md',
  'json',
  'zip',
  'doc',
  'docx',
  'xlsx',
  'xls',
  'pptx',
  'mp3',
  'mp4',
  'wav',
  'mov',
  'html',
  'svg',
];

List<Json> rows(dynamic value) =>
    value is List ? value.whereType<Json>().toList() : [];
List<String> strings(dynamic value) =>
    value is List ? value.whereType<String>().toList() : [];
bool isImage(String name) => const [
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
].contains(name.split('.').last.toLowerCase());
bool validChatFile(String name) =>
    !name.startsWith('.') &&
    utf8.encode(name).length <= 180 &&
    !RegExp(r'[/\\:\x00-\x1f\x7f-\x9f]').hasMatch(name) &&
    name.contains('.') &&
    chatExtensions.contains(name.split('.').last.toLowerCase());

Future<ChatFile> downloadFile(
  ChatRequest request,
  int pane,
  String thread,
  int message,
  int index, {
  String? handle,
  String? queueKey,
  bool thumbnail = false,
}) async {
  final data = BytesBuilder(copy: false);
  int? total;
  String? name;
  List<String> checksums = [];
  int chunk = 0;
  do {
    const invalid = CompanionApiException(
      'File changed or incomplete. Try again.',
    );
    if (chunk > 0 && chunk > checksums.length) throw invalid;
    final checksum = chunk == 0 ? null : checksums[chunk - 1];
    final part = await request('download', {
      'pane': pane,
      'thread': thread,
      'message': message,
      'index': index,
      'id': ?handle,
      'queue_key': ?queueKey,
      'offset': data.length,
      'thumbnail': thumbnail,
      'checksum': ?checksum,
    });
    name ??= part['name'] as String?;
    total ??= part['size'] as int?;
    if (total == null ||
        total < 0 ||
        total > maxChatBytes ||
        total != part['size'] ||
        name == null ||
        name != part['name'] ||
        !validChatFile(name)) {
      throw invalid;
    }
    if (chunk == 0) checksums = strings(part['checksums']);
    final bytes = base64Decode(part['data'] as String);
    if ((bytes.isEmpty && total > 0) ||
        data.length + bytes.length > total ||
        (checksum != null &&
            base64Encode(sha256.convert(bytes).bytes) != checksum)) {
      throw invalid;
    }
    data.add(bytes);
    chunk++;
  } while (data.length < total);
  return (name: name, bytes: data.takeBytes());
}

/// One instance per host epoch, pane and chat thread. Only one revision can
/// be in flight. A lost response never schedules another send.
class ChatDraft extends ChangeNotifier {
  ChatDraft(this.pane, this.request) {
    editor.addListener(_watchComposition);
  }
  final int pane;
  final ChatRequest request;
  final editor = TextEditingController();
  final files = <ChatFile>[];
  int version = 0, localFiles = 0;
  String _base = '';
  bool _closed = false, _writing = false, sending = false, available = false;
  double? progress;
  String? error;
  Json? conflict, _pending;
  Timer? _timer;
  (String, String?)? _next;
  bool get dirty => editor.text != _base;
  bool get composing =>
      editor.value.composing.isValid && !editor.value.composing.isCollapsed;
  bool get canSubmit =>
      available &&
      version > 0 &&
      !sending &&
      conflict == null &&
      localFiles == 0 &&
      !_closed &&
      (editor.text.trim().isNotEmpty || files.isNotEmpty);
  bool get busy => _writing;

  // Keyboards can commit a candidate by dropping the composing range
  // without changing the text. TextField.onChanged skips that update.
  bool _wasComposing = false;
  String _previousText = '';
  void _watchComposition() {
    final active = composing;
    final rangeOnly = _wasComposing != active && _previousText == editor.text;
    _wasComposing = active;
    _previousText = editor.text;
    if (rangeOnly) {
      scheduleMicrotask(() {
        if (!_closed && composing == active && !sending && error == null) {
          changed();
        }
      });
    }
  }

  void _accept(Json incoming, {bool keep = false}) {
    version = incoming['version'] as int;
    _base = incoming['text'] as String;
    localFiles = incoming['local_files'] as int? ?? 0;
    conflict = null;
    error = null;
    if (!keep && editor.text != _base) {
      editor.value = TextEditingValue(
        text: _base,
        selection: TextSelection.collapsed(offset: _base.length),
      );
    }
  }

  void receive(Json? incoming) {
    available = incoming != null;
    if (incoming == null) {
      _timer?.cancel();
      return;
    }
    if (incoming['version'] == version) {
      localFiles = incoming['local_files'] ?? 0;
    }
    if (incoming['version'] <= version) return;
    if (_writing || composing) {
      if (_pending == null || incoming['version'] > _pending!['version']) {
        _pending = incoming;
      }
    } else if (dirty && editor.text != incoming['text']) {
      if (conflict == null || incoming['version'] >= conflict!['version']) {
        conflict = incoming;
      }
    } else {
      _accept(incoming);
    }
  }

  void resolve(bool keep) {
    if (conflict == null) return;
    _accept(conflict!, keep: keep);
    changed();
  }

  void changed() {
    _timer?.cancel();
    if (!sending) error = null;
    if (!composing && !_writing && available && _pending != null) {
      final pending = _pending;
      _pending = null;
      receive(pending);
    }
    if (dirty &&
        available &&
        !composing &&
        conflict == null &&
        !sending &&
        error == null) {
      _timer = Timer(const Duration(milliseconds: 450), () => write('edit'));
    }
    if (!_closed) notifyListeners();
  }

  void attach(List<ChatFile> incoming) {
    final all = [...files, ...incoming];
    if (all.length > 8 ||
        all.fold<int>(0, (n, f) => n + f.bytes.length) > maxChatBytes ||
        incoming.any((f) => !validChatFile(f.name) || f.bytes.isEmpty)) {
      throw const CompanionApiException(
        'Choose up to 8 supported files, 12 MB total.',
      );
    }
    if (sending || _closed) return;
    files.addAll(incoming);
    notifyListeners();
  }

  // IMEs leave the last word composing until a space is typed. Only an
  // explicit action commits it. Auto-save still waits for IME confirmation.
  void commitInput() {
    if (!composing || _closed) return;
    editor.clearComposing();
    if (!_writing && _pending != null) {
      final pending = _pending!;
      _pending = null;
      if (pending['version'] > version && pending['text'] != editor.text) {
        conflict = pending;
      } else {
        receive(pending);
      }
      notifyListeners();
    }
  }

  Future<void> write(String operation, {String? queued, String? turn}) async {
    if ((operation == 'send' || operation == 'steer') && canSubmit) {
      commitInput();
    }
    if (_closed ||
        !available ||
        composing ||
        conflict != null ||
        version == 0 ||
        sending) {
      return;
    }
    final editing = operation == 'edit';
    if (editing && !dirty) return;
    if (!editing && operation != 'edit-queue' && !canSubmit) return;
    if (operation == 'edit-queue' &&
        (dirty || files.isNotEmpty || localFiles > 0 || _writing)) {
      return;
    }
    _timer?.cancel();
    if (_writing) {
      if (!editing) {
        _next = (operation, turn);
        sending = true;
        notifyListeners();
      }
      return;
    }
    final text = editor.text;
    _writing = true;
    sending = !editing;
    error = null;
    notifyListeners();
    try {
      final ids = editing
          ? <String>[]
          : await uploadChatFiles(
              request,
              pane,
              files,
              cancelled: () => _closed || !available,
              progress: (value) {
                progress = value;
                notifyListeners();
              },
            );
      if (_closed || !available) return;
      final result = await request('draft', {
        'pane': pane,
        'version': version,
        'operation': operation,
        'turn': ?turn,
        'text': queued ?? text,
        'files': ids,
      });
      if (_closed) return;
      if (result['conflict'] case final Json latest) {
        if (editing && latest['text'] == editor.text) {
          _accept(latest);
        } else {
          conflict = latest;
        }
      } else if (result['draft'] case final Json draft) {
        _accept(draft, keep: text != editor.text || composing);
        if (!editing) files.clear();
      } else {
        throw const CompanionApiException(
          'No confirmation received. Check the conversation.',
        );
      }
    } catch (e) {
      error = editing
          ? 'Draft not synced. $e'
          : 'Check the conversation before retrying. $e';
    } finally {
      final next = _next;
      _next = null;
      _writing = false;
      sending = false;
      progress = null;
      if (!_closed) {
        if (available && _pending != null && !composing) {
          final incoming = _pending;
          _pending = null;
          receive(incoming);
        }
        if (next != null && error == null && conflict == null && canSubmit) {
          unawaited(write(next.$1, turn: next.$2));
        } else if (dirty &&
            error == null &&
            conflict == null &&
            text != editor.text) {
          changed();
        } else {
          notifyListeners();
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    editor.dispose();
    super.dispose();
  }
}

Future<List<String>> uploadChatFiles(
  ChatRequest request,
  int pane,
  List<ChatFile> files, {
  required bool Function() cancelled,
  required ValueChanged<double> progress,
}) async {
  final ids = <String>[];
  final total = files.fold<int>(0, (n, f) => n + f.bytes.length);
  int sent = 0;
  for (final f in files) {
    String id = '';
    for (int start = 0; start < f.bytes.length;) {
      if (cancelled()) {
        throw const CompanionApiException('Transfer cancelled.');
      }
      final end = (start + 40960).clamp(0, f.bytes.length);
      final response = await request('upload', {
        'pane': pane,
        'id': id,
        'name': f.name,
        'offset': start,
        'text': base64Encode(Uint8List.sublistView(f.bytes, start, end)),
      });
      final next = response['id'] as String?;
      if (next == null || next.isEmpty || (id.isNotEmpty && next != id)) {
        throw const CompanionApiException('Upload interrupted.');
      }
      id = next;
      sent += end - start;
      start = end;
      if (!cancelled()) progress(sent / total);
    }
    ids.add(id);
  }
  return ids;
}
