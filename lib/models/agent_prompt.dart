/// What an agent's terminal asks right now, as the desktop reads it from the screen
/// (`src/agent_prompt.rs`, TernaryCode desktop 0.3.35+): a permission, a question with choices, a
/// plan to approve, a folder to trust, an update, or a menu. The phone shows it as a card and
/// answers with `POST /api/pane/<id>/answer`; the desktop types the keys for it.
library;

enum PromptKind { permission, question, plan, trust, update, select }

enum OptionRole { allow, allowAlways, deny, text, submit, chat, cancel, neutral }

enum DetailKind { command, diff, plan, text }

PromptKind _kind(String? s) => switch (s) {
      'permission' => PromptKind.permission,
      'question' => PromptKind.question,
      'plan' => PromptKind.plan,
      'trust' => PromptKind.trust,
      'update' => PromptKind.update,
      _ => PromptKind.select,
    };

OptionRole _role(String? s) => switch (s) {
      'allow' => OptionRole.allow,
      'allow_always' => OptionRole.allowAlways,
      'deny' => OptionRole.deny,
      'text' => OptionRole.text,
      'submit' => OptionRole.submit,
      'chat' => OptionRole.chat,
      'cancel' => OptionRole.cancel,
      _ => OptionRole.neutral,
    };

DetailKind? _detailKind(String? s) => switch (s) {
      'command' => DetailKind.command,
      'diff' => DetailKind.diff,
      'plan' => DetailKind.plan,
      'text' => DetailKind.text,
      _ => null,
    };

class PromptOption {
  const PromptOption({
    required this.index,
    required this.label,
    this.description,
    this.role = OptionRole.neutral,
    this.key,
    this.checked,
  });

  /// Place in the list as drawn on the desktop.
  final int index;
  final String label;
  final String? description;
  final OptionRole role;

  /// The agent's own key for it (Codex: `y`, `p`, `a`, `esc`).
  final String? key;

  /// Ticked, in a list of several choices (`null`: not a tick box).
  final bool? checked;

  bool get isAllow => role == OptionRole.allow || role == OptionRole.allowAlways;

  factory PromptOption.fromJson(Map<String, dynamic> j) => PromptOption(
        index: (j['index'] as num?)?.toInt() ?? 0,
        label: (j['label'] as String?) ?? '',
        description: j['description'] as String?,
        role: _role(j['role'] as String?),
        key: j['key'] as String?,
        checked: j['checked'] as bool?,
      );
}

class PromptStep {
  const PromptStep({
    required this.index,
    required this.total,
    this.labels = const [],
    this.answered = const [],
  });

  final int index;
  final int total;
  final List<String> labels;
  final List<bool> answered;

  factory PromptStep.fromJson(Map<String, dynamic> j) => PromptStep(
        index: (j['index'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 1,
        labels: ((j['labels'] as List?) ?? const []).whereType<String>().toList(),
        answered: ((j['answered'] as List?) ?? const []).whereType<bool>().toList(),
      );
}

class AgentPrompt {
  const AgentPrompt({
    required this.id,
    this.formId = '',
    required this.kind,
    this.agent,
    required this.title,
    this.question,
    this.notes = const [],
    this.detail,
    this.detailKind,
    this.step,
    this.multi = false,
    this.options = const [],
    this.selected = 0,
    this.input,
    this.canCancel = true,
    this.hint,
  });

  final String id;
  final String formId;
  final PromptKind kind;
  final String? agent;
  final String title;
  final String? question;
  final List<String> notes;
  final String? detail;
  final DetailKind? detailKind;
  final PromptStep? step;
  final bool multi;
  final List<PromptOption> options;
  final int selected;

  /// An answer field open on the desktop (Antigravity CLI's write-in), with its text.
  final String? input;
  final bool canCancel;
  final String? hint;

  factory AgentPrompt.fromJson(Map<String, dynamic> j) => AgentPrompt(
        id: (j['id'] as String?) ?? '',
        formId: (j['form_id'] as String?) ?? '',
        kind: _kind(j['kind'] as String?),
        agent: j['agent'] as String?,
        title: (j['title'] as String?) ?? '',
        question: j['question'] as String?,
        notes: ((j['notes'] as List?) ?? const []).whereType<String>().toList(),
        detail: j['detail'] as String?,
        detailKind: _detailKind(j['detail_kind'] as String?),
        step: j['step'] is Map<String, dynamic>
            ? PromptStep.fromJson(j['step'] as Map<String, dynamic>)
            : null,
        multi: (j['multi'] as bool?) ?? false,
        options: ((j['options'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PromptOption.fromJson)
            .toList(),
        selected: (j['selected'] as num?)?.toInt() ?? 0,
        input: j['input'] as String?,
        canCancel: (j['can_cancel'] as bool?) ?? true,
        hint: j['hint'] as String?,
      );

  /// The choices to tick in a list of several (not "Submit", "Type something", "Chat about this").
  List<PromptOption> get tickOptions =>
      options.where((o) => o.checked != null && o.role != OptionRole.text).toList();

  /// The ticked ones as the desktop shows them now.
  Set<int> get checkedIndexes =>
      {for (final o in options) if (o.checked == true) o.index};

  PromptOption? firstWhereRole(OptionRole role) {
    for (final o in options) {
      if (o.role == role) return o;
    }
    return null;
  }

  /// Used when explicitly selecting the affirmative option on the full card.
  PromptOption? get approveOption =>
      firstWhereRole(OptionRole.allow) ?? firstWhereRole(OptionRole.allowAlways);

  PromptOption? get denyOption => firstWhereRole(OptionRole.deny);

  /// Quick actions must never grant persistent access or hide part of a command.
  bool get canAnswerFromNotification =>
      id.isNotEmpty &&
      kind == PromptKind.permission &&
      detailKind == DetailKind.command &&
      (detail?.trim().isNotEmpty ?? false) &&
      !detail!.trim().contains(RegExp(r'[\r\n]')) &&
      summary.length <= 120 &&
      firstWhereRole(OptionRole.allow) != null &&
      denyOption != null;

  /// One line for lists and notifications: "Bash command · touch x.txt".
  String get summary {
    final d = detail?.trim().split('\n').first.trim();
    if (kind == PromptKind.plan) return 'Plan ready · $title';
    if (d != null && d.isNotEmpty && detailKind == DetailKind.command) {
      return '$title · $d';
    }
    return question != null && question!.isNotEmpty && kind == PromptKind.permission
        ? '$title · ${question!}'
        : title;
  }
}

/// What the agent is doing, from its status lines.
class AgentActivity {
  const AgentActivity({
    this.working = false,
    this.label,
    this.detail,
    this.mode,
    this.model,
  });

  final bool working;
  final String? label;
  final String? detail;
  final String? mode;
  final String? model;

  factory AgentActivity.fromJson(Map<String, dynamic> j) => AgentActivity(
        working: (j['working'] as bool?) ?? false,
        label: j['label'] as String?,
        detail: j['detail'] as String?,
        mode: j['mode'] as String?,
        model: j['model'] as String?,
      );
}
