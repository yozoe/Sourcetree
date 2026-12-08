import 'package:flutter/material.dart';

export 'design_icons.dart';

// GENERATED from the Git Desktop design system tokens (tokens.json).
// 由 Git Desktop 设计规范 tokens.json 生成；修改值时请同步更新设计规范页面。

/// 中文：Git Desktop 设计规范中的语义颜色 token，按浅色/深色主题提供。
/// 通过 [ThemeData.extensions] 注册，组件用 [GitDesktopColors.of] 读取；
/// 不持有任何窗口或异步资源。
///
/// English: Semantic color tokens of the Git Desktop design system for the
/// light and dark themes. Registered through [ThemeData.extensions] and read by
/// widgets with [GitDesktopColors.of]; owns no window or async resources.
@immutable
final class GitDesktopColors extends ThemeExtension<GitDesktopColors> {
  /// 中文：以全部颜色 token 创建实例。
  /// English: Creates an instance from every color token.
  const GitDesktopColors({
    required this.bgApp,
    required this.bgPanel,
    required this.bgSidebar,
    required this.bgToolbar,
    required this.bgRaised,
    required this.bgHover,
    required this.bgSelected,
    required this.bgSelectedMuted,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.textSubtle,
    required this.accent,
    required this.accentHover,
    required this.accentPressed,
    required this.textOnAccent,
    required this.accentText,
    required this.accentSoft,
    required this.accentRing,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerHover,
    required this.textOnDanger,
    required this.dangerSoft,
    required this.gitAdded,
    required this.gitModified,
    required this.gitDeleted,
    required this.gitRenamed,
    required this.gitConflict,
    required this.gitUntracked,
    required this.diffAddBg,
    required this.diffAddWord,
    required this.diffDelBg,
    required this.diffDelWord,
    required this.diffHunkBg,
    required this.refLocalBg,
    required this.refLocalFg,
    required this.refRemoteBg,
    required this.refRemoteFg,
    required this.refTagBg,
    required this.refTagFg,
    required this.lane1,
    required this.lane2,
    required this.lane3,
    required this.lane4,
    required this.lane5,
    required this.lane6,
    required this.lane7,
    required this.lane8,
    required this.brandCyan,
    required this.brandViolet,
    required this.brandPink,
    required this.brandInk,
  });

  /// Window background behind panes; home screen ground.
  final Color bgApp;

  /// History list, file list and Diff panes.
  final Color bgPanel;

  /// Left repository sidebar (branches, remotes, tags, stashes).
  final Color bgSidebar;

  /// Top Git action bar and status bar.
  final Color bgToolbar;

  /// Menus, popovers, dialogs and tooltips sit on this.
  final Color bgRaised;

  /// Hover fill for rows, toolbar buttons and ghost buttons.
  final Color bgHover;

  /// Selected row while its pane has focus.
  final Color bgSelected;

  /// Selected row while its pane is not focused.
  final Color bgSelectedMuted;

  /// Pane dividers, input and card borders.
  final Color border;

  /// Checkbox and secondary button outlines (3:1 control boundary).
  final Color borderStrong;

  /// Primary text on every bg-* surface.
  final Color text;

  /// Secondary text: authors, dates, paths' parent folders, section labels.
  final Color textMuted;

  /// Disabled labels, placeholders and line numbers only. Not for readable copy (below 4.5:1).
  final Color textSubtle;

  /// The one accent: primary button fill, focus, current branch dot, progress.
  final Color accent;

  /// Primary button hover.
  final Color accentHover;

  /// Primary button pressed.
  final Color accentPressed;

  /// Label on an accent fill.
  final Color textOnAccent;

  /// Links and accent-colored text on bg-panel / bg-app.
  final Color accentText;

  /// Tinted accent ground: info banners, local branch badge.
  final Color accentSoft;

  /// 3px keyboard focus ring around controls.
  final Color accentRing;

  /// Completed operation feedback.
  final Color success;

  /// Success banner ground.
  final Color successSoft;

  /// Warnings such as diverged branches or detached HEAD.
  final Color warning;

