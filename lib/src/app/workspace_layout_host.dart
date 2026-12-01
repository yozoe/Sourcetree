import 'package:flutter/widgets.dart';

import '../presentation/workspace_layout_memory.dart';
import 'desktop_window_bridge.dart';

/// Loads and saves pane and dialog preferences for the current native workspace.
/// 中文：读取和保存当前原生工作区的分栏及弹窗偏好。
final class WorkspaceLayoutHost extends StatefulWidget {
  const WorkspaceLayoutHost({
    super.key,
    required this.repositoryPath,
    required this.child,
  });

  final String? repositoryPath;
  final Widget child;

  @override
  State<WorkspaceLayoutHost> createState() => _WorkspaceLayoutHostState();
}

final class _WorkspaceLayoutHostState extends State<WorkspaceLayoutHost> {
  Map<String, double> _values = {};
  int _revision = 0;

  /// Starts a read for the repository originally shown by this host.
  /// 中文：读取宿主初始仓库的布局。
  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Invalidates the previous repository's read when this host switches.
  /// 中文：切换仓库时令旧仓库的异步读取失效。
  @override
  void didUpdateWidget(WorkspaceLayoutHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositoryPath != widget.repositoryPath) {
      _values = {};
      _load();
    }
  }

  /// Applies the saved snapshot after registration, preserving newer drag edits.
  /// 中文：登记后恢复偏好，读取过程中发生的拖动优先。
  void _load() {
    final path = widget.repositoryPath;
    final values = _values;
    if (path == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          widget.repositoryPath != path ||
          !identical(_values, values)) {
        return;
      }
      final stored = await DesktopWindowBridge.readWorkspaceLayout(path);
      if (!mounted ||
          widget.repositoryPath != path ||
          !identical(_values, values)) {
        return;
      }
      if (stored.isEmpty) return;
      setState(() {
        for (final entry in stored.entries) {
          values.putIfAbsent(entry.key, () => entry.value);
        }
        _revision++;
      });
    });
  }

  /// Shares layout with panes and dialogs, deferring persistence while dragging.
  /// 中文：将布局传给工作区和弹窗，拖动期间延后保存。
  @override
  Widget build(BuildContext context) {
    final path = widget.repositoryPath;
    final values = _values;
    return WorkspaceLayoutMemory(
      values: values,
      revision: _revision,
      onChanged: (changes) {
        if (!mounted || !identical(_values, values)) return;
        final updates = {
          for (final entry in changes.entries)
            if (values[entry.key] != entry.value) entry.key: entry.value,
        };
        if (updates.isEmpty) return;
        values.addAll(updates);
        if (path != null) {
          DesktopWindowBridge.queueWorkspaceLayoutSave(path, updates);
        }
      },
      child: widget.child,
    );
  }
}
