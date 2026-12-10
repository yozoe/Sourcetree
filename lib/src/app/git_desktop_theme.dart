import 'package:flutter/material.dart';

import '../presentation/design_tokens.dart';

/// 中文：按 Git Desktop 设计规范创建与桌面 Git 工作台信息密度相匹配的应用主题。
/// 输入亮度并返回无外部 UI 依赖的不可变 [ThemeData]，其中注册了
/// [GitDesktopColors] 扩展；调用方在每次 [MaterialApp] 重建时读取它，
/// 不持有窗口或异步资源。
///
/// English: Creates the application theme from the Git Desktop design system,
/// with the density and hierarchy of a desktop Git workbench. It returns
/// immutable [ThemeData] for the requested brightness with the
/// [GitDesktopColors] extension registered, and owns no window or asynchronous
/// resources.
ThemeData buildGitDesktopTheme(Brightness brightness) {
  final GitDesktopColors tokens = brightness == Brightness.dark
      ? GitDesktopColors.dark
      : GitDesktopColors.light;
  final colors = _colorScheme(brightness, tokens);
  final textTheme = _textTheme(colors);
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
  );
  final raisedShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(GitDesktopRadius.md),
    side: BorderSide(color: tokens.border),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colors,
    extensions: <ThemeExtension<dynamic>>[tokens],
    scaffoldBackgroundColor: tokens.bgApp,
    hoverColor: tokens.bgHover,
    textTheme: textTheme,
    dividerTheme: DividerThemeData(
      color: tokens.border,
      space: 1,
      thickness: 1,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: tokens.bgToolbar,
      foregroundColor: tokens.text,
      toolbarHeight: 38,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: textTheme.titleSmall,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: tokens.bgPanel,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: GitDesktopSpace.s8,
        vertical: GitDesktopSpace.s8,
      ),
      hintStyle: textTheme.bodySmall?.copyWith(color: tokens.textSubtle),
      border: _inputBorder(tokens.border),
      enabledBorder: _inputBorder(tokens.border),
      focusedBorder: _inputBorder(tokens.accentRing, width: 1.5),
      errorBorder: _inputBorder(tokens.danger),
      focusedErrorBorder: _inputBorder(tokens.danger, width: 1.5),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.bgRaised,
      surfaceTintColor: Colors.transparent,
      shape: raisedShape,
      textStyle: textTheme.bodySmall,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(tokens.bgRaised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(raisedShape),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.bgRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.lg),
      ),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: tokens.bgRaised,
        borderRadius: BorderRadius.circular(GitDesktopRadius.md),
        border: Border.all(color: tokens.border),
      ),
      textStyle: textTheme.labelSmall?.copyWith(
        color: tokens.text,
        fontWeight: FontWeight.w400,
      ),
      waitDuration: const Duration(milliseconds: 450),
    ),
    iconTheme: IconThemeData(
      color: tokens.textMuted,
      size: GitDesktopSize.iconLg,
    ),
    listTileTheme: ListTileThemeData(
      dense: true,
      minVerticalPadding: GitDesktopSpace.s2,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: GitDesktopSpace.s12,
      ),
      iconColor: tokens.textMuted,
      textColor: tokens.text,
      selectedColor: tokens.text,
      selectedTileColor: tokens.bgSelected,
    ),
    checkboxTheme: CheckboxThemeData(
      side: BorderSide(color: tokens.borderStrong),
      checkColor: WidgetStatePropertyAll(tokens.textOnAccent),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: tokens.accent,
      linearTrackColor: tokens.bgSelectedMuted,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, GitDesktopSize.controlMd),
        padding: const EdgeInsets.symmetric(
          horizontal: GitDesktopSpace.s12,
          vertical: GitDesktopSpace.s6,
        ),
        foregroundColor: tokens.accentText,
        textStyle: textTheme.labelMedium,
        shape: controlShape,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, GitDesktopSize.controlMd),
        padding: const EdgeInsets.symmetric(
          horizontal: GitDesktopSpace.s12,
          vertical: GitDesktopSpace.s6,
        ),
        backgroundColor: tokens.accent,
        foregroundColor: tokens.textOnAccent,
        textStyle: textTheme.labelMedium,
        shape: controlShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, GitDesktopSize.controlMd),
        padding: const EdgeInsets.symmetric(
          horizontal: GitDesktopSpace.s12,
          vertical: GitDesktopSpace.s6,
        ),
        foregroundColor: tokens.text,
        backgroundColor: tokens.bgPanel,
        side: BorderSide(color: tokens.borderStrong),
        textStyle: textTheme.labelMedium,
        shape: controlShape,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: tokens.bgRaised,
      contentTextStyle: textTheme.bodySmall?.copyWith(color: tokens.text),
      actionTextColor: tokens.accentText,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.md),
        side: BorderSide(color: tokens.border),
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// 中文：把设计规范颜色 token 映射为 Material [ColorScheme]，供未直接读取
/// [GitDesktopColors] 的组件使用。结果只由 [brightness] 与 [tokens] 决定。
///
/// English: Maps the design-system color tokens onto a Material [ColorScheme]
/// for widgets that do not read [GitDesktopColors] directly. The result depends
/// only on [brightness] and [tokens].
ColorScheme _colorScheme(Brightness brightness, GitDesktopColors tokens) {
  return ColorScheme.fromSeed(
    seedColor: tokens.accent,
    brightness: brightness,
  ).copyWith(
    primary: tokens.accent,
    onPrimary: tokens.textOnAccent,
    primaryContainer: tokens.accentSoft,
    onPrimaryContainer: tokens.accentText,
    secondary: tokens.textMuted,
    onSecondary: tokens.bgPanel,
    secondaryContainer: tokens.bgSelected,
    onSecondaryContainer: tokens.text,
    tertiary: tokens.success,
    onTertiary: tokens.bgPanel,
    tertiaryContainer: tokens.successSoft,
    onTertiaryContainer: tokens.text,
    error: tokens.danger,
    onError: tokens.textOnDanger,
    errorContainer: tokens.dangerSoft,
    onErrorContainer: tokens.text,
    surface: tokens.bgApp,
    onSurface: tokens.text,
    surfaceContainerLowest: tokens.bgPanel,
    surfaceContainerLow: tokens.bgSidebar,
    surfaceContainer: tokens.bgToolbar,
    surfaceContainerHigh: tokens.bgHover,
    surfaceContainerHighest: tokens.bgSelectedMuted,
    onSurfaceVariant: tokens.textMuted,
    outline: tokens.borderStrong,
    outlineVariant: tokens.border,
    shadow: Colors.black,
    scrim: Colors.black,
  );
}

