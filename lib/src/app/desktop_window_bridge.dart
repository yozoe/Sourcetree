import 'dart:async';

import 'package:flutter/services.dart';

/// Sends window-management requests from Flutter to the macOS application.
///
/// The single native process owns every window and Flutter Engine so repository
/// workspaces remain isolated while sharing one application lifecycle.
///
/// 中文：将窗口管理请求从 Flutter 发送到 macOS 应用。单个原生进程拥有所有窗口
/// 和 Flutter Engine，同时保持各仓库工作区隔离并共享应用生命周期。
final class DesktopWindowBridge {
  const DesktopWindowBridge._();

  static const MethodChannel _channel = MethodChannel(
    'com.yeknom.git_desktop/window',
  );
  static FutureOr<void> Function(String repositoryPath)?
  _repositoryOpenedHandler;
  static FutureOr<void> Function(List<String> directoryPaths)?
  _repositoryDirectoriesDroppedHandler;
  static void Function(bool isActive)? _repositoryDirectoryDragStateHandler;
  static FutureOr<void> Function()? _prepareToCloseHandler;
  static final _workspaceLayoutWrites = <Future<void>>{};
  static final _queuedLayoutChanges = <String, Map<String, double>>{};
  static Timer? _layoutSaveTimer;
  static FutureOr<void> Function(String action)? _workspaceActionHandler;

  /// Reads the dimensions saved for the repository owned by this window.
  /// 中文：读取当前原生窗口所拥有仓库的布局尺寸。
  static Future<Map<String, double>> readWorkspaceLayout(
    String repositoryPath,
  ) async {
    try {
      final values = await _channel.invokeMapMethod<String, num>(
        'readWorkspaceLayout',
        {'repositoryPath': repositoryPath},
      );
      return {
        for (final entry in (values ?? const <String, num>{}).entries)
          if (entry.value.isFinite) entry.key: entry.value.toDouble(),
      };
    } on MissingPluginException {
      return {};
    } on PlatformException {
      return {};
    }
  }

  /// Batches drag updates, keeping only the latest value for each dimension.
  /// 中文：合并拖动更新，每个尺寸只保留最近一次调整后的值。
  static void queueWorkspaceLayoutSave(
    String repositoryPath,
    Map<String, double> changes,
  ) {
    _queuedLayoutChanges.putIfAbsent(repositoryPath, () => {}).addAll(changes);
    _layoutSaveTimer?.cancel();
    _layoutSaveTimer = Timer(const Duration(milliseconds: 180), () {
      unawaited(_flushWorkspaceLayoutSaves());
    });
  }

  /// Sends queued dimensions and waits for native acknowledgements.
  /// 中文：发送待保存尺寸并等待原生窗口确认。
  static Future<void> _flushWorkspaceLayoutSaves() async {
    _layoutSaveTimer?.cancel();
    _layoutSaveTimer = null;
    final queued = Map.of(_queuedLayoutChanges);
    _queuedLayoutChanges.clear();
    for (final entry in queued.entries) {
      unawaited(_saveWorkspaceLayout(entry.key, entry.value));
    }
    await Future.wait([
      for (final write in _workspaceLayoutWrites) write.catchError((_) {}),
    ]);
  }

  /// Saves one group of changes through the owning macOS window.
  /// 中文：通过所属 macOS 窗口保存本次布局变更。
  static Future<void> _saveWorkspaceLayout(
    String repositoryPath,
    Map<String, double> changes,
  ) async {
    final write = _channel.invokeMethod<void>('saveWorkspaceLayout', {
      'repositoryPath': repositoryPath,
      'changes': changes,
    });
    _workspaceLayoutWrites.add(write);
    try {
      await write;
    } on MissingPluginException {
      // An embedded view can still retain its sizes for the session.
    } on PlatformException {
      // Keep the live layout when the native host is closing.
    } finally {
      _workspaceLayoutWrites.remove(write);
    }
  }

  /// Opens a dedicated repository workspace window.
  ///
  /// A null [repositoryPath] creates an empty workspace, where the user can
  /// open, clone or initialize a repository using the existing safe flows.
  static Future<void> openWorkspace({
    String? repositoryPath,
    String? initialAction,
  }) {
    return _channel.invokeMethod<void>('openWorkspace', <String, Object?>{
      'repositoryPath': ?repositoryPath,
      'initialAction': ?initialAction,
    });
  }

  /// Reports the repository currently owned by this workspace window.
  static Future<void> repositoryOpened(String repositoryPath) {
    return _channel.invokeMethod<void>('repositoryOpened', <String, Object>{
      'repositoryPath': repositoryPath,
    });
  }

  /// Reports a status refresh for an already registered workspace repository.
  ///
  /// 中文：上报已登记工作区的状态刷新；不会触发原生窗口去重或关闭逻辑。
  static Future<void> repositoryStatusUpdated(String repositoryPath) {
    return _channel.invokeMethod<void>(
      'repositoryStatusUpdated',
      <String, Object>{'repositoryPath': repositoryPath},
    );
  }