  /// Warning banner ground.
  final Color warningSoft;

  /// Destructive actions and errors.
  final Color danger;

  /// Danger button hover.
  final Color dangerHover;

  /// Label on a danger fill.
  final Color textOnDanger;

  /// Error banner ground.
  final Color dangerSoft;

  /// Status letter A and added counts.
  final Color gitAdded;

  /// Status letter M.
  final Color gitModified;

  /// Status letter D and removed counts.
  final Color gitDeleted;

  /// Status letters R and C.
  final Color gitRenamed;

  /// Status U and conflict markers.
  final Color gitConflict;

  /// Status ? (untracked).
  final Color gitUntracked;

  /// Added line background.
  final Color diffAddBg;

  /// Changed words inside an added line.
  final Color diffAddWord;

  /// Removed line background.
  final Color diffDelBg;

  /// Changed words inside a removed line.
  final Color diffDelWord;

  /// Hunk header row (@@ … @@).
  final Color diffHunkBg;

  /// Local branch badge ground.
  final Color refLocalBg;

  /// Local branch badge text.
  final Color refLocalFg;

  /// Remote branch badge ground.
  final Color refRemoteBg;

  /// Remote branch badge text.
  final Color refRemoteFg;

  /// Tag badge ground.
  final Color refTagBg;

  /// Tag badge text.
  final Color refTagFg;

  /// Graph lane 1, reserved for the HEAD lineage.
  final Color lane1;

  /// Graph lane 2.
  final Color lane2;

  /// Graph lane 3.
  final Color lane3;

  /// Graph lane 4.
  final Color lane4;

  /// Graph lane 5.
  final Color lane5;

  /// Graph lane 6.
  final Color lane6;

  /// Graph lane 7.
  final Color lane7;

  /// Graph lane 8, also the overflow lane for paths 9+.
  final Color lane8;

  /// App icon main-line start. Brand moments only (about, onboarding), never UI state.
  final Color brandCyan;

  /// App icon main-line end. Brand moments only.
  final Color brandViolet;

  /// App icon branch. Brand moments only.
  final Color brandPink;

  /// App icon tile. Brand moments only.
  final Color brandInk;

