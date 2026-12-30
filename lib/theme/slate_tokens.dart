import 'package:flutter/material.dart';

/// Desktop default palette (src/ui/style.rs and tc-term/src/scheme.rs).
/// Small phone labels use a higher-contrast midpoint between muted and faint.
/// The canvas, chrome, user bubble and composer match the opaque desktop fills.
@immutable
class SlateColors extends ThemeExtension<SlateColors> {
  const SlateColors({
    required this.isDark,
    required this.window,
    required this.chrome,
    required this.userBubble,
    required this.composer,
    required this.sheet,
    required this.raised,
    required this.overlay,
    required this.menu,
    required this.inset,
    required this.scrim,
    required this.hover,
    required this.active,
    required this.selected,
    required this.lineSubtle,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.text2,
    required this.text3,
    required this.text4,
    required this.accent,
    required this.accentHover,
    required this.accentText,
    required this.accentTint,
    required this.onAccent,
    required this.focusGlow,
    required this.running,
    required this.input,
    required this.done,
    required this.failed,
    required this.idle,
    required this.limited,
    required this.cooldown,
    required this.runningTint,
    required this.inputTint,
    required this.doneTint,
    required this.failedTint,
    required this.limitedTint,
    required this.cooldownTint,
    required this.idleTint,
    required this.diffAdd,
    required this.diffDel,
    required this.termFg,
    required this.termDim,
    required this.termBlue,
    required this.termGreen,
    required this.termYellow,
    required this.termRed,
    required this.termMag,
    required this.termCyan,
    required this.claude,
  });

  final bool isDark;

  // Surfaces
  final Color window;
  final Color chrome;
  final Color userBubble;
  final Color composer;
  final Color sheet;
  final Color raised;
  final Color overlay;
  final Color menu;
  final Color inset;
  final Color scrim;

  // Interaction states
  final Color hover;
  final Color active;
  final Color selected;

  // Hairlines
  final Color lineSubtle;
  final Color line;
  final Color lineStrong;

  // Text
  final Color text;
  final Color text2;
  final Color text3;
  final Color text4;

  // Accent
  final Color accent;
  final Color accentHover;
  final Color accentText;
  final Color accentTint;
  final Color onAccent;
  final Color focusGlow;

  // Semantic statuses
  final Color running;
  final Color input;
  final Color done;
  final Color failed;
  final Color idle;
  final Color limited;
  final Color cooldown;

  // Status tints
  final Color runningTint;
  final Color inputTint;
  final Color doneTint;
  final Color failedTint;
  final Color limitedTint;
  final Color cooldownTint;
  final Color idleTint;

  // Diff & terminal ANSI
  final Color diffAdd;
  final Color diffDel;
  final Color termFg;
  final Color termDim;
  final Color termBlue;
  final Color termGreen;
  final Color termYellow;
  final Color termRed;
  final Color termMag;
  final Color termCyan;
  final Color claude;

  static const SlateColors dark = SlateColors(
    isDark: true,
    window: Color(0xFF151517),
    chrome: Color(0xFF0D0D0F),
    userBubble: Color(0xFF262930),
    composer: Color(0xFF1B1C20),
    sheet: Color(0xFF19191C),
    raised: Color(0xFF1D1D20),
    overlay: Color(0xFF19191C),
    menu: Color(0xFF232327),
    inset: Color(0xFF101012),
    scrim: Color(0x9E000000),
    hover: Color(0x0BFFFFFF),
    active: Color(0x14FFFFFF),
    selected: Color(0x13FFFFFF),
    lineSubtle: Color(0x14FFFFFF),
    line: Color(0x14FFFFFF),
    lineStrong: Color(0x24FFFFFF),
    text: Color(0xFFEDEDF0),
    text2: Color(0xFFA1A1AA),
    text3: Color(0xFF97979F),
    text4: Color(0xFF75757E),
    accent: Color(0xFF2E6BE6),
    accentHover: Color(0xFF3A78F0),
    accentText: Color(0xFF85AFFF),
    accentTint: Color(0x292E6BE6),
    onAccent: Color(0xFFFFFFFF),
    focusGlow: Color(0x7385AFFF),
    running: Color(0xFF6AA5FF),
    input: Color(0xFFF0AD42),
    done: Color(0xFF4DC48C),
    failed: Color(0xFFF06560),
    idle: Color(0xFFA1A1AA),
    limited: Color(0xFFF0894A),
    cooldown: Color(0xFF62CCD8),
    runningTint: Color(0x196AA5FF),
    inputTint: Color(0x19F0AD42),
    doneTint: Color(0x194DC48C),
    failedTint: Color(0x19F06560),
    limitedTint: Color(0x19F0894A),
    cooldownTint: Color(0x1962CCD8),
    idleTint: Color(0x0BFFFFFF),
    diffAdd: Color(0x1C4DC48C),
    diffDel: Color(0x1CF06560),
    termFg: Color(0xFFDCDEE4),
    termDim: Color(0xFF97979F),
    termBlue: Color(0xFF7AA7FF),
    termGreen: Color(0xFF7FD19A),
    termYellow: Color(0xFFEBC06A),
    termRed: Color(0xFFF07470),
    termMag: Color(0xFFC49BFF),
    termCyan: Color(0xFF62CCD8),
    claude: Color(0xFFD97757),
  );