  /// Performs one native read-only action for explicitly validated files.
  ///
  /// The macOS host independently verifies that every [filePaths] entry
  /// remains inside [repositoryRootPath] and still exists before opening
  /// system UI. Actions that require a single target are rejected natively.
  ///
  /// 中文：对明确校验的文件执行原生只读操作。macOS 宿主会再次确认 [filePaths]
  /// 中每个路径仍位于 [repositoryRootPath] 内且存在，然后才打开系统界面；只支持
  /// 单目标的动作会在原生层再次拒绝多选。
  static Future<void> performFileAction({
    required String action,
    required String repositoryRootPath,
    required List<String> filePaths,
  }) {
    return _channel.invokeMethod<void>('performFileAction', <String, Object>{
      'action': action,
      'repositoryRootPath': repositoryRootPath,
      'filePaths': filePaths,
    });
  }

  /// Opens binary historical content through a host-owned private temporary
  /// file that is removed when the workspace window closes.
  ///
  /// 中文：由宿主创建私有临时文件打开历史二进制内容；工作区窗口关闭时清理。
  static Future<void> openHistoricalFile({
    required String repositoryRootPath,
    required String suggestedFileName,
    required Uint8List bytes,
  }) {
    return _channel.invokeMethod<void>('openHistoricalFile', <String, Object>{
      'repositoryRootPath': repositoryRootPath,
      'suggestedFileName': suggestedFileName,
      'bytes': bytes,
    });
  }

  /// Opens two immutable historical snapshots in Apple FileMerge.
  ///
  /// 中文：将两个不可变历史快照交给 Apple FileMerge 进行外部差异比对。
  static Future<void> openHistoricalDiff({
    required String repositoryRootPath,
    required String suggestedFileName,
    required Uint8List beforeBytes,
    required Uint8List afterBytes,
  }) {
    return _channel.invokeMethod<void>('openHistoricalDiff', <String, Object>{
      'repositoryRootPath': repositoryRootPath,
      'suggestedFileName': suggestedFileName,
      'beforeBytes': beforeBytes,
      'afterBytes': afterBytes,
    });
  }

  /// Confirms that the home Engine can receive deferred repository
  /// registrations from active workspace windows.
  ///
  /// 中文：首页 Engine 已安装仓库回调，可接收工作区延迟登记的仓库。
  static Future<void> repositoryLibraryReady() {
    return _channel.invokeMethod<void>('repositoryLibraryReady');
  }

  /// Updates native workspace-menu availability from Flutter's current state.
  ///
  /// 中文：将 Flutter 已校验的工作区菜单可用状态同步给当前 macOS 窗口；原生
  /// 菜单只使用该快照控制可点击性，实际执行前仍由应用层重新校验 Git 状态。
  /// [generation] 按 Engine 单调递增，原生层会拒绝迟到的旧快照。
  static Future<void> setWorkspaceMenuState({
    required int generation,
    required bool canAddRemote,
    required bool canStopTracking,
    required bool canApplyPatch,
    required bool canCheckout,
    required bool canAbortOperation,
    required bool canMarkConflictResolved,
    required bool canCommitAll,
    required bool canCommitSelected,
    required bool canCommit,
    required bool canContinueOperation,
    required bool canCopySelected,
    required bool canMoveSelected,
    required bool canUseConflictStage2,
    required bool canUseConflictStage3,
    required bool canFetch,
    required bool canInteractiveRebase,
    required bool canIgnoreSelected,
    required bool canMerge,
    required bool canPull,
    required bool canPush,
    required bool canReviewSelected,
    required bool canRemoveSelected,
    required bool canResetRepository,
    required bool canResetSelected,
    required bool canResetToSelectedCommit,
    required bool canStageSelected,
    required bool canCreateBranch,
    required bool canStash,
    required bool canTag,
    required bool canUnstageSelected,
    required bool canViewSelectedFileHistory,
    required String? activeRepositoryOperation,
    required String conflictStage2Label,
    required String conflictStage3Label,
    required String? repositoryRootPath,
    required List<String> selectedFilePaths,
    required bool hasFileSelection,
  }) {
    return _channel
        .invokeMethod<void>('setWorkspaceMenuState', <String, Object?>{
          'generation': generation,
          'canAddRemote': canAddRemote,
          'canStopTracking': canStopTracking,
          'canApplyPatch': canApplyPatch,
          'canCheckout': canCheckout,
          'canAbortOperation': canAbortOperation,
          'canMarkConflictResolved': canMarkConflictResolved,
          'canCommitAll': canCommitAll,
          'canCommitSelected': canCommitSelected,
          'canCommit': canCommit,
          'canContinueOperation': canContinueOperation,
          'canCopySelected': canCopySelected,
          'canMoveSelected': canMoveSelected,
          'canUseConflictStage2': canUseConflictStage2,
          'canUseConflictStage3': canUseConflictStage3,
          'canFetch': canFetch,
          'canInteractiveRebase': canInteractiveRebase,
          'canIgnoreSelected': canIgnoreSelected,
          'canMerge': canMerge,
          'canPull': canPull,
          'canPush': canPush,
          'canReviewSelected': canReviewSelected,
          'canRemoveSelected': canRemoveSelected,
          'canResetRepository': canResetRepository,
          'canResetSelected': canResetSelected,
          'canResetToSelectedCommit': canResetToSelectedCommit,
          'canStageSelected': canStageSelected,
          'canCreateBranch': canCreateBranch,
          'canStash': canStash,
          'canTag': canTag,
          'canUnstageSelected': canUnstageSelected,
          'canViewSelectedFileHistory': canViewSelectedFileHistory,
          'activeRepositoryOperation': activeRepositoryOperation,
          'conflictStage2Label': conflictStage2Label,
          'conflictStage3Label': conflictStage3Label,
          'repositoryRootPath': repositoryRootPath,
          'selectedFilePaths': selectedFilePaths,
          'hasFileSelection': hasFileSelection,
        });
  }