/// 中文：按设计规范的字号层级建立紧凑的系统字体文本主题，并应用前景色。
/// display=22/28，title=15/20，heading=13/18，body=13/18，small=12/16，
/// button=12/16，label/caption=11/14。
///
/// English: Builds the compact system-font text theme from the design-system
/// type scale and applies the foreground colors.
TextTheme _textTheme(ColorScheme colors) => TextTheme(
  displayLarge: const TextStyle(fontSize: 26, height: 32 / 26),
  displayMedium: const TextStyle(fontSize: 24, height: 30 / 24),
  displaySmall: const TextStyle(
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  ),
  headlineLarge: const TextStyle(
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w600,
  ),
  headlineMedium: const TextStyle(
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
  ),
  headlineSmall: const TextStyle(
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
  ),
  titleLarge: const TextStyle(
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
  ),
  titleMedium: const TextStyle(
    fontSize: 14,
    height: 18 / 14,
    fontWeight: FontWeight.w600,
  ),
  titleSmall: const TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w600,
  ),
  bodyLarge: const TextStyle(fontSize: 14, height: 20 / 14),
  bodyMedium: const TextStyle(fontSize: 13, height: 18 / 13),
  bodySmall: const TextStyle(fontSize: 12, height: 16 / 12),
  labelLarge: const TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w500,
  ),
  labelMedium: const TextStyle(
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
  ),
  labelSmall: const TextStyle(
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w600,
  ),
).apply(bodyColor: colors.onSurface, displayColor: colors.onSurface);

/// 中文：创建工作台输入控件共用的边框，圆角为 [GitDesktopRadius.sm]。
///
/// English: Creates the shared border for workbench inputs, rounded with
/// [GitDesktopRadius.sm].
OutlineInputBorder _inputBorder(Color color, {double width = 1}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
      borderSide: BorderSide(color: color, width: width),
    );