  /// 中文/English: 浅色 / Light theme tokens.
  static const GitDesktopColors light = GitDesktopColors(
    bgApp: Color(0xFFF5F6F8),
    bgPanel: Color(0xFFFFFFFF),
    bgSidebar: Color(0xFFEEF0F3),
    bgToolbar: Color(0xFFE9ECF0),
    bgRaised: Color(0xFFFFFFFF),
    bgHover: Color(0xFFE6E9EE),
    bgSelected: Color(0xFFD3F1F7),
    bgSelectedMuted: Color(0xFFE3E6EB),
    border: Color(0xFFD6DAE0),
    borderStrong: Color(0xFF8A93A2),
    text: Color(0xFF161A22),
    textMuted: Color(0xFF535C6B),
    textSubtle: Color(0xFF8A93A2),
    accent: Color(0xFF0B7A93),
    accentHover: Color(0xFF096A80),
    accentPressed: Color(0xFF085A6C),
    textOnAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF0A6F86),
    accentSoft: Color(0xFFDDF3F8),
    accentRing: Color(0x660B7A93),
    success: Color(0xFF18794E),
    successSoft: Color(0xFFE3F4EA),
    warning: Color(0xFF955400),
    warningSoft: Color(0xFFFDF0DC),
    danger: Color(0xFFC2313A),
    dangerHover: Color(0xFFA82830),
    textOnDanger: Color(0xFFFFFFFF),
    dangerSoft: Color(0xFFFCE8E9),
    gitAdded: Color(0xFF18794E),
    gitModified: Color(0xFF955400),
    gitDeleted: Color(0xFFC2313A),
    gitRenamed: Color(0xFF7444CC),
    gitConflict: Color(0xFFB8296F),
    gitUntracked: Color(0xFF5E6878),
    diffAddBg: Color(0xFFE7F6EC),
    diffAddWord: Color(0xFFBDE8CB),
    diffDelBg: Color(0xFFFCEBEC),
    diffDelWord: Color(0xFFF6C4C8),
    diffHunkBg: Color(0xFFEEF1F5),
    refLocalBg: Color(0xFFDDF3F8),
    refLocalFg: Color(0xFF0A6F86),
    refRemoteBg: Color(0xFFEFE7FC),
    refRemoteFg: Color(0xFF6435B8),
    refTagBg: Color(0xFFFCF0D9),
    refTagFg: Color(0xFF8A5100),
    lane1: Color(0xFF0E9AB8),
    lane2: Color(0xFF8B3FE0),
    lane3: Color(0xFFD9468F),
    lane4: Color(0xFFAD7600),
    lane5: Color(0xFF23985E),
    lane6: Color(0xFF3A6FE0),
    lane7: Color(0xFFE06A1B),
    lane8: Color(0xFF6E7889),
    brandCyan: Color(0xFF22D3EE),
    brandViolet: Color(0xFFA855F7),
    brandPink: Color(0xFFF472B6),
    brandInk: Color(0xFF161A24),
  );

  /// 中文/English: 深色 / Dark theme tokens.
  static const GitDesktopColors dark = GitDesktopColors(
    bgApp: Color(0xFF12151B),
    bgPanel: Color(0xFF171B22),
    bgSidebar: Color(0xFF1B2028),
    bgToolbar: Color(0xFF20262F),
    bgRaised: Color(0xFF232A34),
    bgHover: Color(0xFF262D38),
    bgSelected: Color(0xFF123C47),
    bgSelectedMuted: Color(0xFF2A313C),
    border: Color(0xFF2C3440),
    borderStrong: Color(0xFF647083),
    text: Color(0xFFE7EAF0),
    textMuted: Color(0xFF9BA4B3),
    textSubtle: Color(0xFF677183),
    accent: Color(0xFF2CC4E0),
    accentHover: Color(0xFF4FD3EA),
    accentPressed: Color(0xFF1AA9C4),
    textOnAccent: Color(0xFF04222A),
    accentText: Color(0xFF4FD1EA),
    accentSoft: Color(0xFF133A45),
    accentRing: Color(0x662CC4E0),
    success: Color(0xFF4CC38A),
    successSoft: Color(0xFF15301F),
    warning: Color(0xFFF0B24A),
    warningSoft: Color(0xFF3A2C12),
    danger: Color(0xFFF06B74),
    dangerHover: Color(0xFFF58A91),
    textOnDanger: Color(0xFF2B0B0F),
    dangerSoft: Color(0xFF3B1B1F),
    gitAdded: Color(0xFF4CC38A),
    gitModified: Color(0xFFF0B24A),
    gitDeleted: Color(0xFFF06B74),
    gitRenamed: Color(0xFFB494FF),
    gitConflict: Color(0xFFF27BB8),
    gitUntracked: Color(0xFF8E98A8),
    diffAddBg: Color(0xFF14301F),
    diffAddWord: Color(0xFF1F5233),
    diffDelBg: Color(0xFF3A1A1E),
    diffDelWord: Color(0xFF64262D),
    diffHunkBg: Color(0xFF1E2530),
    refLocalBg: Color(0xFF133A45),
    refLocalFg: Color(0xFF4FD1EA),
    refRemoteBg: Color(0xFF2C2148),
    refRemoteFg: Color(0xFFC3A6FF),
    refTagBg: Color(0xFF3A2C12),
    refTagFg: Color(0xFFF3C46A),
    lane1: Color(0xFF22D3EE),
    lane2: Color(0xFFB47CF8),
    lane3: Color(0xFFF472B6),
    lane4: Color(0xFFF5C04A),
    lane5: Color(0xFF4CC38A),
    lane6: Color(0xFF6C9BFF),
    lane7: Color(0xFFFF9A52),
    lane8: Color(0xFF9AA3B2),
    brandCyan: Color(0xFF22D3EE),
    brandViolet: Color(0xFFA855F7),
    brandPink: Color(0xFFF472B6),
    brandInk: Color(0xFF161A24),
  );

  /// 中文：返回八条提交图车道颜色，按从左到右的分配顺序；第一条固定给 HEAD 谱系。
  /// English: Returns the eight commit-graph lane colors in left-to-right
  /// assignment order; the first lane is reserved for the HEAD lineage.
  List<Color> get lanes => [
    lane1,
    lane2,
    lane3,
    lane4,
    lane5,
    lane6,
    lane7,
    lane8,
  ];

  /// 中文：读取当前主题注册的颜色 token；未注册时按亮度回退到内置值。
  /// English: Reads the color tokens registered on the current theme, falling
  /// back to the built-in values for the theme brightness.
  static GitDesktopColors of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<GitDesktopColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// 中文：复制并替换指定 token。
  /// English: Copies this instance, replacing the given tokens.
  @override
  GitDesktopColors copyWith({
    Color? bgApp,
    Color? bgPanel,
    Color? bgSidebar,
    Color? bgToolbar,
    Color? bgRaised,
    Color? bgHover,
    Color? bgSelected,
    Color? bgSelectedMuted,
    Color? border,
    Color? borderStrong,
    Color? text,
    Color? textMuted,
    Color? textSubtle,
    Color? accent,
    Color? accentHover,
    Color? accentPressed,
    Color? textOnAccent,
    Color? accentText,
    Color? accentSoft,
    Color? accentRing,
    Color? success,
    Color? successSoft,
    Color? warning,
    Color? warningSoft,
    Color? danger,
    Color? dangerHover,
    Color? textOnDanger,
    Color? dangerSoft,
    Color? gitAdded,
    Color? gitModified,
    Color? gitDeleted,
    Color? gitRenamed,
    Color? gitConflict,
    Color? gitUntracked,
    Color? diffAddBg,
    Color? diffAddWord,
    Color? diffDelBg,
    Color? diffDelWord,
    Color? diffHunkBg,
    Color? refLocalBg,
    Color? refLocalFg,
    Color? refRemoteBg,
    Color? refRemoteFg,
    Color? refTagBg,
    Color? refTagFg,
    Color? lane1,
    Color? lane2,
    Color? lane3,
    Color? lane4,
    Color? lane5,
    Color? lane6,
    Color? lane7,
    Color? lane8,
    Color? brandCyan,
    Color? brandViolet,
    Color? brandPink,
    Color? brandInk,
  }) => GitDesktopColors(
    bgApp: bgApp ?? this.bgApp,
    bgPanel: bgPanel ?? this.bgPanel,
    bgSidebar: bgSidebar ?? this.bgSidebar,
    bgToolbar: bgToolbar ?? this.bgToolbar,
    bgRaised: bgRaised ?? this.bgRaised,
    bgHover: bgHover ?? this.bgHover,
    bgSelected: bgSelected ?? this.bgSelected,
    bgSelectedMuted: bgSelectedMuted ?? this.bgSelectedMuted,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    text: text ?? this.text,
    textMuted: textMuted ?? this.textMuted,
    textSubtle: textSubtle ?? this.textSubtle,
    accent: accent ?? this.accent,
    accentHover: accentHover ?? this.accentHover,
    accentPressed: accentPressed ?? this.accentPressed,
    textOnAccent: textOnAccent ?? this.textOnAccent,
    accentText: accentText ?? this.accentText,
    accentSoft: accentSoft ?? this.accentSoft,
    accentRing: accentRing ?? this.accentRing,
    success: success ?? this.success,
    successSoft: successSoft ?? this.successSoft,
    warning: warning ?? this.warning,
    warningSoft: warningSoft ?? this.warningSoft,
    danger: danger ?? this.danger,
    dangerHover: dangerHover ?? this.dangerHover,
    textOnDanger: textOnDanger ?? this.textOnDanger,
    dangerSoft: dangerSoft ?? this.dangerSoft,
    gitAdded: gitAdded ?? this.gitAdded,
    gitModified: gitModified ?? this.gitModified,
    gitDeleted: gitDeleted ?? this.gitDeleted,
    gitRenamed: gitRenamed ?? this.gitRenamed,
    gitConflict: gitConflict ?? this.gitConflict,
    gitUntracked: gitUntracked ?? this.gitUntracked,
    diffAddBg: diffAddBg ?? this.diffAddBg,
    diffAddWord: diffAddWord ?? this.diffAddWord,
    diffDelBg: diffDelBg ?? this.diffDelBg,
    diffDelWord: diffDelWord ?? this.diffDelWord,
    diffHunkBg: diffHunkBg ?? this.diffHunkBg,
    refLocalBg: refLocalBg ?? this.refLocalBg,
    refLocalFg: refLocalFg ?? this.refLocalFg,
    refRemoteBg: refRemoteBg ?? this.refRemoteBg,
    refRemoteFg: refRemoteFg ?? this.refRemoteFg,
    refTagBg: refTagBg ?? this.refTagBg,
    refTagFg: refTagFg ?? this.refTagFg,
    lane1: lane1 ?? this.lane1,
    lane2: lane2 ?? this.lane2,
    lane3: lane3 ?? this.lane3,
    lane4: lane4 ?? this.lane4,
    lane5: lane5 ?? this.lane5,
    lane6: lane6 ?? this.lane6,
    lane7: lane7 ?? this.lane7,
    lane8: lane8 ?? this.lane8,
    brandCyan: brandCyan ?? this.brandCyan,
    brandViolet: brandViolet ?? this.brandViolet,
    brandPink: brandPink ?? this.brandPink,
    brandInk: brandInk ?? this.brandInk,
  );

  /// 中文：在主题切换动画中逐项插值颜色。
  /// English: Interpolates every color during theme transitions.
  @override
  GitDesktopColors lerp(covariant GitDesktopColors? other, double t) {
    if (other == null) return this;
    return GitDesktopColors(
      bgApp: Color.lerp(bgApp, other.bgApp, t)!,
      bgPanel: Color.lerp(bgPanel, other.bgPanel, t)!,
      bgSidebar: Color.lerp(bgSidebar, other.bgSidebar, t)!,
      bgToolbar: Color.lerp(bgToolbar, other.bgToolbar, t)!,
      bgRaised: Color.lerp(bgRaised, other.bgRaised, t)!,
      bgHover: Color.lerp(bgHover, other.bgHover, t)!,
      bgSelected: Color.lerp(bgSelected, other.bgSelected, t)!,
      bgSelectedMuted: Color.lerp(bgSelectedMuted, other.bgSelectedMuted, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      textSubtle: Color.lerp(textSubtle, other.textSubtle, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentHover: Color.lerp(accentHover, other.accentHover, t)!,
      accentPressed: Color.lerp(accentPressed, other.accentPressed, t)!,
      textOnAccent: Color.lerp(textOnAccent, other.textOnAccent, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      accentRing: Color.lerp(accentRing, other.accentRing, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerHover: Color.lerp(dangerHover, other.dangerHover, t)!,
      textOnDanger: Color.lerp(textOnDanger, other.textOnDanger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      gitAdded: Color.lerp(gitAdded, other.gitAdded, t)!,
      gitModified: Color.lerp(gitModified, other.gitModified, t)!,
      gitDeleted: Color.lerp(gitDeleted, other.gitDeleted, t)!,
      gitRenamed: Color.lerp(gitRenamed, other.gitRenamed, t)!,
      gitConflict: Color.lerp(gitConflict, other.gitConflict, t)!,
      gitUntracked: Color.lerp(gitUntracked, other.gitUntracked, t)!,
      diffAddBg: Color.lerp(diffAddBg, other.diffAddBg, t)!,
      diffAddWord: Color.lerp(diffAddWord, other.diffAddWord, t)!,
      diffDelBg: Color.lerp(diffDelBg, other.diffDelBg, t)!,
      diffDelWord: Color.lerp(diffDelWord, other.diffDelWord, t)!,
      diffHunkBg: Color.lerp(diffHunkBg, other.diffHunkBg, t)!,
      refLocalBg: Color.lerp(refLocalBg, other.refLocalBg, t)!,
      refLocalFg: Color.lerp(refLocalFg, other.refLocalFg, t)!,
      refRemoteBg: Color.lerp(refRemoteBg, other.refRemoteBg, t)!,
      refRemoteFg: Color.lerp(refRemoteFg, other.refRemoteFg, t)!,
      refTagBg: Color.lerp(refTagBg, other.refTagBg, t)!,
      refTagFg: Color.lerp(refTagFg, other.refTagFg, t)!,
      lane1: Color.lerp(lane1, other.lane1, t)!,
      lane2: Color.lerp(lane2, other.lane2, t)!,
      lane3: Color.lerp(lane3, other.lane3, t)!,
      lane4: Color.lerp(lane4, other.lane4, t)!,
      lane5: Color.lerp(lane5, other.lane5, t)!,
      lane6: Color.lerp(lane6, other.lane6, t)!,
      lane7: Color.lerp(lane7, other.lane7, t)!,
      lane8: Color.lerp(lane8, other.lane8, t)!,
      brandCyan: Color.lerp(brandCyan, other.brandCyan, t)!,
      brandViolet: Color.lerp(brandViolet, other.brandViolet, t)!,
      brandPink: Color.lerp(brandPink, other.brandPink, t)!,
      brandInk: Color.lerp(brandInk, other.brandInk, t)!,
    );
  }
}

/// 中文：4px 网格间距 token（逻辑像素）。
/// English: Spacing tokens on the 4px grid, in logical pixels.
abstract final class GitDesktopSpace {
  /// Gap between a status letter and its badge edge; icon-to-badge offsets.
  static const double s2 = 2;

  /// Gap between icon and label inside a control; badge padding (vertical).
  static const double s4 = 4;

  /// Badge horizontal padding; gap between badges on a commit row.
  static const double s6 = 6;

  /// Default gap between sibling controls; list row horizontal padding.
  static const double s8 = 8;

  /// Pane inner padding; gap between control groups in the toolbar.
  static const double s12 = 12;

  /// Dialog body padding; gap between form fields.
  static const double s16 = 16;

  /// Dialog outer padding; empty-state block spacing.
  static const double s24 = 24;

  /// Home window margins; spacing around display headings.
  static const double s32 = 32;
}

/// 中文：按用途划分的圆角 token（逻辑像素）。
/// English: Corner radius tokens by role, in logical pixels.
abstract final class GitDesktopRadius {
  /// Ref badges, status letters, diff word highlights.
  static const double xs = 3;

  /// Buttons, inputs, checkboxes, toolbar buttons, selected rows.
  static const double sm = 5;

  /// Menus, popovers, banners, tooltips.
  static const double md = 8;

  /// Dialogs and sheets.
  static const double lg = 12;

  /// Ahead/behind counters, progress bars, commit nodes.
  static const double full = 999;
}

/// 中文：行高、控件、图标与提交图尺寸 token（逻辑像素）。
/// English: Row, control, icon and graph size tokens, in logical pixels.
abstract final class GitDesktopSize {
  /// History (graph) row height at 1.0 text scale.
  static const double rowHistory = 24;

  /// File list and sidebar row height.
  static const double rowList = 26;

  /// Compact buttons inside panes (Stage, Discard).
  static const double controlSm = 22;

  /// Default button and input height.
  static const double controlMd = 28;

  /// Git action bar button: 18px icon above a button label.
  static const double toolbarButton = 48;

  /// Icons inside rows and badges.
  static const double iconSm = 14;

  /// Icons in buttons and menus.
  static const double iconMd = 16;

  /// Toolbar action icons.
  static const double iconLg = 18;

  /// Horizontal pitch between graph lanes.
  static const double laneWidth = 14;

  /// Commit node diameter; merge commits use a 2px ring of the same size.
  static const double nodeSize = 9;
}