  /// 中文：报告启动恢复的仓库已无法由 Git 验证，以便原生宿主清除恢复记录并关闭该窗口。
  /// English: Reports that a restored repository can no longer be verified so
  /// the native host removes its restore record and closes that workspace.
  static Future<void> repositoryRestoreFailed(String repositoryPath) {
    return _channel.invokeMethod<void>(
      'repositoryRestoreFailed',
      <String, Object>{'repositoryPath': repositoryPath},
    );
  }

  /// Receives repositories opened by independent workspace Engines.
  static void setRepositoryOpenedHandler(
    FutureOr<void> Function(String repositoryPath)? handler,
  ) {
    _repositoryOpenedHandler = handler;
    _updateMethodCallHandler();
  }

  /// 中文：注册首页接收原生目录拖放后的回调。
  ///
  /// English: Registers the library callback for directories dropped by the
  /// native macOS window host.
  static void setRepositoryDirectoryDropHandlers({
    FutureOr<void> Function(List<String> directoryPaths)? onDirectoriesDropped,
    void Function(bool isActive)? onDragStateChanged,
  }) {
    _repositoryDirectoriesDroppedHandler = onDirectoriesDropped;
    _repositoryDirectoryDragStateHandler = onDragStateChanged;
    _updateMethodCallHandler();
  }

  /// 中文：注册原生宿主销毁 Engine 前执行的清理；回调必须停止 Git 并释放 Dart 所有者。
  ///
  /// English: Registers cleanup before the native host destroys an Engine. The
  /// callback must stop active Git work and release Dart owners.
  static void setPrepareToCloseHandler(FutureOr<void> Function()? handler) {
    _prepareToCloseHandler = handler;
    _updateMethodCallHandler();
  }

  /// Registers menu actions delivered by the native macOS workspace menu.
  /// 中文：注册由原生 macOS 工作区菜单投递的动作。
  static void setWorkspaceActionHandler(
    FutureOr<void> Function(String action)? handler,
  ) {
    _workspaceActionHandler = handler;
    _updateMethodCallHandler();
  }

  /// 中文：根据当前回调集合安装或移除原生调用处理器。
  /// English: Installs or removes the native call handler for active callbacks.
  static void _updateMethodCallHandler() {
    if (_repositoryOpenedHandler == null &&
        _repositoryDirectoriesDroppedHandler == null &&
        _repositoryDirectoryDragStateHandler == null &&
        _prepareToCloseHandler == null &&
        _workspaceActionHandler == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  /// 中文：把原生窗口事件路由到当前 Engine 注册的 Dart 回调。
  /// English: Routes native window events to this Engine's Dart callbacks.
  static Future<void> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'repositoryOpened':
        final arguments = call.arguments;
        final repositoryPath = arguments is Map
            ? arguments['repositoryPath'] as String?
            : null;
        final handler = _repositoryOpenedHandler;
        if (handler == null ||
            repositoryPath == null ||
            repositoryPath.trim().isEmpty) {
          return;
        }
        await handler(repositoryPath);
        return;
      case 'prepareToClose':
        final saves = _flushWorkspaceLayoutSaves();
        try {
          final handler = _prepareToCloseHandler;
          if (handler != null) await handler();
        } finally {
          await saves;
          await _flushWorkspaceLayoutSaves();
        }
        return;
      case 'workspaceAction':
        final action = call.arguments is Map
            ? (call.arguments as Map)['action'] as String?
            : null;
        final handler = _workspaceActionHandler;
        if (handler != null && action != null && action.isNotEmpty) {
          await handler(action);
        }
        return;
      case 'repositoryDirectoriesDropped':
        final arguments = call.arguments;
        final paths = arguments is Map ? arguments['paths'] : null;
        final directoryPaths = paths is List
            ? paths
                  .whereType<String>()
                  .where((path) => path.trim().isNotEmpty)
                  .toList(growable: false)
            : const <String>[];
        final handler = _repositoryDirectoriesDroppedHandler;
        if (handler != null && directoryPaths.isNotEmpty) {
          await handler(directoryPaths);
        }
        return;
      case 'repositoryDirectoryDragState':
        final arguments = call.arguments;
        final isActive = arguments is Map && arguments['isActive'] == true;
        _repositoryDirectoryDragStateHandler?.call(isActive);
        return;
      default:
        throw MissingPluginException('Unknown window method: ${call.method}');
    }
  }
}
