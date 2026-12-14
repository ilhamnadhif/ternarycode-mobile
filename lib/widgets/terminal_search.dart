import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/companion_models.dart';
import '../services/ansi_parser.dart';
import '../state/app_controller.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import 'slate_widgets.dart';

/// Freeze the visible output while searching so incoming frames cannot move
/// a result under the user's finger. History is fetched only on request.
class TerminalSearch extends StatefulWidget {
  const TerminalSearch({super.key, required this.pane, required this.controller});
  final CompanionPane pane;
  final AppController controller;

  @override
  State<TerminalSearch> createState() => _TerminalSearchState();
}

class _TerminalSearchState extends State<TerminalSearch> {
  final _query = TextEditingController();
  late final _epoch = widget.controller.hostEpoch;
  late List<String> _lines;
  List<int> _results = [];
  RegExp? _pattern;
  bool _loading = false;
  String _source = 'Screen';

  @override
  void initState() {
    super.initState();
    _index(widget.pane.output);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _index(String output) {
    _lines = const LineSplitter().convert(AnsiTerminalParser.plainText(output));
    _filter();
  }

  void _filter() {
    final term = _query.text.trim();
    _pattern = term.isEmpty ? null : RegExp(RegExp.escape(term), caseSensitive: false);
    _results = [
      for (var i = _lines.length - 1; i >= 0; i--)
        if (_pattern?.hasMatch(_lines[i]) ?? _lines[i].trim().isNotEmpty) i,
    ];
  }

  Future<void> _history() async {
    if (_loading || _epoch != widget.controller.hostEpoch) return;
    setState(() => _loading = true);
    final history = await widget.controller.loadPaneHistory(widget.pane.id, lines: 10000);
    if (!mounted || _epoch != widget.controller.hostEpoch) return;
    setState(() {
      _loading = false;
      if (history == null || history.text.trim().isEmpty) {
        widget.controller.showToast('Earlier output unavailable. Showing the screen.');
        return;
      }
      _source = history.isTranscript ? 'Transcript' : 'History';
      _index(history.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SafeArea(
        top: false,
        child: FractionallySizedBox(
          heightFactor: inset > 0 ? 1 : 0.86,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Search output', style: SlateTypography.title(c, size: 20)),
                        ),
                        IconButton(
                          tooltip: 'Close search',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(PhosphorIconsRegular.x),
                        ),
                      ],
                    ),
                    SlateTextField(
                      controller: _query,
                      hint: 'Find text in ${widget.pane.projectName}',
                      prefixIcon: PhosphorIconsRegular.magnifyingGlass,
                      onChanged: (_) => setState(_filter),
                      suffixIcon: _query.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(PhosphorIconsRegular.x, size: 16),
                              onPressed: () => setState(() {
                                _query.clear();
                                _filter();
                              }),
                            ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$_source · ${_results.length} lines',
                            style: SlateTypography.data(c, color: c.text2),
                          ),
                        ),
                        TextButton(
                          onPressed: _loading
                              ? null
                              : _source == 'Screen'
                              ? _history
                              : () {
                                  setState(() {
                                    _source = 'Screen';
                                    _index(widget.pane.output);
                                  });
                                },
                          child: Text(
                            _loading
                                ? 'Loading…'
                                : _source == 'Screen'
                                ? 'Search history'
                                : 'Back to screen',
                            style: SlateTypography.body2(c).copyWith(color: c.accentText),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_results.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No matching lines',
                      textAlign: TextAlign.center,
                      style: SlateTypography.body(c),
                    ),
                  ),
                ),
              SliverList.builder(
                itemCount: _results.length,
                itemBuilder: (context, index) {
                  final row = _results[index];
                  final text = _lines[row];
                  final spans = <TextSpan>[];
                  var start = 0;
                  if (_pattern != null) {
                    for (final match in _pattern!.allMatches(text)) {
                      spans.add(TextSpan(text: text.substring(start, match.start)));
                      spans.add(
                        TextSpan(
                          text: match[0],
                          style: TextStyle(
                            backgroundColor: c.inputTint,
                            color: c.input,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                      start = match.end;
                    }
                  }
                  spans.add(TextSpan(text: text.substring(start)));
                  return ColoredBox(
                    color: index.isEven ? c.inset : c.sheet,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 50,
                          child: Text(
                            '${row + 1}',
                            textAlign: TextAlign.center,
                            style: SlateTypography.data(c),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text.rich(
                              TextSpan(children: spans),
                              style: SlateTypography.data(c, color: c.termFg, size: 12),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy line ${row + 1}',
                          icon: Icon(PhosphorIconsRegular.copy, size: 17, color: c.text3),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: text));
                            if (mounted) widget.controller.showToast('Copied line ${row + 1}');
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
