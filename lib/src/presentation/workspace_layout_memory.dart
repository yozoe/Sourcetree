import 'package:flutter/widgets.dart';

/// Carries preferred dimensions through the workspace and into its dialogs.
/// 中文：把工作区布局偏好传给各面板和弹窗。
final class WorkspaceLayoutMemory extends InheritedTheme {
  const WorkspaceLayoutMemory({
    super.key,
    required this.values,
    required this.onChanged,
    required super.child,
    this.prefix = '',
    this.revision = 0,
  });

  final Map<String, double> values;
  final ValueChanged<Map<String, double>> onChanged;
  final String prefix;
  final int revision;

  /// Subscribes to the current layout scope, if the host supplies one.
  /// 中文：订阅当前布局作用域；嵌入场景可以不提供。
  static WorkspaceLayoutMemory? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WorkspaceLayoutMemory>();

  /// Reads a preferred dimension before the caller clamps it to its viewport.
  /// 中文：读取偏好值，由调用方按当前可用空间约束。
  double? operator [](String key) => values['$prefix$key'];

  /// Saves the changed dimensions together so adjacent dividers stay aligned.
  /// 中文：一并保存本次改动的尺寸，保持相邻列的拖动边界对齐。
  void record(Map<String, double> changes) => onChanged({
    for (final entry in changes.entries) '$prefix${entry.key}': entry.value,
  });

  /// Isolates dimensions for embedded panes inside a named dialog.
  /// 中文：为指定弹窗中的嵌入面板使用独立的布局偏好。
  Widget forDialog(String name, Widget child) => WorkspaceLayoutMemory(
    values: values,
    onChanged: onChanged,
    prefix: '$prefix$name.',
    revision: revision,
    child: child,
  );

  /// Retains the workspace's layout scope when Flutter opens a dialog route.
  /// 中文：Flutter 打开弹窗路由时携带当前工作区的布局作用域。
  @override
  Widget wrap(BuildContext context, Widget child) => WorkspaceLayoutMemory(
    values: values,
    onChanged: onChanged,
    prefix: prefix,
    revision: revision,
    child: child,
  );

  /// Invalidates descendants when a different preference snapshot is loaded.
  /// 中文：加载另一份偏好快照后重新构建依赖该布局的界面。
  @override
  bool updateShouldNotify(WorkspaceLayoutMemory oldWidget) =>
      revision != oldWidget.revision ||
      !identical(values, oldWidget.values) ||
      prefix != oldWidget.prefix;
}