  static const SlateColors light = SlateColors(
    isDark: false,
    window: Color(0xFFF3F2ED),
    chrome: Color(0xFFE5E4DF),
    userBubble: Color(0xFFE9E8E2),
    composer: Color(0xFFFAF9F5),
    sheet: Color(0xFFF8F7F2),
    raised: Color(0xFFFAF9F5),
    overlay: Color(0xFFF8F7F2),
    menu: Color(0xFFFAF9F5),
    inset: Color(0xFFE9E8E2),
    scrim: Color(0x57000000),
    hover: Color(0x0D1F2024),
    active: Color(0x161F2024),
    selected: Color(0x121F2024),
    lineSubtle: Color(0x161F2024),
    line: Color(0x1A1F2024),
    lineStrong: Color(0x2C1F2024),
    text: Color(0xFF1F2024),
    text2: Color(0xFF50525C),
    text3: Color(0xFF5E606A),
    text4: Color(0xFF71737E),
    accent: Color(0xFF1D5CBD),
    accentHover: Color(0xFF184FA6),
    accentText: Color(0xFF184FA8),
    accentTint: Color(0x1E1D5CBD),
    onAccent: Color(0xFFFAF9F5),
    focusGlow: Color(0x73184FA8),
    running: Color(0xFF1D5CBD),
    input: Color(0xFF915305),
    done: Color(0xFF156F43),
    failed: Color(0xFFB82925),
    idle: Color(0xFF50525C),
    limited: Color(0xFFA34506),
    cooldown: Color(0xFF0D6D80),
    runningTint: Color(0x121D5CBD),
    inputTint: Color(0x12915305),
    doneTint: Color(0x12156F43),
    failedTint: Color(0x12B82925),
    limitedTint: Color(0x12A34506),
    cooldownTint: Color(0x120D6D80),
    idleTint: Color(0x0D1F2024),
    diffAdd: Color(0x14156F43),
    diffDel: Color(0x14B82925),
    termFg: Color(0xFF1F2024),
    termDim: Color(0xFF50525C),
    termBlue: Color(0xFF1D58B8),
    termGreen: Color(0xFF156F43),
    termYellow: Color(0xFF8C5105),
    termRed: Color(0xFFB82925),
    termMag: Color(0xFF6D3AC4),
    termCyan: Color(0xFF0D6D80),
    claude: Color(0xFFC65D3B),
  );

  (Color fg, Color tint) statusTone(String status) {
    switch (status) {
      case 'running':
        return (running, runningTint);
      case 'needs_input':
        return (input, inputTint);
      case 'done':
        return (done, doneTint);
      case 'failed':
      case 'error':
        return (failed, failedTint);
      case 'rate_limited':
        return (limited, limitedTint);
      case 'cooldown':
        return (cooldown, cooldownTint);
      default:
        return (idle, idleTint);
    }
  }

  @override
  SlateColors copyWith({bool? isDark}) => (isDark ?? this.isDark) ? dark : light;

  @override
  SlateColors lerp(ThemeExtension<SlateColors>? other, double t) {
    if (other is! SlateColors) return this;
    return t < 0.5 ? this : other;
  }
}

extension SlateBuildContext on BuildContext {
  SlateColors get slate =>
      Theme.of(this).extension<SlateColors>() ?? SlateColors.dark;
}
