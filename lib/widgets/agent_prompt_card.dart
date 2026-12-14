import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/agent_prompt.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';

/// One answer to an agent's question: an option (with text for a typed answer or a note after a
/// No), the ticks of a list of several, or Esc.
class PromptAnswer {
  const PromptAnswer({this.option, this.text, this.checked, this.cancel = false});

  final int? option;
  final String? text;
  final List<int>? checked;
  final bool cancel;
}

/// The native card for what an agent asks on its terminal (desktop 0.3.35+): a permission with
/// the command or the change, a question with its choices (one, several, or typed in), a plan
/// to approve or change, a folder to trust, an update, or any menu. Every answer goes to the
/// desktop as a choice; the desktop types the keys against the live screen.
class AgentPromptCard extends StatefulWidget {
  const AgentPromptCard({
    super.key,
    required this.prompt,
    required this.agentLabel,
    required this.onAnswer,
    this.answering = false,
    this.compact = false,
    this.maxHeight,
  });

  final AgentPrompt prompt;
  final String agentLabel;
  final ValueChanged<PromptAnswer> onAnswer;

  /// An answer was sent and the desktop still shows this question.
  final bool answering;

  /// The keyboard is open: less room.
  final bool compact;
  final double? maxHeight;

  @override
  State<AgentPromptCard> createState() => _AgentPromptCardState();
}

class _AgentPromptCardState extends State<AgentPromptCard> {
  /// The option whose text field is open (a typed answer, or a note after a No).
  int? _writing;
  final TextEditingController _text = TextEditingController();
  final FocusNode _textFocus = FocusNode();
  Set<int>? _ticks;
  String? _ticksFor;

  AgentPrompt get p => widget.prompt;

