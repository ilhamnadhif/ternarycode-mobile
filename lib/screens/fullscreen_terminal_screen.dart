import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../models/companion_models.dart';
import '../state/app_controller.dart';
import '../theme/agent_icons.dart';
import '../theme/slate_theme.dart';
import '../theme/slate_tokens.dart';
import '../widgets/slate_widgets.dart';
import '../widgets/terminal_search.dart';

/// Fullscreen changes only the toolbar. The underlying terminal, history,
/// question and unsent text stay mounted.
class FullscreenToolbar extends StatelessWidget {
  const FullscreenToolbar({super.key, required this.ctrl, required this.pane});
  final AppController ctrl;
  final CompanionPane pane;

  @override
  Widget build(BuildContext context) {
    final c = context.slate;
    final settings = ctrl.settings;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: c.sheet,
        border: Border(bottom: BorderSide(color: c.lineSubtle)),
      ),
      child: Row(
        children: [
          SlateIconButton(
            icon: PhosphorIconsRegular.arrowLeft,
            tooltip: 'Back',
            small: true,
            onPressed: () => ctrl.setFullscreen(null),
          ),
          if (MediaQuery.sizeOf(context).width >= 400) ...[
            AgentTile(agent: pane.agentKey),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${pane.projectName} · ${pane.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SlateTypography.body(c, weight: FontWeight.w500).copyWith(fontSize: 12.5),
                ),
                Text(
                  [pane.profile ?? pane.label, ?pane.branch].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SlateTypography.data(c),
                ),
              ],
            ),
          ),
          SlateIconButton(
            icon: PhosphorIconsRegular.magnifyingGlass,
            tooltip: 'Search output',
            small: true,
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => TerminalSearch(pane: pane, controller: ctrl),
            ),
          ),
          SlateIconButton(
            icon: null,
            label: 'A-',
            tooltip: 'Smaller text',
            small: true,
            onPressed: () => ctrl.updateSettings(
              settings.copyWith(termFontSize: (settings.termFontSize - 1).clamp(9.0, 16.0)),
            ),
          ),
          SlateIconButton(
            icon: null,
            label: 'A+',
            tooltip: 'Larger text',
            small: true,
            onPressed: () => ctrl.updateSettings(
              settings.copyWith(termFontSize: (settings.termFontSize + 1).clamp(9.0, 16.0)),
            ),
          ),
          SlateIconButton(
            icon: PhosphorIconsRegular.arrowUDownLeft,
            tooltip: 'Toggle line wrap',
            small: true,
            active: settings.termWrap,
            onPressed: () => ctrl.updateSettings(settings.copyWith(termWrap: !settings.termWrap)),
          ),
        ],
      ),
    );
  }
}