  @override
  void didUpdateWidget(covariant AgentPromptCard old) {
    super.didUpdateWidget(old);
    if (old.prompt.id != widget.prompt.id) {
      _writing = null;
      _text.clear();
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  Set<int> get ticks {
    if (_ticksFor != p.formId || _ticks == null) {
      _ticks = p.checkedIndexes;
      _ticksFor = p.formId;
    }
    return _ticks!;
  }

  void _send(PromptAnswer a) {
    if (widget.answering) return;
    FocusScope.of(context).unfocus();
    widget.onAnswer(a);
  }

  void _openWriting(int option) {
    setState(() {
      _writing = option;
      _text.clear();
      if (p.input != null && p.input!.isNotEmpty) {
        _text.text = p.input!;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final tone = _tone(c);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(c, tone),
        if (p.step != null && p.step!.total > 1) ...[const SizedBox(height: 8), _steps(c)],
        if (_question() != null) ...[
          const SizedBox(height: 6),
          Text(
            _question()!,
            style: SlateTypography.body(c, weight: FontWeight.w500).copyWith(fontSize: 13),
          ),
        ],
        for (final n
            in (p.kind == PromptKind.plan ? const <String>[] : p.notes)
                .where((n) => n.trim().isNotEmpty)
                .take(4))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              n,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: SlateTypography.body2(c).copyWith(fontSize: 11.5),
            ),
          ),
        if (p.detail != null && p.detail!.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          _DetailBlock(
            kind: p.detailKind ?? DetailKind.text,
            text: p.detail!,
            title: p.kind == PromptKind.plan ? 'Plan' : p.title,
            compact: widget.compact,
          ),
        ],
        const SizedBox(height: 10),
        ..._answers(c),
      ],
    );
    final card = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: tone.$2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tone.$1.withValues(alpha: 0.32)),
      ),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 160),
        opacity: widget.answering ? 0.55 : 1,
        child: IgnorePointer(ignoring: widget.answering, child: body),
      ),
    );
    final limited = widget.maxHeight == null
        ? card
        : ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.maxHeight!),
            child: SingleChildScrollView(child: card),
          );
    return Stack(
      children: [
        limited,
        if (widget.answering)
          Positioned(
            top: 10,
            right: 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.6, color: tone.$1),
                ),
                const SizedBox(width: 6),
                Text('Sending…', style: SlateTypography.data(c, color: c.text2)),
              ],
            ),
          ),
      ],
    );
  }

  (Color, Color) _tone(SlateColors c) => switch (p.kind) {
    PromptKind.permission || PromptKind.trust => (c.input, c.inputTint),
    PromptKind.plan => (c.hViolet, c.hVioletTint),
    PromptKind.question => (c.accent, c.accentTint),
    PromptKind.update => (c.hGreen, c.hGreenTint),
    PromptKind.select => (c.text2, c.raised),
  };

  String? _question() {
    final q = p.question?.trim();
    if (q == null || q.isEmpty || q == p.title) return null;
    return q;
  }

  Widget _header(SlateColors c, (Color, Color) tone) {
    final (icon, kindLabel) = switch (p.kind) {
      PromptKind.permission => (PhosphorIconsRegular.shieldCheck, 'Permission'),
      PromptKind.question => (PhosphorIconsRegular.chatCircleText, 'Question'),
      PromptKind.plan => (PhosphorIconsRegular.listChecks, 'Plan'),
      PromptKind.trust => (PhosphorIconsRegular.folderLock, 'Trust folder'),
      PromptKind.update => (PhosphorIconsRegular.arrowCircleUp, 'Update'),
      PromptKind.select => (PhosphorIconsRegular.listBullets, 'Choose'),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: tone.$1.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: tone.$1),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$kindLabel · ${widget.agentLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.data(c, size: 10.5, color: tone.$1, weight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                p.title.isEmpty ? 'The agent is asking' : p.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.body(c, weight: FontWeight.w600).copyWith(fontSize: 14),
              ),
            ],
          ),
        ),
        if (p.canCancel && !widget.answering) ...[
          const SizedBox(width: 6),
          _GhostChip(
            label: 'Esc',
            tooltip: 'Cancel (Esc)',
            onTap: () => _send(const PromptAnswer(cancel: true)),
          ),
        ],
      ],
    );
  }

  Widget _steps(SlateColors c) {
    final s = p.step!;
    final labels = s.labels.isNotEmpty
        ? s.labels
        : [for (var i = 0; i < s.total; i++) 'Question ${i + 1}'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Icon(PhosphorIconsRegular.caretRight, size: 10, color: c.text4),
              ),
            Builder(
              builder: (_) {
                final done = i < s.answered.length ? s.answered[i] : i < s.index;
                final current = i == s.index;
                final fg = current ? c.accentText : (done ? c.done : c.text3);
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: current ? c.accent.withValues(alpha: 0.18) : c.hover,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (done && !current) ...[
                        Icon(PhosphorIconsBold.check, size: 10, color: c.done),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        labels[i],
                        style: SlateTypography.data(
                          c,
                          size: 10.5,
                          color: fg,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          if (s.index >= labels.length) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(PhosphorIconsRegular.caretRight, size: 10, color: c.text4),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Review',
                style: SlateTypography.data(
                  c,
                  size: 10.5,
                  color: c.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _answers(SlateColors c) {
    // An answer field open on the desktop (Antigravity CLI's write-in): finish it here.
    if (p.input != null) {
      final opt = p.options.isNotEmpty
          ? p.options[p.selected.clamp(0, p.options.length - 1)]
          : null;
      if (_writing == null && opt != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _writing == null) _openWriting(opt.index);
        });
      }
    }
    if (p.multi) return _multi(c);
    return switch (p.kind) {
      PromptKind.permission ||
      PromptKind.trust ||
      PromptKind.plan ||
      PromptKind.update => _buttons(c),
      PromptKind.question => _choices(c, tiles: true),
      PromptKind.select => _choices(c, tiles: true),
    };
  }

  /// Approvals: the agent's own wording on buttons, Allow first.
  List<Widget> _buttons(SlateColors c) {
    final out = <Widget>[];
    final allows = p.options.where((o) => o.isAllow).toList();
    final others = p.options.where((o) => !o.isAllow).toList();
    for (var i = 0; i < allows.length; i++) {
      final o = allows[i];
      out.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: _OptionButton(
            label: _buttonLabel(o),
            sub: o.label != _buttonLabel(o) ? null : _description(o),
            icon: o.role == OptionRole.allowAlways
                ? PhosphorIconsRegular.infinity
                : PhosphorIconsBold.check,
            primary: i == 0,
            keyHint: o.key,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        ),
      );
    }
    for (final o in others) {
      out.add(const SizedBox(height: 6));
      if (o.role == OptionRole.text) {
        out.add(
          _writing == o.index
              ? _textField(
                  c,
                  o,
                  hint: p.kind == PromptKind.plan
                      ? 'What should change in the plan?'
                      : 'Your answer',
                )
              : _OptionButton(
                  label: o.label,
                  sub: _description(o),
                  icon: PhosphorIconsRegular.pencilSimple,
                  onTap: () => _openWriting(o.index),
                ),
        );
      } else if (o.role == OptionRole.deny) {
        out.add(
          _writing == o.index
              ? _textField(c, o, hint: 'What should ${widget.agentLabel} do instead?', deny: true)
              : Row(
                  children: [
                    Expanded(
                      child: _OptionButton(
                        label: o.label,
                        icon: PhosphorIconsRegular.x,
                        danger: true,
                        keyHint: o.key,
                        onTap: () => _send(PromptAnswer(option: o.index)),
                      ),
                    ),
                    if (p.kind == PromptKind.permission) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: 'No, and say what to do instead',
                        child: _SquareButton(
                          label: 'Add a rejection note',
                          icon: PhosphorIconsRegular.chatTeardropText,
                          onTap: () => _openWriting(o.index),
                        ),
                      ),
                    ],
                  ],
                ),
        );
      } else {
        out.add(
          _OptionButton(
            label: o.label,
            sub: _description(o),
            icon: PhosphorIconsRegular.arrowRight,
            keyHint: o.key,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        );
      }
    }
    return out;
  }

  /// An option's description, without the agent's keyboard hints ("shift+tab to approve with
  /// this feedback"): the phone has buttons for those.
  String? _description(PromptOption o) {
    final d = o.description?.trim();
    if (d == null || d.isEmpty) return null;
    final l = d.toLowerCase();
    if (l.contains('shift+tab') ||
        l.contains('ctrl+') ||
        l.startsWith('(esc)') ||
        l.contains('tab to ')) {
      return null;
    }
    return d;
  }

  String _buttonLabel(PromptOption o) {
    final l = o.label;
    if (p.kind == PromptKind.permission &&
        o.role == OptionRole.allow &&
        (l == 'Yes' || l.startsWith('Yes, proceed') || l.startsWith('Yes, run'))) {
      return 'Allow';
    }
    return l;
  }

  /// Questions and menus: one tile per choice; a tap answers.
  List<Widget> _choices(SlateColors c, {required bool tiles}) {
    final out = <Widget>[];
    final main = p.options.where((o) => o.role != OptionRole.chat).toList();
    final chat = p.options.where((o) => o.role == OptionRole.chat).toList();
    for (final o in main) {
      if (o.role == OptionRole.text) {
        out.add(
          _writing == o.index
              ? _textField(c, o, hint: 'Type your answer')
              : _ChoiceTile(
                  label: 'Type your own answer',
                  description: o.label != 'Type something' && o.label != 'Write-in'
                      ? o.label
                      : null,
                  icon: PhosphorIconsRegular.pencilSimple,
                  onTap: () => _openWriting(o.index),
                ),
        );
      } else if (o.role == OptionRole.submit) {
        out.add(
          _OptionButton(
            label: o.label,
            icon: PhosphorIconsBold.paperPlaneTilt,
            primary: true,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        );
      } else if (o.role == OptionRole.cancel) {
        out.add(
          _OptionButton(
            label: o.label,
            icon: PhosphorIconsRegular.x,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        );
      } else {
        out.add(
          _ChoiceTile(
            label: o.label,
            description: _description(o),
            current: p.kind == PromptKind.select && o.index == p.selected,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        );
      }
      out.add(const SizedBox(height: 6));
    }
    if (out.isNotEmpty) out.removeLast();
    for (final o in chat) {
      out.add(const SizedBox(height: 8));
      out.add(
        Align(
          alignment: Alignment.centerLeft,
          child: _GhostChip(
            label: o.label,
            icon: PhosphorIconsRegular.chatsCircle,
            onTap: () => _send(PromptAnswer(option: o.index)),
          ),
        ),
      );
    }
    return out;
  }

  /// Several choices: tick boxes kept here, sent together.
  List<Widget> _multi(SlateColors c) {
    final opts = p.tickOptions;
    final out = <Widget>[];
    for (final o in opts) {
      final on = ticks.contains(o.index);
      out.add(
        _ChoiceTile(
          label: o.label,
          description: _description(o),
          checkbox: on,
          onTap: () => setState(() {
            on ? ticks.remove(o.index) : ticks.add(o.index);
          }),
        ),
      );
      out.add(const SizedBox(height: 6));
    }
    out.add(
      _OptionButton(
        label: ticks.isEmpty ? 'Send (none chosen)' : 'Send ${ticks.length} chosen',
        icon: PhosphorIconsBold.paperPlaneTilt,
        primary: true,
        onTap: () => _send(PromptAnswer(checked: ticks.toList()..sort())),
      ),
    );
    final chat = p.firstWhereRole(OptionRole.chat);
    if (chat != null) {
      out.add(const SizedBox(height: 8));
      out.add(
        Align(
          alignment: Alignment.centerLeft,
          child: _GhostChip(
            label: chat.label,
            icon: PhosphorIconsRegular.chatsCircle,
            onTap: () => _send(PromptAnswer(option: chat.index)),
          ),
        ),
      );
    }
    return out;
  }

  Widget _textField(SlateColors c, PromptOption o, {required String hint, bool deny = false}) {
    void submit() {
      final t = _text.text.trim();
      if (t.isEmpty) return;
      _send(PromptAnswer(option: o.index, text: t));
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: c.inset,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: deny ? c.failed.withValues(alpha: 0.4) : c.accent.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _textFocus,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => submit(),
              style: SlateTypography.body(c),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                hintStyle: SlateTypography.body(c).copyWith(color: c.text3),
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
              ),
            ),
          ),
          _SquareButton(
            label: 'Cancel writing',
            icon: PhosphorIconsRegular.x,
            onTap: () => setState(() => _writing = null),
          ),
          const SizedBox(width: 4),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (_, v, _) => _SquareButton(
              label: 'Submit answer',
              icon: PhosphorIconsBold.paperPlaneTilt,
              filled: true,
              danger: deny,
              onTap: v.text.trim().isEmpty ? null : submit,
            ),
          ),
        ],
      ),
    );
  }
}

/// The command, change, plan or path an answer is about.
class _DetailBlock extends StatelessWidget {
  const _DetailBlock({
    required this.kind,
    required this.text,
    required this.title,
    this.compact = false,
  });

  final DetailKind kind;
  final String text;
  final String title;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final lines = text.trimRight().split('\n');
    final limit = switch (kind) {
      DetailKind.plan => compact ? 6 : 12,
      DetailKind.diff => compact ? 6 : 10,
      _ => compact ? 4 : 8,
    };
    final cut = lines.length > limit;
    final shown = cut ? lines.take(limit).toList() : lines;
    final content = kind == DetailKind.plan
        ? _PlanText(lines: shown)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < shown.length; i++) _codeLine(c, shown[i], first: i == 0),
            ],
          );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
      decoration: BoxDecoration(
        color: c.inset,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.lineSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: shown.length == 1
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Expanded(child: content),
              const SizedBox(width: 4),
              _SquareButton(
                label: 'Copy details',
                icon: PhosphorIconsRegular.copy,
                small: true,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                    const SnackBar(content: Text('Copied'), duration: Duration(milliseconds: 900)),
                  );
                },
              ),
            ],
          ),
          if (cut)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 30),
                  foregroundColor: c.accentText,
                ),
                onPressed: () => _showFull(context),
                icon: Icon(PhosphorIconsRegular.arrowsOutSimple, size: 13, color: c.accentText),
                label: Text(
                  kind == DetailKind.plan
                      ? 'Read the whole plan (${lines.length} lines)'
                      : 'Show all ${lines.length} lines',
                  style: SlateTypography.data(
                    c,
                    size: 11,
                    color: c.accentText,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _codeLine(SlateColors c, String line, {bool first = false}) {
    Color color = c.termFg;
    final t = line.trimLeft();
    final afterNum = t.replaceFirst(RegExp(r'^\d+\s*'), '');
    if (kind == DetailKind.diff) {
      if (afterNum.startsWith('+')) color = c.termGreen;
      if (afterNum.startsWith('-')) color = c.termRed;
    }
    final prefix = kind == DetailKind.command && first ? '\$ ' : '';
    return Text(
      '$prefix$line',
      style: SlateTypography.data(c, size: 11.5, color: color).copyWith(height: 1.45),
    );
  }

  void _showFull(BuildContext context) {
    final c = context.slate;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.85,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
                child: Row(
                  children: [
                    Expanded(child: Text(title, style: SlateTypography.title(c, size: 17))),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: Icon(PhosphorIconsRegular.x, color: c.text2),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.lineSubtle),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: kind == DetailKind.plan
                      ? _PlanText(lines: text.split('\n'))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (i, l) in text.split('\n').indexed)
                              _codeLine(c, l, first: i == 0),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A plan in Markdown, drawn plainly: headings, bullets, code.
class _PlanText extends StatelessWidget {
  const _PlanText({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final out = <Widget>[];
    var inCode = false;
    for (final raw in lines) {
      final l = raw.trimRight();
      if (l.trimLeft().startsWith('```')) {
        inCode = !inCode;
        continue;
      }
      if (inCode) {
        out.add(Text(l, style: SlateTypography.data(c, size: 11.5, color: c.termFg)));
        continue;
      }
      if (l.trim().isEmpty) {
        out.add(const SizedBox(height: 6));
        continue;
      }
      final h = RegExp(r'^(#{1,4})\s+(.*)$').firstMatch(l.trimLeft());
      if (h != null) {
        final level = h.group(1)!.length;
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Text(
              _inline(h.group(2)!),
              style: SlateTypography.body(
                c,
                weight: FontWeight.w600,
              ).copyWith(fontSize: level <= 1 ? 14.5 : (level == 2 ? 13.5 : 13)),
            ),
          ),
        );
        continue;
      }
      final b = RegExp(r'^(\s*)([-*•]|\d+\.)\s+(.*)$').firstMatch(l);
      if (b != null) {
        final depth = (b.group(1)!.length / 2).floor();
        out.add(
          Padding(
            padding: EdgeInsets.only(left: 4.0 + depth * 12, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 16,
                  child: Text(
                    b.group(2)!.endsWith('.') ? b.group(2)! : '•',
                    style: SlateTypography.body2(c).copyWith(color: c.text3),
                  ),
                ),
                Expanded(
                  child: Text(
                    _inline(b.group(3)!),
                    style: SlateTypography.body2(c).copyWith(color: c.text),
                  ),
                ),
              ],
            ),
          ),
        );
        continue;
      }
      out.add(Text(_inline(l.trim()), style: SlateTypography.body2(c).copyWith(color: c.text)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  /// `**bold**` and `` `code` `` marks dropped (kept plain and readable).
  String _inline(String s) => s.replaceAll('**', '').replaceAll('`', '');
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({
    required this.label,
    required this.onTap,
    this.sub,
    this.icon,
    this.primary = false,
    this.danger = false,
    this.keyHint,
  });

  final String label;
  final String? sub;
  final IconData? icon;
  final bool primary;
  final bool danger;
  final String? keyHint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final bg = primary ? c.accent : (danger ? c.failedTint : c.raised);
    final fg = primary ? c.onAccent : (danger ? c.failed : c.text);
    final border = primary ? c.accent : (danger ? c.failed.withValues(alpha: 0.3) : c.line);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Ink(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: sub == null ? 11 : 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: border),
            ),
            child: Row(
              children: [
                if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 9)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      if (sub != null && sub!.isNotEmpty) ...[
                        const SizedBox(height: 1),
                        Text(
                          sub!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 11,
                            color: primary ? c.onAccent.withValues(alpha: 0.8) : c.text3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (keyHint != null && keyHint != 'esc') ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      border: Border.all(color: fg.withValues(alpha: 0.35)),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(keyHint!, style: SlateTypography.data(c, size: 10, color: fg)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.label,
    required this.onTap,
    this.description,
    this.icon,
    this.checkbox,
    this.current = false,
  });

  final String label;
  final String? description;
  final IconData? icon;

  /// Ticked (`null`: not a tick box).
  final bool? checkbox;

  /// Where the desktop's cursor is (menus).
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final on = checkbox == true;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            decoration: BoxDecoration(
              color: on ? c.accent.withValues(alpha: 0.14) : c.raised,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: on || current ? c.accent.withValues(alpha: 0.55) : c.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: checkbox != null
                      ? Icon(
                          on ? PhosphorIconsFill.checkSquare : PhosphorIconsRegular.square,
                          size: 17,
                          color: on ? c.accent : c.text3,
                        )
                      : Icon(
                          icon ??
                              (current
                                  ? PhosphorIconsFill.caretCircleRight
                                  : PhosphorIconsRegular.circle),
                          size: 16,
                          color: current ? c.accent : c.text3,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: SlateTypography.body(c, weight: FontWeight.w500)),
                      if (description != null && description!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          description!,
                          style: SlateTypography.body2(c).copyWith(fontSize: 11.5),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostChip extends StatelessWidget {
  const _GhostChip({required this.label, required this.onTap, this.icon, this.tooltip});

  final String label;
  final IconData? icon;
  final String? tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final chip = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: c.raised,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: c.lineSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 12, color: c.text2),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: SlateTypography.data(c, size: 11, color: c.text2, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
    this.danger = false,
    this.small = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final bool danger;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    const size = 48.0;
    final bg = filled ? (danger ? c.failed : c.accent) : c.raised;
    final fg = filled ? c.onAccent : c.text2;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Ink(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: onTap == null ? bg.withValues(alpha: 0.5) : bg,
            borderRadius: BorderRadius.circular(8),
            border: filled ? null : Border.all(color: c.lineSubtle),
          ),
          child: Icon(icon, semanticLabel: label, size: small ? 16 : 18, color: fg),
        ),
      ),
    );
  }
}

/// What the agent is doing, under the pane's bar: working (with its own words and time), its
/// mode and model.
class AgentActivityStrip extends StatelessWidget {
  const AgentActivityStrip({
    super.key,
    required this.activity,
    required this.working,
    this.onCycleMode,
  });

  final AgentActivity activity;
  final bool working;

  /// Shift+Tab: the agent's next mode (Claude Code, Antigravity CLI).
  final VoidCallback? onCycleMode;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final chips = <Widget>[];
    if (activity.mode != null) {
      chips.add(_chip(c, PhosphorIconsRegular.gauge, activity.mode!, onTap: onCycleMode));
    }
    if (activity.model != null) {
      chips.add(_chip(c, PhosphorIconsRegular.cpu, activity.model!));
    }
    if (!working && chips.isEmpty) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: c.sheet,
        border: Border(bottom: BorderSide(color: c.lineSubtle)),
      ),
      child: Row(
        children: [
          if (working) ...[
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.4, color: c.running),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                [
                  activity.label ?? 'Working…',
                  if (activity.detail != null) activity.detail!,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SlateTypography.data(
                  c,
                  size: 10.5,
                  color: c.running,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ],
          Expanded(
            flex: 3,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final w in chips) ...[const SizedBox(width: 5), Flexible(child: w)],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(SlateColors c, IconData icon, String text, {VoidCallback? onTap}) {
    final body = Container(
      constraints: const BoxConstraints(maxWidth: 150),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.hover,
        borderRadius: BorderRadius.circular(6),
        border: onTap != null ? Border.all(color: c.lineSubtle) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: c.text3),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SlateTypography.data(c, size: 10, color: c.text2),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 3),
            Icon(PhosphorIconsRegular.arrowsClockwise, size: 9, color: c.text3),
          ],
        ],
      ),
    );
    return onTap == null
        ? body
        : Tooltip(
            message: 'Next mode (Shift+Tab)',
            child: GestureDetector(onTap: onTap, child: body),
          );
  }
}

/// The agents' own slash commands (each checked against the agent's menu), offered above the
/// composer.
const Map<String, List<(String, String)>> agentSlashCommands = {
  'claude': [
    ('/clear', 'New session'),
    ('/compact', 'Summarize context'),
    ('/model', 'Switch model'),
    ('/resume', 'Resume a session'),
    ('/plan', 'Plan mode'),
    ('/context', 'Context use'),
    ('/usage', 'Plan usage'),
    ('/status', 'Status'),
    ('/init', 'Write CLAUDE.md'),
    ('/config', 'Settings'),
    ('/help', 'Help'),
  ],
  'codex': [
    ('/new', 'New chat'),
    ('/compact', 'Summarize context'),
    ('/model', 'Model & effort'),
    ('/permissions', 'What Codex may do'),
    ('/diff', 'Git diff'),
    ('/review', 'Review changes'),
    ('/resume', 'Resume a chat'),
    ('/status', 'Session & tokens'),
    ('/init', 'Write AGENTS.md'),
  ],
  'antigravity': [
    ('/clear', 'New conversation'),
    ('/compact', 'Summarize context'),
    ('/model', 'Switch model'),
    ('/resume', 'Past conversations'),
    ('/config', 'Settings'),
    ('/help', 'Help'),
  ],
};

/// Slash commands of `agent` matching what is typed (`/` alone: all).
List<(String, String)> slashSuggestions(String? agent, String typed) {
  final list = agentSlashCommands[agent] ?? const [];
  final t = typed.trim().toLowerCase();
  if (!t.startsWith('/') || t.contains(' ')) return const [];
  return list.where((e) => e.$1.startsWith(t) && e.$1 != t).toList();
}

/// A row of slash commands to tap, over the composer.
class SlashCommandBar extends StatelessWidget {
  const SlashCommandBar({super.key, required this.commands, required this.onPick});

  final List<(String, String)> commands;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: commands.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) {
          final (cmd, what) = commands[i];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => onPick(cmd),
              borderRadius: BorderRadius.circular(8),
              child: Ink(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: c.raised,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: c.lineSubtle),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cmd,
                      style: SlateTypography.data(
                        c,
                        size: 11.5,
                        color: c.accentText,
                        weight: FontWeight.w600,
                      ),
                    ),
                    Text(what, style: SlateTypography.data(c, size: 9.5, color: c.text3)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
