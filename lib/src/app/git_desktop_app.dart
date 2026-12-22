import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path_utils;

import '../git/git.dart';
import '../presentation/presentation.dart';
import '../presentation/workspace_layout_memory.dart';
import 'desktop_window_bridge.dart';
import 'git_desktop_theme.dart';
import 'git_askpass_prompt_coordinator.dart';
import 'repository_library_controller.dart';
import 'repository_push_dialog.dart';
import 'repository_session.dart';
import 'repository_session_store.dart';
import 'repository_trust.dart';
import 'repository_view_mapper.dart';
import 'theme_preferences.dart';
import 'workspace_layout_host.dart';

/// Builds a stable identity for a visible working-tree selection.
///
/// 中文：为可见工作区选择生成稳定标识，用于刷新后重新解析选中项。
String _nativeChangeSelectionKey(RepositoryChangeViewData change) =>
    '${change.isStaged ? 'staged' : 'unstaged'}\u0000${change.path}';

/// Returns whether [candidateId] is an ancestor of [headId] within the latest
/// loaded Git history snapshot.
///
/// 中文：判断 [candidateId] 是否为 [headId] 在最新已加载 Git 历史快照中的祖先；
/// 缺失链路按不可安全确认处理，避免从原生菜单意外变基到侧分支。
bool _isLoadedAncestorOfHead({
  required String candidateId,
  required String headId,
  required Iterable<GitCommit> commits,
}) {
  if (candidateId == headId) return false;
  final commitsById = {for (final commit in commits) commit.objectId: commit};
  final pending = <String>[headId];
  final visited = <String>{};
  while (pending.isNotEmpty) {
    final currentId = pending.removeLast();
    if (!visited.add(currentId)) continue;
    final current = commitsById[currentId];
    if (current == null) return false;
    for (final parentId in current.parentIds) {
      if (parentId == candidateId) return true;
      pending.add(parentId);
    }
  }
  return false;
}

/// Returns operation-aware names for Git index stages two and three.
///
/// 中文：返回与当前 Git 操作匹配的索引第二、第三阶段版本名称，避免在变基、
/// 遴选或回滚时把 ours/theirs 误解为当前分支和合并来源。
(String, String) conflictVersionLabels(
  GitRepositoryOperationState operation, {
  required String currentBranch,
}) => switch (operation) {
  GitRepositoryOperationState.merge => ('当前分支版本 · $currentBranch', '合并来源版本'),
  GitRepositoryOperationState.rebase => ('变基目标基线版本', '正在重放的提交版本'),
  GitRepositoryOperationState.cherryPick => (
    '当前分支版本 · $currentBranch',
    '遴选提交版本',
  ),
  GitRepositoryOperationState.revert => ('当前分支版本 · $currentBranch', '待应用的回滚版本'),
  GitRepositoryOperationState.none => ('当前基线版本', '待应用版本'),
};

/// Returns native mutation-menu availability from the current repository
/// capability snapshot.
///
/// 中文：根据当前仓库 capability 快照返回原生写操作菜单可用性；没有仓库、
/// 后台任务或暂停中的 Git 操作都会关闭相关入口。
({
  bool canAddRemote,
  bool canApplyPatch,
  bool canAbortOperation,
  bool canMarkConflictResolved,
  bool canCheckout,
  bool canCommitAll,
  bool canCommitSelected,
  bool canCreateBranch,
  bool canCommit,
  bool canContinueOperation,
  bool canCopySelected,
  bool canMoveSelected,
  bool canUseConflictStage2,
  bool canUseConflictStage3,
  bool canFetch,
  bool canInteractiveRebase,
  bool canIgnoreSelected,
  bool canMerge,
  bool canPull,
  bool canPush,
  bool canReviewSelected,
  bool canRemoveSelected,
  bool canResetRepository,
  bool canResetSelected,
  bool canResetToSelectedCommit,
  bool canStageSelected,
  bool canStash,
  bool canStopTracking,
  bool canTag,
  bool canUnstageSelected,
  bool canViewSelectedFileHistory,
})
nativeWorkspaceMenuAvailability(
  RepositorySessionState session,
  RepositoryOverviewViewData overview, {
  List<RepositoryChangeViewData>? selectedChanges,
}) {
  final repository = overview.repository;
  final canApplyPatch =
      session.phase == RepositorySessionPhase.ready &&
      repository != null &&
      !repository.blocksRepositoryMutations;
  final selectedChange = repository?.selectedChange;
  // A selected commit replaces the working-tree list with committed files.
  // Do not retain a now-hidden working-tree multi-selection as an actionable
  // native menu target.
  final menuSelection = repository?.selectedCommit == null
      ? selectedChanges ?? [?selectedChange]
      : const <RepositoryChangeViewData>[];
  final localBranchNames = {
    for (final reference in repository?.refs ?? const <RepositoryRefViewData>[])
      if (reference.kind == RepositoryRefKind.localBranch) reference.label,
  };
  final hasCheckoutTarget =
      repository != null &&
      (repository.refs.any(
            (reference) =>
                reference.kind == RepositoryRefKind.localBranch &&
                !reference.isCurrent,
          ) ||
          (repository.isWorkingTreeClean &&
              repository.refs.any((reference) {
                if (reference.kind != RepositoryRefKind.remoteBranch ||
                    reference.isSymbolicRemote) {
                  return false;
                }
                final separator = reference.label.indexOf('/');
                return separator > 0 &&
                    !localBranchNames.contains(
                      reference.label.substring(separator + 1),
                    );
              })) ||
          repository.commits.any((commit) => commit.oid != repository.headOid));
  final commitAllChanges =
      repository?.changes
          .where(
            (change) =>
                change.isStaged ||
                change.kind != RepositoryChangeKind.untracked,
          )
          .toList(growable: false) ??
      const <RepositoryChangeViewData>[];
  final canCommitSelection =
      menuSelection.isNotEmpty &&
      menuSelection.every(
        (change) => change.isActionEnabled && change.isPathValidUtf8,
      );
  final hasRecoverableOperation =
      repository != null &&
      session.repository != null &&
      session.operationState != GitRepositoryOperationState.none &&
      session.phase != RepositorySessionPhase.loading &&
      !session.isWorkingTreeBusy;
  final selectedConflict =
      repository?.selectedCommit == null &&
          menuSelection.length == 1 &&
          menuSelection.single.kind == RepositoryChangeKind.conflicted &&
          menuSelection.single.isActionEnabled &&
          menuSelection.single.isPathValidUtf8
      ? session.status?.conflictedEntries
            .where((entry) => entry.path.display == menuSelection.single.path)
            .firstOrNull
      : null;
  final canResolveSelectedConflict =
      repository != null &&
      session.repository != null &&
      session.phase != RepositorySessionPhase.loading &&
      !session.isWorkingTreeBusy &&
      selectedConflict != null;
  final canTransferSelected =
      canApplyPatch &&
      menuSelection.isNotEmpty &&
      menuSelection.every(
        (change) =>
            change.isActionEnabled &&
            change.isPathValidUtf8 &&
            change.kind != RepositoryChangeKind.conflicted &&
            change.kind != RepositoryChangeKind.deleted &&
            !change.path.contains('\n') &&
            !change.path.contains('\r'),
      );
  final selectedCommitFile = session.selectedCommitFile;
  final canViewSelectedFileHistory =
      session.phase == RepositorySessionPhase.ready &&
      repository != null &&
      !session.isWorkingTreeBusy &&
      ((repository.selectedCommit != null &&
              selectedCommitFile?.objectId == session.selectedCommitId &&
              selectedCommitFile?.file.path.isValidUtf8 == true) ||
          (repository.selectedCommit == null &&
              menuSelection.length == 1 &&
              menuSelection.single.isPathValidUtf8 &&
              menuSelection.single.kind != RepositoryChangeKind.untracked));
  final canReviewSelected =
      session.phase == RepositorySessionPhase.ready &&
      repository != null &&
      !session.isWorkingTreeBusy &&
      (repository.selectedCommit != null
          ? session.selectedCommitFile?.objectId == session.selectedCommitId &&
                repository.selectedCommitFile?.isPathValidUtf8 == true
          : menuSelection.isNotEmpty &&
                menuSelection.every(
                  (change) => change.isActionEnabled && change.isPathValidUtf8,
                ));
  final canResetRepository =
      canApplyPatch &&
      !repository.isDetachedHead &&
      repository.headOid != null &&
      session.commits.isNotEmpty;
  final canResetToSelectedCommit =
      canResetRepository &&
      repository.selectedCommit != null &&
      repository.commits.any(
        (commit) => commit.oid == repository.selectedCommit!.oid,
      );
  return (
    canAddRemote: canApplyPatch,
    canApplyPatch: canApplyPatch,
    canAbortOperation: hasRecoverableOperation,
    canMarkConflictResolved: canResolveSelectedConflict,
    canCheckout: canApplyPatch && hasCheckoutTarget,
    canCommitAll: canApplyPatch && commitAllChanges.isNotEmpty,
    canCommitSelected: canApplyPatch && canCommitSelection,
    canContinueOperation:
        hasRecoverableOperation &&
        session.status != null &&
        session.status!.conflictedEntries.isEmpty,
    canCopySelected: canTransferSelected,
    canMoveSelected: canTransferSelected,
    canUseConflictStage2:
        canResolveSelectedConflict && selectedConflict.stage2ObjectId != null,
    canUseConflictStage3:
        canResolveSelectedConflict && selectedConflict.stage3ObjectId != null,
    canFetch:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.fetch),
    canInteractiveRebase:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        repository.isWorkingTreeClean &&
        !repository.isDetachedHead &&
        repository.headOid != null &&
        repository.selectedCommit != null &&
        repository.selectedCommit!.oid != repository.headOid &&
        repository.commits.any(
          (commit) => commit.oid == repository.selectedCommit!.oid,
        ) &&
        _isLoadedAncestorOfHead(
          candidateId: repository.selectedCommit!.oid,
          headId: repository.headOid!,
          commits: session.commits,
        ),
    canIgnoreSelected:
        canApplyPatch &&
        menuSelection.isNotEmpty &&
        menuSelection.every(
          (change) =>
              change.isActionEnabled &&
              change.isPathValidUtf8 &&
              change.kind != RepositoryChangeKind.conflicted &&
              !change.path.contains('\n') &&
              !change.path.contains('\r'),
        ),
    canMerge:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.mergeBranch),
    canCommit:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.commit),
    canPull:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.pull),
    canPush:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.push),
    canReviewSelected: canReviewSelected,
    canRemoveSelected:
        canApplyPatch &&
        menuSelection.isNotEmpty &&
        menuSelection.every(
          (change) => change.isActionEnabled && change.isPathValidUtf8,
        ),
    canResetRepository: canResetRepository,
    canResetSelected:
        canApplyPatch &&
        repository.selectedCommit == null &&
        menuSelection.isNotEmpty &&
        menuSelection.every((change) => change.canResetToHead),
    canResetToSelectedCommit: canResetToSelectedCommit,
    canStageSelected:
        canApplyPatch &&
        menuSelection.any(
          (change) => change.canToggleStage && !change.isStaged,
        ),
    canCreateBranch:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.createBranch),
    canStash:
        session.phase == RepositorySessionPhase.ready &&
        repository != null &&
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(RepositoryAction.stash),
    canStopTracking:
        canApplyPatch &&
        (session.selectedCommitFile?.file.path.isValidUtf8 == true ||
            (menuSelection.isNotEmpty &&
                menuSelection.every((change) => change.canStopTracking))),
    canTag:
        canApplyPatch &&
        (session.selectedCommitId ?? session.status?.branch.objectId) != null,
    canUnstageSelected:
        canApplyPatch &&
        menuSelection.any((change) => change.canToggleStage && change.isStaged),
    canViewSelectedFileHistory: canViewSelectedFileHistory,
  );
}

/// Resolves the current Flutter file selection into absolute workspace paths
/// for read-only native macOS actions.
///
/// 中文：将当前 Flutter 文件选择解析为工作区内的绝对路径，供 macOS 原生只读
/// 动作使用；无效 UTF-8 或越界路径会保留“已有选择”状态但不向平台暴露路径。
({
  String? repositoryRootPath,
  List<String> selectedFilePaths,
  bool hasFileSelection,
})
nativeWorkspaceMenuFileTargets(
  RepositorySessionState session,
  RepositoryOverviewViewData overview, {
  List<RepositoryChangeViewData>? selectedChanges,
}) {
  final root = session.repository?.workTreeRoot;
  if (root == null) {
    return (
      repositoryRootPath: null,
      selectedFilePaths: const [],
      hasFileSelection: false,
    );
  }
  // The commit-file pane replaces the working-tree pane. Prefer its visible
  // selection even if a prior working-tree multi-selection remains cached.
  final changes = overview.repository?.selectedCommit == null
      ? selectedChanges ?? [?overview.repository?.selectedChange]
      : const <RepositoryChangeViewData>[];
  final hasChangeSelection = changes.isNotEmpty;
  final commitPath = !hasChangeSelection
      ? session.selectedCommitFile?.file.path
      : null;
  final hasFileSelection = hasChangeSelection || commitPath != null;
  final relativePaths = hasChangeSelection
      ? changes
            .where((change) => change.isPathValidUtf8)
            .map((change) => change.path)
            .toList(growable: false)
      : commitPath?.isValidUtf8 == true
      ? [commitPath!.display]
      : const <String>[];
  if (relativePaths.length != (hasChangeSelection ? changes.length : 1)) {
    return (
      repositoryRootPath: root,
      selectedFilePaths: const [],
      hasFileSelection: hasFileSelection,
    );
  }
  final resolved = <String>[];
  for (final relativePath in relativePaths) {
    final target = path_utils.normalize(path_utils.join(root, relativePath));
    if (!path_utils.isWithin(root, target)) {
      return (
        repositoryRootPath: root,
        selectedFilePaths: const [],
        hasFileSelection: hasFileSelection,
      );
    }
    resolved.add(target);
  }
  return (
    repositoryRootPath: root,
    selectedFilePaths: List.unmodifiable(resolved),
    hasFileSelection: hasFileSelection,
  );
}

class GitDesktopApp extends ConsumerStatefulWidget {
  const GitDesktopApp({
    super.key,
    this.isWorkspaceWindow = false,
    this.initialRepositoryPath,
    this.initialWorkspaceAction,
    this.restoresPreviouslyOpenWorkspace = false,
  });

  /// Whether this Flutter engine is hosted by a repository workspace window.
  final bool isWorkspaceWindow;

  /// Repository path opened automatically by a newly created workspace.
  final String? initialRepositoryPath;

  /// Optional action requested by the repository library for a new workspace.
  final String? initialWorkspaceAction;

  /// Whether this workspace was reopened automatically from the last launch.
  final bool restoresPreviouslyOpenWorkspace;

  @override
  ConsumerState<GitDesktopApp> createState() => _GitDesktopAppState();
}

class _GitDesktopAppState extends ConsumerState<GitDesktopApp> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    ref.listen<int>(
      gitDesktopThemePreferencesProvider.select(
        (state) => state.saveFailureCount,
      ),
      (previous, next) {
        if (previous == null || next <= previous) return;
        _messengerKey.currentState
          ?..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('主题偏好保存失败；本次切换仍然有效。')));
      },
    );
    final themePreferences = ref.watch(
      gitDesktopThemePreferencesProvider.select((state) => state.preferences),
    );
    final themeControl = GitDesktopThemeMenuButton(
      preferences: themePreferences,
      onThemeModeChanged: ref
          .read(gitDesktopThemePreferencesProvider.notifier)
          .setThemeMode,
    );
    return MaterialApp(
      title: 'Git Desktop',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      themeMode: themePreferences.mode,
      theme: buildGitDesktopTheme(Brightness.light),
      darkTheme: buildGitDesktopTheme(Brightness.dark),
      builder: widget.isWorkspaceWindow
          ? (context, child) => Consumer(
              child: child,
              builder: (context, ref, child) => WorkspaceLayoutHost(
                repositoryPath: ref.watch(
                  repositorySessionProvider.select(
                    (state) => state.repository?.commandDirectory,
                  ),
                ),
                child: child!,
              ),
            )
          : null,
      home: widget.isWorkspaceWindow
          ? RepositoryWorkspaceScreen(
              key: ValueKey<String>(
                '${widget.initialRepositoryPath ?? ''}|${widget.initialWorkspaceAction ?? ''}',
              ),
              initialRepositoryPath: widget.initialRepositoryPath,
              initialAction: widget.initialWorkspaceAction,
              isRestoredWorkspace: widget.restoresPreviouslyOpenWorkspace,
              themeControl: themeControl,
            )
          : RepositoryLibraryWindow(themeControl: themeControl),
    );
  }
}

/// The independent window that lists locally known repositories.
class RepositoryLibraryWindow extends ConsumerStatefulWidget {
  const RepositoryLibraryWindow({super.key, this.themeControl});

  final Widget? themeControl;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  ConsumerState<RepositoryLibraryWindow> createState() =>
      _RepositoryLibraryWindowState();
}

class _RepositoryLibraryWindowState
    extends ConsumerState<RepositoryLibraryWindow> {
  bool _isDirectoryDropActive = false;

  /// 中文：首页窗口初始化时恢复本地仓库清单。
  /// English: Restores the local repository list when the library window
  /// initializes.
  @override
  void initState() {
    super.initState();
    unawaited(_restoreRepositoryLibrary());
    DesktopWindowBridge.setRepositoryOpenedHandler(_recordRepositoryOpened);
    DesktopWindowBridge.setRepositoryDirectoryDropHandlers(
      onDirectoriesDropped: _registerDroppedDirectories,
      onDragStateChanged: _updateDirectoryDropState,
    );
    unawaited(DesktopWindowBridge.repositoryLibraryReady().catchError((_) {}));
  }

  /// 中文：恢复首页仓库清单；损坏或暂时不可读时保留原文件并显示可恢复提示。
  ///
  /// English: Restores the home repository list, preserving an unreadable
  /// snapshot and showing a recoverable error when loading fails.
  Future<void> _restoreRepositoryLibrary() async {
    try {
      await ref.read(repositoryLibraryProvider.notifier).restore();
    } on RepositorySessionLoadException {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法读取已保存的仓库清单；原文件已保留，可重新添加仓库进行恢复。')),
        );
      });
    } on RepositoryLibraryPersistenceException {
      // Persistence failures are reported by the provider listener so restore
      // and later add/reorder/select writes share one recoverable error path.
    }
  }

  /// 中文：显示仓库清单保存失败的可恢复提示，不暴露底层路径或异常详情。
  /// English: Shows a recoverable repository-library persistence warning
  /// without exposing storage paths or underlying exception details.
  void _showRepositoryLibraryPersistenceFailure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('仓库清单暂时无法保存；本次仓库更改已保留在当前窗口，但尚未写入磁盘。请检查磁盘空间或权限后再次调整清单。'),
        ),
      );
    });
  }

  @override
  void dispose() {
    DesktopWindowBridge.setRepositoryOpenedHandler(null);
    DesktopWindowBridge.setRepositoryDirectoryDropHandlers();
    super.dispose();
  }

  /// Adds a repository confirmed by a workspace to the live library and its
  /// persisted repository list.
  ///
  /// 中文：仅在首页完成登记和持久化后确认工作区回传；失败会保留原生重试记录。
  Future<void> _recordRepositoryOpened(String repositoryPath) async {
    final controller = ref.read(repositoryLibraryProvider.notifier);
    final result = await controller.registerAndPersist(repositoryPath);
    if (result != RepositoryLibraryRegistrationResult.added &&
        result != RepositoryLibraryRegistrationResult.alreadyRegistered) {
      throw StateError('Repository registration was not persisted.');
    }
    controller.select(repositoryPath);
    await controller.flushPendingWrites();
  }

  /// 中文：处理原生窗口投递的目录，依次识别 Git 根目录后添加到首页清单。
  ///
  /// English: Processes native dropped directories sequentially, adding only
  /// the Git roots recognized by the application layer to the library.
  Future<void> _registerDroppedDirectories(List<String> directoryPaths) async {
    var added = 0;
    var alreadyRegistered = 0;
    var rejected = 0;
    final controller = ref.read(repositoryLibraryProvider.notifier);
    for (final directoryPath in directoryPaths) {
      switch (await controller.add(directoryPath)) {
        case RepositoryLibraryRegistrationResult.added:
          added++;
        case RepositoryLibraryRegistrationResult.alreadyRegistered:
          alreadyRegistered++;
        case RepositoryLibraryRegistrationResult.notRepository:
        case RepositoryLibraryRegistrationResult.failed:
          rejected++;
      }
    }
    try {
      await controller.flushPendingWrites();
    } on RepositoryLibraryPersistenceException {
      // The provider listener explains that the additions remain in memory
      // but were not saved, so do not also show a misleading success message.
      return;
    }
    if (!mounted) return;
    final message = switch ((added, alreadyRegistered, rejected)) {
      (0, 0, _) => '未添加目录：请拖入可读取的 Git 仓库。',
      (0, _, 0) => '拖入的仓库已在清单中。',
      (_, 0, 0) => '已添加 $added 个 Git 仓库。',
      _ => '已添加 $added 个 Git 仓库；$alreadyRegistered 个已存在，$rejected 个未添加。',
    };
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// 中文：更新目录拖入首页时的视觉反馈状态。
  ///
  /// English: Updates the library drop-target visual state sent by the native
  /// macOS window.
  void _updateDirectoryDropState(bool isActive) {
    if (!mounted || _isDirectoryDropActive == isActive) return;
    setState(() => _isDirectoryDropActive = isActive);
  }

  /// 中文：在独立工作区窗口中显示选中的仓库。
  /// English: Shows the selected repository in an independent workspace
  /// window.
  Future<void> _openWorkspace(
    String? repositoryPath, {
    String? initialAction,
  }) async {
    try {
      await DesktopWindowBridge.openWorkspace(
        repositoryPath: repositoryPath,
        initialAction: initialAction,
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('无法创建工作区窗口：$error')));
    }
  }

  /// 中文：从首页直接选择本地仓库，并在独立工作区窗口中打开它。
  /// English: Picks a local repository from the library and opens it directly
  /// in an independent workspace window.
  Future<void> _pickRepositoryAndOpen() async {
    final directory = await getDirectoryPath(confirmButtonText: '打开仓库');
    if (directory == null || !mounted) return;
    await _openWorkspace(directory);
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    ref.listen<(int, String?)>(
      repositoryLibraryProvider.select(
        (state) => (state.persistenceFailureCount, state.persistenceError),
      ),
      (previous, next) {
        if (next.$1 > (previous?.$1 ?? 0)) {
          _showRepositoryLibraryPersistenceFailure();
        }
      },
    );
    final repositories = ref.watch(
      repositoryLibraryProvider.select((state) => state.repositories),
    );
    return Scaffold(
      body: RepositoryLibraryPage(
        repositories: repositories
            .map(
              (RepositoryTab tab) => RepositoryLibraryItem(
                path: tab.path,
                label: tab.label,
                branchName: tab.branchName,
                changedFileCount: tab.changedFileCount,
                isDetached: tab.isDetached,
                isUnborn: tab.isUnborn,
                hasStatus: tab.hasStatus,
              ),
            )
            .toList(growable: false),
        activePath: null,
        onRepositorySelected: (String path) {
          ref.read(repositoryLibraryProvider.notifier).select(path);
          return _openWorkspace(path);
        },
        onOpenRepository: () => unawaited(_pickRepositoryAndOpen()),
        onCloneRepository: () =>
            unawaited(_openWorkspace(null, initialAction: 'cloneRepository')),
        onInitializeRepository: () => unawaited(
          _openWorkspace(null, initialAction: 'initializeRepository'),
        ),
        onRepositoriesReordered: ref
            .read(repositoryLibraryProvider.notifier)
            .reorder,
        isDirectoryDropActive: _isDirectoryDropActive,
        trailing: widget.themeControl,
      ),
    );
  }
}

/// Maps a route action name to the safe workspace action it requests.
RepositoryAction? _repositoryActionFromName(String? name) => switch (name) {
  'openRepository' => RepositoryAction.openRepository,
  'cloneRepository' => RepositoryAction.cloneRepository,
  'initializeRepository' => RepositoryAction.initializeRepository,
  _ => null,
};

enum _RebasePromptAction { continueRebase, abort, cancel }

enum _RepositoryCheckoutTargetKind { localBranch, remoteBranch, commit }

enum _CommitScope { stagedIndex, allTracked, selectedPaths }

typedef _RepositoryCheckoutTarget = ({
  String id,
  _RepositoryCheckoutTargetKind kind,
  String value,
  String title,
  String subtitle,
  bool isEnabled,
  CommitViewData? commit,
});

class RepositoryWorkspaceScreen extends ConsumerStatefulWidget {
  const RepositoryWorkspaceScreen({
    super.key,
    this.initialRepositoryPath,
    this.initialAction,
    this.isRestoredWorkspace = false,
    this.themeControl,
  });

  /// Repository selected by the independent repository library window.
  final String? initialRepositoryPath;

  /// Action to start after this independent workspace window is ready.
  final String? initialAction;

  /// Whether an initial repository-open failure must discard a saved window.
  final bool isRestoredWorkspace;
  final Widget? themeControl;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  ConsumerState<RepositoryWorkspaceScreen> createState() =>
      _RepositoryWorkspaceScreenState();
}

class _RepositoryWorkspaceScreenState
    extends ConsumerState<RepositoryWorkspaceScreen>
    with WidgetsBindingObserver {
  bool _isAskPassDialogVisible = false;
  bool _isRebasePromptVisible = false;
  bool _isSequencerPromptVisible = false;
  bool _hasHandledInitialAction = false;
  bool? _lastNativeAddRemoteAvailability;
  bool? _lastNativeStopTrackingAvailability;
  bool? _lastNativeApplyPatchAvailability;
  bool? _lastNativeCheckoutAvailability;
  bool? _lastNativeAbortOperationAvailability;
  bool? _lastNativeMarkConflictResolvedAvailability;
  bool? _lastNativeCommitAllAvailability;
  bool? _lastNativeCommitSelectedAvailability;
  bool? _lastNativeCommitAvailability;
  bool? _lastNativeContinueOperationAvailability;
  bool? _lastNativeCopySelectedAvailability;
  bool? _lastNativeMoveSelectedAvailability;
  bool? _lastNativeUseConflictStage2Availability;
  bool? _lastNativeUseConflictStage3Availability;
  bool? _lastNativeFetchAvailability;
  bool? _lastNativeInteractiveRebaseAvailability;
  bool? _lastNativeIgnoreSelectedAvailability;
  bool? _lastNativeMergeAvailability;
  bool? _lastNativePullAvailability;
  bool? _lastNativePushAvailability;
  bool? _lastNativeReviewSelectedAvailability;
  bool? _lastNativeRemoveSelectedAvailability;
  bool? _lastNativeResetRepositoryAvailability;
  bool? _lastNativeResetSelectedAvailability;
  bool? _lastNativeResetToSelectedCommitAvailability;
  bool? _lastNativeStageSelectedAvailability;
  bool? _lastNativeCreateBranchAvailability;
  bool? _lastNativeStashAvailability;
  bool? _lastNativeTagAvailability;
  bool? _lastNativeUnstageSelectedAvailability;
  bool? _lastNativeViewSelectedFileHistoryAvailability;
  String? _lastNativeActiveRepositoryOperation;
  String? _lastNativeConflictStage2Label;
  String? _lastNativeConflictStage3Label;
  String? _lastNativeFileTargetSignature;
  int _nativeWorkspaceMenuGeneration = 0;
  Set<String>? _nativeSelectedChangeKeys;
  String? _nativeSelectionRepositoryId;
  String? _lastReportedRepositoryId;
  late RepositorySessionController _repositorySessionController;

  /// 中文：在窗口首次绘制后执行首页请求的仓库操作；恢复窗口打开失败时清除其原生恢复记录。
  /// English: Starts the repository action requested by the library after the
  /// workspace window has drawn; removes the native restore record when a
  /// restored workspace fails to open its repository.
  @override
  void initState() {
    super.initState();
    _repositorySessionController = ref.read(repositorySessionProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    DesktopWindowBridge.setWorkspaceActionHandler(_handleWorkspaceMenuAction);
    unawaited(_repositorySessionController.enableAutomaticRefresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareWorkspace());
  }

  /// Uses foreground activation as a full fallback for missed events.
  ///
  /// 中文：窗口从后台恢复时完整校准仓库，以补偿平台可能遗漏的文件事件。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _repositorySessionController.requestAutomaticRefresh(
        repositoryMetadataChanged: true,
      );
    }
  }

  /// Releases the lifecycle observer and this window's automatic monitor.
  ///
  /// 中文：释放生命周期观察者和当前窗口拥有的自动刷新监听。
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_repositorySessionController.disableAutomaticRefresh());
    DesktopWindowBridge.setWorkspaceActionHandler(null);
    super.dispose();
  }

  /// Routes one native workspace-menu action to its Flutter use case.
  ///
  /// 中文：将当前前台工作区的原生菜单动作路由至 Flutter 用例；停止追踪优先
  /// 使用历史文件选择，其余选择在进入会话写入流程前仍会重新校验。
  Future<void> _handleWorkspaceMenuAction(String action) async {
    if (!mounted) return;
    switch (action) {
      case 'refresh':
        // The menu shortcut repeats while held and bypasses the toolbar's
        // disabled state, so skip it while Git is being read or written.
        final session = ref.read(repositorySessionProvider);
        if (session.phase == RepositorySessionPhase.loading ||
            session.hasRunningOperation) {
          return;
        }
        await ref
            .read(repositorySessionProvider.notifier)
            .refresh(preserveHistoryView: true);
      case 'fetch':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.fetch,
            ) ==
            false) {
          _showFetchDialog();
        }
      case 'commit':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.commit,
            ) ==
            false) {
          _showCommitDialog();
        }
      case 'commitAll':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: _nativeSelectedChanges(overview),
        );
        if (availability.canCommitAll) {
          await _showCommitDialog(scope: _CommitScope.allTracked);
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('当前没有可由“提交所有”包含的已跟踪改动。')));
      case 'commitSelected':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final selected = _nativeSelectedChanges(overview);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: selected,
        );
        if (availability.canCommitSelected) {
          await _showCommitDialog(
            scope: _CommitScope.selectedPaths,
            selectedChanges: selected,
          );
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请选择至少一个可提交的工作区文件。')));
      case 'continueOperation':
        await _continueActiveRepositoryOperation();
      case 'abortOperation':
        await _confirmAbortActiveRepositoryOperation();
      case 'useConflictStage2':
        await _resolveSelectedConflictFromNativeMenu(
          RepositoryConflictAction.useOurs,
        );
      case 'useConflictStage3':
        await _resolveSelectedConflictFromNativeMenu(
          RepositoryConflictAction.useTheirs,
        );
      case 'markConflictResolved':
        await _resolveSelectedConflictFromNativeMenu(
          RepositoryConflictAction.markResolved,
        );
      case 'viewSelectedFileHistory':
        await _showNativeSelectedFileHistory();
      case 'ignoreSelected':
        await _showIgnoreSelectedDialog();
      case 'copySelected':
        await _showCopySelectedDialog();
      case 'moveSelected':
        await _showMoveSelectedDialog();
      case 'reviewSelected':
        await _showNativeSelectedReview();
      case 'resetRepository':
        await _showRepositoryResetDialog();
      case 'resetSelected':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final selected = _nativeSelectedChanges(overview);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: selected,
        );
        if (availability.canResetSelected && selected.isNotEmpty) {
          await _resetChangesToHead(selected);
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请选择可恢复到 HEAD 的已跟踪修改或删除文件。')),
        );
      case 'resetToSelectedCommit':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: _nativeSelectedChanges(overview),
        );
        final selectedCommit = _selectedCommitForNativeAction(overview);
        if (availability.canResetToSelectedCommit && selectedCommit != null) {
          await _confirmResetCurrentBranch(selectedCommit);
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请选择一个已加载的历史提交。')));
      case 'checkout':
        await _showCheckoutDialog();
      case 'merge':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.mergeBranch,
            ) ==
            false) {
          await _showMergeBranchDialog();
        }
      case 'interactiveRebase':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: _nativeSelectedChanges(overview),
        );
        final selectedCommit = _selectedCommitForNativeAction(overview);
        if (availability.canInteractiveRebase && selectedCommit != null) {
          await _showInteractiveRebaseDialog(selectedCommit);
          return;
        }
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请选择当前分支 HEAD 之前的提交，并确保工作区干净。')),
        );
      case 'addRemote':
        await _showAddRemoteDialog();
      case 'tag':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: _nativeSelectedChanges(overview),
        );
        if (availability.canTag) {
          await _showTagDialog(initialCommitId: session.selectedCommitId);
        }
      case 'pull':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.pull,
            ) ==
            false) {
          _confirmPull();
        }
      case 'push':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.push,
            ) ==
            false) {
          _confirmPush();
        }
      case 'createBranch':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.createBranch,
            ) ==
            false) {
          _showBranchManagerDialog();
        }
      case 'stash':
        final overview = mapRepositoryOverview(
          ref.read(repositorySessionProvider),
        );
        if (overview.repository?.disabledActions.contains(
              RepositoryAction.stash,
            ) ==
            false) {
          await _showCreateStashDialog();
        }
      case 'createPatch':
        await _showCreatePatchDialog();
      case 'applyPatch':
        await _showApplyPatchDialog();
      case 'repositoryDetails':
        await _showRepositoryDetailsDialog();
      case 'repositoryFeaturePending':
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('该菜单功能待实现。')));
      case 'stopTracking':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final selected = _nativeSelectedChanges(overview);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: selected,
        );
        if (availability.canStopTracking &&
            session.selectedCommitFile?.file.path.isValidUtf8 == true) {
          await _stopTrackingSelectedCommitFile();
          return;
        }
        if (availability.canStopTracking && selected.isNotEmpty) {
          await _stopTrackingChanges(selected);
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请选择一个可停止追踪的已跟踪或已暂存文件。')));
      case 'stageSelected':
      case 'unstageSelected':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final selected = _nativeSelectedChanges(overview);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: selected,
        );
        final shouldStage = action == 'stageSelected';
        final canPerform = shouldStage
            ? availability.canStageSelected
            : availability.canUnstageSelected;
        final applicable = selected
            .where(
              (change) =>
                  change.canToggleStage && change.isStaged != shouldStage,
            )
            .toList(growable: false);
        if (canPerform && applicable.isNotEmpty) {
          await ref
              .read(repositorySessionProvider.notifier)
              .toggleStageGroup(applicable, stage: shouldStage);
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(shouldStage ? '请选择一个可暂存的文件。' : '请选择一个可取消暂存的文件。'),
          ),
        );
      case 'removeSelected':
        final session = ref.read(repositorySessionProvider);
        final overview = mapRepositoryOverview(session);
        final selected = _nativeSelectedChanges(overview);
        final availability = nativeWorkspaceMenuAvailability(
          session,
          overview,
          selectedChanges: selected,
        );
        if (availability.canRemoveSelected && selected.isNotEmpty) {
          await _removeChanges(selected);
          return;
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('请选择可安全移除的工作区文件。')));
    }
  }

  /// Synchronizes native mutation-menu availability with Flutter state.
  ///
  /// 中文：将当前仓库写入边界与选中文件能力快照交给 macOS 菜单；实际执行仍会
  /// 在 Flutter 入口重新读取状态，避免原生菜单使用过期快照。
  Future<void> _syncNativeWorkspaceMenuAvailability(
    RepositorySessionState session,
    RepositoryOverviewViewData overview,
  ) async {
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    final canAddRemote = availability.canAddRemote;
    final canApplyPatch = availability.canApplyPatch;
    final canCheckout = availability.canCheckout;
    final canAbortOperation = availability.canAbortOperation;
    final canMarkConflictResolved = availability.canMarkConflictResolved;
    final canCommitAll = availability.canCommitAll;
    final canCommitSelected = availability.canCommitSelected;
    final canCommit = availability.canCommit;
    final canContinueOperation = availability.canContinueOperation;
    final canCopySelected = availability.canCopySelected;
    final canMoveSelected = availability.canMoveSelected;
    final canUseConflictStage2 = availability.canUseConflictStage2;
    final canUseConflictStage3 = availability.canUseConflictStage3;
    final canFetch = availability.canFetch;
    final canInteractiveRebase = availability.canInteractiveRebase;
    final canIgnoreSelected = availability.canIgnoreSelected;
    final canMerge = availability.canMerge;
    final canPull = availability.canPull;
    final canPush = availability.canPush;
    final canReviewSelected = availability.canReviewSelected;
    final canRemoveSelected = availability.canRemoveSelected;
    final canResetRepository = availability.canResetRepository;
    final canResetSelected = availability.canResetSelected;
    final canResetToSelectedCommit = availability.canResetToSelectedCommit;
    final canStageSelected = availability.canStageSelected;
    final canCreateBranch = availability.canCreateBranch;
    final canStash = availability.canStash;
    final canStopTracking = availability.canStopTracking;
    final canTag = availability.canTag;
    final canUnstageSelected = availability.canUnstageSelected;
    final canViewSelectedFileHistory = availability.canViewSelectedFileHistory;
    final activeRepositoryOperation = switch (session.operationState) {
      GitRepositoryOperationState.none => null,
      final operation => operation.name,
    };
    final conflictLabels = conflictVersionLabels(
      session.operationState,
      currentBranch: session.status?.branch.head ?? '当前分支',
    );
    final fileTargets = nativeWorkspaceMenuFileTargets(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    final fileTargetSignature = [
      fileTargets.repositoryRootPath ?? '',
      fileTargets.hasFileSelection.toString(),
      ...fileTargets.selectedFilePaths,
    ].join('\u0000');
    if (_lastNativeAddRemoteAvailability == canAddRemote &&
        _lastNativeStopTrackingAvailability == canStopTracking &&
        _lastNativeApplyPatchAvailability == canApplyPatch &&
        _lastNativeCheckoutAvailability == canCheckout &&
        _lastNativeAbortOperationAvailability == canAbortOperation &&
        _lastNativeMarkConflictResolvedAvailability ==
            canMarkConflictResolved &&
        _lastNativeCommitAllAvailability == canCommitAll &&
        _lastNativeCommitSelectedAvailability == canCommitSelected &&
        _lastNativeCommitAvailability == canCommit &&
        _lastNativeContinueOperationAvailability == canContinueOperation &&
        _lastNativeCopySelectedAvailability == canCopySelected &&
        _lastNativeMoveSelectedAvailability == canMoveSelected &&
        _lastNativeUseConflictStage2Availability == canUseConflictStage2 &&
        _lastNativeUseConflictStage3Availability == canUseConflictStage3 &&
        _lastNativeFetchAvailability == canFetch &&
        _lastNativeInteractiveRebaseAvailability == canInteractiveRebase &&
        _lastNativeIgnoreSelectedAvailability == canIgnoreSelected &&
        _lastNativeMergeAvailability == canMerge &&
        _lastNativePullAvailability == canPull &&
        _lastNativePushAvailability == canPush &&
        _lastNativeReviewSelectedAvailability == canReviewSelected &&
        _lastNativeRemoveSelectedAvailability == canRemoveSelected &&
        _lastNativeResetRepositoryAvailability == canResetRepository &&
        _lastNativeResetSelectedAvailability == canResetSelected &&
        _lastNativeResetToSelectedCommitAvailability ==
            canResetToSelectedCommit &&
        _lastNativeStageSelectedAvailability == canStageSelected &&
        _lastNativeCreateBranchAvailability == canCreateBranch &&
        _lastNativeStashAvailability == canStash &&
        _lastNativeUnstageSelectedAvailability == canUnstageSelected &&
        _lastNativeViewSelectedFileHistoryAvailability ==
            canViewSelectedFileHistory &&
        _lastNativeTagAvailability == canTag &&
        _lastNativeActiveRepositoryOperation == activeRepositoryOperation &&
        _lastNativeConflictStage2Label == conflictLabels.$1 &&
        _lastNativeConflictStage3Label == conflictLabels.$2 &&
        _lastNativeFileTargetSignature == fileTargetSignature) {
      return;
    }
    _lastNativeAddRemoteAvailability = canAddRemote;
    _lastNativeStopTrackingAvailability = canStopTracking;
    _lastNativeApplyPatchAvailability = canApplyPatch;
    _lastNativeCheckoutAvailability = canCheckout;
    _lastNativeAbortOperationAvailability = canAbortOperation;
    _lastNativeMarkConflictResolvedAvailability = canMarkConflictResolved;
    _lastNativeCommitAllAvailability = canCommitAll;
    _lastNativeCommitSelectedAvailability = canCommitSelected;
    _lastNativeCommitAvailability = canCommit;
    _lastNativeContinueOperationAvailability = canContinueOperation;
    _lastNativeCopySelectedAvailability = canCopySelected;
    _lastNativeMoveSelectedAvailability = canMoveSelected;
    _lastNativeUseConflictStage2Availability = canUseConflictStage2;
    _lastNativeUseConflictStage3Availability = canUseConflictStage3;
    _lastNativeFetchAvailability = canFetch;
    _lastNativeInteractiveRebaseAvailability = canInteractiveRebase;
    _lastNativeIgnoreSelectedAvailability = canIgnoreSelected;
    _lastNativeMergeAvailability = canMerge;
    _lastNativePullAvailability = canPull;
    _lastNativePushAvailability = canPush;
    _lastNativeReviewSelectedAvailability = canReviewSelected;
    _lastNativeRemoveSelectedAvailability = canRemoveSelected;
    _lastNativeResetRepositoryAvailability = canResetRepository;
    _lastNativeResetSelectedAvailability = canResetSelected;
    _lastNativeResetToSelectedCommitAvailability = canResetToSelectedCommit;
    _lastNativeStageSelectedAvailability = canStageSelected;
    _lastNativeCreateBranchAvailability = canCreateBranch;
    _lastNativeStashAvailability = canStash;
    _lastNativeUnstageSelectedAvailability = canUnstageSelected;
    _lastNativeViewSelectedFileHistoryAvailability = canViewSelectedFileHistory;
    _lastNativeTagAvailability = canTag;
    _lastNativeActiveRepositoryOperation = activeRepositoryOperation;
    _lastNativeConflictStage2Label = conflictLabels.$1;
    _lastNativeConflictStage3Label = conflictLabels.$2;
    _lastNativeFileTargetSignature = fileTargetSignature;
    try {
      final generation = ++_nativeWorkspaceMenuGeneration;
      await DesktopWindowBridge.setWorkspaceMenuState(
        generation: generation,
        canAddRemote: canAddRemote,
        canStopTracking: canStopTracking,
        canApplyPatch: canApplyPatch,
        canCheckout: canCheckout,
        canAbortOperation: canAbortOperation,
        canMarkConflictResolved: canMarkConflictResolved,
        canCommitAll: canCommitAll,
        canCommitSelected: canCommitSelected,
        canCommit: canCommit,
        canContinueOperation: canContinueOperation,
        canCopySelected: canCopySelected,
        canMoveSelected: canMoveSelected,
        canUseConflictStage2: canUseConflictStage2,
        canUseConflictStage3: canUseConflictStage3,
        canFetch: canFetch,
        canInteractiveRebase: canInteractiveRebase,
        canIgnoreSelected: canIgnoreSelected,
        canMerge: canMerge,
        canPull: canPull,
        canPush: canPush,
        canReviewSelected: canReviewSelected,
        canRemoveSelected: canRemoveSelected,
        canResetRepository: canResetRepository,
        canResetSelected: canResetSelected,
        canResetToSelectedCommit: canResetToSelectedCommit,
        canStageSelected: canStageSelected,
        canCreateBranch: canCreateBranch,
        canStash: canStash,
        canTag: canTag,
        canUnstageSelected: canUnstageSelected,
        canViewSelectedFileHistory: canViewSelectedFileHistory,
        activeRepositoryOperation: activeRepositoryOperation,
        conflictStage2Label: conflictLabels.$1,
        conflictStage3Label: conflictLabels.$2,
        repositoryRootPath: fileTargets.repositoryRootPath,
        selectedFilePaths: fileTargets.selectedFilePaths,
        hasFileSelection: fileTargets.hasFileSelection,
      );
    } on Object {
      // The Engine can be closing while a state notification is in flight.
      // Engine 可能正在关闭，状态通知在传输途中失效时无需更新已销毁的窗口。
    }
  }

  /// Resolves the visible multi-selection against the latest repository view.
  ///
  /// 中文：根据最新仓库视图重新解析可见多选，避免原生菜单使用刷新前的文件对象。
  List<RepositoryChangeViewData> _nativeSelectedChanges(
    RepositoryOverviewViewData overview,
  ) {
    final repository = overview.repository;
    if (repository == null) return const [];
    final keys = _nativeSelectionRepositoryId == repository.path
        ? _nativeSelectedChangeKeys
        : null;
    if (keys == null) {
      return [?repository.selectedChange];
    }
    return repository.changes
        .where((change) => keys.contains(_nativeChangeSelectionKey(change)))
        .toList(growable: false);
  }

  /// Resolves the selected commit details to the current visible history row.
  ///
  /// 中文：将当前提交详情重新解析为可见历史行，避免原生菜单使用刷新前的提交对象。
  CommitViewData? _selectedCommitForNativeAction(
    RepositoryOverviewViewData overview,
  ) {
    final repository = overview.repository;
    final selectedCommitId = repository?.selectedCommit?.oid;
    if (repository == null || selectedCommitId == null) return null;
    for (final commit in repository.commits) {
      if (commit.oid == selectedCommitId) return commit;
    }
    return null;
  }

  /// Updates this Engine's visible file selection for native menu actions.
  ///
  /// 中文：更新当前 Engine 提供给原生菜单动作的可见文件多选快照。
  void _handleChangeSelectionChanged(List<RepositoryChangeViewData> changes) {
    final session = ref.read(repositorySessionProvider);
    _nativeSelectionRepositoryId = session.repository?.commandDirectory;
    _nativeSelectedChangeKeys = {
      for (final change in changes) _nativeChangeSelectionKey(change),
    };
    unawaited(
      _syncNativeWorkspaceMenuAvailability(
        session,
        mapRepositoryOverview(session),
      ),
    );
  }

  /// 中文：从 macOS“仓库”菜单显示当前仓库的真实 Git 详情。
  /// English: Opens the current repository's Git-backed details window from
  /// the native Repository menu.
  Future<void> _showRepositoryDetailsDialog() async {
    final repository = ref.read(repositorySessionProvider).repository;
    if (repository == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先打开一个仓库。')));
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RepositoryDetailsDialog(
        repositoryName: path_utils.basename(
          repository.workTreeRoot ?? repository.commonDirectory,
        ),
      ),
    );
  }

  /// 中文：执行首页请求的单仓库打开或新建操作。
  /// English: Fulfills the single-repository request from the library window.
  Future<void> _prepareWorkspace() async {
    if (!mounted || _hasHandledInitialAction) return;
    final controller = ref.read(repositorySessionProvider.notifier);
    final String? repositoryPath = widget.initialRepositoryPath;
    if (repositoryPath != null && repositoryPath.isNotEmpty) {
      _hasHandledInitialAction = true;
      await controller.openRepository(repositoryPath);
      if (!mounted) return;
      if (widget.isRestoredWorkspace &&
          ref.read(repositorySessionProvider).phase !=
              RepositorySessionPhase.ready) {
        unawaited(
          DesktopWindowBridge.repositoryRestoreFailed(
            repositoryPath,
          ).catchError((_) {}),
        );
      }
      return;
    }
    final RepositoryAction? action = _repositoryActionFromName(
      widget.initialAction,
    );
    if (action == null) return;
    _hasHandledInitialAction = true;
    _handleAction(action);
  }

  /// Shows one queued Git credential prompt and returns the submitted secret.
  /// 中文：显示一个串行 Git 凭据提示，并返回用户提交的秘密值。
  Future<void> _showAskPassPrompt(GitAskPassRequest request) async {
    final secret = await showGitAskPassPromptDialog(context, request);
    if (!mounted) {
      return;
    }
    // The dialog may have been dismissed by cancellation. In either case, the
    // coordinator accepts at most one answer and never retains it in state.
    _isAskPassDialogVisible = false;
    ref.read(gitAskPassPromptCoordinatorProvider.notifier).submit(secret);
  }

  /// 中文：打开目标资源。
  /// English: Opens the target resource.
  Future<void> _openRepository() async {
    final directory = await getDirectoryPath(confirmButtonText: '打开仓库');
    if (directory == null || !mounted) return;
    try {
      await DesktopWindowBridge.openWorkspace(repositoryPath: directory);
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('无法创建工作区窗口：$error')));
    }
  }

  /// 中文：向首页上报当前工作区的仓库和最新 Git 状态快照。
  /// English: Reports the workspace repository and its newest Git status
  /// snapshot to the library window.
  void _reportRepositoryStatus(
    RepositorySessionState? previous,
    RepositorySessionState next,
  ) {
    final repository = next.repository;
    if (next.phase != RepositorySessionPhase.ready || repository == null) {
      return;
    }
    if (previous?.phase == RepositorySessionPhase.ready &&
        previous?.repository?.id == repository.id &&
        identical(previous?.status, next.status)) {
      return;
    }
    final repositoryId = repository.id.toString();
    if (_lastReportedRepositoryId == repositoryId) {
      unawaited(
        DesktopWindowBridge.repositoryStatusUpdated(
          repository.commandDirectory,
        ).catchError((_) {}),
      );
      return;
    }
    unawaited(() async {
      try {
        await DesktopWindowBridge.repositoryOpened(repository.commandDirectory);
        if (mounted) {
          _lastReportedRepositoryId = repositoryId;
        }
      } on Object {
        // Retry registration on the next ready state if the native channel is
        // temporarily unavailable during Engine startup or teardown.
      }
    }());
  }

  /// 中文：在变基因冲突暂停时提供继续、中止或稍后处理的操作提示。
  /// English: Offers continue, abort, or defer actions when a rebase pauses.
  void _handleRepositoryStateChange(
    RepositorySessionState? previous,
    RepositorySessionState next,
  ) {
    _reportRepositoryStatus(previous, next);
    final repository = next.repository;
    if (next.phase == RepositorySessionPhase.ready && repository != null) {
      unawaited(
        ref
            .read(repositoryTrustProvider.notifier)
            .loadRepository(
              RepositoryTrustId(
                commonDirectory: repository.commonDirectory,
                workTreeRoot: repository.workTreeRoot,
              ),
            ),
      );
    }
    final enteredRebase =
        next.operationState == GitRepositoryOperationState.rebase &&
        previous?.operationState != GitRepositoryOperationState.rebase;
    if (enteredRebase && !_isRebasePromptVisible && mounted) {
      _isRebasePromptVisible = true;
      unawaited(_showRebasePrompt());
    }
    final enteredSequencer =
        (next.operationState == GitRepositoryOperationState.cherryPick ||
            next.operationState == GitRepositoryOperationState.revert) &&
        previous?.operationState != next.operationState;
    if (enteredSequencer && !_isSequencerPromptVisible && mounted) {
      _isSequencerPromptVisible = true;
      unawaited(_showSequencerPrompt(next.operationState));
    }
  }

  Future<void> _showRebasePrompt() async {
    final action = await showDialog<_RebasePromptAction>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('变基进行中'),
        content: Text(
          ref
                      .read(repositorySessionProvider)
                      .status
                      ?.conflictedEntries
                      .isNotEmpty ??
                  false
              ? '变基因冲突暂停。请解决冲突并暂存后继续变基，或放弃当前变基。'
              : rebasePausedMessage,
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.cancel),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.abort),
            child: const Text('放弃变基'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.continueRebase),
            child: const Text('继续变基'),
          ),
        ],
      ),
    );
    _isRebasePromptVisible = false;
    if (!mounted || action == null || action == _RebasePromptAction.cancel) {
      return;
    }
    if (action == _RebasePromptAction.continueRebase) {
      await _continueRebase();
    } else {
      await _confirmAbortRebase();
    }
  }

  Future<void> _showSequencerPrompt(
    GitRepositoryOperationState operationState,
  ) async {
    final isCherryPick =
        operationState == GitRepositoryOperationState.cherryPick;
    final operationName = isCherryPick ? '遴选' : '回滚';
    final isEmpty = ref.read(repositorySessionProvider).isPausedCommitEmpty;
    final action = await showDialog<_RebasePromptAction>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('$operationName进行中'),
        content: Text(
          isEmpty
              ? emptyPausedCommitMessage
              : 'Git 因冲突暂停了$operationName。请解决冲突并暂存后继续，或放弃本次$operationName。',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.cancel),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.abort),
            child: Text('放弃$operationName'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_RebasePromptAction.continueRebase),
            child: Text(isEmpty ? '跳过此提交' : '继续$operationName'),
          ),
        ],
      ),
    );
    _isSequencerPromptVisible = false;
    if (!mounted || action == null || action == _RebasePromptAction.cancel) {
      return;
    }
    if (action == _RebasePromptAction.abort) {
      await _confirmAbortSequencer();
    } else if (isEmpty) {
      await _skipSequencer();
    } else {
      await _continueSequencer();
    }
  }

  /// 中文：初始化当前功能。
  /// English: Initializes the current feature.
  Future<void> _initializeRepository() async {
    final directory = await getDirectoryPath(confirmButtonText: '选择空目录');
    if (directory == null || !mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('初始化 Git 仓库'),
        content: const Text('仅当所选目录为空时才会继续。Git 将在其中创建 .git 目录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('初始化'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final initialized = await ref
        .read(repositorySessionProvider.notifier)
        .initializeRepository(directory);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(initialized ? '已初始化 Git 仓库。' : '初始化失败，请查看仓库错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：收集远端地址和存放位置，经用户确认后创建同名子目录并克隆。
  ///
  /// English: Collects a remote URL and parent destination, confirms with the
  /// user, then creates a repository-named child and clones into it.
  Future<void> _cloneRepository() async {
    final remoteUrl = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => const _CloneDialog(),
    );
    if (remoteUrl == null || !mounted) return;
    final directory = await getDirectoryPath(confirmButtonText: '选择存放位置');
    if (directory == null || !mounted) return;
    final repositoryName = cloneRepositoryNameFromRemote(remoteUrl);
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('克隆 Git 仓库'),
        content: Text('将在所选位置下自动创建“$repositoryName”目录。克隆可能需要现有 Git 凭据。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('克隆'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final cloned = await ref
        .read(repositorySessionProvider.notifier)
        .cloneRepositoryIntoParent(
          remoteUrl: remoteUrl,
          parentDirectoryPath: directory,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(cloned ? '已克隆并打开仓库。' : '克隆失败，请查看仓库错误信息。')),
    );
  }

  /// 中文：处理当前事件。
  /// English: Handles the current event.
  void _handleAction(RepositoryAction action) {
    switch (action) {
      case RepositoryAction.openRepository:
        _openRepository();
      case RepositoryAction.initializeRepository:
        _initializeRepository();
      case RepositoryAction.cloneRepository:
        _cloneRepository();
      case RepositoryAction.cancelClone:
        ref.read(repositorySessionProvider.notifier).cancelClone();
      case RepositoryAction.fetch:
        _showFetchDialog();
      case RepositoryAction.cancelFetch:
        ref.read(repositorySessionProvider.notifier).cancelFetch();
      case RepositoryAction.pull:
        _confirmPull();
      case RepositoryAction.cancelPull:
        ref.read(repositorySessionProvider.notifier).cancelPull();
      case RepositoryAction.cancelStash:
        ref.read(repositorySessionProvider.notifier).cancelStash();
      case RepositoryAction.continueRebase:
        unawaited(_continueRebase());
      case RepositoryAction.abortRebase:
        unawaited(_confirmAbortRebase());
      case RepositoryAction.continueSequencer:
        unawaited(_continueSequencer());
      case RepositoryAction.abortSequencer:
        unawaited(_confirmAbortSequencer());
      case RepositoryAction.push:
        _confirmPush();
      case RepositoryAction.cancelPush:
        ref.read(repositorySessionProvider.notifier).cancelPush();
      case RepositoryAction.showOperationLog:
        _showOperationLog();
      case RepositoryAction.refresh:
      case RepositoryAction.retry:
        ref
            .read(repositorySessionProvider.notifier)
            .refresh(preserveHistoryView: true);
      case RepositoryAction.commit:
        _showCommitDialog();
      case RepositoryAction.stash:
        unawaited(_showCreateStashDialog());
      case RepositoryAction.createBranch:
        _showBranchManagerDialog();
      case RepositoryAction.createTag:
        unawaited(_showTagDialog());
      case RepositoryAction.mergeBranch:
        _showMergeBranchDialog();
    }
  }

  /// 中文：显示相应界面或信息。
  /// English: Shows the corresponding UI or information.
  Future<void> _showOperationLog() async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? child) {
          final operations = ref.watch(
            repositorySessionProvider.select((session) => session.operations),
          );
          return AlertDialog(
            title: const Text('操作日志'),
            content: SizedBox(
              width: 560,
              height: 360,
              child: operations.isEmpty
                  ? const Center(child: Text('尚无可显示的操作。'))
                  : ListView.separated(
                      itemCount: operations.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const Divider(height: 1),
                      itemBuilder: (BuildContext context, int index) {
                        final operation = operations[index];
                        return ListTile(
                          dense: true,
                          leading: Icon(_operationIcon(operation.outcome)),
                          title: Text(_operationName(operation.kind)),
                          subtitle: Text(
                            [
                              _operationSummary(operation.outcome),
                              _operationTime(operation),
                              if (operation.message != null) operation.message!,
                            ].join('\n'),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('关闭'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 中文：返回操作日志中展示的本地化操作名称。
  ///
  /// English: Returns the localized operation name shown in the activity log.
  String _operationName(RepositoryOperationKind kind) => switch (kind) {
    RepositoryOperationKind.clone => '克隆仓库',
    RepositoryOperationKind.fetch => '获取远端更新',
    RepositoryOperationKind.pull => '拉取更新',
    RepositoryOperationKind.push => '推送当前分支',
    RepositoryOperationKind.commit => '提交改动',
    RepositoryOperationKind.file => '文件操作',
    RepositoryOperationKind.remote => '远端配置',
    RepositoryOperationKind.ref => '引用操作',
    RepositoryOperationKind.stash => '管理贮藏',
    RepositoryOperationKind.history => '历史提交操作',
  };

  /// 中文：返回操作结果对应的简短本地化状态说明。
  ///
  /// English: Returns a concise localized status description for an operation
  /// outcome.
  String _operationSummary(RepositoryOperationOutcome outcome) =>
      switch (outcome) {
        RepositoryOperationOutcome.running => '正在运行',
        RepositoryOperationOutcome.succeeded => '已完成',
        RepositoryOperationOutcome.cancelled => '已取消；请检查仓库状态。',
        RepositoryOperationOutcome.failed => '未完成',
        RepositoryOperationOutcome.partiallySucceeded => '部分完成；请检查仓库状态。',
        RepositoryOperationOutcome.uncertain => '结果不确定；请刷新确认。',
      };

  /// 中文：为操作结果选择日志列表中使用的状态图标。
  ///
  /// English: Selects the status icon used for an operation in the log list.
  IconData _operationIcon(RepositoryOperationOutcome outcome) =>
      switch (outcome) {
        RepositoryOperationOutcome.running => GitDesktopIcons.running,
        RepositoryOperationOutcome.succeeded => GitDesktopIcons.success,
        RepositoryOperationOutcome.cancelled => GitDesktopIcons.cancel,
        RepositoryOperationOutcome.failed => GitDesktopIcons.error,
        RepositoryOperationOutcome.partiallySucceeded =>
          GitDesktopIcons.warning,
        RepositoryOperationOutcome.uncertain => GitDesktopIcons.help,
      };

  /// 中文：将操作开始时间与已用时格式化为日志副标题；未完成的操作显示进行中。
  ///
  /// English: Formats an operation's start time and elapsed duration for its
  /// log subtitle, marking unfinished operations as running.
  String _operationTime(RepositoryOperationRecord operation) {
    final started = operation.startedAt.toLocal();
    final startedAt =
        '${_twoDigits(started.hour)}:${_twoDigits(started.minute)}';
    final completed = operation.completedAt;
    if (completed == null) {
      return '$startedAt 开始 · 进行中';
    }
    final seconds = completed.difference(operation.startedAt).inSeconds;
    return '$startedAt 开始 · 用时 ${seconds < 1 ? '< 1 秒' : '$seconds 秒'}';
  }

  /// 中文：将数字补齐为两位，供时间的小时和分钟显示使用。
  ///
  /// English: Pads a number to two digits for hour and minute display.
  String _twoDigits(int value) => value.toString().padLeft(2, '0');

  /// 中文：显示抓取配置弹框，并按用户选择更新远端引用。
  ///
  /// English: Shows the fetch configuration dialog and updates remote refs
  /// using the options explicitly selected by the user.
  Future<void> _showFetchDialog() async {
    final options = await showDialog<GitFetchOptions>(
      context: context,
      builder: (context) => const _FetchDialog(),
    );
    if (options == null || !mounted) return;
    final fetched = await ref
        .read(repositorySessionProvider.notifier)
        .fetchWithOptions(options);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(fetched ? '已抓取远端更新。' : '抓取未完成，请查看仓库状态和错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：请求并处理用户确认。
  /// English: Requests and handles user confirmation.
  Future<void> _confirmPull({String? preferredRemote}) async {
    var session = ref.read(repositorySessionProvider);
    final controller = ref.read(repositorySessionProvider.notifier);
    final branch = session.status?.branch;
    final localBranch = branch?.head;
    final upstream = branch?.upstream;
    if (localBranch == null) return;
    final separator = upstream?.indexOf('/') ?? -1;
    final upstreamRemote = separator > 0
        ? upstream!.substring(0, separator)
        : null;
    final upstreamBranch = separator > 0 && separator < upstream!.length - 1
        ? upstream.substring(separator + 1)
        : null;
    final remoteNames = <String>{...session.remoteNames, ?upstreamRemote};
    if (remoteNames.isEmpty) return;
    final branchesByRemote = <String, List<String>>{};
    for (final remoteName in remoteNames) {
      branchesByRemote[remoteName] = <String>[];
    }
    for (final remoteBranch in session.remoteBranches) {
      if (remoteBranch.isSymbolic) continue;
      final slash = remoteBranch.name.indexOf('/');
      if (slash > 0) {
        final remote = remoteBranch.name.substring(0, slash);
        remoteNames.add(remote);
        branchesByRemote
            .putIfAbsent(remote, () => <String>[])
            .add(remoteBranch.name.substring(slash + 1));
      }
    }
    if (upstreamRemote != null && upstreamBranch != null) {
      final branches = branchesByRemote.putIfAbsent(
        upstreamRemote,
        () => <String>[],
      );
      if (!branches.contains(upstreamBranch)) branches.add(upstreamBranch);
    }
    for (final branches in branchesByRemote.values) {
      branches.sort();
    }
    final selectedRemote = remoteNames.contains(preferredRemote)
        ? preferredRemote!
        : upstreamRemote ??
              (remoteNames.contains('origin') ? 'origin' : remoteNames.first);
    String? initialRemoteUrl;
    try {
      initialRemoteUrl = await controller.readRemoteUrl(selectedRemote);
    } on Object {
      // The dialog retains its own recoverable URL-loading path.
    }
    if (!mounted) return;
    final options = await showDialog<GitPullOptions>(
      context: context,
      builder: (BuildContext context) => PullDialog(
        remoteNames: remoteNames.toList()..sort(),
        branchesByRemote: branchesByRemote,
        selectedRemote: selectedRemote,
        upstreamRemote: upstreamRemote,
        upstreamBranch: upstreamBranch,
        localBranch: localBranch,
        remoteUrl: initialRemoteUrl,
        onRefresh: (remoteName) async {
          final fetched = await controller.fetchRemote(remoteName);
          if (!fetched) {
            throw const GitException('Unable to refresh the selected remote.');
          }
          final latest = ref.read(repositorySessionProvider);
          final refreshed = <String, List<String>>{};
          for (final remoteBranch in latest.remoteBranches) {
            if (remoteBranch.isSymbolic) continue;
            final slash = remoteBranch.name.indexOf('/');
            if (slash <= 0) continue;
            refreshed
                .putIfAbsent(remoteBranch.name.substring(0, slash), () => [])
                .add(remoteBranch.name.substring(slash + 1));
          }
          return PullRefreshResult(
            branchesByRemote: refreshed,
            remoteUrl: await controller.readRemoteUrl(remoteName),
          );
        },
        onRemoteChanged: (remoteName) => ref
            .read(repositorySessionProvider.notifier)
            .readRemoteUrl(remoteName),
      ),
    );
    if (options == null || !mounted) return;
    final pulled = await ref
        .read(repositorySessionProvider.notifier)
        .pullWithOptions(options);
    if (!mounted) return;
    session = ref.read(repositorySessionProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(switch ((
          pulled,
          session.operationState,
          session.status?.conflictedEntries.isNotEmpty ?? false,
        )) {
          (true, GitRepositoryOperationState.merge, _) =>
            '已拉取更新并合并，但尚未提交；请检查后从“动作”菜单继续或中止合并。',
          (true, _, _) => '已拉取更新。',
          (false, _, true) => '拉取遇到冲突；请解决并暂存后继续，或中止操作。',
          (false, _, false) => '未拉取，请查看仓库状态和错误信息。',
        }),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Routes the native Continue command to the currently active Git recovery
  /// workflow after re-reading this workspace's operation marker.
  ///
  /// 中文：重新读取当前工作区操作标记后，将原生“继续”命令路由到对应恢复流程。
  Future<void> _continueActiveRepositoryOperation() async {
    final controller = ref.read(repositorySessionProvider.notifier);
    await controller.refresh();
    if (!mounted) return;
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (session.phase != RepositorySessionPhase.ready ||
        !availability.canContinueOperation) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            session.status?.conflictedEntries.isNotEmpty == true
                ? '仍有未解决的冲突，全部解决并暂存后才能继续。'
                : '当前没有可继续的 Git 操作。',
          ),
        ),
      );
      return;
    }
    switch (session.operationState) {
      case GitRepositoryOperationState.merge:
        await _continueMerge();
      case GitRepositoryOperationState.rebase:
        await _continueRebase();
      case GitRepositoryOperationState.cherryPick:
      case GitRepositoryOperationState.revert:
        await _continueSequencer();
      case GitRepositoryOperationState.none:
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('当前没有可继续的 Git 操作。')));
    }
  }

  /// Routes the native Abort command to the confirmation appropriate for the
  /// currently active Git recovery workflow.
  ///
  /// 中文：将原生“中止”命令路由到当前 Git 恢复流程对应的影响确认。
  Future<void> _confirmAbortActiveRepositoryOperation() async {
    final controller = ref.read(repositorySessionProvider.notifier);
    await controller.refresh();
    if (!mounted) return;
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (session.phase != RepositorySessionPhase.ready ||
        !availability.canAbortOperation) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可中止的 Git 操作。')));
      return;
    }
    switch (session.operationState) {
      case GitRepositoryOperationState.merge:
        await _confirmAbortMerge();
      case GitRepositoryOperationState.rebase:
        await _confirmAbortRebase();
      case GitRepositoryOperationState.cherryPick:
      case GitRepositoryOperationState.revert:
        await _confirmAbortSequencer();
      case GitRepositoryOperationState.none:
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('当前没有可中止的 Git 操作。')));
    }
  }

  /// Re-reads Git state, resolves the current single conflict selection, and
  /// applies one native conflict-menu action only when it remains valid.
  ///
  /// 中文：重新读取 Git 状态并解析当前单个冲突选择，仅在选择仍有效时执行原生冲突菜单动作。
  Future<void> _resolveSelectedConflictFromNativeMenu(
    RepositoryConflictAction action,
  ) async {
    final controller = ref.read(repositorySessionProvider.notifier);
    await controller.refresh();
    if (!mounted) return;
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final selected = _nativeSelectedChanges(overview);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: selected,
    );
    final canPerform = switch (action) {
      RepositoryConflictAction.useOurs => availability.canUseConflictStage2,
      RepositoryConflictAction.useTheirs => availability.canUseConflictStage3,
      RepositoryConflictAction.markResolved =>
        availability.canMarkConflictResolved,
      _ => false,
    };
    if (session.phase != RepositorySessionPhase.ready ||
        !canPerform ||
        selected.length != 1) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择一个仍处于未解决状态的冲突文件。')));
      return;
    }
    await _resolveConflictWithConfirmation(selected.single, action);
  }

  /// Resolves one conflicted file directly through Git and reports the result.
  /// Actions that overwrite the work-tree file ask for confirmation first.
  ///
  /// 中文：直接通过 Git 处理一个冲突文件并提示结果；会覆盖工作区文件的操作先请用户
  /// 确认。
  Future<void> _resolveConflictWithConfirmation(
    RepositoryChangeViewData change,
    RepositoryConflictAction action,
  ) async {
    final session = ref.read(repositorySessionProvider);
    final labels = conflictVersionLabels(
      session.operationState,
      currentBranch: session.status?.branch.head ?? '当前分支',
    );
    final (String, String)? confirmation = switch (action) {
      RepositoryConflictAction.useOurs => (
        '使用${labels.$1}',
        '将用${labels.$1}覆盖 ${change.path} 并标记为已解决；如果该版本删除了此文件，文件会被删除。',
      ),
      RepositoryConflictAction.useTheirs => (
        '使用${labels.$2}',
        '将用${labels.$2}覆盖 ${change.path} 并标记为已解决；如果该版本删除了此文件，文件会被删除。',
      ),
      RepositoryConflictAction.restartMerge => (
        '重新合并',
        '将重新生成 ${change.path} 带冲突标记的合并内容。',
      ),
      _ => null,
    };
    if (confirmation != null) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(confirmation.$1),
          content: SingleChildScrollView(
            child: Text('${confirmation.$2}\n\n你在该文件中已做的手工合并会永久丢失，无法恢复。'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('confirm-conflict-overwrite'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('覆盖文件'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    final resolved = await ref
        .read(repositorySessionProvider.notifier)
        .resolveConflict(change, action);
    if (!mounted) return;
    final success = switch (action) {
      RepositoryConflictAction.useOurs => '已使用${labels.$1}解决 ${change.path}。',
      RepositoryConflictAction.useTheirs => '已使用${labels.$2}解决 ${change.path}。',
      RepositoryConflictAction.markResolved => '已将 ${change.path} 标记为已解决。',
      RepositoryConflictAction.restartMerge => '已重新生成 ${change.path} 的合并内容。',
      RepositoryConflictAction.markUnresolved => '已将 ${change.path} 标记为未解决。',
      _ => '已解决 ${change.path}。',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(resolved ? success : '冲突状态已变化或操作失败，请查看仓库状态。')),
      );
  }

  /// Continues a paused merge and reports Git's refreshed result.
  /// 中文：继续暂停的合并，并显示 Git 刷新后的结果。
  Future<void> _continueMerge() async {
    final continued = await ref
        .read(repositorySessionProvider.notifier)
        .continueMerge();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(continued ? '已继续合并。' : '合并尚未完成，请处理冲突后重试。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Explains merge-abort recovery before asking Git to restore prior state.
  /// 中文：在请求 Git 恢复合并前状态之前，说明中止合并的影响。
  Future<void> _confirmAbortMerge() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('中止合并'),
        content: const Text('Git 将尝试恢复到合并开始前的索引和工作区状态。若合并开始后又修改了文件，恢复可能失败。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('中止合并'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final aborted = await ref
        .read(repositorySessionProvider.notifier)
        .abortMerge();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(aborted ? '已中止合并。' : '中止合并失败，请查看仓库错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：Git 当前是否仍停在变基过程中。
  /// English: Whether Git is still paused inside a rebase.
  bool get _isRebasePaused =>
      ref.read(repositorySessionProvider).operationState ==
      GitRepositoryOperationState.rebase;

  /// Continues the paused rebase and reports Git's refreshed result.
  /// 中文：继续暂停的变基，并显示 Git 刷新后的结果。
  Future<void> _continueRebase() async {
    final continued = await ref
        .read(repositorySessionProvider.notifier)
        .continueRebase();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !continued
              ? '变基尚未完成，请处理冲突后重试。'
              : _isRebasePaused
              ? rebasePausedMessage
              : '已继续变基。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _confirmAbortRebase() async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('中止变基'),
        content: const Text(
          '将放弃当前变基过程并恢复变基前的分支状态。\n\n'
          '变基期间对已跟踪文件的未提交修改（包括已解决的冲突）会丢失且无法恢复；未跟踪文件会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('中止变基'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await _abortRebase();
  }

  Future<void> _abortRebase() async {
    final aborted = await ref
        .read(repositorySessionProvider.notifier)
        .abortRebase();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(aborted ? '已中止变基。' : '中止变基失败，请查看仓库错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：继续当前暂停的遴选或回滚，并保留 Git 的冲突恢复语义。
  /// English: Continues the current paused cherry-pick or revert while
  /// preserving Git's conflict recovery semantics.
  Future<void> _continueSequencer() async {
    final operationState = ref.read(repositorySessionProvider).operationState;
    final isCherryPick =
        operationState == GitRepositoryOperationState.cherryPick;
    if (!isCherryPick && operationState != GitRepositoryOperationState.revert) {
      return;
    }
    if (ref.read(repositorySessionProvider).isPausedCommitEmpty) {
      await _confirmSkipSequencer(isCherryPick ? '遴选' : '回滚');
      return;
    }
    final completed = isCherryPick
        ? await ref
              .read(repositorySessionProvider.notifier)
              .continueCherryPick()
        : await ref.read(repositorySessionProvider.notifier).continueRevert();
    if (!mounted) return;
    final operationName = isCherryPick ? '遴选' : '回滚';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed ? '已继续$operationName。' : '$operationName尚未完成，请处理冲突后重试。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：当前提交没有可提交内容时，说明原因并由用户决定是否跳过。
  ///
  /// English: Explains that the paused commit has nothing to commit and lets
  /// the user decide whether to skip it.
  Future<void> _confirmSkipSequencer(String operationName) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('继续$operationName'),
        content: const Text(emptyPausedCommitMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('跳过此提交'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    await _skipSequencer();
  }

  /// 中文：跳过暂停的空提交；执行前重新读取 Git 状态，出现已暂存改动或冲突时不再跳过。
  ///
  /// English: Skips the paused empty commit after re-reading Git state, and
  /// refuses when staged changes or conflicts have appeared.
  Future<void> _skipSequencer() async {
    final controller = ref.read(repositorySessionProvider.notifier);
    await controller.refresh();
    if (!mounted) return;
    final session = ref.read(repositorySessionProvider);
    final skipped =
        session.isPausedCommitEmpty &&
        (session.operationState == GitRepositoryOperationState.cherryPick
            ? await controller.skipCherryPick()
            : await controller.skipRevert());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(skipped ? '已跳过此提交。' : '未跳过此提交，请查看仓库状态。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：在中止当前暂停的遴选或回滚前说明恢复范围。
  /// English: Confirms aborting a paused cherry-pick or revert before Git
  /// restores the branch to its pre-operation state.
  Future<void> _confirmAbortSequencer() async {
    final operationState = ref.read(repositorySessionProvider).operationState;
    final isCherryPick =
        operationState == GitRepositoryOperationState.cherryPick;
    if (!isCherryPick && operationState != GitRepositoryOperationState.revert) {
      return;
    }
    final operationName = isCherryPick ? '遴选' : '回滚';
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('中止$operationName'),
        content: Text(
          '将放弃当前$operationName过程并恢复操作前的分支状态。\n\n'
          '已解决的冲突和已暂存的改动会丢失且无法恢复；未跟踪文件会保留。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('中止$operationName'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final aborted = isCherryPick
        ? await ref.read(repositorySessionProvider.notifier).abortCherryPick()
        : await ref.read(repositorySessionProvider.notifier).abortRevert();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          aborted ? '已中止$operationName。' : '中止$operationName失败，请查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：显示多分支推送面板，并按用户选择执行非强制推送。[branchName] 指定时预选
  /// 该本地分支并优先使用它的上游远端，否则预选当前分支。
  ///
  /// English: Shows the multi-branch push panel and performs the selected
  /// non-force push operation. A [branchName] preselects that local branch and
  /// prefers its upstream remote; otherwise the current branch is preselected.
  Future<void> _confirmPush({
    String? preferredRemote,
    String? branchName,
  }) async {
    final repositoryId = ref.read(repositorySessionProvider).repository?.id;
    if (repositoryId == null) return;
    final controller = ref.read(repositorySessionProvider.notifier);
    final remoteNames = await controller.readRemoteNames();
    if (!mounted ||
        ref.read(repositorySessionProvider).repository?.id != repositoryId) {
      return;
    }
    if (remoteNames.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前仓库没有可推送的远端。')));
      return;
    }
    final session = ref.read(repositorySessionProvider);
    final upstream = branchName == null
        ? session.status?.branch.upstream
        : session.localBranches
              .where((branch) => branch.name == branchName)
              .firstOrNull
              ?.upstream;
    final upstreamRemote = pushTrackingRemote(upstream, remoteNames);
    final selectedRemote = remoteNames.contains(preferredRemote)
        ? preferredRemote!
        : remoteNames.contains(upstreamRemote)
        ? upstreamRemote!
        : remoteNames.contains('origin')
        ? 'origin'
        : remoteNames.first;
    final remoteBranchesByRemote = <String, List<String>>{};
    for (final remoteBranch in session.remoteBranches) {
      if (remoteBranch.isSymbolic) continue;
      final remote = pushTrackingRemote(remoteBranch.name, remoteNames);
      if (remote == null) continue;
      remoteBranchesByRemote
          .putIfAbsent(remote, () => [])
          .add(remoteBranch.name.substring(remote.length + 1));
    }
    for (final branches in remoteBranchesByRemote.values) {
      branches.sort();
    }
    final initialRemoteUrl = await controller.readRemoteUrl(selectedRemote);
    if (!mounted ||
        ref.read(repositorySessionProvider).repository?.id != repositoryId) {
      return;
    }
    final latest = ref.read(repositorySessionProvider);
    final options = await showDialog<GitPushOptions>(
      context: context,
      builder: (BuildContext context) => RepositoryPushDialog(
        localBranches: latest.localBranches,
        head: latest.status?.branch,
        initialBranch: branchName,
        remoteNames: remoteNames,
        remoteBranchesByRemote: remoteBranchesByRemote,
        selectedRemote: selectedRemote,
        initialRemoteUrl: initialRemoteUrl,
        onRemoteChanged: controller.readRemoteUrl,
      ),
    );
    if (options == null ||
        !mounted ||
        ref.read(repositorySessionProvider).repository?.id != repositoryId) {
      return;
    }
    final pushed = await controller.pushWithOptions(options);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(pushed ? '已推送所选引用。' : '推送未完成，请查看仓库状态和错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：让用户确认远端目标后，只推送所选提交及其祖先。
  ///
  /// English: Confirms the remote destination, then pushes only the selected
  /// commit and its ancestors.
  Future<void> _confirmPushRevision(CommitViewData commit) async {
    final controller = ref.read(repositorySessionProvider.notifier);
    final session = ref.read(repositorySessionProvider);
    final repositoryId = session.repository?.id;
    final remoteNames = session.remoteNames;
    if (repositoryId == null) return;
    if (remoteNames.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前仓库没有可推送的远端。')));
      return;
    }
    final branch = session.status?.branch;
    final options = await showDialog<GitPushRevisionOptions>(
      context: context,
      builder: (context) => PushRevisionDialog(
        objectId: commit.oid,
        shortObjectId: commit.shortOid,
        subject: commit.subject,
        remoteNames: remoteNames,
        upstream: branch?.upstream,
        localBranch: branch?.isDetached ?? true ? null : branch?.head,
      ),
    );
    if (options == null ||
        !mounted ||
        ref.read(repositorySessionProvider).repository?.id != repositoryId) {
      return;
    }
    final pushed = await controller.pushRevision(options);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          pushed
              ? '已将 ${commit.shortOid} 推送到 '
                    '${options.remoteName}/${options.remoteBranch}。'
              : '推送未完成，请查看仓库状态和错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Opens the standard, all-tracked, or selected-path commit workflow and
  /// delegates the confirmed scope to the repository application layer.
  ///
  /// 中文：打开普通、全部已跟踪或所选路径提交流程，并将确认范围交给仓库应用层。
  Future<void> _showCommitDialog({
    _CommitScope scope = _CommitScope.stagedIndex,
    List<RepositoryChangeViewData> selectedChanges = const [],
  }) async {
    final result = await showDialog<_CommitDialogResult>(
      context: context,
      builder: (BuildContext context) =>
          _CommitDialog(scope: scope, selectedChanges: selectedChanges),
    );
    if (result == null || !mounted) {
      return;
    }

    final controller = ref.read(repositorySessionProvider.notifier);
    final created = switch (scope) {
      _CommitScope.stagedIndex => await controller.createCommit(
        result.message,
        amend: result.amend,
      ),
      _CommitScope.allTracked => await controller.createCommitFromAllTracked(
        result.message,
      ),
      _CommitScope.selectedPaths => await controller.createCommitFromSelection(
        result.message,
        selectedChanges,
      ),
    };
    if (!mounted) {
      return;
    }
    if (created && result.pushAfterCommit) {
      final pushed = await ref
          .read(repositorySessionProvider.notifier)
          .pushUpstream();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(pushed ? '已创建提交并推送到上游。' : '已创建提交，但推送未完成，请查看仓库状态。'),
          duration: const Duration(seconds: 3),
        ),
      );
      return;
    }
    final failureMessage = switch (scope) {
      _CommitScope.selectedPaths => '提交选中项未完成；Git 状态已刷新，所选新文件可能保留为待添加状态。',
      _CommitScope.allTracked => '提交所有未完成；Git 状态已刷新，请查看仓库错误信息。',
      _CommitScope.stagedIndex => '提交未完成，请查看仓库错误信息。',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(created ? '已创建提交。' : failureMessage),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Opens the stash management panel and reloads its Git-backed list after
  /// each operation so reflog indexes never become stale in the UI.
  ///
  /// 中文：打开贮藏管理面板；每次操作后都重新读取 Git 列表，避免 reflog 索引
  /// 变化导致界面误操作其他贮藏。
  Future<void> _showStashManager() async {
    final controller = ref.read(repositorySessionProvider.notifier);
    while (mounted) {
      late final List<GitStashEntry> stashes;
      try {
        stashes = await controller.readStashes();
      } on Object {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法读取贮藏列表，请查看仓库错误信息。')));
        return;
      }
      if (!mounted) return;
      final result = await showDialog<_StashManagerResult>(
        context: context,
        builder: (BuildContext context) =>
            _StashManagerDialog(stashes: stashes),
      );
      if (result == null || !mounted) return;
      if (result.kind == _StashManagerAction.create) {
        await _showCreateStashDialog();
        continue;
      }

      final entry = result.entry!;
      final approved = await _confirmStashAction(result.kind, entry);
      if (approved != true || !mounted) continue;
      final succeeded = switch (result.kind) {
        _StashManagerAction.apply => await controller.applyStash(entry),
        _StashManagerAction.pop => await controller.popStash(entry),
        _StashManagerAction.drop => await controller.dropStash(entry),
        _StashManagerAction.create => false,
      };
      if (!mounted) return;
      final label = switch (result.kind) {
        _StashManagerAction.apply => '恢复贮藏',
        _StashManagerAction.pop => '恢复并弹出贮藏',
        _StashManagerAction.drop => '删除贮藏',
        _StashManagerAction.create => '创建贮藏',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(succeeded ? '已$label。' : '$label未完成，请查看仓库状态。')),
      );
    }
  }

  /// 中文：显示创建贮藏对话框，并在 Git 操作后展示可恢复的结果提示。
  /// English: Shows the create-stash dialog and reports the Git-backed result.
  Future<void> _showCreateStashDialog() async {
    final options = await showDialog<_CreateStashOptions>(
      context: context,
      builder: (BuildContext context) => const _CreateStashDialog(),
    );
    if (options == null || !mounted) return;
    final created = await ref
        .read(repositorySessionProvider.notifier)
        .createStash(options.message, keepIndex: options.keepIndex);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(created ? '已创建贮藏。' : '未创建贮藏，请确认有可保存的改动且不存在冲突。')),
    );
  }

  /// 中文：在执行会改变工作区或删除数据的贮藏操作前显示影响说明并请求确认。
  /// English: Explains a work-tree-changing or destructive stash action and
  /// requests confirmation before it is run.
  Future<bool?> _confirmStashAction(
    _StashManagerAction action,
    GitStashEntry entry,
  ) {
    final title = switch (action) {
      _StashManagerAction.apply => '恢复贮藏',
      _StashManagerAction.pop => '恢复并弹出贮藏',
      _StashManagerAction.drop => '删除贮藏',
      _StashManagerAction.create => '创建贮藏',
    };
    final content = switch (action) {
      _StashManagerAction.apply =>
        '将 ${entry.reference} 的改动写回当前工作区，并尝试恢复原有暂存区。该贮藏会保留。\n\n'
            '仅在工作区干净时执行；若发生冲突，Git 会保留贮藏和冲突文件。',
      _StashManagerAction.pop =>
        '将 ${entry.reference} 的改动写回当前工作区，并尝试恢复原有暂存区。\n\n'
            'Git 仅在恢复成功后删除该贮藏；若发生冲突，贮藏会保留。',
      _StashManagerAction.drop =>
        '将永久删除 ${entry.reference}。删除后无法从本应用恢复其中的改动。\n\n'
            '确定要删除“${entry.message}”吗？',
      _StashManagerAction.create => '',
    };
    final label = action == _StashManagerAction.drop ? '删除' : '继续';
    return showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: action == _StashManagerAction.drop
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            child: Text(label),
          ),
        ],
      ),
    );
  }

  /// 中文：显示带动画的分支管理面板，并执行新建、检出或安全删除操作。
  ///
  /// English: Shows the animated branch manager and executes the requested
  /// create, checkout, or safe-delete operation through the session layer.
  Future<void> _showBranchManagerDialog({String? initialCommitId}) async {
    final session = ref.read(repositorySessionProvider);
    final result = await showGeneralDialog<BranchManagerResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '分支管理',
      barrierColor: Colors.black.withValues(alpha: .24),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) =>
          BranchManagerDialog(
            session: session,
            initialCommitId: initialCommitId,
          ),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, .08),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
    if (result == null || !mounted) return;

    final controller = ref.read(repositorySessionProvider.notifier);
    bool completed;
    String message;
    if (result.action == BranchManagerAction.create) {
      final branchName = result.branchName!;
      completed = result.sourceCommitId == null
          ? await controller.createLocalBranch(branchName)
          : await controller.createLocalBranchFromCommit(
              branchName,
              result.sourceCommitId!,
            );
      if (completed && result.checkout) {
        completed = await controller.switchToLocalBranch(branchName);
      }
      message = completed
          ? result.checkout
                ? '已创建并切换到分支 $branchName。'
                : '已创建本地分支 $branchName。'
          : '分支未创建，请查看仓库状态和错误信息。';
    } else {
      final approved = await _confirmBranchDeletion(result);
      if (!approved || !mounted) return;
      completed = await controller.deleteBranches(
        localBranchNames: result.localBranchNames,
        remoteBranchNames: result.remoteBranchNames,
        forceLocal: result.forceLocalDelete,
      );
      message = completed ? '已删除所选分支。' : '分支未完全删除；请查看仓库状态和错误信息。';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  /// 中文：确认分支删除的范围、远端影响和本地强制删除风险。
  ///
  /// English: Confirms deletion scope, remote impact, and local force-delete
  /// risk before any destructive Git command is started.
  Future<bool> _confirmBranchDeletion(BranchManagerResult result) async {
    final local = result.localBranchNames;
    final remote = result.remoteBranchNames;
    final details = <String>[
      if (local.isNotEmpty) '本地：${local.join('、')}',
      if (remote.isNotEmpty) '远端：${remote.join('、')}',
      if (result.forceLocalDelete && local.isNotEmpty)
        '将忽略合并状态强制删除所选本地分支；其中未合并提交可能无法通过分支引用找回。',
      if (remote.isNotEmpty) '远端分支删除会推送到对应远端，受远端权限与保护规则限制。',
    ].join('\n\n');
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认删除分支'),
            content: Text(details),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(GitDesktopIcons.delete),
                label: const Text('删除分支'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// 中文：显示分支命名对话框，并以指定本地分支的提交创建新分支而不切换工作区。
  ///
  /// English: Shows the branch naming dialog and creates a branch at the
  /// selected local branch without switching the work tree.
  Future<void> _showCreateBranchFromReferenceDialog(String sourceName) async {
    final name = await showDialog<String>(
      context: context,
      builder: (BuildContext context) =>
          _CreateBranchDialog(sourceBranch: sourceName),
    );
    if (name == null || !mounted) return;

    final created = await ref
        .read(repositorySessionProvider.notifier)
        .createLocalBranchFromLocalBranch(name, sourceName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          created ? '已从 $sourceName 创建本地分支 $name。' : '分支未创建，请查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：请求新名称并安全重命名指定本地分支。
  ///
  /// English: Requests a new name and safely renames the specified local
  /// branch.
  Future<void> _showRenameLocalBranchDialog(String oldName) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => RenameBranchDialog(oldName: oldName),
    );
    if (newName == null || !mounted) return;

    final renamed = await ref
        .read(repositorySessionProvider.notifier)
        .renameLocalBranch(oldName, newName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          renamed ? '已将分支 $oldName 重命名为 $newName。' : '分支未重命名，请查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：确认删除一个非当前本地分支，并允许用户明确选择强制删除或同步删除其上游远端分支。
  ///
  /// English: Confirms deletion of a non-current local branch and lets the user
  /// explicitly opt into force deletion or deletion of its upstream remote ref.
  Future<void> _confirmDeleteLocalBranch(String branchName) async {
    final session = ref.read(repositorySessionProvider);
    final upstream = session.localBranches
        .where((branch) => branch.name == branchName)
        .map((branch) => branch.upstream)
        .firstOrNull;
    final remoteBranchName =
        upstream != null &&
            session.remoteBranches.any((branch) => branch.name == upstream)
        ? upstream
        : null;
    final result = await showDialog<DeleteLocalBranchDialogResult>(
      context: context,
      builder: (BuildContext context) => DeleteLocalBranchDialog(
        branchName: branchName,
        remoteBranchName: remoteBranchName,
      ),
    );
    if (result == null || !mounted) return;

    final deleted = await ref
        .read(repositorySessionProvider.notifier)
        .deleteBranches(
          localBranchNames: [branchName],
          remoteBranchNames: result.deleteRemote && remoteBranchName != null
              ? [remoteBranchName]
              : const [],
          forceLocal: result.force,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(deleted ? '已删除分支 $branchName。' : '分支未完全删除；请查看仓库状态和错误信息。'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：列出除当前分支外的本地分支，供用户选择合并到当前分支的来源。
  ///
  /// English: Lists local branches other than the current one so the user can
  /// choose a source to merge into the current branch.
  Future<void> _showMergeBranchDialog() async {
    final session = ref.read(repositorySessionProvider);
    final currentBranch = session.status?.branch.head;
    if (currentBranch == null) return;
    final sourceBranches = session.localBranches
        .map((branch) => branch.name)
        .where((name) => name != currentBranch)
        .toList(growable: false);
    if (sourceBranches.isEmpty) return;

    final sourceName = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('合并到 $currentBranch'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 360),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: sourceBranches.length,
            itemBuilder: (BuildContext context, int index) {
              final source = sourceBranches[index];
              return ListTile(
                leading: const Icon(GitDesktopIcons.branch),
                title: Text(source),
                subtitle: Text('合并 $source 到 $currentBranch'),
                onTap: () => Navigator.of(context).pop(source),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (sourceName == null || !mounted) return;
    await _confirmMergeBranch(currentBranch, sourceName);
  }

  /// 中文：确认后将右键选中的历史提交合并到当前分支。
  ///
  /// English: Confirms merging the right-clicked historical commit into the
  /// currently checked-out branch.
  Future<void> _confirmMergeCommit(CommitViewData commit) async {
    final currentBranch = ref
        .read(repositorySessionProvider)
        .status
        ?.branch
        .head;
    if (currentBranch == null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认合并提交'),
        content: Text(
          '将提交 ${commit.shortOid} 合并到 $currentBranch。Git 会保留冲突状态，'
          '不会自动继续或中止合并。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.merge),
            label: const Text('合并'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final merged = await ref
        .read(repositorySessionProvider.notifier)
        .mergeCommit(commit.oid);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          merged
              ? '已将提交 ${commit.shortOid} 合并到 $currentBranch。'
              : '合并未完成；如存在冲突，请处理并暂存后从“动作”菜单继续或中止合并。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：确认后把当前分支变基到右键选中的提交；变基会改写提交历史。
  /// English: Confirms rebasing the current branch onto the selected commit;
  /// rebasing rewrites local commit history.
  Future<void> _confirmRebaseOntoCommit(CommitViewData commit) async {
    final session = ref.read(repositorySessionProvider);
    final currentBranch = session.status?.branch.head;
    if (currentBranch == null) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('变基'),
        content: Text(
          '将 $currentBranch 变基到提交 ${commit.shortOid}。\n\n'
          '这会重写当前分支上该提交之后的本地历史，其中的合并提交会被展开为线性历史。仅在工作区干净、且没有正在进行的 Git 操作时执行；'
          '如果这些提交已经推送给他人，请先确认协作影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.rebase),
            label: const Text('开始变基'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final controller = ref.read(repositorySessionProvider.notifier);
    final completed = await controller.rebaseOntoCommit(commit.oid);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(completed ? '已完成变基。' : '变基未完成；请确认工作区干净并查看仓库状态。'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：读取可编辑的 todo 列表，并在确认后按用户选择执行交互式变基。
  /// English: Reads an editable todo list and runs interactive rebase after
  /// the user confirms the chosen order and actions.
  Future<void> _showInteractiveRebaseDialog(CommitViewData commit) async {
    final controller = ref.read(repositorySessionProvider.notifier);
    final session = ref.read(repositorySessionProvider);
    final branchName = session.status?.branch.head;
    if (branchName == null) return;
    List<GitInteractiveRebaseInstruction> todo;
    try {
      todo = await controller.readInteractiveRebaseTodo(commit.oid);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法读取交互式变基列表，请刷新仓库后重试。')));
      return;
    }
    if (!mounted) return;
    if (todo.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前分支没有可在此提交之后重放的提交。')));
      return;
    }
    final instructions =
        await showDialog<List<GitInteractiveRebaseInstruction>>(
          context: context,
          barrierDismissible: false,
          builder: (context) => InteractiveRebaseDialog(
            branchName: branchName,
            upstreamCommit: commit,
            initialInstructions: todo,
          ),
        );
    if (instructions == null || !mounted) return;
    final completed = await controller.interactiveRebaseOntoCommit(
      commit.oid,
      instructions: instructions,
      expectedBranch: branchName,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !completed
              ? '交互式变基未完成，请查看仓库状态。'
              : _isRebasePaused
              ? rebasePausedMessage
              : '已完成交互式变基。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Lets the user choose one loaded commit before opening the shared reset
  /// mode and impact confirmation flow.
  ///
  /// 中文：让用户先选择一个已加载提交，再进入共用的重置模式与影响确认流程。
  Future<void> _showRepositoryResetDialog() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final repository = overview.repository;
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (!availability.canResetRepository || repository == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前仓库没有可安全重置的提交。')));
      return;
    }
    final targetId = await showDialog<String>(
      context: context,
      builder: (context) =>
          _CommitBasePicker(commits: session.commits, title: '选择重置目标'),
    );
    if (targetId == null || !mounted) return;
    GitCommit? targetCommit;
    for (final commit in session.commits) {
      if (commit.objectId == targetId) {
        targetCommit = commit;
        break;
      }
    }
    if (targetCommit == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('目标提交已不在当前历史中，请刷新后重试。')));
      return;
    }
    await _confirmResetCurrentBranch(
      CommitViewData(
        oid: targetCommit.objectId,
        shortOid: targetCommit.objectId.substring(
          0,
          math.min(8, targetCommit.objectId.length),
        ),
        subject: targetCommit.subject,
        author: targetCommit.author.name,
        relativeDate: '',
        parents: targetCommit.parentIds,
      ),
    );
  }

  /// 中文：让用户选择重置模式，并在 hard 重置前明确说明可能丢失的改动。
  /// English: Lets the user choose a reset mode and explains data loss before
  /// a hard reset can be confirmed.
  Future<void> _confirmResetCurrentBranch(CommitViewData commit) async {
    final session = ref.read(repositorySessionProvider);
    final currentBranch = session.status?.branch.head;
    if (currentBranch == null) return;
    final discardedTrackedPaths = _trackedResetDiscardPaths(session);
    final result = await showDialog<GitResetMode>(
      context: context,
      builder: (context) => _ResetCommitDialog(
        branchName: currentBranch,
        commit: commit,
        discardedTrackedPaths: discardedTrackedPaths,
      ),
    );
    if (result == null || !mounted) return;
    final controller = ref.read(repositorySessionProvider.notifier);
    await controller.refresh();
    if (!mounted) return;
    final refreshedSession = ref.read(repositorySessionProvider);
    final refreshedOverview = mapRepositoryOverview(refreshedSession);
    final refreshedAvailability = nativeWorkspaceMenuAvailability(
      refreshedSession,
      refreshedOverview,
      selectedChanges: _nativeSelectedChanges(refreshedOverview),
    );
    final targetStillLoaded = refreshedSession.commits.any(
      (candidate) => candidate.objectId == commit.oid,
    );
    if (!refreshedAvailability.canResetRepository ||
        refreshedSession.status?.branch.head != currentBranch ||
        !targetStillLoaded) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('仓库状态或目标提交已变化，请重新打开重置流程。')));
      return;
    }
    final refreshedDiscardedPaths = _trackedResetDiscardPaths(refreshedSession);
    final discardedPathSet = discardedTrackedPaths.toSet();
    if (result == GitResetMode.hard &&
        (discardedPathSet.length != refreshedDiscardedPaths.length ||
            !discardedPathSet.containsAll(refreshedDiscardedPaths))) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('将丢弃的文件已变化，请重新检查列表并确认。')));
      return;
    }
    final completed = await controller.resetCurrentBranchToCommit(
      commit.oid,
      mode: result,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed
              ? '已将 $currentBranch 重置到 ${commit.shortOid}。'
              : '重置未完成，请查看仓库状态和错误信息。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// Returns the unique tracked paths a hard reset would discard.
  ///
  /// 中文：返回 hard reset 会丢弃未提交改动的去重已跟踪路径列表。
  List<String> _trackedResetDiscardPaths(RepositorySessionState session) =>
      (<String>{
        for (final change
            in mapRepositoryOverview(session).repository?.changes ??
                const <RepositoryChangeViewData>[])
          if (change.kind != RepositoryChangeKind.untracked) change.path,
      }.toList()..sort());

  /// 中文：确认后创建所选提交的反向提交，不移动已有分支历史。
  /// English: Confirms creation of an inverse commit without moving existing
  /// branch history.
  Future<void> _confirmRevertCommit(CommitViewData commit) async {
    int? mainlineParent;
    if (commit.parents.length > 1) {
      mainlineParent = await _selectMainlineParent(commit, operation: '回滚');
      if (mainlineParent == null || !mounted) return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('提交回滚'),
        content: Text(
          '将创建一个新提交来撤销 ${commit.shortOid} 的改动。不会删除原提交；'
          '若出现冲突，Git 会保留冲突状态供你解决。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.revert),
            label: const Text('回滚提交'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .revertCommit(commit.oid, mainlineParent: mainlineParent);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed ? '已创建 ${commit.shortOid} 的回滚提交。' : '回滚未完成，请查看仓库状态。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：确认后把右键选中的提交遴选到当前分支；提交信息会标记来源。
  /// English: Confirms cherry-picking the selected commit onto the current
  /// branch and records the source in the resulting commit message.
  Future<void> _confirmCherryPickCommit(CommitViewData commit) async {
    final currentBranch = ref
        .read(repositorySessionProvider)
        .status
        ?.branch
        .head;
    if (currentBranch == null) return;
    int? mainlineParent;
    if (commit.parents.length > 1) {
      mainlineParent = await _selectMainlineParent(commit, operation: '遴选');
      if (mainlineParent == null || !mounted) return;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('遴选提交'),
        content: Text(
          '将提交 ${commit.shortOid} 应用到当前分支 $currentBranch。'
          '若出现冲突，Git 会保留冲突状态供你解决。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.cherryPick),
            label: const Text('遴选'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .cherryPickCommit(commit.oid, mainlineParent: mainlineParent);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed ? '已遴选提交 ${commit.shortOid}。' : '遴选未完成，请查看仓库状态。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：合并提交需要用户指定主线父提交，Git 据此决定要保留的一侧。
  /// English: Lets the user choose the mainline parent Git needs for a merge
  /// commit revert or cherry-pick.
  Future<int?> _selectMainlineParent(
    CommitViewData commit, {
    required String operation,
  }) => showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('$operation合并提交'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('提交 ${commit.shortOid} 有多个父提交。请选择要保留为主线的一侧：'),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: commit.parents.length,
                itemBuilder: (context, index) => ListTile(
                  title: Text('父提交 ${index + 1}'),
                  subtitle: Text(commit.parents[index]),
                  onTap: () => Navigator.of(context).pop(index + 1),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );

  /// 中文：要求用户选择补丁输出位置，然后通过应用层导出所选提交。
  /// English: Requests a user-selected patch destination, then exports the
  /// selected commit through the application layer.
  Future<void> _createPatchForCommit(CommitViewData commit) async {
    final location = await getSaveLocation(
      suggestedName:
          '${commit.shortOid}-${_safePatchFileStem(commit.subject)}.patch',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Git patch', extensions: ['patch']),
      ],
    );
    if (location == null || !mounted) return;
    final outputPath = location.path;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .createPatchForCommit(commit.oid, outputPath: outputPath);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(completed ? '已创建补丁：$outputPath' : _patchFailureMessage),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：返回会话记录的补丁失败原因，缺失时使用通用提示。
  /// English: Returns the recorded patch failure, or a generic fallback.
  String get _patchFailureMessage =>
      ref.read(repositorySessionProvider).message ?? '未能创建补丁，请查看仓库状态。';

  /// Requests a destination and exports the selected tracked work-tree rows
  /// relative to HEAD after the session revalidates their current Git state.
  /// 中文：选择目标位置后，将所选已跟踪工作区行相对 HEAD 导出；会话层会先
  /// 重新读取并验证当前 Git 状态。
  Future<void> _createPatchForWorkingTreeChanges(
    List<RepositoryChangeViewData> changes,
  ) async {
    if (changes.isEmpty) return;
    final location = await getSaveLocation(
      suggestedName: 'working-tree.patch',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Git patch', extensions: ['patch']),
      ],
    );
    if (location == null || !mounted) return;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .createPatchForWorkingTreeChanges(changes, outputPath: location.path);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed ? '已创建工作区补丁：${location.path}' : '未能创建工作区补丁；选择或文件状态可能已变化。',
        ),
      ),
    );
  }

  String _safePatchFileStem(String subject) {
    final normalized = subject
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    if (normalized.isEmpty) return 'commit';
    return normalized.length <= 48 ? normalized : normalized.substring(0, 48);
  }

  /// 中文：从 macOS“动作”菜单打开补丁创建窗口，选择已加载提交和输出位置。
  /// English: Opens the patch-export window from the native Action menu.
  Future<void> _showCreatePatchDialog() async {
    final session = ref.read(repositorySessionProvider);
    if (session.repository == null || session.historyCommits.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先打开包含提交历史的仓库。')));
      return;
    }
    final request = await showDialog<_PatchCreateRequest>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Consumer(
        builder: (context, dialogRef, _) {
          final dialogSession = dialogRef.watch(repositorySessionProvider);
          // The workspace search field only filters the main history view.
          // Patch export must retain every loaded commit, otherwise a search
          // can silently remove the selected commit from this dialog.
          final repository = mapRepositoryOverview(
            dialogSession.copyWith(searchQuery: ''),
          ).repository;
          if (repository == null || repository.commits.isEmpty) {
            return AlertDialog(
              content: const Text('当前仓库没有可导出的提交。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('关闭'),
                ),
              ],
            );
          }
          final controller = dialogRef.read(repositorySessionProvider.notifier);
          return _PatchCreateDialog(
            repository: repository,
            selectedCommitId: session.selectedCommitId,
            onCommitSelected: (commit) =>
                unawaited(controller.selectCommit(commit.oid)),
            onCommitFileSelected: (file) =>
                unawaited(controller.selectCommitFile(file)),
            onLoadMore: repository.hasMoreHistory
                ? () => unawaited(controller.loadMoreHistory())
                : null,
          );
        },
      ),
    );
    if (request == null || !mounted) return;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .createPatches(
          request.commitIds,
          outputPath: request.outputPath,
          createSeparateFiles: request.createSeparateFiles,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed ? '已创建补丁：${request.outputPath}' : _patchFailureMessage,
        ),
      ),
    );
  }

  /// 中文：处理 macOS“动作”菜单的应用补丁请求；先复核实时仓库写入 capability，
  /// 可写时才打开窗口并根据用户选项检查或应用补丁。
  ///
  /// English: Handles Apply Patch from the native Action menu, revalidating
  /// the live repository mutation capability before opening the dialog.
  Future<void> _showApplyPatchDialog() async {
    final session = ref.read(repositorySessionProvider);
    final repository = mapRepositoryOverview(session).repository;
    if (repository == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先打开一个仓库。')));
      return;
    }
    if (repository.blocksRepositoryMutations) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前仓库正在执行任务或等待冲突恢复，暂时无法应用补丁。')),
      );
      return;
    }
    final request = await showDialog<_PatchApplyRequest>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const _PatchApplyDialog(),
    );
    if (request == null || !mounted) return;
    final completed = await ref
        .read(repositorySessionProvider.notifier)
        .applyPatchFile(
          patchPath: request.patchPath,
          stripLevel: request.stripLevel,
          basePath: request.basePath,
          checkOnly: request.checkOnly,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          completed
              ? (request.checkOnly ? '补丁检查通过。' : '已应用补丁。')
              : '补丁未能应用，请查看仓库状态。',
        ),
      ),
    );
  }

  /// 中文：确认后将来源分支合并到当前分支，并提示成功或需要人工处理的冲突。
  ///
  /// English: Confirms merging a source branch into the current branch and
  /// reports success or a conflict that requires manual resolution.
  Future<void> _confirmMergeBranch(
    String currentBranch,
    String sourceName,
  ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('确认合并分支'),
        content: Text(
          '将 $sourceName 合并到 $currentBranch。Git 会创建显式合并提交；'
          '若发生冲突，不会自动继续或中止，需先处理冲突再刷新仓库。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.merge),
            label: const Text('合并'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final merged = await ref
        .read(repositorySessionProvider.notifier)
        .mergeLocalBranch(sourceName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          merged
              ? '已将 $sourceName 合并到 $currentBranch。'
              : '合并未完成；如存在冲突，请处理并暂存后从“动作”菜单继续或中止合并。',
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// 中文：处理当前事件。
  /// English: Handles the current event.
  /// 中文：双击提交时确认修改工作副本并进入分离 HEAD 状态。
  /// English: Confirms changing the working copy before checking out a commit.
  Future<void> _confirmCheckoutCommit(CommitViewData commit) async {
    final hasWorkingChanges =
        !(ref.read(repositorySessionProvider).status?.isClean ?? true);
    final workingChangesWarning = hasWorkingChanges
        ? '当前工作区有未提交改动。Git 只会在不会覆盖这些改动时完成检出。\n\n'
        : '';
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('确认修改工作副本'),
        content: Text(
          '你确定你想要检出 ${commit.oid}？\n\n'
          '这样做会使你的工作区变成一个“分离的 HEAD”。这意味着你不能在任何一个分支上。'
          '如果你在这之后想要提交，你很可能会丢失这些提交；要么创建一个新的分支。\n\n'
          '$workingChangesWarning这样可以吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final checkedOut = await ref
        .read(repositorySessionProvider.notifier)
        .checkoutCommit(commit.oid);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          checkedOut
              ? '已检出 ${commit.shortOid}（分离 HEAD）。'
              : '未检出提交，请确认工作区干净并查看仓库状态。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _handleReferenceActivated(RepositoryRefViewData reference) {
    switch (reference.kind) {
      case RepositoryRefKind.localBranch when !reference.isCurrent:
        _confirmSwitchBranch(reference.label);
      case RepositoryRefKind.remoteBranch:
        _confirmSwitchRemoteBranch(reference.label);
      default:
        return;
    }
  }

  /// 中文：将引用右键菜单的安全操作路由到既有确认流程或仓库控制器。
  ///
  /// English: Routes safe reference context-menu actions through existing
  /// confirmation flows or the repository controller.
  void _handleReferenceContextAction(
    RepositoryRefViewData reference,
    RepositoryRefContextAction action,
  ) {
    switch (action) {
      case RepositoryRefContextAction.fetchOrigin:
        final remoteName = _remoteNameForReference(reference);
        if (remoteName != null) {
          unawaited(_fetchRemote(remoteName));
        } else {
          _handleAction(RepositoryAction.fetch);
        }
      case RepositoryRefContextAction.pullCurrentBranch:
        unawaited(
          _confirmPull(
            preferredRemote: reference.kind == RepositoryRefKind.remote
                ? reference.label
                : null,
          ),
        );
      case RepositoryRefContextAction.pushCurrentBranch:
        unawaited(
          _confirmPush(
            preferredRemote: reference.kind == RepositoryRefKind.remote
                ? reference.label
                : null,
          ),
        );
      case RepositoryRefContextAction.pushBranch:
        if (reference.kind == RepositoryRefKind.localBranch) {
          unawaited(_confirmPush(branchName: reference.label));
        }
      case RepositoryRefContextAction.removeRemote:
        if (reference.kind == RepositoryRefKind.remote) {
          unawaited(_confirmRemoveRemote(reference.label));
        }
      case RepositoryRefContextAction.copyRemoteUrl:
        unawaited(_copyRemoteUrl(reference.label));
      case RepositoryRefContextAction.refresh:
        _handleAction(RepositoryAction.refresh);
      case RepositoryRefContextAction.checkout:
        _handleReferenceActivated(reference);
      case RepositoryRefContextAction.mergeIntoCurrent:
        if (reference.kind != RepositoryRefKind.localBranch ||
            reference.isCurrent) {
          return;
        }
        final currentBranch = ref
            .read(repositorySessionProvider)
            .status
            ?.branch
            .head;
        if (currentBranch != null) {
          unawaited(_confirmMergeBranch(currentBranch, reference.label));
        }
      case RepositoryRefContextAction.createBranchFromReference:
        if (reference.kind == RepositoryRefKind.localBranch) {
          unawaited(_showCreateBranchFromReferenceDialog(reference.label));
        }
      case RepositoryRefContextAction.renameLocalBranch:
        if (reference.kind == RepositoryRefKind.localBranch) {
          unawaited(_showRenameLocalBranchDialog(reference.label));
        }
      case RepositoryRefContextAction.deleteLocalBranch:
        if (reference.kind == RepositoryRefKind.localBranch &&
            !reference.isCurrent) {
          unawaited(_confirmDeleteLocalBranch(reference.label));
        }
      case RepositoryRefContextAction.createStash:
        unawaited(_showCreateStashDialog());
      case RepositoryRefContextAction.manageStashes:
        unawaited(_showStashManager());
    }
  }

  /// 中文：将提交右键操作路由到标签面板；标签始终以右键选中的提交为默认目标。
  ///
  /// English: Routes commit context actions to the tag panel, using the
  /// right-clicked commit as the default tag target.
  Future<void> _handleCommitContextAction(
    CommitViewData commit,
    RepositoryCommitContextAction action,
  ) async {
    switch (action) {
      case RepositoryCommitContextAction.checkout:
        await _confirmCheckoutCommit(commit);
        return;
      case RepositoryCommitContextAction.merge:
        await _confirmMergeCommit(commit);
        return;
      case RepositoryCommitContextAction.createBranch:
        await _showBranchManagerDialog(initialCommitId: commit.oid);
        return;
      case RepositoryCommitContextAction.copyCommitHash:
        await Clipboard.setData(ClipboardData(text: commit.oid));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已复制提交 SHA-1。'),
            duration: Duration(seconds: 2),
          ),
        );
        return;
      case RepositoryCommitContextAction.pushRevision:
        await _confirmPushRevision(commit);
        return;
      case RepositoryCommitContextAction.rebase:
        await _confirmRebaseOntoCommit(commit);
        return;
      case RepositoryCommitContextAction.interactiveRebase:
        await _showInteractiveRebaseDialog(commit);
        return;
      case RepositoryCommitContextAction.reset:
        await _confirmResetCurrentBranch(commit);
        return;
      case RepositoryCommitContextAction.revert:
        await _confirmRevertCommit(commit);
        return;
      case RepositoryCommitContextAction.createPatch:
        await _createPatchForCommit(commit);
        return;
      case RepositoryCommitContextAction.cherryPick:
        await _confirmCherryPickCommit(commit);
        return;
      case RepositoryCommitContextAction.tag:
        await _showTagDialog(initialCommitId: commit.oid);
        return;
    }
  }

  /// 中文：显示标签管理面板；给出 [initialCommitId] 时预选该提交，否则以工作副本
  /// 父节点为目标。
  ///
  /// English: Shows tag management with [initialCommitId] preselected, or the
  /// working-copy parent as the target when it is omitted.
  Future<void> _showTagDialog({String? initialCommitId}) async {
    if (!mounted) return;
    final session = ref.read(repositorySessionProvider);
    final result = await showGeneralDialog<TagDialogResult>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '标签',
      barrierColor: Colors.black.withValues(alpha: .24),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) =>
          TagDialog(session: session, initialCommitId: initialCommitId),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: ScaleTransition(
              scale: Tween<double>(begin: .96, end: 1).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
              child: child,
            ),
          ),
    );
    if (result == null || !mounted) return;

    final controller = ref.read(repositorySessionProvider.notifier);
    final completed = switch (result) {
      CreateTagDialogResult(:final options) => await controller.createTag(
        options,
      ),
      DeleteTagDialogResult(:final options) =>
        await _confirmTagDeletion(options) && mounted
            ? await controller.deleteTag(options)
            : false,
    };
    if (!mounted) return;
    final sessionAfterOperation = ref.read(repositorySessionProvider);
    final operationMessage = sessionAfterOperation.message;
    final createdLocally = switch (result) {
      CreateTagDialogResult(:final options)
          when !completed &&
              options.pushRemoteName != null &&
              sessionAfterOperation.tags.any(
                (tag) => tag.name == options.name.trim(),
              ) =>
        true,
      _ => false,
    };
    final message = switch (result) {
      CreateTagDialogResult(:final options) =>
        completed
            ? options.pushRemoteName == null
                  ? '已添加标签 ${options.name}。'
                  : '已添加标签 ${options.name} 并推送到 ${options.pushRemoteName}。'
            : createdLocally
            ? '已创建本地标签 ${options.name}，但推送到 ${options.pushRemoteName} 失败：${operationMessage ?? '请检查远端和认证。'}'
            : '标签未添加：${operationMessage ?? '请检查标签名、当前提交和仓库状态。'}',
      DeleteTagDialogResult(:final options) =>
        completed
            ? options.deleteRemoteName == null
                  ? '已删除本地标签 ${options.name}。'
                  : '已从本地和 ${options.deleteRemoteName} 删除标签 ${options.name}。'
            : '标签未完全删除：${operationMessage ?? '请查看仓库状态和错误信息。'}',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  /// 中文：在删除前明确提示本地和远端引用的不可逆影响。
  /// English: Explicitly confirms the irreversible local and optional remote
  /// ref removal before any Git delete command begins.
  Future<bool> _confirmTagDeletion(GitDeleteTagOptions options) async {
    final remote = options.deleteRemoteName;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('确认删除标签'),
            content: Text(
              remote == null
                  ? '将删除本地标签 ${options.name}。该引用将无法通过界面恢复。'
                  : '将删除本地标签 ${options.name}，并推送删除到远端 $remote。远端协作者将不再看到该标签。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                icon: const Icon(GitDesktopIcons.delete),
                label: const Text('删除标签'),
              ),
            ],
          ),
        ) ??
        false;
  }

  /// 中文：从引用数据解析其所属远端，供上下文菜单执行精确操作。
  /// English: Resolves the configured remote owned by one reference for exact
  /// context-menu operations.
  String? _remoteNameForReference(RepositoryRefViewData reference) {
    if (reference.kind == RepositoryRefKind.remote) return reference.label;
    if (reference.kind != RepositoryRefKind.remoteBranch) return null;
    final candidates =
        ref
            .read(repositorySessionProvider)
            .remoteNames
            .where((name) => reference.label.startsWith('$name/'))
            .toList(growable: false)
          ..sort((a, b) => b.length.compareTo(a.length));
    return candidates.firstOrNull;
  }

  /// 中文：获取指定远端并显示该远端操作的明确反馈。
  /// English: Fetches one named remote and reports its explicit outcome.
  Future<void> _fetchRemote(String remoteName) async {
    final fetched = await ref
        .read(repositorySessionProvider.notifier)
        .fetchRemote(remoteName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          fetched ? '已从 $remoteName 获取更新。' : '未能从 $remoteName 获取更新，请查看仓库状态。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：复制已去除凭据的远端地址，并提示结果；剪贴板不可用时说明失败。
  /// English: Copies the credential-free remote URL and reports the outcome,
  /// including when the clipboard is unavailable.
  Future<void> _copyRemoteUrl(String remoteName) async {
    final url = ref.read(repositorySessionProvider).remoteUrls[remoteName];
    if (url == null) return;
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: url));
      message = '已复制 $remoteName 的地址。';
    } on Object {
      message = '无法复制 $remoteName 的地址，请重试。';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  /// 中文：确认移除本地远端配置；不会删除远端仓库或远端分支。
  /// English: Confirms removal of a local remote configuration only.
  Future<void> _confirmRemoveRemote(String remoteName) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('移除 $remoteName'),
        content: Text(
          '这会从本地仓库移除 $remoteName 的远端配置及其远端跟踪引用。'
          '不会删除远端仓库或其上的分支。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.removeCircle),
            label: const Text('移除远端'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final removed = await ref
        .read(repositorySessionProvider.notifier)
        .removeRemote(remoteName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          removed ? '已移除远端 $remoteName。' : '未移除远端 $remoteName，请查看仓库状态。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：确认后切换到本地分支；由 Git 判断未提交改动是否可安全保留。
  /// English: Confirms a local branch switch and lets Git decide whether
  /// uncommitted changes can be carried safely.
  Future<void> _confirmSwitchBranch(String branchName) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('切换分支'),
        content: Text('切换到 $branchName？未提交改动会保留；如果切换会覆盖改动，Git 将拒绝执行。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.checkout),
            label: const Text('切换'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) {
      return;
    }

    final switched = await ref
        .read(repositorySessionProvider.notifier)
        .switchToLocalBranch(branchName);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          switched ? '已切换到 $branchName。' : '未切换分支，请确认工作区干净并查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：确认后基于已获取的远端跟踪引用创建本地分支并切换过去。
  ///
  /// English: Confirms creation of a local branch from an already fetched
  /// remote-tracking ref, then switches to it.
  Future<void> _confirmSwitchRemoteBranch(String remoteName) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('检出远端分支'),
        content: Text(
          '将基于已获取的 $remoteName 创建本地跟踪分支并切换过去。'
          '仅当工作区和暂存区均无改动时才会执行。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(GitDesktopIcons.checkout),
            label: const Text('创建并切换'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final switched = await ref
        .read(repositorySessionProvider.notifier)
        .switchToRemoteBranch(remoteName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          switched
              ? '已创建本地跟踪分支并切换到 $remoteName。'
              : '未检出远端分支；请确认工作区干净、引用仍存在并查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Shows a compact picker for local branches, fetched remote branches, and
  /// loaded commits, then delegates the selected target to existing flows.
  ///
  /// 中文：以紧凑选择器展示本地分支、已获取远端分支和已加载提交，再将目标交给
  /// 既有确认与 Git 应用层流程处理。
  Future<void> _showCheckoutDialog() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final repository = overview.repository;
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (!availability.canCheckout || repository == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可安全检出的目标。')));
      return;
    }

    final currentBranch = session.status?.branch.head;
    final localBranchNames = {
      for (final branch in session.localBranches) branch.name,
    };
    final targets = <_RepositoryCheckoutTarget>[
      for (final branch in session.localBranches)
        if (branch.name != currentBranch)
          (
            id: 'local:${branch.name}',
            kind: _RepositoryCheckoutTargetKind.localBranch,
            value: branch.name,
            title: branch.name,
            subtitle: '本地分支',
            isEnabled: true,
            commit: null,
          ),
      for (final branch in session.remoteBranches)
        if (!branch.isSymbolic && branch.name.contains('/'))
          (
            id: 'remote:${branch.name}',
            kind: _RepositoryCheckoutTargetKind.remoteBranch,
            value: branch.name,
            title: branch.name,
            subtitle: !repository.isWorkingTreeClean
                ? '远端分支 · 需要干净工作区'
                : localBranchNames.contains(
                    branch.name.substring(branch.name.indexOf('/') + 1),
                  )
                ? '远端分支 · 已存在同名本地分支'
                : '远端分支 · 将创建本地跟踪分支',
            isEnabled:
                repository.isWorkingTreeClean &&
                !localBranchNames.contains(
                  branch.name.substring(branch.name.indexOf('/') + 1),
                ),
            commit: null,
          ),
      for (final commit in repository.commits)
        if (commit.oid != repository.headOid)
          (
            id: 'commit:${commit.oid}',
            kind: _RepositoryCheckoutTargetKind.commit,
            value: commit.oid,
            title: commit.subject.isEmpty ? '（无提交标题）' : commit.subject,
            subtitle:
                '${commit.shortOid} · ${commit.author} · ${commit.relativeDate}',
            isEnabled: true,
            commit: commit,
          ),
    ];
    final selectedCommitId = repository.selectedCommit?.oid;
    final initialTargetId = selectedCommitId == null
        ? null
        : 'commit:$selectedCommitId';
    final target = await showDialog<_RepositoryCheckoutTarget>(
      context: context,
      builder: (BuildContext context) => _RepositoryCheckoutDialog(
        currentBranch: currentBranch,
        targets: targets,
        initialTargetId: initialTargetId,
      ),
    );
    if (target == null || !mounted) return;

    switch (target.kind) {
      case _RepositoryCheckoutTargetKind.localBranch:
        await _confirmSwitchBranch(target.value);
      case _RepositoryCheckoutTargetKind.remoteBranch:
        await _confirmSwitchRemoteBranch(target.value);
      case _RepositoryCheckoutTargetKind.commit:
        final commit = target.commit;
        if (commit != null) await _confirmCheckoutCommit(commit);
    }
  }

  /// Opens the local remote-configuration form and delegates the confirmed
  /// name and credential-free URL to the repository application layer.
  ///
  /// 中文：打开本地远端配置表单，并将确认后的名称和无内嵌凭据地址交给仓库应用层。
  Future<void> _showAddRemoteDialog() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (!availability.canAddRemote) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前仓库暂时不能添加远端。')));
      return;
    }
    final result = await showDialog<_AddRemoteDialogResult>(
      context: context,
      builder: (context) =>
          _AddRemoteDialog(existingRemoteNames: session.remoteNames.toSet()),
    );
    if (result == null || !mounted) return;
    final added = await ref
        .read(repositorySessionProvider.notifier)
        .addRemote(result.name, result.url);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? '已添加远端 ${result.name}；尚未连接或抓取。'
              : '未添加远端 ${result.name}，请查看仓库错误信息。',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 中文：将冲突菜单操作分流到内部 Diff 或直接的 Git 解决命令。
  ///
  /// English: Routes a conflict-menu action to the internal Diff or a direct
  /// Git resolution command.
  Future<void> _handleConflictAction(
    RepositoryChangeViewData change,
    RepositoryConflictAction action,
  ) async {
    final controller = ref.read(repositorySessionProvider.notifier);
    if (action != RepositoryConflictAction.launchInternalDiffTool) {
      await _resolveConflictWithConfirmation(change, action);
      return;
    }

    final versions = await controller.readConflictVersions(change);
    if (!mounted) return;
    if (versions == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法读取冲突版本，请刷新后重试。')));
      return;
    }
    final branch = ref.read(repositorySessionProvider).status?.branch.head;
    final operation = ref.read(repositorySessionProvider).operationState;
    final labels = conflictVersionLabels(
      operation,
      currentBranch: branch ?? '当前分支',
    );
    final result = await showDialog<ConflictResolverResult>(
      context: context,
      barrierDismissible: false,
      builder: (context) => InternalConflictResolverDialog(
        path: versions.path.display,
        currentBranch: branch ?? '当前分支',
        oursText: versions.oursText,
        theirsText: versions.theirsText,
        workingText: versions.workingText,
        oursLabel: labels.$1,
        theirsLabel: labels.$2,
        isBinary: versions.isBinary,
        isTruncated: versions.isTruncated,
        oursExists: versions.oursExists,
        theirsExists: versions.theirsExists,
      ),
    );
    if (result == null || !mounted) return;
    if (result is ConflictResolverDeletedSide) {
      await _resolveConflictWithConfirmation(
        change,
        result.useOurs
            ? RepositoryConflictAction.useOurs
            : RepositoryConflictAction.useTheirs,
      );
      return;
    }

    final content = (result as ConflictResolverContent).text;
    final resolved = await controller.resolveConflictWithContent(
      change,
      content,
      expected: versions,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            resolved ? '已保存 ${change.path} 并标记为已解决。' : '未能保存冲突结果，请查看仓库错误信息。',
          ),
          // The dialog is gone, so a failed save must not lose the edits.
          duration: Duration(seconds: resolved ? 4 : 20),
          action: resolved
              ? null
              : SnackBarAction(
                  label: '复制合并结果',
                  onPressed: () => unawaited(
                    Clipboard.setData(ClipboardData(text: content)),
                  ),
                ),
        ),
      );
  }

  /// Resolves an explicit working-tree menu selection against the latest
  /// repository view before a read-only action is allowed to continue.
  ///
  /// 中文：只读文件动作执行前，将右键菜单交付的明确选择重新解析到最新仓库
  /// 视图；路径、暂存来源或可操作状态已变化时拒绝使用过期对象。
  List<RepositoryChangeViewData>? _resolveWorkingTreeMenuSelection(
    List<RepositoryChangeViewData> requested,
  ) {
    final session = ref.read(repositorySessionProvider);
    final repository = mapRepositoryOverview(session).repository;
    if (session.phase != RepositorySessionPhase.ready ||
        session.isWorkingTreeBusy ||
        repository == null ||
        repository.selectedCommit != null ||
        requested.isEmpty) {
      return null;
    }
    final currentByKey = {
      for (final change in repository.changes)
        _nativeChangeSelectionKey(change): change,
    };
    final resolved = <RepositoryChangeViewData>[];
    final seen = <String>{};
    for (final change in requested) {
      final key = _nativeChangeSelectionKey(change);
      final current = currentByKey[key];
      if (!seen.add(key) ||
          current == null ||
          !current.isActionEnabled ||
          !current.isPathValidUtf8) {
        return null;
      }
      resolved.add(current);
    }
    return resolved;
  }

  /// Performs a native read-only action for a current working-tree selection.
  /// The host independently rechecks ownership, containment, and existence.
  ///
  /// 中文：对最新工作区选择执行原生只读文件动作；宿主层会再次校验窗口归属、
  /// 仓库边界和执行时存在性，任一路径失效时不会部分执行。
  Future<void> _performWorkingTreeFileAction(
    String action,
    List<RepositoryChangeViewData> requested,
  ) async {
    final changes = _resolveWorkingTreeMenuSelection(requested);
    final root = ref.read(repositorySessionProvider).repository?.workTreeRoot;
    if (changes == null || root == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('文件选择或仓库状态已变化，请重试。')));
      return;
    }
    if (action == 'terminal' && changes.length != 1) return;
    final paths = <String>[];
    final seenPaths = <String>{};
    for (final change in changes) {
      final absolutePath = _workspaceChangePath(root, change.path);
      if (absolutePath == null) return;
      if (seenPaths.add(absolutePath)) paths.add(absolutePath);
    }
    try {
      await DesktopWindowBridge.performFileAction(
        action: action,
        repositoryRootPath: root,
        filePaths: paths,
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前工作区中没有可用于此操作的文件。')));
    }
  }

  /// Opens Terminal at the containing directory of one current file.
  /// 中文：在单个当前工作区文件所在目录打开系统 Terminal。
  Future<void> _openChangeInTerminal(List<RepositoryChangeViewData> changes) =>
      _performWorkingTreeFileAction('terminal', changes);

  /// Previews the complete current file selection with macOS Quick Look.
  /// 中文：使用 macOS Quick Look 预览完整的当前工作区文件选择。
  Future<void> _quickLookChanges(List<RepositoryChangeViewData> changes) =>
      _performWorkingTreeFileAction('quickLook', changes);

  /// Reveals the complete current file selection in Finder.
  /// 中文：在 Finder 中定位完整的当前工作区文件选择。
  Future<void> _revealChangesInFinder(List<RepositoryChangeViewData> changes) =>
      _performWorkingTreeFileAction('reveal', changes);

  /// Opens the exact Git layers represented by one working-tree row in Apple
  /// FileMerge after the session refreshes and revalidates that row.
  /// 中文：会话刷新并复核单个工作区行后，在 Apple FileMerge 中打开该行对应的
  /// 精确 Git 前后层级。
  Future<void> _openWorkingTreeExternalDiff(
    List<RepositoryChangeViewData> requested,
  ) async {
    final changes = _resolveWorkingTreeMenuSelection(requested);
    final root = ref.read(repositorySessionProvider).repository?.workTreeRoot;
    if (changes?.length != 1 || root == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择一个可比较的已跟踪文件。')));
      return;
    }
    final change = changes!.single;
    try {
      final comparison = await ref
          .read(repositorySessionProvider.notifier)
          .readWorkingTreeFileComparison(change);
      if (!mounted) return;
      await DesktopWindowBridge.openHistoricalDiff(
        repositoryRootPath: root,
        suggestedFileName: path_utils.basename(change.path),
        beforeBytes: comparison.beforeBytes,
        afterBytes: comparison.afterBytes,
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('无法启动外部差异比对；文件状态可能已变化或未安装 Apple FileMerge。'),
        ),
      );
    }
  }

  /// Opens file history for one latest, tracked working-tree selection.
  /// 中文：为最新视图中单个已跟踪工作区文件打开只读修改日志。
  Future<void> _showWorkingTreeFileHistory(
    List<RepositoryChangeViewData> requested,
  ) async {
    final changes = _resolveWorkingTreeMenuSelection(requested);
    if (changes?.length != 1 ||
        changes!.single.kind == RepositoryChangeKind.untracked) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择一个可读取修改日志的已跟踪文件。')));
      return;
    }
    await _showFileHistory(path: changes.single.path);
  }

  /// Opens the built-in read-only review for the latest explicit selection.
  /// 中文：为最新视图中的明确工作区文件选择打开内置只读审查。
  Future<void> _showWorkingTreeReview(
    List<RepositoryChangeViewData> requested,
  ) async {
    final changes = _resolveWorkingTreeMenuSelection(requested);
    if (changes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择至少一个可审查的文件。')));
      return;
    }
    final controller = ref.read(repositorySessionProvider.notifier);
    await _showReviewDialog([
      for (final change in changes)
        _RepositoryReviewTarget(
          id: '${change.isStaged ? 'staged' : 'working'}:${change.path}',
          path: change.path,
          sourceLabel: change.isStaged ? '已暂存' : '工作区',
          loadDiff: (cancellationToken) => controller.readWorkingTreeReviewDiff(
            change,
            cancellationToken: cancellationToken,
          ),
        ),
    ]);
  }

  /// Previews and appends ignore rules for the current validated selection.
  /// Tracked paths remain in the index and are called out before confirmation.
  ///
  /// 中文：预览并为当前有效选择追加忽略规则；已跟踪路径仍保留在索引中，确认前会明确提示。
  Future<void> _showIgnoreSelectedDialog([
    List<RepositoryChangeViewData>? requested,
  ]) async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final selected = requested == null
        ? _nativeSelectedChanges(overview)
        : _resolveWorkingTreeMenuSelection(requested) ?? const [];
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: selected,
    );
    if (!availability.canIgnoreSelected || selected.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择可安全生成忽略规则的工作区文件。')));
      return;
    }

    var patternKind = GitIgnorePatternKind.exactPath;
    var destination = GitIgnoreDestination.repositoryGitignore;
    final canIgnoreByExtension = selected.every(
      (change) => path_utils.extension(change.path).isNotEmpty,
    );
    final containsTrackedPath = selected.any(
      (change) => change.kind != RepositoryChangeKind.untracked,
    );
    final options =
        await showDialog<
          ({GitIgnorePatternKind patternKind, GitIgnoreDestination destination})
        >(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) {
              final patterns = gitIgnorePatternsForPaths(
                selected.map((change) => change.path),
                patternKind,
              );
              return AlertDialog(
                title: const Text('忽略所选文件'),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('规则类型'),
                        RadioGroup<GitIgnorePatternKind>(
                          groupValue: patternKind,
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() => patternKind = value);
                            }
                          },
                          child: Column(
                            children: [
                              const RadioListTile<GitIgnorePatternKind>(
                                value: GitIgnorePatternKind.exactPath,
                                title: Text('仅忽略所选路径'),
                              ),
                              RadioListTile<GitIgnorePatternKind>(
                                value: GitIgnorePatternKind.fileExtension,
                                enabled: canIgnoreByExtension,
                                title: const Text('忽略相同扩展名的文件'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text('写入位置'),
                        RadioGroup<GitIgnoreDestination>(
                          groupValue: destination,
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() => destination = value);
                            }
                          },
                          child: const Column(
                            children: [
                              RadioListTile<GitIgnoreDestination>(
                                value: GitIgnoreDestination.repositoryGitignore,
                                title: Text('仓库根目录 .gitignore'),
                                subtitle: Text('可提交并与协作者共享'),
                              ),
                              RadioListTile<GitIgnoreDestination>(
                                value: GitIgnoreDestination.localExclude,
                                title: Text('本机 .git/info/exclude'),
                                subtitle: Text('仅此工作副本生效，不进入提交'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text('将追加以下规则：'),
                        const SizedBox(height: 6),
                        SelectableText(patterns.join('\n')),
                        if (containsTrackedPath) ...[
                          const SizedBox(height: 12),
                          Text(
                            '所选内容包含已跟踪文件。忽略规则不会停止追踪它们，已有改动仍会显示。',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(
                      dialogContext,
                    ).pop((patternKind: patternKind, destination: destination)),
                    child: const Text('添加规则'),
                  ),
                ],
              );
            },
          ),
        );
    if (options == null || !mounted) return;

    final result = await ref
        .read(repositorySessionProvider.notifier)
        .ignoreChanges(
          selected,
          patternKind: options.patternKind,
          destination: options.destination,
        );
    if (!mounted) return;
    final targetName =
        options.destination == GitIgnoreDestination.repositoryGitignore
        ? '.gitignore'
        : '.git/info/exclude';
    final message = result == null
        ? '所选文件状态已变化，或忽略文件无法安全写入。'
        : result.addedPatterns.isEmpty
        ? '所选忽略规则已存在，未重复写入。'
        : '已向 $targetName 添加 ${result.addedPatterns.length} 条规则。';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Chooses one destination directory, previews every source-to-target
  /// mapping, and copies the current validated file selection without
  /// replacing any existing entry.
  ///
  /// 中文：选择一个目标目录并预览全部源与目标映射，再以不覆盖方式复制当前
  /// 已校验的文件选择；确认后仍由会话层重新读取 Git 状态。
  Future<void> _showCopySelectedDialog() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final selected = _nativeSelectedChanges(overview);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: selected,
    );
    if (!availability.canCopySelected || selected.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择可复制的现存工作区文件。')));
      return;
    }

    final destination = await getDirectoryPath(confirmButtonText: '选择复制位置');
    if (destination == null || !mounted) return;
    final names = <String>{};
    final selectedPaths = <String>{};
    final duplicatePaths = <String>[];
    final mappings = <({String source, String target})>[];
    for (final change in selected) {
      if (!selectedPaths.add(change.path)) continue;
      final name = path_utils.basename(change.path);
      if (!names.add(name.toLowerCase())) duplicatePaths.add(change.path);
      mappings.add((
        source: change.path,
        target: path_utils.join(destination, name),
      ));
    }
    if (duplicatePaths.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '多个所选文件具有相同名称，无法复制到同一目录：\n'
            '${duplicatePaths.join('\n')}',
          ),
        ),
      );
      return;
    }
    final conflicts = <String>[];
    for (final mapping in mappings) {
      if (await FileSystemEntity.type(mapping.target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        conflicts.add(mapping.target);
      }
    }
    if (!mounted) return;
    if (conflicts.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('目标文件已存在'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                '为避免覆盖数据，本次不会复制任何文件。请选择其他目录，或先处理以下目标：\n\n'
                '${conflicts.join('\n')}',
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('好'),
            ),
          ],
        ),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('复制 ${mappings.length} 个文件'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('目标目录：$destination'),
                const SizedBox(height: 12),
                const Text('将创建以下文件（不会覆盖已有目标）：'),
                const SizedBox(height: 6),
                SelectableText(
                  mappings
                      .map((mapping) => '${mapping.source} → ${mapping.target}')
                      .join('\n'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('复制'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final result = await ref
        .read(repositorySessionProvider.notifier)
        .copyChanges(selected, destinationDirectory: destination);
    if (!mounted) return;
    final String message;
    if (result == null) {
      message = '未能复制所选文件；仓库状态可能已变化，请刷新后重试。';
    } else if (result.conflictingPaths.isNotEmpty) {
      message = result.copiedPaths.isEmpty && result.failedPaths.isEmpty
          ? '目标存在同名文件，本次未复制任何内容。'
          : '已复制 ${result.copiedPaths.length} 个文件，另有 '
                '${result.conflictingPaths.length} 个目标冲突、'
                '${result.failedPaths.length} 个失败。';
    } else if (result.failedPaths.isNotEmpty) {
      message = result.copiedPaths.isEmpty
          ? '未能复制 ${result.failedPaths.length} 个文件；源文件可能已变化或不是普通文件。'
          : '已复制 ${result.copiedPaths.length} 个文件，另有 '
                '${result.failedPaths.length} 个失败；请检查目标目录。';
    } else {
      message = '已复制 ${result.copiedPaths.length} 个文件。';
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Chooses one destination directory, previews source-to-target mappings and
  /// cross-volume behavior, then moves the revalidated selection without
  /// replacing any existing entry.
  ///
  /// 中文：选择目标目录，预览全部源与目标及跨卷行为，再以不覆盖方式移动
  /// 重新校验后的文件选择。
  Future<void> _showMoveSelectedDialog() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final selected = _nativeSelectedChanges(overview);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: selected,
    );
    if (!availability.canMoveSelected || selected.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择可移动的现存工作区文件。')));
      return;
    }

    final destination = await getDirectoryPath(confirmButtonText: '选择移动位置');
    if (destination == null || !mounted) return;
    final names = <String>{};
    final selectedPaths = <String>{};
    final duplicatePaths = <String>[];
    final mappings = <({String source, String target})>[];
    for (final change in selected) {
      if (!selectedPaths.add(change.path)) continue;
      final name = path_utils.basename(change.path);
      if (!names.add(name.toLowerCase())) duplicatePaths.add(change.path);
      mappings.add((
        source: change.path,
        target: path_utils.join(destination, name),
      ));
    }
    if (duplicatePaths.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '多个所选文件具有相同名称，无法移动到同一目录：\n'
            '${duplicatePaths.join('\n')}',
          ),
        ),
      );
      return;
    }
    final conflicts = <String>[];
    for (final mapping in mappings) {
      if (await FileSystemEntity.type(mapping.target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        conflicts.add(mapping.target);
      }
    }
    if (!mounted) return;
    if (conflicts.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('目标文件已存在'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: SelectableText(
                '为避免覆盖数据，本次不会移动任何文件。请选择其他目录，或先处理以下目标：\n\n'
                '${conflicts.join('\n')}',
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('好'),
            ),
          ],
        ),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('移动 ${mappings.length} 个文件'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('目标目录：$destination'),
                const SizedBox(height: 12),
                const Text('将移动以下文件（不会覆盖已有目标）：'),
                const SizedBox(height: 6),
                SelectableText(
                  mappings
                      .map((mapping) => '${mapping.source} → ${mapping.target}')
                      .join('\n'),
                ),
                const SizedBox(height: 12),
                const Text(
                  '同卷目标使用原子移动；跨卷目标会先完整写入副本，再删除仍未变化的源文件。'
                  '若无法安全删除源文件，将保留源文件和目标副本并明确报告。',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('移动'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final result = await ref
        .read(repositorySessionProvider.notifier)
        .moveChanges(selected, destinationDirectory: destination);
    if (!mounted) return;
    final String message;
    if (result == null) {
      message = '未能移动所选文件；仓库状态可能已变化，请刷新后重试。';
    } else if (result.hasFailures) {
      message =
          '已移动 ${result.movedPaths.length} 个文件；另有 '
          '${result.conflictingPaths.length} 个目标冲突、'
          '${result.retainedSourcePaths.length} 个保留了源文件、'
          '${result.failedPaths.length} 个失败。';
    } else {
      message = '已移动 ${result.movedPaths.length} 个文件。';
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Confirms deletion of selected staged or unstaged working-tree files.
  ///
  /// 中文：确认删除暂存或未暂存列表中选中文件的工作区副本。删除不会直接
  /// 改写 Git 索引或提交历史，但未提交且未暂存的本地内容将无法恢复。
  Future<void> _removeChanges(List<RepositoryChangeViewData> changes) async {
    if (changes.isEmpty) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认删除修改过的或未被跟踪的文件？'),
        content: Text(
          '下列文件包含了不在版本控制内的变更或信息，若它们被删除，将无法被找回：\n\n'
          '${changes.map((change) => change.path).toSet().join('\n')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final removal = await ref
        .read(repositorySessionProvider.notifier)
        .removeChanges(changes);
    if (!mounted) return;
    final String message;
    if (removal == null) {
      message = '未能移除所选文件；仓库状态可能已经变化，请刷新后重试。';
    } else if (removal.hasFailures) {
      final completed = removal.removedPaths.length;
      message = completed == 0
          ? '未能移除 ${removal.failedPaths.length} 个文件：\n'
                '${removal.failedPaths.join('\n')}\n'
                '失败目录可能已有部分内容被删除，请检查工作区。'
          : '已移除 $completed 个文件，${removal.failedPaths.length} 个删除失败：\n'
                '${removal.failedPaths.join('\n')}\n'
                '失败目录可能已有部分内容被删除，请检查工作区。';
    } else if (removal.removedPaths.isEmpty) {
      message = '所选 ${removal.missingPaths.length} 个文件已不在工作区。';
    } else if (removal.missingPaths.isNotEmpty) {
      message =
          '已从工作区移除 ${removal.removedPaths.length} 个文件；'
          '另有 ${removal.missingPaths.length} 个文件已不存在。';
    } else {
      message = '已从工作区移除 ${removal.removedPaths.length} 个文件。';
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Confirms stopping Git tracking while retaining the selected local files.
  ///
  /// 中文：明确说明索引删除和后续提交的影响；实际执行前由应用层重新读取
  /// Git 状态，确保确认窗口期间发生的外部改动不会作用到过期选择。
  Future<void> _stopTrackingChanges(
    List<RepositoryChangeViewData> changes,
  ) async {
    final supported =
        changes.isNotEmpty && changes.every((change) => change.canStopTracking);
    if (!supported) return;

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('停止追踪文件'),
        content: Text(
          '这会从 Git 索引移除以下 ${changes.length} 个文件，但保留本地文件。\n\n'
          '${changes.map((change) => change.path).join('\n')}\n\n'
          '对于已有提交的文件，操作后会留下待提交的删除记录；只有提交后才会停止版本追踪。'
          '已暂存但尚未提交的新增文件会恢复为未追踪状态。\n\n'
          '若不将路径加入 .gitignore，这些文件之后仍可能被再次添加。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('停止追踪'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final stopped = await ref
        .read(repositorySessionProvider.notifier)
        .stopTrackingChanges(changes);
    if (!mounted) return;
    if (stopped) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已从索引移除 ${changes.length} 个文件；已有提交的文件请提交暂存的删除记录。'),
        ),
      );
      return;
    }
    if (ref.read(repositorySessionProvider).phase ==
        RepositorySessionPhase.ready) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('选中的文件状态已变化，请刷新后重试。')));
    }
  }

  /// Confirms stopping tracking for the selected historical file path.
  ///
  /// 中文：确认是否对历史提交文件列表中选择的路径停止追踪；执行时仍由会话层
  /// 重读当前工作区和索引，避免将历史快照中的路径直接作为写入依据。
  Future<void> _stopTrackingSelectedCommitFile() async {
    final selected = ref.read(repositorySessionProvider).selectedCommitFile;
    if (selected == null || !selected.file.path.isValidUtf8) return;
    final selectedPath = selected.file.path.display;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('停止追踪文件'),
        content: Text(
          '这会从当前工作区的 Git 索引移除以下历史文件，但保留本地文件。\n\n'
          '$selectedPath\n\n'
          '操作后会留下待提交的删除记录；只有提交后才会停止版本追踪。\n\n'
          '若文件已不在当前索引中、已删除或状态不再安全，操作将不会执行。'
          '若不将路径加入 .gitignore，文件之后仍可能被再次添加。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('停止追踪'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final stopped = await ref
        .read(repositorySessionProvider.notifier)
        .stopTrackingSelectedCommitFile();
    if (!mounted) return;
    if (stopped) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已从索引移除文件；请提交暂存的删除记录。')));
      return;
    }
    if (ref.read(repositorySessionProvider).phase ==
        RepositorySessionPhase.ready) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('历史文件未在当前工作区安全追踪，请刷新后重试。')));
    }
  }

  /// Confirms resetting selected tracked files to HEAD in index and work tree.
  ///
  /// 中文：确认将所选已暂存或未暂存的已跟踪文件之索引和工作区同时恢复到
  /// HEAD；执行前由应用层重新读取 Git 状态，避免确认期间的外部改动影响过期选择。
  Future<void> _resetChangesToHead(
    List<RepositoryChangeViewData> changes,
  ) async {
    final supported =
        changes.isNotEmpty && changes.every((change) => change.canResetToHead);
    if (!supported) return;

    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置文件到 HEAD'),
        content: Text(
          '这会将以下 ${changes.length} 个文件的索引和工作区恢复到 HEAD 版本：\n\n'
          '${changes.map((change) => change.path).join('\n')}\n\n'
          '该文件的已暂存和未暂存改动都会永久丢失，无法通过提交恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('重置文件'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final reset = await ref
        .read(repositorySessionProvider.notifier)
        .resetChangesToHead(changes);
    if (!mounted) return;
    if (reset) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将 ${changes.length} 个文件重置到 HEAD。')),
      );
      return;
    }
    if (ref.read(repositorySessionProvider).phase ==
        RepositorySessionPhase.ready) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('选中的文件状态已变化，请刷新后重试。')));
    }
  }

  /// Routes one source-specific Diff hunk action through the session layer.
  ///
  /// Staging and unstaging are reversible index operations and run directly.
  /// Discarding working-tree content or reverse-applying a committed hunk first
  /// explains the impact and requires confirmation. Every mutation uses the
  /// raw Diff retained by the session so Git can reject stale context.
  ///
  /// 中文：根据 Diff 来源路由区块操作。暂存和取消暂存只修改索引，可直接执行；
  /// 放弃未暂存内容或反向应用已提交区块前会解释影响并要求确认。所有写入都使用
  /// 会话保留的原始 Diff，让 Git 拒绝已经过期的上下文。
  Future<void> _handleDiffHunkAction(
    RepositoryDiffHunkAction action,
    int hunkIndex,
  ) async {
    if (hunkIndex < 0) return;
    // The session may refresh while a confirmation is open, so later steps
    // compare against the Diff the user is looking at now.
    final session = ref.read(repositorySessionProvider);
    if (action == RepositoryDiffHunkAction.discard) {
      final change = session.selectedChange;
      if (change == null || session.diff == null || change.isStaged) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('放弃区块'),
          content: Text(
            '将把 ${change.entry.path.display} 的此区块恢复到暂存区版本。'
            '该区块的未暂存内容会永久丢失，无法通过提交恢复。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('放弃区块'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    } else if (action == RepositoryDiffHunkAction.revertCommitted) {
      final selected = session.selectedCommitFile;
      if (selected == null || session.commitDiff == null) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('回滚已提交区块'),
          content: Text(
            '将把 ${selected.file.path.display} 在所选提交中的此区块反向应用到当前工作区。'
            '原提交和历史不会改变，工作区会产生一条新的未提交改动；若当前内容不匹配，'
            'Git 会拒绝操作。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('回滚区块'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }

    final controller = ref.read(repositorySessionProvider.notifier);
    final succeeded = switch (action) {
      RepositoryDiffHunkAction.stage => await controller.stageSelectedDiffHunk(
        hunkIndex,
      ),
      RepositoryDiffHunkAction.discard || RepositoryDiffHunkAction.unstage =>
        await controller.revertSelectedDiffHunk(
          hunkIndex,
          expectedDiff: session.diff,
        ),
      RepositoryDiffHunkAction.revertCommitted =>
        await controller.revertSelectedCommitDiffHunk(
          hunkIndex,
          expectedDiff: session.commitDiff,
        ),
    };
    if (!mounted) return;
    if (succeeded) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (action) {
            RepositoryDiffHunkAction.stage => '已暂存该区块。',
            RepositoryDiffHunkAction.discard => '已放弃该区块。',
            RepositoryDiffHunkAction.unstage => '已取消暂存该区块。',
            RepositoryDiffHunkAction.revertCommitted => '已将该提交区块回滚到当前工作区。',
          }),
        ),
      );
      return;
    }
    if (ref.read(repositorySessionProvider).phase ==
        RepositorySessionPhase.ready) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('区块或文件状态已变化，请刷新后重试。')));
    }
  }

  /// Routes one historical-file context-menu action through the application
  /// layer.
  ///
  /// 中文：将历史提交文件右键菜单动作路由至应用层。查看修改日志和审查只读取
  /// Git 历史与 Diff；重置会先解释覆盖影响并由会话层重新验证选择。
  void _handleCommitFileContextAction(
    CommitFileViewData file,
    RepositoryCommitFileContextAction action,
  ) {
    if (action == RepositoryCommitFileContextAction.viewSelectedFileLog) {
      unawaited(_showSelectedFileHistory(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.reviewSelectedItem) {
      unawaited(_showCommitFileReview(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.resetToCommit) {
      unawaited(_resetSelectedCommitFileToCommit(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.copyPath) {
      unawaited(_copySelectedCommitFilePath(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.openSelectedVersion) {
      unawaited(_openSelectedCommitFileVersion(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.externalDiff) {
      unawaited(_openSelectedCommitFileExternalDiff(file));
      return;
    }
    if (action == RepositoryCommitFileContextAction.openCurrentVersion ||
        action == RepositoryCommitFileContextAction.revealInFinder ||
        action == RepositoryCommitFileContextAction.quickLook) {
      unawaited(_performCurrentCommitFileAction(file, action));
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('“${file.path}”的该菜单功能待实现。')));
  }

  /// Copies the repository-relative path of the current historical-file
  /// selection without reading or modifying the work tree.
  ///
  /// 中文：复制当前历史文件选择的仓库相对路径，不读取或修改工作区。执行前
  /// 再次核对提交与路径选择，避免菜单打开后切换选择时复制过期内容。
  Future<void> _copySelectedCommitFilePath(CommitFileViewData file) async {
    final session = ref.read(repositorySessionProvider);
    final selected = session.selectedCommitFile;
    if (!file.isPathValidUtf8 ||
        selected == null ||
        selected.objectId != session.selectedCommitId ||
        selected.file.path.display != file.path) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('提交或文件选择已变化，请重试。')));
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: file.path));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制仓库相对路径。')));
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法复制路径到剪贴板。')));
    }
  }

  /// Exports and opens the current historical-file selection without
  /// modifying the repository. Git bytes remain binary-safe and the native
  /// host owns the private temporary file until this workspace closes.
  ///
  /// 中文：在不修改仓库的前提下导出并打开当前历史文件选择。Git 内容保持
  /// 二进制安全，私有临时文件由原生宿主持有并在工作区关闭时清理。
  Future<void> _openSelectedCommitFileVersion(CommitFileViewData file) async {
    final session = ref.read(repositorySessionProvider);
    final selected = session.selectedCommitFile;
    final root = session.repository?.workTreeRoot;
    if (root == null ||
        selected == null ||
        !file.isPathValidUtf8 ||
        file.kind == RepositoryChangeKind.deleted ||
        selected.objectId != session.selectedCommitId ||
        selected.file.path.display != file.path) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可打开的历史文件版本。')));
      return;
    }
    try {
      final bytes = await ref
          .read(repositorySessionProvider.notifier)
          .readSelectedCommitFileBytes();
      if (!mounted) return;
      final current = ref.read(repositorySessionProvider);
      if (current.repository?.workTreeRoot != root ||
          current.selectedCommitFile?.objectId != selected.objectId ||
          current.selectedCommitFile?.file.path != selected.file.path) {
        throw StateError('The historical file selection changed.');
      }
      await DesktopWindowBridge.openHistoricalFile(
        repositoryRootPath: root,
        suggestedFileName: path_utils.basename(file.path),
        bytes: bytes,
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开所选历史版本；文件可能过大或选择已变化。')));
    }
  }

  /// Opens the selected commit file and its first-parent version in Apple
  /// FileMerge without invoking repository-configured diff commands.
  ///
  /// 中文：在 Apple FileMerge 中打开所选提交文件及其第一父提交版本；不会执行
  /// 仓库配置的外部 Diff 命令。
  Future<void> _openSelectedCommitFileExternalDiff(
    CommitFileViewData file,
  ) async {
    final session = ref.read(repositorySessionProvider);
    final selected = session.selectedCommitFile;
    final root = session.repository?.workTreeRoot;
    if (root == null ||
        selected == null ||
        !file.isPathValidUtf8 ||
        selected.objectId != session.selectedCommitId ||
        selected.file.path.display != file.path) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可进行外部差异比对的历史文件。')));
      return;
    }
    try {
      final comparison = await ref
          .read(repositorySessionProvider.notifier)
          .readSelectedCommitFileComparison();
      if (!mounted) return;
      await DesktopWindowBridge.openHistoricalDiff(
        repositoryRootPath: root,
        suggestedFileName: path_utils.basename(file.path),
        beforeBytes: comparison.beforeBytes,
        afterBytes: comparison.afterBytes,
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法启动外部差异比对；请确认已安装 Apple FileMerge。')),
      );
    }
  }

  /// Opens, reveals, or previews the current work-tree counterpart of a
  /// historical file after validating that the same selection is still live.
  ///
  /// 中文：复核历史提交与路径选择仍有效后，打开、定位或快速查看该路径当前的
  /// 工作区版本。原生层会再次检查仓库边界及文件存在性。
  Future<void> _performCurrentCommitFileAction(
    CommitFileViewData file,
    RepositoryCommitFileContextAction action,
  ) async {
    final session = ref.read(repositorySessionProvider);
    final selected = session.selectedCommitFile;
    final root = session.repository?.workTreeRoot;
    final absolutePath = root == null
        ? null
        : _workspaceChangePath(root, file.path);
    if (!file.isPathValidUtf8 ||
        selected == null ||
        selected.objectId != session.selectedCommitId ||
        selected.file.path.display != file.path ||
        absolutePath == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('提交或文件选择已变化，请重试。')));
      return;
    }
    final nativeAction = switch (action) {
      RepositoryCommitFileContextAction.openCurrentVersion => 'open',
      RepositoryCommitFileContextAction.revealInFinder => 'reveal',
      RepositoryCommitFileContextAction.quickLook => 'quickLook',
      _ => null,
    };
    if (nativeAction == null) return;
    try {
      await DesktopWindowBridge.performFileAction(
        action: nativeAction,
        repositoryRootPath: root!,
        filePaths: [absolutePath],
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前工作区中没有可用于此操作的文件版本。')));
    }
  }

  /// Confirms restoring a historical file version into both the index and
  /// work tree, then delegates stale-selection and Git-state validation to the
  /// repository session.
  ///
  /// 中文：确认将历史文件版本同时恢复到索引与工作区，再由仓库会话复核过期
  /// 选择和 Git 状态。该操作不移动 HEAD，但会永久覆盖该路径的本地内容。
  Future<void> _resetSelectedCommitFileToCommit(CommitFileViewData file) async {
    final session = ref.read(repositorySessionProvider);
    final selected = session.selectedCommitFile;
    if (selected == null ||
        !file.isPathValidUtf8 ||
        selected.file.path.display != file.path ||
        selected.objectId != session.selectedCommitId ||
        session.operationState != GitRepositoryOperationState.none ||
        session.isWorkingTreeBusy) {
      return;
    }
    final objectId = selected.objectId;
    final abbreviatedObjectId = objectId.length <= 12
        ? objectId
        : objectId.substring(0, 12);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置文件到提交'),
        content: Text(
          '将以下文件恢复为提交 $abbreviatedObjectId 中的版本：\n\n'
          '${file.path}\n\n'
          '该路径当前已暂存和未暂存的内容都会被覆盖；如果该提交中路径不存在，'
          '当前路径会从索引和工作区移除。此操作不会移动 HEAD 或改写提交历史。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('重置文件'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;

    final reset = await ref
        .read(repositorySessionProvider.notifier)
        .resetSelectedCommitFileToCommit(objectId: objectId, path: file.path);
    if (!mounted) return;
    if (reset) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将“${file.path}”恢复到提交 $abbreviatedObjectId。')),
      );
      return;
    }
    if (ref.read(repositorySessionProvider).phase ==
        RepositorySessionPhase.ready) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('提交、文件选择或仓库状态已变化，请刷新后重试。')));
    }
  }

  /// Opens the built-in review for the latest valid native-menu selection.
  /// Working-tree multi-selection and the selected historical file both use
  /// cancellable, read-only Git queries without changing the main selection.
  ///
  /// 中文：为原生菜单当前仍有效的选择打开内置审查。工作区多选和历史提交
  /// 文件都使用可取消的只读 Git 查询，不改变主工作区选择。
  Future<void> _showNativeSelectedReview() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: _nativeSelectedChanges(overview),
    );
    if (!availability.canReviewSelected) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择至少一个可审查的文件。')));
      return;
    }
    final repository = overview.repository!;
    if (repository.selectedCommit != null) {
      final file = repository.selectedCommitFile;
      if (file != null) await _showCommitFileReview(file);
      return;
    }
    final controller = ref.read(repositorySessionProvider.notifier);
    final selected = _nativeSelectedChanges(overview);
    await _showReviewDialog([
      for (final change in selected)
        _RepositoryReviewTarget(
          id: '${change.isStaged ? 'staged' : 'working'}:${change.path}',
          path: change.path,
          sourceLabel: change.isStaged ? '已暂存' : '工作区',
          loadDiff: (cancellationToken) => controller.readWorkingTreeReviewDiff(
            change,
            cancellationToken: cancellationToken,
          ),
        ),
    ]);
  }

  /// Opens the built-in review for one file in the selected commit.
  /// 中文：为当前选中提交中的一个文件打开内置审查。
  Future<void> _showCommitFileReview(CommitFileViewData file) async {
    final session = ref.read(repositorySessionProvider);
    final objectId = session.selectedCommitId;
    final commit = objectId == null
        ? null
        : session.commits
              .where((candidate) => candidate.objectId == objectId)
              .firstOrNull;
    if (!file.isPathValidUtf8 || commit == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可审查的提交文件。')));
      return;
    }
    final shortId = commit.objectId.substring(
      0,
      math.min(8, commit.objectId.length),
    );
    final controller = ref.read(repositorySessionProvider.notifier);
    await _showReviewDialog([
      _RepositoryReviewTarget(
        id: '${commit.objectId}:${file.path}',
        path: file.path,
        sourceLabel: '提交 $shortId',
        loadDiff: (cancellationToken) => controller.readCommitReviewDiff(
          commit,
          path: file.path,
          cancellationToken: cancellationToken,
        ),
      ),
    ]);
  }

  /// Presents the shared, read-only review surface for [targets].
  /// 中文：为 [targets] 打开共用的只读审查界面。
  Future<void> _showReviewDialog(List<_RepositoryReviewTarget> targets) async {
    if (targets.isEmpty || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _RepositoryReviewDialog(targets: targets),
    );
  }

  /// Opens a focused, read-only history window for one historical file.
  ///
  /// 中文：为一个历史提交文件打开聚焦的只读历史窗口。窗口使用会话应用层读取
  /// Git，不改写主工作区的提交、文件或 Diff 选择。
  Future<void> _showSelectedFileHistory(CommitFileViewData file) async {
    final session = ref.read(repositorySessionProvider);
    if (!file.isPathValidUtf8 ||
        session.phase != RepositorySessionPhase.ready ||
        session.repository == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前没有可读取修改日志的仓库。')));
      return;
    }
    await _showFileHistory(
      path: file.path,
      sourceCommitId: session.selectedCommitId,
    );
  }

  /// Opens file history for the latest valid single selection exposed to the
  /// native Action menu.
  ///
  /// 中文：为原生“动作”菜单当前仍有效的单个文件选择打开修改日志。
  Future<void> _showNativeSelectedFileHistory() async {
    final session = ref.read(repositorySessionProvider);
    final overview = mapRepositoryOverview(session);
    final selected = _nativeSelectedChanges(overview);
    final availability = nativeWorkspaceMenuAvailability(
      session,
      overview,
      selectedChanges: selected,
    );
    if (!availability.canViewSelectedFileHistory) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请选择一个可读取修改日志的已跟踪文件。')));
      return;
    }
    final commitFile = session.selectedCommitFile?.file;
    if (overview.repository?.selectedCommit != null && commitFile != null) {
      await _showFileHistory(
        path: commitFile.path.display,
        sourceCommitId: session.selectedCommitId,
      );
      return;
    }
    if (selected.length == 1) {
      await _showFileHistory(path: selected.single.path);
    }
  }

  /// Opens the shared read-only history dialog for one validated Git path.
  /// 中文：为一个已校验 Git 路径打开共用的只读修改日志窗口。
  Future<void> _showFileHistory({
    required String path,
    String? sourceCommitId,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _FileHistoryDialog(
        path: path,
        loadHistory: (path, cancellationToken) => ref
            .read(repositorySessionProvider.notifier)
            .readFileHistory(
              path,
              sourceCommitId: sourceCommitId,
              cancellationToken: cancellationToken,
            ),
        loadCommitChanges: (commit, cancellationToken) => ref
            .read(repositorySessionProvider.notifier)
            .readFileHistoryCommitChanges(
              commit,
              cancellationToken: cancellationToken,
            ),
        loadCommitDiff: (commit, path, cancellationToken) => ref
            .read(repositorySessionProvider.notifier)
            .readFileHistoryCommitDiff(
              commit,
              path: path,
              cancellationToken: cancellationToken,
            ),
      ),
    );
  }

  String? _workspaceChangePath(String root, String changePath) {
    final target = path_utils.normalize(path_utils.join(root, changePath));
    return path_utils.isWithin(root, target) ? target : null;
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    ref.listen<GitAskPassRequest?>(gitAskPassPromptCoordinatorProvider, (
      previous,
      next,
    ) {
      if (next != null && !_isAskPassDialogVisible) {
        _isAskPassDialogVisible = true;
        unawaited(_showAskPassPrompt(next));
      } else if (next == null && previous != null && _isAskPassDialogVisible) {
        _isAskPassDialogVisible = false;
        unawaited(Navigator.of(context, rootNavigator: true).maybePop());
      }
    });
    ref.listen<RepositorySessionState>(
      repositorySessionProvider,
      _handleRepositoryStateChange,
    );
    final session = ref.watch(repositorySessionProvider);
    final controller = ref.read(repositorySessionProvider.notifier);
    final overview = mapRepositoryOverview(session);
    unawaited(_syncNativeWorkspaceMenuAvailability(session, overview));
    return Scaffold(
      body: Stack(
        children: [
          RepositoryOverview(
            data: overview,
            toolbarTrailing: widget.themeControl,
            callbacks: RepositoryOverviewCallbacks(
              onAction: _handleAction,
              onRefSelected: (reference) {
                unawaited(controller.selectReference(reference));
                if (reference.kind == RepositoryRefKind.stash) {
                  if (reference.stashReference == null) {
                    unawaited(_showCreateStashDialog());
                  }
                }
              },
              onRefActivated: _handleReferenceActivated,
              onRefContextAction: _handleReferenceContextAction,
              onSearchChanged: controller.setSearchQuery,
              onLoadMoreHistory: () => unawaited(controller.loadMoreHistory()),
              onHistoryScopeChanged: (scope) => unawaited(
                controller.setHistoryScope(switch (scope) {
                  RepositoryHistoryScope.allBranches =>
                    GitHistoryScope.allBranches,
                  RepositoryHistoryScope(:final branchName?) =>
                    GitHistoryScope.branch(branchName),
                  _ => GitHistoryScope.currentBranch,
                }),
              ),
              onCommitSelected: (commit) =>
                  unawaited(controller.selectCommit(commit.oid)),
              onCommitActivated: (commit) =>
                  unawaited(_confirmCheckoutCommit(commit)),
              onCommitContextAction: (commit, action) =>
                  unawaited(_handleCommitContextAction(commit, action)),
              onUncommittedChangesSelected: controller.selectUncommittedChanges,
              onCommitFileSelected: (file) =>
                  unawaited(controller.selectCommitFile(file)),
              onCommitFileContextAction: _handleCommitFileContextAction,
              onChangeSelected: controller.selectChange,
              onChangeSelectionChanged: _handleChangeSelectionChanged,
              onChangeStageToggled: controller.toggleStage,
              onChangeGroupStageToggled: (changes, stage) =>
                  controller.toggleStageGroup(changes, stage: stage),
              onConflictAction: (change, action) =>
                  unawaited(_handleConflictAction(change, action)),
              onChangeRevealInFinder: (changes) =>
                  unawaited(_revealChangesInFinder(changes)),
              onChangeOpenTerminal: (changes) =>
                  unawaited(_openChangeInTerminal(changes)),
              onChangeQuickLook: (changes) =>
                  unawaited(_quickLookChanges(changes)),
              onChangeViewFileHistory: (changes) =>
                  unawaited(_showWorkingTreeFileHistory(changes)),
              onChangeReview: (changes) =>
                  unawaited(_showWorkingTreeReview(changes)),
              onChangeIgnore: (changes) =>
                  unawaited(_showIgnoreSelectedDialog(changes)),
              onChangeExternalDiff: (changes) =>
                  unawaited(_openWorkingTreeExternalDiff(changes)),
              onCreatePatch: (changes) =>
                  unawaited(_createPatchForWorkingTreeChanges(changes)),
              onApplyPatch: () => unawaited(_showApplyPatchDialog()),
              onChangeRemove: (changes) => unawaited(_removeChanges(changes)),
              onChangeStopTracking: (changes) =>
                  unawaited(_stopTrackingChanges(changes)),
              onChangeReset: (changes) =>
                  unawaited(_resetChangesToHead(changes)),
              onDiffHunkAction: (action, hunkIndex) =>
                  unawaited(_handleDiffHunkAction(action, hunkIndex)),
            ),
          ),
          if (overview.repository == null && widget.themeControl != null)
            Positioned(
              top: 8,
              right: 8,
              child: SafeArea(child: widget.themeControl!),
            ),
        ],
      ),
    );
  }
}

/// Dense checkout target picker matching the repository menu's desktop flow.
///
/// 中文：与仓库菜单配套的紧凑检出目标选择器，按本地分支、远端分支和提交分组。
final class _RepositoryCheckoutDialog extends StatefulWidget {
  const _RepositoryCheckoutDialog({
    required this.currentBranch,
    required this.targets,
    required this.initialTargetId,
  });

  final String? currentBranch;
  final List<_RepositoryCheckoutTarget> targets;
  final String? initialTargetId;

  @override
  State<_RepositoryCheckoutDialog> createState() =>
      _RepositoryCheckoutDialogState();
}

final class _RepositoryCheckoutDialogState
    extends State<_RepositoryCheckoutDialog> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _selectedTargetId;

  @override
  void initState() {
    super.initState();
    final requested = widget.initialTargetId;
    _selectedTargetId =
        widget.targets.any(
          (target) => target.id == requested && target.isEnabled,
        )
        ? requested
        : widget.targets.where((target) => target.isEnabled).firstOrNull?.id;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _query.trim().toLowerCase();
    final visibleTargets = query.isEmpty
        ? widget.targets
        : widget.targets
              .where(
                (target) =>
                    target.title.toLowerCase().contains(query) ||
                    target.subtitle.toLowerCase().contains(query),
              )
              .toList(growable: false);
    final selectedTarget = widget.targets
        .where((target) => target.id == _selectedTargetId)
        .firstOrNull;
    final rows = <Widget>[];
    for (final kind in _RepositoryCheckoutTargetKind.values) {
      final group = visibleTargets
          .where((target) => target.kind == kind)
          .toList(growable: false);
      if (group.isEmpty) continue;
      final heading = switch (kind) {
        _RepositoryCheckoutTargetKind.localBranch => '本地分支',
        _RepositoryCheckoutTargetKind.remoteBranch => '远端分支',
        _RepositoryCheckoutTargetKind.commit => '已加载提交',
      };
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Text(
            heading,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
      for (final target in group) {
        final selected = target.id == _selectedTargetId;
        final icon = switch (target.kind) {
          _RepositoryCheckoutTargetKind.localBranch => GitDesktopIcons.branch,
          _RepositoryCheckoutTargetKind.remoteBranch => GitDesktopIcons.remote,
          _RepositoryCheckoutTargetKind.commit => GitDesktopIcons.commit,
        };
        rows.add(
          ListTile(
            dense: true,
            enabled: target.isEnabled,
            selected: selected,
            selectedTileColor: theme.colorScheme.primaryContainer.withValues(
              alpha: .55,
            ),
            leading: Icon(icon, size: 18),
            title: Text(
              target.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              target.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: selected
                ? const Icon(GitDesktopIcons.check, size: 18)
                : null,
            onTap: target.isEnabled
                ? () => setState(() => _selectedTargetId = target.id)
                : null,
          ),
        );
      }
    }

    final impact = switch (selectedTarget?.kind) {
      _RepositoryCheckoutTargetKind.localBranch => '未提交改动仅在 Git 判断可安全携带时保留。',
      _RepositoryCheckoutTargetKind.remoteBranch => '将创建同名本地跟踪分支；要求工作区干净。',
      _RepositoryCheckoutTargetKind.commit => '将进入分离 HEAD；若要保留后续提交，请及时创建分支。',
      null => '选择一个可用目标以继续。',
    };

    return AlertDialog(
      title: const Text('检出'),
      content: SizedBox(
        width: 560,
        height: 500,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.currentBranch == null
                  ? '选择分支或提交'
                  : '当前分支：${widget.currentBranch}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(GitDesktopIcons.search, size: 18),
                labelText: '搜索分支或提交',
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
                ),
                child: rows.isEmpty
                    ? const Center(child: Text('没有匹配的检出目标。'))
                    : ListView(children: rows),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              impact,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: selectedTarget?.isEnabled == true
              ? () => Navigator.of(context).pop(selectedTarget)
              : null,
          icon: const Icon(GitDesktopIcons.checkout),
          label: const Text('继续'),
        ),
      ],
    );
  }
}

/// A Sourcetree-style, focused read-only history surface for one file.
///
/// The dialog owns only transient presentation state. Every displayed commit,
/// change summary and diff comes from the application-layer callbacks, so it
/// cannot mutate repository state or overwrite the workspace selection.
///
/// 中文：一个文件的 Sourcetree 风格聚焦只读历史界面。对话框只拥有短暂的
/// 展示状态；每一条提交、改动摘要和 Diff 都由应用层回调读取，因此不会修改
/// 仓库状态或覆盖主工作区选择。
final class _RepositoryReviewTarget {
  const _RepositoryReviewTarget({
    required this.id,
    required this.path,
    required this.sourceLabel,
    required this.loadDiff,
  });

  final String id;
  final String path;
  final String sourceLabel;
  final Future<GitUnifiedDiff> Function(GitCancellationToken cancellationToken)
  loadDiff;
}

/// A focused read-only review for one or more selected Git file diffs.
/// 中文：用于审查一个或多个所选 Git 文件差异的聚焦只读界面。
final class _RepositoryReviewDialog extends StatefulWidget {
  const _RepositoryReviewDialog({required this.targets});

  final List<_RepositoryReviewTarget> targets;

  @override
  State<_RepositoryReviewDialog> createState() =>
      _RepositoryReviewDialogState();
}

final class _RepositoryReviewDialogState
    extends State<_RepositoryReviewDialog> {
  final Map<String, GitUnifiedDiff> _loadedDiffs = {};
  _RepositoryReviewTarget? _selectedTarget;
  GitCancellationToken? _cancellation;
  Object? _error;
  var _isLoading = false;
  var _generation = 0;

  /// Starts the first cancellable Diff read owned by this dialog.
  /// 中文：启动由当前弹窗持有的首次可取消 Diff 读取。
  @override
  void initState() {
    super.initState();
    _selectedTarget = widget.targets.first;
    unawaited(_loadTarget(widget.targets.first));
  }

  /// Cancels an outstanding Diff read before destroying dialog-local state.
  /// 中文：销毁弹窗局部状态前取消仍在执行的 Diff 读取。
  @override
  void dispose() {
    _generation++;
    _cancellation?.cancel();
    super.dispose();
  }

  /// Selects [target], invalidates an older read, and caches its loaded Diff.
  /// 中文：选择 [target]、使旧读取失效，并缓存已读取的 Diff。
  Future<void> _loadTarget(_RepositoryReviewTarget target) async {
    final generation = ++_generation;
    _cancellation?.cancel();
    final cached = _loadedDiffs[target.id];
    if (cached != null) {
      setState(() {
        _selectedTarget = target;
        _error = null;
        _isLoading = false;
      });
      return;
    }
    final cancellation = GitCancellationToken();
    _cancellation = cancellation;
    setState(() {
      _selectedTarget = target;
      _error = null;
      _isLoading = true;
    });
    try {
      final diff = await target.loadDiff(cancellation);
      if (!mounted || cancellation.isCancelled || generation != _generation) {
        return;
      }
      setState(() {
        _loadedDiffs[target.id] = diff;
        _isLoading = false;
      });
    } on Object catch (error) {
      if (!mounted || cancellation.isCancelled || generation != _generation) {
        return;
      }
      setState(() {
        _error = error;
        _isLoading = false;
      });
    } finally {
      if (identical(_cancellation, cancellation)) {
        _cancellation = null;
      }
    }
  }

  /// Builds the bounded two-pane review dialog.
  /// 中文：构建具有尺寸边界的双栏审查弹窗。
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 760),
        child: SizedBox(
          width: 1080,
          height: 680,
          child: Column(
            children: [
              Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: colors.surfaceContainerHigh,
                child: Row(
                  children: [
                    const Icon(GitDesktopIcons.review, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '审查选定项目',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(GitDesktopIcons.close, size: 19),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(width: 280, child: _buildTargetList(context)),
                    VerticalDivider(width: 1, color: colors.outlineVariant),
                    Expanded(child: _buildDiffPane(context)),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: colors.surfaceContainerLow,
                child: Row(
                  children: [
                    Text(
                      '${widget.targets.length} 个文件 · 只读，不会暂存或提交',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the compact file navigator for this review selection.
  /// 中文：为当前审查选择构建紧凑文件导航列表。
  Widget _buildTargetList(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          height: 31,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: colors.surfaceContainerHigh,
          alignment: Alignment.centerLeft,
          child: const Text('文件'),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          child: ListView.builder(
            itemCount: widget.targets.length,
            itemExtent: 48,
            itemBuilder: (context, index) {
              final target = widget.targets[index];
              final selected = target.id == _selectedTarget?.id;
              final name = path_utils.basename(target.path);
              final parent = path_utils.dirname(target.path);
              return InkWell(
                onTap: () => unawaited(_loadTarget(target)),
                child: Container(
                  color: selected ? colors.primary : null,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      color: selected ? colors.onPrimary : colors.onSurface,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          parent == '.'
                              ? target.sourceLabel
                              : '$parent · ${target.sourceLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? colors.onPrimary.withValues(alpha: 0.78)
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Builds loading, error, empty, or read-only Diff content.
  /// 中文：构建加载、错误、空结果或只读 Diff 内容。
  Widget _buildDiffPane(BuildContext context) {
    final target = _selectedTarget;
    if (target == null) {
      return const _FileHistoryMessage(
        icon: GitDesktopIcons.select,
        title: '选择文件',
        message: '从左侧选择文件以审查其差异。',
      );
    }
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_error != null) {
      return _FileHistoryMessage(
        icon: GitDesktopIcons.error,
        title: '无法读取差异',
        message: _error.toString(),
      );
    }
    final diff = _loadedDiffs[target.id];
    if (diff == null || diff.text.isEmpty) {
      return const _FileHistoryMessage(
        icon: GitDesktopIcons.diff,
        title: '没有可显示的文本差异',
        message: '文件可能是二进制内容，或当前来源中没有文本改动。',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Text(
            '${target.path} · ${target.sourceLabel}'
            '${diff.isTruncated ? ' · 已截断' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
        Expanded(child: _FileHistoryDiff(text: diff.text)),
      ],
    );
  }
}

final class _FileHistoryDialog extends StatefulWidget {
  const _FileHistoryDialog({
    required this.path,
    required this.loadHistory,
    required this.loadCommitChanges,
    required this.loadCommitDiff,
  });

  final String path;
  final Future<List<GitFileHistoryEntry>> Function(
    String path,
    GitCancellationToken cancellationToken,
  )
  loadHistory;
  final Future<GitCommitChangeSummary> Function(
    GitCommit commit,
    GitCancellationToken cancellationToken,
  )
  loadCommitChanges;
  final Future<GitUnifiedDiff> Function(
    GitCommit commit,
    String path,
    GitCancellationToken cancellationToken,
  )
  loadCommitDiff;

  @override
  State<_FileHistoryDialog> createState() => _FileHistoryDialogState();
}

final class _FileHistoryDialogState extends State<_FileHistoryDialog> {
  List<GitFileHistoryEntry>? _history;
  GitFileHistoryEntry? _selectedEntry;
  GitCommitChangeSummary? _summary;
  GitUnifiedDiff? _diff;
  Object? _historyError;
  Object? _detailError;
  var _isLoadingHistory = true;
  var _isLoadingDetails = false;
  var _detailGeneration = 0;
  GitCancellationToken? _historyCancellation;
  GitCancellationToken? _detailCancellation;

  /// Starts the first cancellable history read for this dialog instance.
  ///
  /// 中文：为当前弹窗实例启动首次可取消的文件历史读取。
  @override
  void initState() {
    super.initState();
    unawaited(_loadHistory());
  }

  /// Cancels dialog-owned Git reads before this local UI state is destroyed.
  ///
  /// 中文：弹窗销毁前取消其持有的文件历史、提交摘要和 Diff Git 读取，避免关闭
  /// 窗口后继续占用子进程与输出缓冲区。
  @override
  void dispose() {
    _detailGeneration++;
    _historyCancellation?.cancel();
    _detailCancellation?.cancel();
    super.dispose();
  }

  /// Reads the selected path's history when the dialog first opens.
  ///
  /// 中文：首次打开对话框时读取所选路径的历史；关闭后的回调不会更新已销毁的
  /// Widget。
  Future<void> _loadHistory() async {
    _historyCancellation?.cancel();
    final cancellation = GitCancellationToken();
    _historyCancellation = cancellation;
    try {
      final history = await widget.loadHistory(widget.path, cancellation);
      if (!mounted || cancellation.isCancelled) return;
      setState(() {
        _history = history;
        _isLoadingHistory = false;
      });
      if (history.isNotEmpty) {
        await _selectHistoryEntry(history.first);
      }
    } on Object catch (error) {
      if (!mounted || cancellation.isCancelled) return;
      setState(() {
        _historyError = error;
        _isLoadingHistory = false;
      });
    } finally {
      if (identical(_historyCancellation, cancellation)) {
        _historyCancellation = null;
      }
    }
  }

  /// Selects a history row and then loads its concrete changed files and diff.
  ///
  /// 中文：选择一条历史记录并读取其实际改动文件和 Diff。递增代次可使较早的
  /// 异步回调失效，快速切换提交时不会显示错误的差异。
  Future<void> _selectHistoryEntry(GitFileHistoryEntry entry) async {
    final generation = ++_detailGeneration;
    _detailCancellation?.cancel();
    final cancellation = GitCancellationToken();
    _detailCancellation = cancellation;
    setState(() {
      _selectedEntry = entry;
      _summary = null;
      _diff = null;
      _detailError = null;
      _isLoadingDetails = true;
    });
    try {
      final summary = await widget.loadCommitChanges(
        entry.commit,
        cancellation,
      );
      if (!mounted ||
          cancellation.isCancelled ||
          generation != _detailGeneration) {
        return;
      }
      setState(() {
        _summary = summary;
      });
      final diff = await widget.loadCommitDiff(
        entry.commit,
        entry.path.display,
        cancellation,
      );
      if (!mounted ||
          cancellation.isCancelled ||
          generation != _detailGeneration) {
        return;
      }
      setState(() {
        _diff = diff;
        _isLoadingDetails = false;
      });
    } on Object catch (error) {
      if (!mounted ||
          cancellation.isCancelled ||
          generation != _detailGeneration) {
        return;
      }
      setState(() {
        _detailError = error;
        _isLoadingDetails = false;
      });
    } finally {
      if (identical(_detailCancellation, cancellation)) {
        _detailCancellation = null;
      }
    }
  }

  /// Builds the bounded three-pane history dialog from dialog-local state.
  ///
  /// 中文：根据弹窗局部状态构建带尺寸约束的文件历史三栏界面。
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 760),
        child: SizedBox(
          width: 1080,
          height: 680,
          child: Column(
            children: [
              Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: colors.surfaceContainerHigh,
                child: Row(
                  children: [
                    const Icon(GitDesktopIcons.history, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '修改日志：${widget.path}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(GitDesktopIcons.close, size: 19),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(width: 432, child: _buildHistoryList(context)),
                    VerticalDivider(width: 1, color: colors.outlineVariant),
                    Expanded(child: _buildDiffPane(context)),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant),
              Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                color: colors.surfaceContainerLow,
                child: Row(
                  children: [
                    Text(
                      _history == null ? '正在读取历史…' : '${_history!.length} 个提交',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the loading, error, empty, or selectable file-history list.
  ///
  /// 中文：构建文件历史列表，并覆盖加载、错误、空结果和可选择记录状态。
  Widget _buildHistoryList(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_isLoadingHistory) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_historyError != null) {
      return _FileHistoryMessage(
        icon: GitDesktopIcons.error,
        title: '无法读取修改日志',
        message: _historyError.toString(),
      );
    }
    final history = _history!;
    if (history.isEmpty) {
      return const _FileHistoryMessage(
        icon: GitDesktopIcons.history,
        title: '没有匹配的提交',
        message: '当前分支中没有这个文件的已提交修改。',
      );
    }
    return Column(
      children: [
        Container(
          height: 31,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: colors.surfaceContainerHigh,
          child: const Row(
            children: [
              SizedBox(width: 68, child: Text('提交号')),
              SizedBox(width: 78, child: Text('日期')),
              SizedBox(width: 78, child: Text('用户')),
              Expanded(child: Text('描述')),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          child: ListView.builder(
            itemCount: history.length,
            itemExtent: 34,
            itemBuilder: (context, index) {
              final entry = history[index];
              final commit = entry.commit;
              final selected =
                  commit.objectId == _selectedEntry?.commit.objectId;
              final shortId = commit.objectId.substring(
                0,
                math.min(8, commit.objectId.length),
              );
              final date = commit.author.when.toLocal();
              final dateLabel = '${date.month}/${date.day}';
              return InkWell(
                onTap: () => unawaited(_selectHistoryEntry(entry)),
                child: Container(
                  color: selected ? colors.primary : null,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.centerLeft,
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      color: selected ? colors.onPrimary : colors.onSurface,
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: 68, child: Text(shortId)),
                        SizedBox(width: 78, child: Text(dateLabel)),
                        SizedBox(
                          width: 78,
                          child: Text(
                            commit.author.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            commit.subject.isEmpty ? '（无提交标题）' : commit.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Builds details for the currently selected file-history record.
  ///
  /// 中文：为当前选中的文件历史记录构建提交摘要和只读 Diff 面板。
  Widget _buildDiffPane(BuildContext context) {
    final selectedEntry = _selectedEntry;
    if (selectedEntry == null) {
      return const _FileHistoryMessage(
        icon: GitDesktopIcons.select,
        title: '选择一个提交',
        message: '从左侧选择提交以查看该文件的修改。',
      );
    }
    if (_isLoadingDetails) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_detailError != null) {
      return _FileHistoryMessage(
        icon: GitDesktopIcons.error,
        title: '无法读取提交差异',
        message: _detailError.toString(),
      );
    }
    final summary = _summary;
    final diff = _diff;
    if (summary == null || diff == null) {
      return const _FileHistoryMessage(
        icon: GitDesktopIcons.diff,
        title: '没有可显示的文件差异',
        message: '此提交没有可读取的文本差异。',
      );
    }
    final shortId = selectedEntry.commit.objectId.substring(
      0,
      math.min(8, selectedEntry.commit.objectId.length),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 8),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$shortId  ${selectedEntry.commit.subject}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '${selectedEntry.path.display} · ${summary.files.length} 个文件 · +${summary.additions} −${summary.deletions}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
        Expanded(child: _FileHistoryDiff(text: diff.text)),
      ],
    );
  }
}

final class _FileHistoryMessage extends StatelessWidget {
  const _FileHistoryMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  /// Builds a centered status message for an empty, loading, or error surface.
  ///
  /// 中文：为空结果、加载或错误界面构建居中的状态提示。
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 30,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 5),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

final class _FileHistoryDiff extends StatelessWidget {
  const _FileHistoryDiff({required this.text});

  final String text;

  /// Builds a horizontally scrollable, selectable, read-only unified diff.
  ///
  /// 中文：构建可横向滚动、可选择且只读的 Unified Diff。
  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SelectableText.rich(
          TextSpan(
            children: [
              for (final line in lines)
                TextSpan(
                  text: '$line\n',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.45,
                    color: _diffLineColor(GitDesktopColors.of(context), line),
                    backgroundColor: _diffLineBackground(
                      GitDesktopColors.of(context),
                      line,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Returns the foreground color for one unified-diff line, using the
  /// design-system Git status tokens for added and removed lines.
  ///
  /// 中文：根据 Unified Diff 行类型返回前景色；新增与删除行使用设计规范的
  /// Git 状态色 token。
  Color _diffLineColor(GitDesktopColors tokens, String line) => switch (line) {
    _ when line.startsWith('+') && !line.startsWith('+++') => tokens.gitAdded,
    _ when line.startsWith('-') && !line.startsWith('---') => tokens.gitDeleted,
    _ when line.startsWith('@@') => tokens.accentText,
    _ when line.startsWith('diff --git') || line.startsWith('index ') =>
      tokens.textMuted,
    _ => tokens.text,
  };

  /// Returns an optional background highlight for one unified-diff line from
  /// the design-system diff tokens.
  ///
  /// 中文：根据 Unified Diff 行类型，从设计规范的 Diff token 返回可选背景色。
  Color? _diffLineBackground(
    GitDesktopColors tokens,
    String line,
  ) => switch (line) {
    _ when line.startsWith('+') && !line.startsWith('+++') => tokens.diffAddBg,
    _ when line.startsWith('-') && !line.startsWith('---') => tokens.diffDelBg,
    _ when line.startsWith('@@') => tokens.diffHunkBg,
    _ => null,
  };
}

final class _ResetCommitDialog extends StatefulWidget {
  const _ResetCommitDialog({
    required this.branchName,
    required this.commit,
    required this.discardedTrackedPaths,
  });

  final String branchName;
  final CommitViewData commit;
  final List<String> discardedTrackedPaths;

  @override
  State<_ResetCommitDialog> createState() => _ResetCommitDialogState();
}

final class _ResetCommitDialogState extends State<_ResetCommitDialog> {
  var _mode = GitResetMode.mixed;
  var _hardResetAcknowledged = false;

  @override
  Widget build(BuildContext context) {
    final isHard = _mode == GitResetMode.hard;
    return AlertDialog(
      title: const Text('将当前分支重置到此次提交'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('将 ${widget.branchName} 重置到 ${widget.commit.shortOid}。'),
              const SizedBox(height: 12),
              RadioGroup<GitResetMode>(
                groupValue: _mode,
                onChanged: (value) => setState(() => _mode = value!),
                child: Column(
                  children: const [
                    RadioListTile<GitResetMode>(
                      value: GitResetMode.soft,
                      title: Text('软重置'),
                      subtitle: Text('保留暂存区和工作区改动。'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<GitResetMode>(
                      value: GitResetMode.mixed,
                      title: Text('混合重置'),
                      subtitle: Text('保留工作区改动，但取消暂存。'),
                      contentPadding: EdgeInsets.zero,
                    ),
                    RadioListTile<GitResetMode>(
                      value: GitResetMode.hard,
                      title: Text('硬重置'),
                      subtitle: Text('丢弃已跟踪文件和暂存区的未提交改动。'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              if (isHard) ...[
                const SizedBox(height: 6),
                Text(
                  widget.discardedTrackedPaths.isEmpty
                      ? '当前没有已跟踪的未提交改动。'
                      : '以下已跟踪路径的未提交改动将永久丢失：\n'
                            '${widget.discardedTrackedPaths.join('\n')}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(height: 6),
                CheckboxListTile(
                  value: _hardResetAcknowledged,
                  onChanged: (value) =>
                      setState(() => _hardResetAcknowledged = value ?? false),
                  title: Text(
                    widget.discardedTrackedPaths.isNotEmpty
                        ? '我知道这会永久丢弃当前已跟踪的未提交改动'
                        : '我知道硬重置会永久丢弃已跟踪的未提交改动',
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: isHard && !_hardResetAcknowledged
              ? null
              : () => Navigator.of(context).pop(_mode),
          style: isHard
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                )
              : null,
          child: const Text('重置'),
        ),
      ],
    );
  }
}

final class InteractiveRebaseDialog extends StatefulWidget {
  const InteractiveRebaseDialog({
    super.key,
    required this.branchName,
    required this.upstreamCommit,
    required this.initialInstructions,
  });

  final String branchName;
  final CommitViewData upstreamCommit;
  final List<GitInteractiveRebaseInstruction> initialInstructions;

  @override
  State<InteractiveRebaseDialog> createState() =>
      _InteractiveRebaseDialogState();
}

final class _InteractiveRebaseDialogState
    extends State<InteractiveRebaseDialog> {
  late final List<GitInteractiveRebaseInstruction> _instructions;

  @override
  void initState() {
    super.initState();
    _instructions = [...widget.initialInstructions];
  }

  bool get _canSubmit {
    var hasPreviousAppliedCommit = false;
    for (final instruction in _instructions) {
      switch (instruction.action) {
        case GitInteractiveRebaseAction.squash:
        case GitInteractiveRebaseAction.fixup:
          if (!hasPreviousAppliedCommit) return false;
        case GitInteractiveRebaseAction.drop:
          continue;
        case GitInteractiveRebaseAction.pick:
        case GitInteractiveRebaseAction.reword:
        case GitInteractiveRebaseAction.edit:
          hasPreviousAppliedCommit = true;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('交互式变基'),
    content: SizedBox(
      width: 660,
      height: 480,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.branchName} 将变基到 ${widget.upstreamCommit.shortOid}。拖动提交可调整顺序；'
            '选择操作后将改写本地历史。',
          ),
          const SizedBox(height: 10),
          const Text('squash 和 fixup 必须位于一个未丢弃提交之后。范围内的合并提交不会列出，变基后历史会变成线性。'),
          const SizedBox(height: 12),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _instructions.length,
              onReorderItem: (oldIndex, newIndex) {
                setState(() {
                  final item = _instructions.removeAt(oldIndex);
                  _instructions.insert(newIndex, item);
                });
              },
              itemBuilder: (context, index) {
                final instruction = _instructions[index];
                return ListTile(
                  key: ValueKey(instruction.objectId),
                  leading: ReorderableDragStartListener(
                    index: index,
                    child: const Icon(GitDesktopIcons.dragRow),
                  ),
                  title: Text(
                    instruction.subject.isEmpty
                        ? '（无提交标题）'
                        : instruction.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(instruction.objectId.substring(0, 8)),
                  trailing: DropdownButton<GitInteractiveRebaseAction>(
                    value: instruction.action,
                    onChanged: (action) {
                      if (action == null) return;
                      setState(() {
                        _instructions[index] = instruction.copyWith(
                          action: action,
                        );
                      });
                    },
                    items: [
                      for (final action in GitInteractiveRebaseAction.values)
                        if (action != GitInteractiveRebaseAction.reword)
                          DropdownMenuItem(
                            value: action,
                            child: Text(_interactiveRebaseActionLabel(action)),
                          ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton.icon(
        onPressed: _canSubmit
            ? () => Navigator.of(context).pop(_instructions)
            : null,
        icon: const Icon(GitDesktopIcons.rebase),
        label: const Text('开始变基'),
      ),
    ],
  );

  String _interactiveRebaseActionLabel(GitInteractiveRebaseAction action) =>
      switch (action) {
        GitInteractiveRebaseAction.pick => 'pick',
        GitInteractiveRebaseAction.reword => 'reword',
        GitInteractiveRebaseAction.edit => 'edit',
        GitInteractiveRebaseAction.squash => 'squash',
        GitInteractiveRebaseAction.fixup => 'fixup',
        GitInteractiveRebaseAction.drop => 'drop',
      };
}

final class _PatchCreateRequest {
  const _PatchCreateRequest({
    required this.commitIds,
    required this.outputPath,
    required this.createSeparateFiles,
  });
  final List<String> commitIds;
  final String outputPath;
  final bool createSeparateFiles;
}

final class _PatchApplyRequest {
  const _PatchApplyRequest({
    required this.patchPath,
    required this.stripLevel,
    required this.basePath,
    required this.checkOnly,
  });
  final String patchPath;
  final int? stripLevel;
  final String basePath;
  final bool checkOnly;
}

final class _RepositoryDetailsDialog extends ConsumerStatefulWidget {
  const _RepositoryDetailsDialog({required this.repositoryName});

  final String repositoryName;

  @override
  ConsumerState<_RepositoryDetailsDialog> createState() =>
      _RepositoryDetailsDialogState();
}

final class _RepositoryDetailsDialogState
    extends ConsumerState<_RepositoryDetailsDialog> {
  GitRepositoryDetails? _details;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final details = await ref
          .read(repositorySessionProvider.notifier)
          .readRepositoryDetails();
      if (mounted) setState(() => _details = details);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    ref.read(repositorySessionProvider.notifier).cancelRepositoryDetailsRead();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ResizableDialogSurface(
    layoutId: 'repositoryDetails',
    initialSize: const Size(660, 670),
    minimumSize: const Size(520, 420),
    builder: (context, _) {
      final details = _details;
      final trust = ref.watch(repositoryTrustProvider);
      if (details == null) {
        return Column(
          children: [
            _dialogTitle('仓库详情'),
            Expanded(
              child: Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(GitDesktopIcons.error, size: 32),
                            const SizedBox(height: 10),
                            const Text('无法读取仓库详情'),
                            const SizedBox(height: 6),
                            Text(
                              _error.toString(),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: () => setState(() {
                                _error = null;
                                unawaited(_load());
                              }),
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
            _dialogActions(
              context,
              enabled: true,
              label: '关闭',
              onConfirm: () => Navigator.of(context).pop(),
            ),
          ],
        );
      }
      final totalAuthorCommits = details.authors.fold<int>(
        0,
        (total, author) => total + author.commitCount,
      );
      return Column(
        children: [
          _dialogTitle('仓库详情'),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  child: Icon(
                    GitDesktopIcons.code,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.repositoryName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 12),
              child: Column(
                children: [
                  _RepositoryTrustControl(
                    state: trust,
                    onChanged: (status) => unawaited(
                      ref
                          .read(repositoryTrustProvider.notifier)
                          .setStatus(status),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _RepositoryDetailsFacts(details: details),
                  const SizedBox(height: 16),
                  _RepositoryAuthorTable(
                    authors: details.authors,
                    totalCommitCount: totalAuthorCommits,
                  ),
                ],
              ),
            ),
          ),
          _dialogActions(
            context,
            enabled: true,
            label: '关闭',
            onConfirm: () => Navigator.of(context).pop(),
          ),
        ],
      );
    },
  );
}

final class _RepositoryTrustControl extends StatelessWidget {
  const _RepositoryTrustControl({required this.state, required this.onChanged});

  final RepositoryTrustState state;
  final ValueChanged<RepositoryTrustStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = state.repository != null && !state.isLoading;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(GitDesktopRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const Icon(GitDesktopIcons.shield, size: 20),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                '仓库信任',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            DropdownButton<RepositoryTrustStatus>(
              value: state.status,
              onChanged: enabled
                  ? (status) {
                      if (status != null) onChanged(status);
                    }
                  : null,
              items: [
                for (final status in RepositoryTrustStatus.values)
                  DropdownMenuItem(
                    value: status,
                    child: Text(_repositoryTrustStatusLabel(status)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _repositoryTrustStatusLabel(RepositoryTrustStatus status) =>
    switch (status) {
      RepositoryTrustStatus.unconfirmed => '未确认（默认限制）',
      RepositoryTrustStatus.trusted => '信任',
      RepositoryTrustStatus.restricted => '受限',
    };

final class _RepositoryDetailsFacts extends StatelessWidget {
  const _RepositoryDetailsFacts({required this.details});

  final GitRepositoryDetails details;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final valueStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600);
    final facts = <(String, String)>[
      ('创建于', _formatRepositoryDate(details.createdAt)),
      ('上次提交', _formatRepositoryDate(details.lastCommitAt)),
      ('占用磁盘空间', _formatBytes(details.diskUsageBytes)),
      ('LFS', details.lfsStatus),
      ('分支', '${details.branchCount}'),
      ('标签', '${details.tagCount}'),
      ('总提交数', '${details.commitCount}'),
      ('已跟踪文件', '${details.trackedFileCount}'),
      ('总作者数', '${details.authors.length}'),
    ];
    return Wrap(
      spacing: 20,
      runSpacing: 12,
      children: [
        for (final fact in facts)
          SizedBox(
            width: 250,
            child: Row(
              children: [
                SizedBox(width: 84, child: Text(fact.$1, style: labelStyle)),
                Expanded(child: Text(fact.$2, style: valueStyle)),
              ],
            ),
          ),
      ],
    );
  }
}

final class _RepositoryAuthorTable extends StatelessWidget {
  const _RepositoryAuthorTable({
    required this.authors,
    required this.totalCommitCount,
  });

  final List<GitRepositoryAuthorSummary> authors;
  final int totalCommitCount;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: const Row(
            children: [
              Expanded(flex: 3, child: Text('作者')),
              Expanded(child: Text('提交')),
              SizedBox(width: 62, child: Text('占比')),
            ],
          ),
        ),
        if (authors.isEmpty)
          const Padding(padding: EdgeInsets.all(18), child: Text('暂无提交作者'))
        else
          for (final author in authors)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      author.email.isEmpty
                          ? author.name
                          : '${author.name} <${author.email}>',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Expanded(child: Text('${author.commitCount}')),
                  SizedBox(
                    width: 62,
                    child: Text(
                      totalCommitCount == 0
                          ? '—'
                          : '${(author.commitCount * 100 / totalCommitCount).toStringAsFixed(1)}%',
                    ),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
}

String _formatRepositoryDate(DateTime? date) {
  if (date == null) return '—';
  return '${date.year}年${date.month}月${date.day}日 '
      '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

final class _ResizableDialogSurface extends StatefulWidget {
  const _ResizableDialogSurface({
    required this.layoutId,
    required this.initialSize,
    required this.minimumSize,
    required this.builder,
  });
  final String layoutId;
  final Size initialSize;
  final Size minimumSize;
  final Widget Function(BuildContext context, Size size) builder;
  @override
  State<_ResizableDialogSurface> createState() =>
      _ResizableDialogSurfaceState();
}

final class _ResizableDialogSurfaceState
    extends State<_ResizableDialogSurface> {
  late Size _size = widget.initialSize;
  var _offset = Offset.zero;

  Size _fitSize(Size candidate, Size viewport) {
    const inset = 20.0;
    final maximumWidth = (viewport.width - inset * 2)
        .clamp(0.0, 1400.0)
        .toDouble();
    final maximumHeight = (viewport.height - inset * 2)
        .clamp(0.0, 960.0)
        .toDouble();
    return Size(
      candidate.width.clamp(0.0, maximumWidth).toDouble(),
      candidate.height.clamp(0.0, maximumHeight).toDouble(),
    );
  }

  /// Resizes from the dragged edge and records the preferred bounds.
  /// 中文：沿拖动边缘调整弹窗，并保存其偏好尺寸及偏移。
  void _resize(_DialogResizeEdge edge, Offset delta) {
    const inset = 20.0;
    final viewport = MediaQuery.sizeOf(context);
    final memory = WorkspaceLayoutMemory.of(context);
    final id = widget.layoutId;
    final currentSize = _fitSize(_preferredSize(memory), viewport);
    final currentOffset = _preferredOffset(memory);
    final maximumWidth = (viewport.width - inset * 2)
        .clamp(0.0, 1400.0)
        .toDouble();
    final maximumHeight = (viewport.height - inset * 2)
        .clamp(0.0, 960.0)
        .toDouble();
    final minimumWidth = widget.minimumSize.width.clamp(0.0, maximumWidth);
    final minimumHeight = widget.minimumSize.height.clamp(0.0, maximumHeight);
    final resizeHorizontally = edge.hasLeft || edge.hasRight;
    final resizeVertically = edge.hasTop || edge.hasBottom;
    final requestedWidth =
        currentSize.width +
        (edge.hasLeft ? -delta.dx : (edge.hasRight ? delta.dx : 0));
    final requestedHeight =
        currentSize.height +
        (edge.hasTop ? -delta.dy : (edge.hasBottom ? delta.dy : 0));
    final nextWidth = resizeHorizontally
        ? requestedWidth.clamp(minimumWidth, maximumWidth).toDouble()
        : currentSize.width;
    final nextHeight = resizeVertically
        ? requestedHeight.clamp(minimumHeight, maximumHeight).toDouble()
        : currentSize.height;
    final widthChange = nextWidth - currentSize.width;
    final heightChange = nextHeight - currentSize.height;
    final requestedOffset =
        currentOffset +
        Offset(
          edge.hasLeft ? -widthChange / 2 : widthChange / 2,
          edge.hasTop ? -heightChange / 2 : heightChange / 2,
        );
    final horizontalLimit = ((viewport.width - inset * 2 - nextWidth) / 2)
        .clamp(0.0, double.infinity);
    final verticalLimit = ((viewport.height - inset * 2 - nextHeight) / 2)
        .clamp(0.0, double.infinity);
    final nextOffset = Offset(
      requestedOffset.dx.clamp(-horizontalLimit, horizontalLimit).toDouble(),
      requestedOffset.dy.clamp(-verticalLimit, verticalLimit).toDouble(),
    );
    memory?.record({
      if (resizeHorizontally) ...{
        '$id.width': nextWidth,
        '$id.x': nextOffset.dx,
      },
      if (resizeVertically) ...{
        '$id.height': nextHeight,
        '$id.y': nextOffset.dy,
      },
    });
    setState(() {
      _size = Size(nextWidth, nextHeight);
      _offset = nextOffset;
    });
  }

  /// Reads the saved preferred dialog size before viewport constraints.
  /// 中文：读取尚未应用视口约束的弹窗尺寸。
  Size _preferredSize(WorkspaceLayoutMemory? memory) => Size(
    memory?['${widget.layoutId}.width'] ?? _size.width,
    memory?['${widget.layoutId}.height'] ?? _size.height,
  );

  /// Reads the saved offset from the center of the dialog's viewport.
  /// 中文：读取弹窗相对视口中心的已保存偏移。
  Offset _preferredOffset(WorkspaceLayoutMemory? memory) => Offset(
    memory?['${widget.layoutId}.x'] ?? _offset.dx,
    memory?['${widget.layoutId}.y'] ?? _offset.dy,
  );

  /// Builds the dialog within the current viewport using its remembered bounds.
  /// 中文：按已保存的位置和尺寸构建弹窗，并保持在当前视口内。
  @override
  Widget build(BuildContext context) {
    const inset = 20.0;
    final viewport = MediaQuery.sizeOf(context);
    final memory = WorkspaceLayoutMemory.of(context);
    final size = _fitSize(_preferredSize(memory), viewport);
    final preferredOffset = _preferredOffset(memory);
    final content = Builder(
      builder: (context) => widget.builder(context, size),
    );
    final horizontalLimit = ((viewport.width - inset * 2 - size.width) / 2)
        .clamp(0.0, double.infinity);
    final verticalLimit = ((viewport.height - inset * 2 - size.height) / 2)
        .clamp(0.0, double.infinity);
    final offset = Offset(
      preferredOffset.dx.clamp(-horizontalLimit, horizontalLimit).toDouble(),
      preferredOffset.dy.clamp(-verticalLimit, verticalLimit).toDouble(),
    );
    return Transform.translate(
      // Translate the complete dialog, including its Material surface. Moving
      // only Dialog.child separates content from the rounded background.
      offset: offset,
      child: Dialog(
        insetPadding: const EdgeInsets.all(20),
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: memory?.forDialog(widget.layoutId, content) ?? content,
              ),
              for (final edge in _DialogResizeEdge.values)
                _DialogResizeHandle(
                  edge: edge,
                  onPanUpdate: (delta) => _resize(edge, delta),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _DialogResizeEdge {
  top,
  right,
  bottom,
  left,
  topLeft,
  topRight,
  bottomRight,
  bottomLeft;

  bool get hasTop => this == top || this == topLeft || this == topRight;
  bool get hasRight => this == right || this == topRight || this == bottomRight;
  bool get hasBottom =>
      this == bottom || this == bottomLeft || this == bottomRight;
  bool get hasLeft => this == left || this == topLeft || this == bottomLeft;

  SystemMouseCursor get cursor => switch (this) {
    top || bottom => SystemMouseCursors.resizeUpDown,
    left || right => SystemMouseCursors.resizeLeftRight,
    topLeft || bottomRight => SystemMouseCursors.resizeUpLeftDownRight,
    topRight || bottomLeft => SystemMouseCursors.resizeUpRightDownLeft,
  };
}

final class _DialogResizeHandle extends StatelessWidget {
  const _DialogResizeHandle({required this.edge, required this.onPanUpdate});
  final _DialogResizeEdge edge;
  final ValueChanged<Offset> onPanUpdate;

  @override
  Widget build(BuildContext context) {
    const edgeSize = 10.0;
    const cornerSize = 24.0;
    final handle = MouseRegion(
      cursor: edge.cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onPanUpdate(details.delta),
      ),
    );
    // Keep each hot zone inside the material bounds. Flutter intentionally
    // excludes overflow from hit testing, which made the previous negative
    // offsets leave the corner handles effectively unreachable.
    return switch (edge) {
      _DialogResizeEdge.top => Positioned(
        left: cornerSize,
        right: cornerSize,
        top: 0,
        height: edgeSize,
        child: handle,
      ),
      _DialogResizeEdge.right => Positioned(
        top: cornerSize,
        right: 0,
        bottom: cornerSize,
        width: edgeSize,
        child: handle,
      ),
      _DialogResizeEdge.bottom => Positioned(
        left: cornerSize,
        right: cornerSize,
        bottom: 0,
        height: edgeSize,
        child: handle,
      ),
      _DialogResizeEdge.left => Positioned(
        top: cornerSize,
        left: 0,
        bottom: cornerSize,
        width: edgeSize,
        child: handle,
      ),
      _DialogResizeEdge.topLeft => Positioned(
        left: 0,
        top: 0,
        width: cornerSize,
        height: cornerSize,
        child: handle,
      ),
      _DialogResizeEdge.topRight => Positioned(
        right: 0,
        top: 0,
        width: cornerSize,
        height: cornerSize,
        child: handle,
      ),
      _DialogResizeEdge.bottomRight => Positioned(
        right: 0,
        bottom: 0,
        width: cornerSize,
        height: cornerSize,
        child: handle,
      ),
      _DialogResizeEdge.bottomLeft => Positioned(
        left: 0,
        bottom: 0,
        width: cornerSize,
        height: cornerSize,
        child: handle,
      ),
    };
  }
}

final class _PatchCreateDialog extends StatefulWidget {
  const _PatchCreateDialog({
    required this.repository,
    required this.onCommitSelected,
    required this.onCommitFileSelected,
    required this.onLoadMore,
    this.selectedCommitId,
  });
  final RepositoryViewData repository;
  final String? selectedCommitId;
  final RepositoryCommitCallback onCommitSelected;
  final RepositoryCommitFileCallback onCommitFileSelected;
  final VoidCallback? onLoadMore;
  @override
  State<_PatchCreateDialog> createState() => _PatchCreateDialogState();
}

final class _PatchCreateDialogState extends State<_PatchCreateDialog> {
  late Set<String> _commitIds = {
    widget.selectedCommitId ?? widget.repository.commits.first.oid,
  };
  final _output = TextEditingController();
  var _createSeparateFiles = false;

  @override
  void initState() {
    super.initState();
    if (widget.selectedCommitId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCommitSelected(widget.repository.commits.first);
      });
    }
  }

  @override
  void dispose() {
    _output.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _PatchCreateDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    final visibleIds = widget.repository.commits
        .map((commit) => commit.oid)
        .toSet();
    final retained = _commitIds.where(visibleIds.contains).toSet();
    if (retained.isEmpty && widget.repository.commits.isNotEmpty) {
      retained.add(widget.repository.commits.first.oid);
    }
    _commitIds = retained;
  }

  Future<void> _browse() async {
    if (_createSeparateFiles) {
      final directory = await getDirectoryPath(confirmButtonText: '选择补丁目录');
      if (directory != null && mounted) {
        setState(() => _output.text = directory);
      }
      return;
    }
    final commit = widget.repository.commits.firstWhere(
      (item) => item.oid == _commitIds.first,
      orElse: () => widget.repository.commits.first,
    );
    final location = await getSaveLocation(
      suggestedName: '${commit.shortOid}.patch',
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Git patch', extensions: ['patch']),
      ],
    );
    if (location != null && mounted) {
      setState(() => _output.text = location.path);
    }
  }

  /// 中文：所选提交是否包含 Git 无法导出为补丁的合并提交。
  /// English: Whether the selection has a merge commit Git cannot export.
  bool get _includesMergeCommit => widget.repository.commits.any(
    (commit) => commit.parents.length > 1 && _commitIds.contains(commit.oid),
  );

  void _toggleCommit(CommitViewData commit) {
    setState(() {
      if (!_commitIds.add(commit.oid)) _commitIds.remove(commit.oid);
    });
    widget.onCommitSelected(commit);
  }

  @override
  Widget build(BuildContext context) => _ResizableDialogSurface(
    layoutId: 'createPatch',
    initialSize: const Size(1320, 820),
    minimumSize: const Size(760, 540),
    builder: (context, _) => Column(
      children: [
        _dialogTitle('由提交操作创建补丁'),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Column(
              children: [
                Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '选择要导出的提交',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _includesMergeCommit ? '合并提交无法生成补丁，请取消选择' : '点击提交可切换选择',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      Text('${_commitIds.length} 个已选择'),
                    ],
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        right: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        bottom: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                    ),
                    child: RepositoryHistoryPane(
                      repository: widget.repository,
                      selectedCommitIds: _commitIds,
                      showPaneHeader: false,
                      includeUncommittedChanges: false,
                      onSelected: _toggleCommit,
                      onLoadMore: widget.onLoadMore,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  flex: 2,
                  child: LayoutBuilder(
                    builder: (context, constraints) => Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: RepositoryCommitChangesPane(
                            repository: widget.repository,
                            onSelected: widget.onCommitFileSelected,
                          ),
                        ),
                        if (constraints.maxWidth >= 960) ...[
                          VerticalDivider(
                            width: 1,
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                          SizedBox(
                            width: 300,
                            child: RepositoryCommitDetailsPane(
                              details: widget.repository.selectedCommit,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          child: Column(
            children: [
              Row(
                children: [
                  Text(_createSeparateFiles ? '补丁目录：' : '补丁文件：'),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _output,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _commitIds.isEmpty ? null : _browse,
                    child: const Text('浏览…'),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _createSeparateFiles,
                onChanged: (value) => setState(() {
                  _createSeparateFiles = value ?? false;
                  _output.clear();
                }),
                title: const Text('为每个提交创建独立的补丁文件（附加序号到文件名）'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
        ),
        _dialogActions(
          context,
          enabled:
              _commitIds.isNotEmpty &&
              !_includesMergeCommit &&
              _output.text.trim().isNotEmpty,
          label: '创建',
          onConfirm: () => Navigator.of(context).pop(
            _PatchCreateRequest(
              // History is displayed newest first; patches must be exported
              // oldest first so dependent changes remain applicable.
              commitIds: widget.repository.commits.reversed
                  .where((commit) => _commitIds.contains(commit.oid))
                  .map((commit) => commit.oid)
                  .toList(growable: false),
              outputPath: _output.text.trim(),
              createSeparateFiles: _createSeparateFiles,
            ),
          ),
        ),
      ],
    ),
  );
}

final class _PatchApplyDialog extends StatefulWidget {
  const _PatchApplyDialog();
  @override
  State<_PatchApplyDialog> createState() => _PatchApplyDialogState();
}

final class _PatchApplyDialogState extends State<_PatchApplyDialog> {
  final _path = TextEditingController();
  final _base = TextEditingController();
  int? _strip;
  var _checkOnly = false;
  @override
  void dispose() {
    _path.dispose();
    _base.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Git patch', extensions: ['patch', 'diff']),
      ],
    );
    if (file != null && mounted) setState(() => _path.text = file.path);
  }

  @override
  Widget build(BuildContext context) => _ResizableDialogSurface(
    layoutId: 'patchFile',
    initialSize: const Size(760, 500),
    minimumSize: const Size(560, 360),
    builder: (context, _) => Column(
      children: [
        _dialogTitle('补丁文件'),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('文件：'),
                    Expanded(
                      child: TextField(
                        controller: _path,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _browse,
                      child: const Text('浏览…'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Container(
                    alignment: Alignment.topLeft,
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: Theme.of(context).dividerColor),
                    ),
                    child: Text(_path.text.isEmpty ? '未指定补丁文件' : _path.text),
                  ),
                ),
                Row(
                  children: [
                    const Text('剥离：'),
                    DropdownButton<int?>(
                      value: _strip,
                      items: const [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text('默认（Git -p1）'),
                        ),
                        DropdownMenuItem<int?>(value: 0, child: Text('0')),
                        DropdownMenuItem<int?>(value: 1, child: Text('1')),
                        DropdownMenuItem<int?>(value: 2, child: Text('2')),
                        DropdownMenuItem<int?>(value: 3, child: Text('3')),
                      ],
                      onChanged: (value) => setState(() => _strip = value),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: TextField(
                        controller: _base,
                        decoration: const InputDecoration(
                          labelText: '基础路径',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    Checkbox(
                      value: _checkOnly,
                      onChanged: (value) =>
                          setState(() => _checkOnly = value ?? false),
                    ),
                    const Text('试运行'),
                  ],
                ),
              ],
            ),
          ),
        ),
        _dialogActions(
          context,
          enabled: _path.text.trim().isNotEmpty,
          label: _checkOnly ? '检查' : '应用',
          onConfirm: () => Navigator.of(context).pop(
            _PatchApplyRequest(
              patchPath: _path.text.trim(),
              stripLevel: _strip,
              basePath: _base.text.trim(),
              checkOnly: _checkOnly,
            ),
          ),
        ),
      ],
    ),
  );
}

/// 中文：创建弹窗标题区，使用设计规范的 title 字号（15/20，600），不加底色。
/// English: Builds a dialog title area in the design-system `title` style
/// (15/20, 600) without a tinted band.
Widget _dialogTitle(String title) => Container(
  width: double.infinity,
  padding: const EdgeInsets.fromLTRB(
    GitDesktopSpace.s24,
    GitDesktopSpace.s24,
    GitDesktopSpace.s24,
    GitDesktopSpace.s8,
  ),
  child: Text(
    title,
    style: const TextStyle(
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w600,
    ),
  ),
);
Widget _dialogActions(
  BuildContext context, {
  required bool enabled,
  required String label,
  required VoidCallback onConfirm,
}) => Padding(
  // Leave a clear interior margin for the bottom-corner resize targets.
  padding: const EdgeInsets.fromLTRB(14, 14, 30, 30),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      const SizedBox(width: 8),
      FilledButton(onPressed: enabled ? onConfirm : null, child: Text(label)),
    ],
  ),
);

enum _StashManagerAction { create, apply, pop, drop }

final class _StashManagerResult {
  const _StashManagerResult(this.kind, {this.entry});

  final _StashManagerAction kind;
  final GitStashEntry? entry;
}

final class _CreateStashOptions {
  const _CreateStashOptions({required this.message, required this.keepIndex});

  final String message;
  final bool keepIndex;
}

class _StashManagerDialog extends StatelessWidget {
  const _StashManagerDialog({required this.stashes});

  final List<GitStashEntry> stashes;

  /// 中文：使用当前界面语言格式化贮藏创建时间。
  /// English: Formats a stash creation time with the current UI locale.
  String _timestamp(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(local)} '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  /// 中文：构建贮藏管理面板。
  /// English: Builds the stash management panel.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('贮藏'),
      content: SizedBox(
        width: 680,
        height: 360,
        child: stashes.isEmpty
            ? const Center(child: Text('没有已贮藏的改动。\n可创建贮藏以暂时清空当前工作区。'))
            : ListView.separated(
                itemCount: stashes.length,
                separatorBuilder: (BuildContext context, int index) =>
                    const Divider(height: 1),
                itemBuilder: (BuildContext context, int index) {
                  final entry = stashes[index];
                  final message = entry.message.trim().isEmpty
                      ? '未命名贮藏'
                      : entry.message;
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: Icon(GitDesktopIcons.stash, color: colors.primary),
                    title: Text(
                      message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${entry.reference} · ${_timestamp(context, entry.createdAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: PopupMenuButton<_StashManagerAction>(
                      tooltip: '贮藏操作',
                      onSelected: (action) => Navigator.of(
                        context,
                      ).pop(_StashManagerResult(action, entry: entry)),
                      itemBuilder: (BuildContext context) => const [
                        PopupMenuItem(
                          value: _StashManagerAction.apply,
                          child: ListTile(
                            dense: true,
                            leading: Icon(GitDesktopIcons.stashApply),
                            title: Text('恢复并保留'),
                          ),
                        ),
                        PopupMenuItem(
                          value: _StashManagerAction.pop,
                          child: ListTile(
                            dense: true,
                            leading: Icon(GitDesktopIcons.stashPop),
                            title: Text('恢复并弹出'),
                          ),
                        ),
                        PopupMenuItem(
                          value: _StashManagerAction.drop,
                          child: ListTile(
                            dense: true,
                            leading: Icon(GitDesktopIcons.delete),
                            title: Text('删除贮藏'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(
            context,
          ).pop(const _StashManagerResult(_StashManagerAction.create)),
          icon: const Icon(GitDesktopIcons.add),
          label: const Text('创建贮藏'),
        ),
      ],
    );
  }
}

class _CreateStashDialog extends StatefulWidget {
  const _CreateStashDialog();

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  State<_CreateStashDialog> createState() => _CreateStashDialogState();
}

class _CreateStashDialogState extends State<_CreateStashDialog> {
  final _messageController = TextEditingController();
  var _keepIndex = false;

  /// 中文：释放当前对象持有的文本控制器。
  /// English: Disposes the text controller owned by this dialog.
  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  /// 中文：提交当前创建选项并关闭对话框，不在界面层直接执行 Git。
  /// English: Returns the selected create options without running Git in the
  /// presentation layer.
  void _submit() {
    Navigator.of(context).pop(
      _CreateStashOptions(
        message: _messageController.text,
        keepIndex: _keepIndex,
      ),
    );
  }

  /// 中文：构建创建贮藏对话框。
  /// English: Builds the create-stash dialog.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: SizedBox(
        width: 500,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _keepIndex ? '将当前改动保存为贮藏，并保留暂存区内容。' : '将当前改动保存为贮藏，并恢复为干净的工作区。',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const SizedBox(width: 42, child: Text('信息：')),
                  Expanded(
                    child: SizedBox(
                      height: 28,
                      child: TextField(
                        controller: _messageController,
                        autofocus: true,
                        maxLength: 240,
                        decoration: const InputDecoration(
                          hintText: '可选',
                          counterText: '',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 42),
                child: InkWell(
                  onTap: () => setState(() => _keepIndex = !_keepIndex),
                  borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: _keepIndex,
                        onChanged: (value) =>
                            setState(() => _keepIndex = value ?? false),
                        visualDensity: VisualDensity.compact,
                      ),
                      const Text('保留暂存的变更'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 86,
                    height: 28,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 86,
                    height: 28,
                    child: FilledButton(
                      onPressed: _submit,
                      child: const Text('贮藏'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class _AddRemoteDialogResult {
  const _AddRemoteDialogResult({required this.name, required this.url});

  final String name;
  final String url;
}

/// Compact form for adding one local Git remote without contacting it.
///
/// 中文：用于添加一个本地 Git 远端的紧凑表单；提交表单不会连接远端。
final class _AddRemoteDialog extends StatefulWidget {
  const _AddRemoteDialog({required this.existingRemoteNames});

  final Set<String> existingRemoteNames;

  @override
  State<_AddRemoteDialog> createState() => _AddRemoteDialogState();
}

final class _AddRemoteDialogState extends State<_AddRemoteDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController(text: 'origin');
  final _urlController = TextEditingController();

  /// Chooses the conventional remote name when available, with a useful
  /// fallback for repositories that already have an origin.
  /// 中文：优先使用惯用远端名称；仓库已有 origin 时提供可用的备用名称。
  @override
  void initState() {
    super.initState();
    if (widget.existingRemoteNames.contains('origin')) {
      _nameController.text = widget.existingRemoteNames.contains('upstream')
          ? ''
          : 'upstream';
    }
  }

  /// Releases both form controllers owned by this dialog.
  /// 中文：释放此对话框持有的两个表单控制器。
  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  /// Validates and returns the explicit local remote configuration.
  /// 中文：校验并返回用户明确填写的本地远端配置。
  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(
      _AddRemoteDialogResult(
        name: _nameController.text.trim(),
        url: _urlController.text.trim(),
      ),
    );
  }

  /// Builds the compact name-and-URL form with its non-network impact notice.
  /// 中文：构建名称与地址表单，并明确说明该操作不会连接网络。
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('添加远程仓库'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '远端名称',
                  hintText: '例如 origin',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final name = value?.trim() ?? '';
                  if (name.isEmpty) return '请输入远端名称。';
                  if (name.startsWith('-') || name.contains(RegExp(r'\s'))) {
                    return '远端名称不能以“-”开头或包含空白字符。';
                  }
                  if (widget.existingRemoteNames.contains(name)) {
                    return '远端 $name 已存在。';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: '远端 URL',
                  hintText: 'git@example.com:owner/repository.git',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    value == null || value.trim().isEmpty ? '请输入远端 URL。' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    GitDesktopIcons.info,
                    size: 17,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '只会修改当前仓库的本地 Git 配置，不会立即连接、抓取或推送。'
                      '请勿在 URL 中填写密码、令牌或签名查询参数。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(GitDesktopIcons.remoteAdd),
          label: const Text('添加'),
        ),
      ],
    );
  }
}

final class _CommitDialogResult {
  const _CommitDialogResult({
    required this.message,
    this.pushAfterCommit = false,
    this.amend = false,
  });

  final String message;
  final bool pushAfterCommit;
  final bool amend;
}

class _CommitDialog extends ConsumerStatefulWidget {
  const _CommitDialog({
    this.scope = _CommitScope.stagedIndex,
    this.selectedChanges = const [],
  });

  final _CommitScope scope;
  final List<RepositoryChangeViewData> selectedChanges;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  ConsumerState<_CommitDialog> createState() => _CommitDialogState();
}

class _CloneDialog extends StatefulWidget {
  const _CloneDialog();

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  State<_CloneDialog> createState() => _CloneDialogState();
}

class _CloneDialogState extends State<_CloneDialog> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();

  /// 中文：释放当前对象持有的资源。
  /// English: Releases resources held by this object.
  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// 中文：提交当前表单或请求。
  /// English: Submits the current form or request.
  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_urlController.text);
    }
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('克隆仓库'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Form(
        key: _formKey,
        child: TextFormField(
          controller: _urlController,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: '远端地址',
            hintText: 'https://… 或 git@host:owner/repository.git',
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return '请输入远端地址。';
            }
            try {
              cloneRepositoryNameFromRemote(value);
              return null;
            } on Object {
              return '无法从远端地址确定仓库名称。';
            }
          },
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('下一步')),
    ],
  );
}

/// 中文：分支管理面板的两种模式。
/// English: The two modes of the branch manager.
enum BranchManagerAction { create, delete }

/// 中文：分支管理面板确认后返回的操作。
/// English: The operation confirmed in the branch manager.
final class BranchManagerResult {
  const BranchManagerResult({
    required this.action,
    this.branchName,
    this.sourceCommitId,
    this.checkout = false,
    this.localBranchNames = const [],
    this.remoteBranchNames = const [],
    this.forceLocalDelete = false,
  });

  final BranchManagerAction action;
  final String? branchName;
  final String? sourceCommitId;
  final bool checkout;
  final List<String> localBranchNames;
  final List<String> remoteBranchNames;
  final bool forceLocalDelete;
}

final class _BranchDeletionTarget {
  const _BranchDeletionTarget({
    required this.name,
    required this.isRemote,
    required this.isCurrentLocal,
  });

  final String name;
  final bool isRemote;
  final bool isCurrentLocal;

  String get key => '${isRemote ? 'remote' : 'local'}:$name';
}

/// 中文：Sourcetree 风格的新建和删除分支面板；给出 [initialCommitId] 时预选该提交。
/// English: Sourcetree-style panel to create and delete branches, with
/// [initialCommitId] preselected when given.
class BranchManagerDialog extends StatefulWidget {
  const BranchManagerDialog({
    super.key,
    required this.session,
    this.initialCommitId,
  });

  final RepositorySessionState session;
  final String? initialCommitId;

  @override
  State<BranchManagerDialog> createState() => _BranchManagerDialogState();
}

class _BranchManagerDialogState extends State<BranchManagerDialog> {
  late final TextEditingController _nameController;
  final _selectedDeletionKeys = <String>{};
  String? _selectedCommitId;
  BranchManagerAction _action = BranchManagerAction.create;
  bool _useSpecifiedCommit = false;
  bool _checkout = true;
  bool _forceLocalDelete = false;

  RepositorySessionState get session => widget.session;

  String get _currentBranch {
    final branch = session.status?.branch;
    if (branch?.isDetached == true) {
      final objectId = branch?.objectId ?? '当前提交';
      return 'HEAD ${objectId.length > 12 ? objectId.substring(0, 12) : objectId}';
    }
    return branch?.head ?? '未创建提交';
  }

  List<_BranchDeletionTarget> get _deletionTargets {
    final current = session.status?.branch.head;
    return [
      for (final branch in session.localBranches)
        _BranchDeletionTarget(
          name: branch.name,
          isRemote: false,
          isCurrentLocal: branch.name == current,
        ),
      for (final branch in session.remoteBranches)
        _BranchDeletionTarget(
          name: branch.name,
          isRemote: true,
          isCurrentLocal: false,
        ),
    ];
  }

  /// 中文：初始化分支管理表单的默认分支选择。
  /// English: Initializes the branch manager's default branch selection.
  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    final initialCommitId = widget.initialCommitId;
    if (initialCommitId != null &&
        session.commits.any((commit) => commit.objectId == initialCommitId)) {
      _useSpecifiedCommit = true;
      _selectedCommitId = initialCommitId;
    }
  }

  /// 中文：释放分支管理表单控制器。
  /// English: Releases the branch manager form controller.
  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// 中文：校验并返回分支管理操作结果。
  /// English: Validates and returns the branch manager operation result.
  void _submit() {
    if (!_canSubmit) return;
    final branchName = _nameController.text.trim();
    final targets = _deletionTargets
        .where((target) => _selectedDeletionKeys.contains(target.key))
        .toList(growable: false);
    Navigator.of(context).pop(
      BranchManagerResult(
        action: _action,
        branchName: _action == BranchManagerAction.create ? branchName : null,
        sourceCommitId: _useSpecifiedCommit ? _selectedCommitId : null,
        checkout: _action == BranchManagerAction.create && _checkout,
        localBranchNames: [
          for (final target in targets)
            if (!target.isRemote) target.name,
        ],
        remoteBranchNames: [
          for (final target in targets)
            if (target.isRemote) target.name,
        ],
        forceLocalDelete: _forceLocalDelete,
      ),
    );
  }

  /// 中文：构建带动画状态切换的创建/删除模式按钮。
  /// English: Builds an animated create/delete mode button.
  Widget _modeButton(
    BuildContext context, {
    required BranchManagerAction action,
    required IconData icon,
    required String label,
    required Color accent,
  }) {
    final selected = _action == action;
    return InkWell(
      key: ValueKey<String>('branch-manager-tab-$action'),
      onTap: () => setState(() => _action = action),
      borderRadius: BorderRadius.circular(GitDesktopRadius.md),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: .10) : Colors.transparent,
          borderRadius: BorderRadius.circular(GitDesktopRadius.md),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: selected ? accent : null),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected ? accent : null,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 中文：判断输入的名称是否与现有本地分支重复。
  /// English: Whether the entered name matches an existing local branch.
  bool get _nameExists => session.localBranches.any(
    (branch) => branch.name == _nameController.text.trim(),
  );

  /// 中文：判断当前模式的输入是否足以提交。
  /// English: Whether the current mode has enough input to submit.
  bool get _canSubmit => switch (_action) {
    BranchManagerAction.create =>
      _nameController.text.trim().isNotEmpty &&
          !_nameExists &&
          (!_useSpecifiedCommit || _selectedCommitId != null),
    BranchManagerAction.delete => _selectedDeletionKeys.isNotEmpty,
  };

  /// 中文：构建新建分支表单。
  /// English: Builds the create-branch form.
  Widget _buildCreate(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = GitDesktopColors.of(context);
    final name = _nameController.text.trim();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        GitDesktopSpace.s24,
        GitDesktopSpace.s16,
        GitDesktopSpace.s24,
        GitDesktopSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('当前分支', style: theme.textTheme.bodySmall),
          const SizedBox(height: GitDesktopSpace.s4),
          Container(
            padding: const EdgeInsets.all(GitDesktopSpace.s8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border.all(color: tokens.border),
              borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
            ),
            child: Text(_currentBranch, style: theme.textTheme.bodyMedium),
          ),
          const SizedBox(height: GitDesktopSpace.s12),
          _RefDialogRow(
            label: '新分支：',
            child: TextField(
              key: const ValueKey<String>('branch-manager-name'),
              controller: _nameController,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(height: GitDesktopSpace.s4),
          _RefDialogRow(
            child: Text(
              name.isEmpty
                  ? '预览'
                  : _nameExists
                  ? '分支 $name 已存在。'
                  : name,
              key: const ValueKey<String>('branch-manager-preview'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: _nameExists ? tokens.danger : tokens.textMuted,
              ),
            ),
          ),
          const SizedBox(height: GitDesktopSpace.s8),
          _RefDialogRow(
            label: '提交：',
            child: _CommitSourceField(
              commits: session.commits,
              specified: _useSpecifiedCommit,
              objectId: _selectedCommitId,
              onChanged: (specified, objectId) => setState(() {
                _useSpecifiedCommit = specified;
                _selectedCommitId = objectId;
              }),
            ),
          ),
          const SizedBox(height: GitDesktopSpace.s4),
          _RefDialogRow(
            child: CheckboxListTile(
              value: _checkout,
              onChanged: (value) => setState(() => _checkout = value ?? false),
              dense: true,
              horizontalTitleGap: GitDesktopSpace.s4,
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('检出新分支'),
            ),
          ),
        ],
      ),
    );
  }

  /// 中文：构建安全删除分支表单。
  /// English: Builds the safe-delete branch form.
  Widget _buildDelete(BuildContext context) {
    final targets = _deletionTargets;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('选择您想要删除的分支：', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 8),
          Container(
            height: 198,
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
            ),
            child: Column(
              children: [
                Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: const Row(
                    children: [
                      SizedBox(width: 20),
                      Expanded(child: Text('分支名称')),
                      SizedBox(width: 92, child: Text('类型')),
                    ],
                  ),
                ),
                Expanded(
                  child: targets.isEmpty
                      ? const Center(child: Text('没有可删除的分支。'))
                      : ListView.builder(
                          itemCount: targets.length,
                          itemBuilder: (context, index) {
                            final target = targets[index];
                            final disabled = target.isCurrentLocal;
                            final selected = _selectedDeletionKeys.contains(
                              target.key,
                            );
                            return InkWell(
                              onTap: disabled
                                  ? null
                                  : () => setState(() {
                                      if (selected) {
                                        _selectedDeletionKeys.remove(
                                          target.key,
                                        );
                                      } else {
                                        _selectedDeletionKeys.add(target.key);
                                      }
                                    }),
                              child: SizedBox(
                                height: 27,
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 36,
                                      child: Checkbox(
                                        value: selected,
                                        onChanged: disabled
                                            ? null
                                            : (value) => setState(() {
                                                if (value ?? false) {
                                                  _selectedDeletionKeys.add(
                                                    target.key,
                                                  );
                                                } else {
                                                  _selectedDeletionKeys.remove(
                                                    target.key,
                                                  );
                                                }
                                              }),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        target.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: disabled
                                            ? Theme.of(
                                                context,
                                              ).textTheme.bodySmall?.copyWith(
                                                color: Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant,
                                              )
                                            : Theme.of(
                                                context,
                                              ).textTheme.bodySmall,
                                      ),
                                    ),
                                    SizedBox(
                                      width: 92,
                                      child: Text(
                                        target.isRemote ? 'Remote' : 'Local',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            key: const ValueKey<String>('branch-manager-force-delete'),
            value: _forceLocalDelete,
            onChanged: (value) =>
                setState(() => _forceLocalDelete = value ?? false),
            dense: true,
            horizontalTitleGap: GitDesktopSpace.s4,
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('忽略合并状态强行删除'),
          ),
          Text(
            '当前检出的本地分支不能删除。远端分支会从对应远端删除。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// 中文：构建带 AnimatedSwitcher 的分支管理面板。
  /// English: Builds the branch manager with an AnimatedSwitcher.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      key: const ValueKey<String>('branch-manager-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.lg),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 540),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              color: colors.surfaceContainerLow,
              child: Row(
                children: [
                  Text(
                    _action == BranchManagerAction.create ? '新建分支' : '删除分支',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  _modeButton(
                    context,
                    action: BranchManagerAction.create,
                    icon: GitDesktopIcons.branch,
                    label: '新建分支',
                    accent: colors.primary,
                  ),
                  const SizedBox(width: 3),
                  _modeButton(
                    context,
                    action: BranchManagerAction.delete,
                    icon: GitDesktopIcons.delete,
                    label: '删除分支',
                    accent: colors.error,
                  ),
                ],
              ),
            ),
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(.04, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: _action == BranchManagerAction.create
                    ? KeyedSubtree(
                        key: const ValueKey<String>(
                          'branch-manager-create-view',
                        ),
                        child: _buildCreate(context),
                      )
                    : KeyedSubtree(
                        key: const ValueKey<String>(
                          'branch-manager-delete-view',
                        ),
                        child: _buildDelete(context),
                      ),
              ),
            ),
            _RefDialogActions(
              cancelKey: const ValueKey<String>('branch-manager-cancel'),
              submitKey: ValueKey<String>(
                _action == BranchManagerAction.create
                    ? 'branch-manager-create'
                    : 'branch-manager-delete',
              ),
              label: _action == BranchManagerAction.create ? '创建分支' : '删除分支',
              destructive: _action == BranchManagerAction.delete,
              onSubmit: _canSubmit ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 中文：标签面板的两种模式。
/// English: The two modes of the tag panel.
enum TagDialogMode { create, delete }

/// 中文：标签面板确认后返回的操作。
/// English: The operation confirmed in the tag panel.
sealed class TagDialogResult {
  const TagDialogResult();
}

final class CreateTagDialogResult extends TagDialogResult {
  const CreateTagDialogResult(this.options);

  final GitCreateTagOptions options;
}

final class DeleteTagDialogResult extends TagDialogResult {
  const DeleteTagDialogResult(this.options);

  final GitDeleteTagOptions options;
}

/// Sourcetree-style tag manager. New tags target the working-copy parent unless
/// [initialCommitId] preselects a historical commit.
///
/// 中文：Sourcetree 风格的标签管理面板；新标签默认指向工作副本父节点，给出
/// [initialCommitId] 时预选该历史提交，删除始终另行确认。
class TagDialog extends StatefulWidget {
  const TagDialog({super.key, required this.session, this.initialCommitId});

  final RepositorySessionState session;
  final String? initialCommitId;

  @override
  State<TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends State<TagDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _annotationController;
  String? _specifiedCommitId;
  TagDialogMode _mode = TagDialogMode.create;
  bool _useSpecifiedCommit = false;
  bool _pushTag = false;
  bool _showAdvanced = false;
  bool _annotated = false;
  String? _remoteName;
  String? _deleteTagName;
  bool _deleteRemote = false;
  String? _deleteRemoteName;

  RepositorySessionState get session => widget.session;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _annotationController = TextEditingController();
    final initialCommitId = widget.initialCommitId;
    if (initialCommitId != null &&
        session.commits.any((commit) => commit.objectId == initialCommitId)) {
      _useSpecifiedCommit = true;
      _specifiedCommitId = initialCommitId;
    }
    _remoteName = _defaultRemote;
    _deleteRemoteName = _defaultRemote;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _annotationController.dispose();
    super.dispose();
  }

  String? get _defaultRemote {
    if (session.remoteNames.contains('origin')) return 'origin';
    return session.remoteNames.firstOrNull;
  }

  /// 中文：返回新标签指向的提交；指定的提交无效时为空。
  /// English: Returns the commit the new tag targets, or null when the
  /// specified commit is not valid.
  String? get _targetCommitId => _useSpecifiedCommit
      ? _specifiedCommitId
      : session.status?.branch.objectId;

  /// 中文：判断输入的名称是否与现有标签重复。
  /// English: Whether the entered name matches an existing tag.
  bool get _nameExists =>
      session.tags.any((tag) => tag.name == _nameController.text.trim());

  /// 中文：判断当前模式的输入是否足以提交。
  /// English: Whether the current mode has enough input to submit.
  bool get _canSubmit => switch (_mode) {
    TagDialogMode.create =>
      _nameController.text.trim().isNotEmpty &&
          !_nameExists &&
          _targetCommitId != null &&
          (!_pushTag || _remoteName != null),
    TagDialogMode.delete =>
      _deleteTagName != null && (!_deleteRemote || _deleteRemoteName != null),
  };

  /// 中文：校验并返回新标签的选项。
  /// English: Validates and returns the options for the new tag.
  void _submitCreate() {
    final objectId = _targetCommitId;
    if (!_canSubmit || objectId == null) return;
    final name = _nameController.text.trim();
    Navigator.of(context).pop(
      CreateTagDialogResult(
        GitCreateTagOptions(
          name: name,
          objectId: objectId,
          annotation: _annotated ? _annotationController.text : null,
          isAnnotated: _annotated,
          pushRemoteName: _pushTag ? _remoteName : null,
        ),
      ),
    );
  }

  void _submitDelete() {
    final name = _deleteTagName;
    if (name == null || (_deleteRemote && _deleteRemoteName == null)) return;
    Navigator.of(context).pop(
      DeleteTagDialogResult(
        GitDeleteTagOptions(
          name: name,
          deleteRemoteName: _deleteRemote ? _deleteRemoteName : null,
        ),
      ),
    );
  }

  Widget _modeButton({
    required TagDialogMode mode,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final selected = _mode == mode;
    return InkWell(
      key: ValueKey<String>('tag-dialog-tab-$mode'),
      borderRadius: BorderRadius.circular(GitDesktopRadius.md),
      onTap: () => setState(() => _mode = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: .10) : Colors.transparent,
          borderRadius: BorderRadius.circular(GitDesktopRadius.md),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: selected ? color : null),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected ? color : null,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _remotePicker({
    required String? value,
    required ValueChanged<String?> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: value,
    isDense: true,
    decoration: const InputDecoration(
      border: OutlineInputBorder(),
      isDense: true,
    ),
    items: [
      for (final remote in session.remoteNames)
        DropdownMenuItem(value: remote, child: Text(remote)),
    ],
    onChanged: onChanged,
  );

  /// 中文：构建添加标签表单。
  /// English: Builds the add-tag form.
  Widget _buildCreate() {
    final theme = Theme.of(context);
    final tokens = GitDesktopColors.of(context);
    return SingleChildScrollView(
      key: const ValueKey<String>('tag-dialog-create-view'),
      padding: const EdgeInsets.fromLTRB(
        GitDesktopSpace.s24,
        GitDesktopSpace.s16,
        GitDesktopSpace.s24,
        GitDesktopSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RefDialogRow(
            label: '标签名称：',
            child: TextField(
              key: const ValueKey<String>('tag-dialog-name'),
              controller: _nameController,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submitCreate(),
              decoration: InputDecoration(
                suffixIcon: session.tags.isEmpty
                    ? null
                    : PopupMenuButton<String>(
                        key: const ValueKey<String>('tag-dialog-existing'),
                        tooltip: '从现有标签名开始填写',
                        padding: EdgeInsets.zero,
                        icon: const Icon(GitDesktopIcons.chevronDown, size: 16),
                        itemBuilder: (context) => [
                          for (final tag in session.tags)
                            PopupMenuItem(
                              value: tag.name,
                              child: Text(tag.name),
                            ),
                        ],
                        onSelected: (name) => setState(
                          () => _nameController.value = TextEditingValue(
                            text: name,
                            selection: TextSelection.collapsed(
                              offset: name.length,
                            ),
                          ),
                        ),
                      ),
                suffixIconConstraints: const BoxConstraints(
                  maxHeight: GitDesktopSize.controlMd,
                ),
              ),
            ),
          ),
          if (_nameExists) ...[
            const SizedBox(height: GitDesktopSpace.s4),
            _RefDialogRow(
              child: Text(
                '标签 ${_nameController.text.trim()} 已存在。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.danger,
                ),
              ),
            ),
          ],
          const SizedBox(height: GitDesktopSpace.s8),
          _RefDialogRow(
            label: '提交：',
            child: _CommitSourceField(
              commits: session.commits,
              specified: _useSpecifiedCommit,
              objectId: _specifiedCommitId,
              onChanged: (specified, objectId) => setState(() {
                _useSpecifiedCommit = specified;
                _specifiedCommitId = objectId;
              }),
            ),
          ),
          const SizedBox(height: GitDesktopSpace.s8),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  key: const ValueKey<String>('tag-dialog-push'),
                  value: _pushTag,
                  onChanged: session.remoteNames.isEmpty
                      ? null
                      : (value) => setState(() => _pushTag = value ?? false),
                  dense: true,
                  horizontalTitleGap: GitDesktopSpace.s4,
                  visualDensity: const VisualDensity(
                    horizontal: -4,
                    vertical: -4,
                  ),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('推送标签：'),
                ),
              ),
              const SizedBox(width: GitDesktopSpace.s8),
              Expanded(
                flex: 2,
                child: session.remoteNames.isEmpty
                    ? Text(
                        '当前仓库没有已配置的远端。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.textMuted,
                        ),
                      )
                    : _remotePicker(
                        value: _remoteName,
                        onChanged: (value) =>
                            setState(() => _remoteName = value),
                      ),
              ),
            ],
          ),
          InkWell(
            key: const ValueKey<String>('tag-dialog-advanced'),
            onTap: () => setState(() => _showAdvanced = !_showAdvanced),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(
                    _showAdvanced
                        ? GitDesktopIcons.chevronDown
                        : GitDesktopIcons.chevronRight,
                    size: 18,
                  ),
                  const SizedBox(width: 4),
                  const Text('高级选项'),
                ],
              ),
            ),
          ),
          if (_showAdvanced) ...[
            CheckboxListTile(
              value: _annotated,
              onChanged: (value) => setState(() => _annotated = value ?? false),
              dense: true,
              horizontalTitleGap: GitDesktopSpace.s4,
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('创建附注标签'),
            ),
            if (_annotated)
              TextField(
                key: const ValueKey<String>('tag-dialog-annotation'),
                controller: _annotationController,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '标签说明（可选）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildDelete() {
    return SingleChildScrollView(
      key: const ValueKey<String>('tag-dialog-delete-view'),
      padding: const EdgeInsets.fromLTRB(
        GitDesktopSpace.s24,
        GitDesktopSpace.s16,
        GitDesktopSpace.s24,
        GitDesktopSpace.s8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey<String>('tag-dialog-delete-name'),
            initialValue: _deleteTagName,
            isDense: true,
            decoration: const InputDecoration(
              labelText: '本地标签',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final tag in session.tags)
                DropdownMenuItem(
                  value: tag.name,
                  child: Text(tag.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _deleteTagName = value),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            value: _deleteRemote,
            onChanged: session.remoteNames.isEmpty
                ? null
                : (value) => setState(() => _deleteRemote = value ?? false),
            dense: true,
            horizontalTitleGap: GitDesktopSpace.s4,
            visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('同时删除远端标签'),
          ),
          if (_deleteRemote)
            Padding(
              padding: const EdgeInsets.only(left: 32, bottom: 8),
              child: _remotePicker(
                value: _deleteRemoteName,
                onChanged: (value) => setState(() => _deleteRemoteName = value),
              ),
            ),
          Text(
            _deleteRemote
                ? '删除会同时影响已选择远端的协作者。下一步会要求确认。'
                : '删除本地标签不会删除远端同名标签。下一步会要求确认。',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      key: const ValueKey<String>('tag-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.lg),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490, maxHeight: 545),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              color: colors.surfaceContainerLow,
              child: Row(
                children: [
                  Text(
                    _mode == TagDialogMode.create ? '添加标签' : '删除标签',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  _modeButton(
                    mode: TagDialogMode.create,
                    icon: GitDesktopIcons.tag,
                    label: '添加标签',
                    color: colors.primary,
                  ),
                  const SizedBox(width: 3),
                  _modeButton(
                    mode: TagDialogMode.delete,
                    icon: GitDesktopIcons.delete,
                    label: '删除标签',
                    color: colors.error,
                  ),
                ],
              ),
            ),
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _mode == TagDialogMode.create
                    ? _buildCreate()
                    : _buildDelete(),
              ),
            ),
            _RefDialogActions(
              submitKey: ValueKey<String>(
                _mode == TagDialogMode.create
                    ? 'tag-dialog-create'
                    : 'tag-dialog-delete',
              ),
              label: _mode == TagDialogMode.create ? '添加' : '删除标签',
              destructive: _mode == TagDialogMode.delete,
              onSubmit: !_canSubmit
                  ? null
                  : _mode == TagDialogMode.create
                  ? _submitCreate
                  : _submitDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// 中文：分支和标签面板共用的表单行，左侧标签右对齐；没有标签时内容仍与上一行对齐。
/// English: Form row shared by the branch and tag panels with a right-aligned
/// label; without a label the content still lines up with the row above.
class _RefDialogRow extends StatelessWidget {
  const _RefDialogRow({this.label, required this.child});

  final String? label;
  final Widget child;

  /// 中文：构建标签列和内容列。
  /// English: Builds the label and content columns.
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(68),
          child: label == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: GitDesktopSpace.s4),
                  child: Text(
                    label!,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
        ),
        const SizedBox(width: GitDesktopSpace.s8),
        Expanded(child: child),
      ],
    );
  }
}

/// 中文：分支和标签面板共用的底部按钮行，取消在左、确认在右。
/// English: Footer shared by the branch and tag panels, with Cancel before the
/// confirming button.
class _RefDialogActions extends StatelessWidget {
  const _RefDialogActions({
    this.cancelKey,
    required this.submitKey,
    required this.label,
    required this.destructive,
    required this.onSubmit,
  });

  final Key? cancelKey;
  final Key submitKey;
  final String label;
  final bool destructive;
  final VoidCallback? onSubmit;

  /// 中文：构建按钮行；删除操作使用危险色。
  /// English: Builds the footer, using the danger color for deletions.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        GitDesktopSpace.s24,
        GitDesktopSpace.s8,
        GitDesktopSpace.s24,
        GitDesktopSpace.s16,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          OutlinedButton(
            key: cancelKey,
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          const SizedBox(width: GitDesktopSpace.s8),
          FilledButton(
            key: submitKey,
            onPressed: onSubmit,
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: colors.error,
                    foregroundColor: colors.onError,
                  )
                : null,
            child: Text(label),
          ),
        ],
      ),
    );
  }
}

/// 中文：选择工作副本父节点或指定提交。输入的 ID 必须唯一匹配一个已加载提交，
/// 否则 [onChanged] 收到空 ID。
///
/// English: Chooses the working-copy parent or a specified commit. A typed ID
/// must match exactly one loaded commit; otherwise [onChanged] receives null.
class _CommitSourceField extends StatefulWidget {
  const _CommitSourceField({
    required this.commits,
    required this.specified,
    required this.objectId,
    required this.onChanged,
  });

  final List<GitCommit> commits;
  final bool specified;
  final String? objectId;
  final void Function(bool specified, String? objectId) onChanged;

  @override
  State<_CommitSourceField> createState() => _CommitSourceFieldState();
}

class _CommitSourceFieldState extends State<_CommitSourceField> {
  late final _idController = TextEditingController(
    text: widget.objectId == null ? '' : _shortId(widget.objectId!),
  );

  /// 中文：释放提交 ID 输入控制器。
  /// English: Releases the commit ID input controller.
  @override
  void dispose() {
    _idController.dispose();
    super.dispose();
  }

  /// 中文：返回用于显示的短提交 ID。
  /// English: Returns the short commit ID used for display.
  String _shortId(String objectId) =>
      objectId.length > 12 ? objectId.substring(0, 12) : objectId;

  /// 中文：把至少 4 位的 ID 前缀解析为唯一的已加载提交。
  /// English: Resolves an ID prefix of at least four characters to exactly one
  /// loaded commit.
  String? _resolve(String input) {
    final prefix = input.trim().toLowerCase();
    if (prefix.length < 4) return null;
    final matches = widget.commits
        .where((commit) => commit.objectId.startsWith(prefix))
        .take(2)
        .toList(growable: false);
    return matches.length == 1 ? matches.single.objectId : null;
  }

  /// 中文：打开已加载提交的选择器，并切换到指定的提交。
  /// English: Opens the loaded-commit picker and switches to the choice.
  Future<void> _pick() async {
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => _CommitBasePicker(commits: widget.commits),
    );
    if (!mounted || selected == null) return;
    _idController.text = _shortId(selected);
    widget.onChanged(true, selected);
  }

  /// 中文：构建一个提交来源单选项。
  /// English: Builds one commit-source radio option.
  Widget _radio({required bool specified, required String label}) {
    final selected = widget.specified == specified;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        onTap: () => widget.onChanged(
          specified,
          specified ? _resolve(_idController.text) : null,
        ),
        borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: GitDesktopSpace.s4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? GitDesktopIcons.radioOn : GitDesktopIcons.radioOff,
                size: 18,
                color: selected ? Theme.of(context).colorScheme.primary : null,
              ),
              const SizedBox(width: GitDesktopSpace.s4),
              Text(label),
            ],
          ),
        ),
      ),
    );
  }

  /// 中文：构建来源单选、提交 ID 输入和选择按钮，并提示匹配结果。
  /// English: Builds the source radios, commit ID input and picker button, with
  /// feedback about the match.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = GitDesktopColors.of(context);
    final matched = widget.commits
        .where((commit) => commit.objectId == widget.objectId)
        .firstOrNull;
    final showsFeedback =
        widget.specified && _idController.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _radio(specified: false, label: '工作副本父节点'),
        _radio(specified: true, label: '指定的提交：'),
        Padding(
          padding: const EdgeInsets.only(left: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: TextField(
                        key: const ValueKey<String>('commit-source-id'),
                        controller: _idController,
                        onChanged: (value) =>
                            widget.onChanged(true, _resolve(value)),
                      ),
                    ),
                  ),
                  const SizedBox(width: GitDesktopSpace.s8),
                  OutlinedButton(
                    key: const ValueKey<String>('commit-source-pick'),
                    onPressed: widget.commits.isEmpty ? null : _pick,
                    child: const Text('选择…'),
                  ),
                ],
              ),
              if (showsFeedback)
                Padding(
                  padding: const EdgeInsets.only(top: GitDesktopSpace.s4),
                  child: Text(
                    matched?.subject ?? '请输入能唯一匹配已加载历史的提交 ID。',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: matched == null ? tokens.danger : tokens.textMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CommitBasePicker extends StatelessWidget {
  const _CommitBasePicker({required this.commits, this.title = '选择提交基点'});

  final List<GitCommit> commits;
  final String title;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        height: 380,
        child: commits.isEmpty
            ? const Center(child: Text('暂无可用提交。'))
            : ListView.builder(
                itemCount: commits.length,
                itemBuilder: (context, index) {
                  final commit = commits[index];
                  final shortId = commit.objectId.length > 8
                      ? commit.objectId.substring(0, 8)
                      : commit.objectId;
                  return ListTile(
                    key: ValueKey<String>('branch-base-${commit.objectId}'),
                    dense: true,
                    leading: const Icon(GitDesktopIcons.commit, size: 18),
                    title: Text(
                      commit.subject.isEmpty ? '（无提交标题）' : commit.subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(shortId),
                    onTap: () => Navigator.of(context).pop(commit.objectId),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class _FetchDialog extends StatefulWidget {
  const _FetchDialog();

  @override
  State<_FetchDialog> createState() => _FetchDialogState();
}

class _FetchDialogState extends State<_FetchDialog> {
  bool _fetchAllRemotes = true;
  bool _pruneDeletedTrackingBranches = false;
  bool _fetchAllTags = false;

  /// 中文：返回当前抓取范围和附加选项。
  /// English: Returns the selected fetch scope and additional options.
  void _submit() {
    Navigator.of(context).pop(
      GitFetchOptions(
        fetchAllRemotes: _fetchAllRemotes,
        pruneDeletedTrackingBranches: _pruneDeletedTrackingBranches,
        fetchAllTags: _fetchAllTags,
      ),
    );
  }

  /// 中文：构建紧凑的抓取选项行。
  /// English: Builds one compact fetch option row.
  Widget _optionRow({
    required bool value,
    required ValueChanged<bool> onChanged,
    required String label,
  }) {
    return SizedBox(
      height: 26,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Row(
          children: [
            Checkbox(
              value: value,
              visualDensity: VisualDensity.compact,
              onChanged: (next) => onChanged(next ?? false),
            ),
            Expanded(child: Text(label)),
          ],
        ),
      ),
    );
  }

  /// 中文：构建抓取配置弹框。
  /// English: Builds the fetch configuration dialog.
  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GitDesktopRadius.lg),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _optionRow(
                value: _fetchAllRemotes,
                onChanged: (value) => setState(() => _fetchAllRemotes = value),
                label: '抓取所有远端更新',
              ),
              _optionRow(
                value: _pruneDeletedTrackingBranches,
                onChanged: (value) =>
                    setState(() => _pruneDeletedTrackingBranches = value),
                label: '删掉在所有远端都已经不存在的跟踪（tracking）分支',
              ),
              _optionRow(
                value: _fetchAllTags,
                onChanged: (value) => setState(() => _fetchAllTags = value),
                label: '抓取并在本地存储所有标签',
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(onPressed: _submit, child: const Text('确定')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreateBranchDialog extends StatefulWidget {
  const _CreateBranchDialog({this.sourceBranch});

  final String? sourceBranch;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  State<_CreateBranchDialog> createState() => _CreateBranchDialogState();
}

class _CreateBranchDialogState extends State<_CreateBranchDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  /// 中文：释放当前对象持有的资源。
  /// English: Releases resources held by this object.
  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// 中文：提交当前表单或请求。
  /// English: Submits the current form or request.
  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    Navigator.of(context).pop(_nameController.text);
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final sourceBranch = widget.sourceBranch;
    return AlertDialog(
      title: Text(sourceBranch == null ? '创建本地分支' : '从分支创建本地分支'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Form(
          key: _formKey,
          child: TextFormField(
            controller: _nameController,
            autofocus: true,
            decoration: InputDecoration(
              border: OutlineInputBorder(),
              hintText: '例如 feature/new-workflow',
              labelText: '分支名称',
              helperText: sourceBranch == null
                  ? '分支将从当前 HEAD 创建，不会切换工作区。'
                  : '分支将从 $sourceBranch 创建，不会切换工作区。',
            ),
            validator: (String? value) {
              if (value == null || value.trim().isEmpty) {
                return '请输入分支名称。';
              }
              return null;
            },
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(GitDesktopIcons.branch),
          label: const Text('创建'),
        ),
      ],
    );
  }
}

class RenameBranchDialog extends StatefulWidget {
  const RenameBranchDialog({super.key, required this.oldName});

  final String oldName;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  State<RenameBranchDialog> createState() => _RenameBranchDialogState();
}

class _RenameBranchDialogState extends State<RenameBranchDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController = TextEditingController(
    text: widget.oldName,
  );

  /// 中文：初始化名称并默认全选，输入后即可直接替换旧分支名。
  /// English: Initializes and selects the complete name so typing immediately
  /// replaces the old branch name.
  @override
  void initState() {
    super.initState();
    _nameController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _nameController.text.length,
    );
  }

  /// 中文：释放当前对象持有的资源。
  /// English: Releases resources held by this object.
  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// 中文：验证新分支名称后关闭对话框。
  /// English: Validates the new branch name and closes the dialog.
  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.of(context).pop(_nameController.text);
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('rename-branch-dialog'),
      title: const Text('重命名分支'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('新分支名称：'),
              const SizedBox(height: 7),
              TextFormField(
                key: const ValueKey<String>('rename-branch-name'),
                controller: _nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入分支名称。';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 7),
              Text(
                '不会覆盖已有分支，名称仍由 Git 校验。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('rename-branch-confirm'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}

final class DeleteLocalBranchDialogResult {
  const DeleteLocalBranchDialogResult({
    required this.force,
    required this.deleteRemote,
  });

  final bool force;
  final bool deleteRemote;
}

class DeleteLocalBranchDialog extends StatefulWidget {
  const DeleteLocalBranchDialog({
    super.key,
    required this.branchName,
    required this.remoteBranchName,
  });

  final String branchName;
  final String? remoteBranchName;

  /// 中文：创建删除分支确认弹窗的状态对象。
  /// English: Creates the state for the branch-deletion confirmation dialog.
  @override
  State<DeleteLocalBranchDialog> createState() =>
      _DeleteLocalBranchDialogState();
}

class _DeleteLocalBranchDialogState extends State<DeleteLocalBranchDialog> {
  bool _force = false;
  bool _deleteRemote = false;

  /// 中文：返回用户明确确认的本地强制删除和远端删除范围。
  /// English: Returns the explicitly confirmed local force-delete and remote
  /// deletion scope.
  void _submit() {
    Navigator.of(context).pop(
      DeleteLocalBranchDialogResult(force: _force, deleteRemote: _deleteRemote),
    );
  }

  /// 中文：构建接近 Sourcetree 信息层级的删除分支确认弹窗。
  /// English: Builds a branch-deletion confirmation dialog with a
  /// Sourcetree-like information hierarchy.
  @override
  Widget build(BuildContext context) {
    final remoteBranchName = widget.remoteBranchName;
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const ValueKey<String>('delete-branch-dialog'),
      title: const Text('确认删除分支'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('您确定要删除以下分支吗？'),
            const SizedBox(height: 7),
            Text(
              widget.branchName,
              key: const ValueKey<String>('delete-branch-name'),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              key: const ValueKey<String>('delete-branch-force'),
              value: _force,
              onChanged: (value) => setState(() => _force = value ?? false),
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('强制删除'),
            ),
            CheckboxListTile(
              key: const ValueKey<String>('delete-branch-remote'),
              value: _deleteRemote,
              onChanged: remoteBranchName == null
                  ? null
                  : (value) => setState(() => _deleteRemote = value ?? false),
              dense: true,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('删除远程分支'),
              subtitle: remoteBranchName == null
                  ? const Text('此分支没有已加载的上游远程分支')
                  : Text(remoteBranchName),
            ),
            const SizedBox(height: 8),
            Text(
              _force
                  ? '强制删除会忽略合并状态，未合并提交可能无法再通过分支引用找回。'
                  : '默认使用 Git 安全删除；包含未合并提交时 Git 会拒绝。',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (_deleteRemote && remoteBranchName != null) ...[
              const SizedBox(height: 5),
              Text(
                '同时请求删除远端 $remoteBranchName，最终结果受远端权限和保护规则限制。',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('delete-branch-confirm'),
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _CommitDialogState extends ConsumerState<_CommitDialog> {
  final _formKey = GlobalKey<FormState>();
  final _messageController = TextEditingController();
  bool _pushAfterCommit = false;
  bool _amend = false;

  /// 中文：释放当前对象持有的资源。
  /// English: Releases resources held by this object.
  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  /// 中文：提交当前表单或请求。
  /// English: Submits the current form or request.
  void _submit({required bool canSubmit}) {
    if (!canSubmit) {
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    Navigator.of(context).pop(
      _CommitDialogResult(
        message: _messageController.text.trim(),
        pushAfterCommit: _pushAfterCommit,
        amend: _amend,
      ),
    );
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    // The commit form only depends on work-tree status, branch/history data,
    // and mutation gates. Avoid rebuilding it for Diff selection, pagination,
    // operation-log, or other session fields that do not affect submission.
    ref.watch(
      repositorySessionProvider.select(
        (session) => (
          phase: session.phase,
          operationState: session.operationState,
          status: session.status,
          commits: session.commits,
          hasOriginRemote: session.hasOriginRemote,
        ),
      ),
    );
    final session = ref.read(repositorySessionProvider);
    final repository = mapRepositoryOverview(session).repository;
    final changes = repository?.changes ?? const <RepositoryChangeViewData>[];
    final staged = changes.where((change) => change.isStaged).toList();
    final unstaged = changes.where((change) => !change.isStaged).toList();
    final fixedScopeChanges = <RepositoryChangeViewData>[];
    final fixedScopeSource = switch (widget.scope) {
      _CommitScope.stagedIndex => const <RepositoryChangeViewData>[],
      _CommitScope.allTracked => changes.where(
        (change) =>
            change.isStaged || change.kind != RepositoryChangeKind.untracked,
      ),
      _CommitScope.selectedPaths => widget.selectedChanges,
    };
    for (final change in fixedScopeSource) {
      if (!fixedScopeChanges.any((item) => item.path == change.path)) {
        fixedScopeChanges.add(change);
      }
    }
    final hasFixedScope = widget.scope != _CommitScope.stagedIndex;
    final isBusy =
        session.phase == RepositorySessionPhase.loading ||
        session.operationState != GitRepositoryOperationState.none;
    final branch = session.status?.branch;
    String? amendMessage;
    final headObjectId = branch?.objectId;
    if (headObjectId != null) {
      for (final commit in session.commits) {
        if (commit.objectId == headObjectId) {
          final body = commit.body.trimRight();
          amendMessage = body.isEmpty
              ? commit.subject
              : '${commit.subject}\n\n$body';
          break;
        }
      }
    }
    final pushAvailable =
        !isBusy &&
        branch != null &&
        (branch.objectId != null || branch.isUnborn) &&
        !branch.isDetached &&
        (session.hasOriginRemote || branch.upstream != null);
    final amendAvailable =
        !hasFixedScope &&
        !isBusy &&
        branch != null &&
        branch.objectId != null &&
        !branch.isDetached;
    final canSubmit = hasFixedScope
        ? fixedScopeChanges.isNotEmpty
        : staged.isNotEmpty || _amend;
    final pushOptionAvailable = pushAvailable && !_amend;

    Widget changeList(String title, List<RepositoryChangeViewData> entries) {
      if (entries.isEmpty) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: colors.surfaceContainerLow,
            child: Row(
              children: [
                Icon(
                  title == '已暂存文件'
                      ? GitDesktopIcons.checkboxOn
                      : GitDesktopIcons.checkboxOff,
                  size: 17,
                  color: title == '已暂存文件'
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text('${entries.length}'),
              ],
            ),
          ),
          ...entries.map(
            (change) => CheckboxListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              value: change.isStaged,
              onChanged: !isBusy && change.canToggleStage
                  ? (_) => ref
                        .read(repositorySessionProvider.notifier)
                        .toggleStage(change)
                  : null,
              title: Text(change.path, overflow: TextOverflow.ellipsis),
              subtitle: change.previousPath == null
                  ? null
                  : Text('来自 ${change.previousPath}'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ),
        ],
      );
    }

    final title = switch (widget.scope) {
      _CommitScope.stagedIndex => '提交工作区改动',
      _CommitScope.allTracked => '提交所有已跟踪改动',
      _CommitScope.selectedPaths => '提交选中项',
    };
    final scopeDescription = switch (widget.scope) {
      _CommitScope.stagedIndex => '选择要提交的文件',
      _CommitScope.allTracked => '以下已跟踪改动和已暂存文件将被提交；纯未跟踪文件不会包含。',
      _CommitScope.selectedPaths => '只提交以下路径的当前完整内容；其他已暂存文件仍保留在索引中。',
    };

    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 760,
        height: 560,
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                scopeDescription,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
                  ),
                  child: (hasFixedScope ? fixedScopeChanges : changes).isEmpty
                      ? const Center(child: Text('工作区没有待提交的改动。'))
                      : hasFixedScope
                      ? ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (final change in fixedScopeChanges)
                              ListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                leading: const Icon(
                                  GitDesktopIcons.success,
                                  size: 18,
                                ),
                                title: Text(
                                  change.path,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: change.previousPath == null
                                    ? null
                                    : Text('来自 ${change.previousPath}'),
                              ),
                          ],
                        )
                      : ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            changeList('已暂存文件', staged),
                            changeList('未暂存文件', unstaged),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _messageController,
                autofocus: true,
                minLines: 3,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                  hintText: '简要说明这次提交的改动',
                  labelText: '提交信息',
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入提交信息。';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 4),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _pushAfterCommit,
                onChanged: pushOptionAvailable
                    ? (value) =>
                          setState(() => _pushAfterCommit = value ?? false)
                    : null,
                title: Text(
                  '立即推送变更到 ${branch?.upstream ?? 'origin/${branch?.head ?? '当前分支'}'}',
                ),
                subtitle: pushOptionAvailable
                    ? null
                    : Text(
                        _amend ? 'Amend 后不会自动强制推送，请手动处理远端分支。' : '当前分支没有可用的远端。',
                      ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _amend,
                onChanged: amendAvailable
                    ? (value) => setState(() {
                        _amend = value ?? false;
                        if (_amend) {
                          _pushAfterCommit = false;
                          if (_messageController.text.trim().isEmpty &&
                              amendMessage != null) {
                            _messageController.text = amendMessage;
                          }
                        }
                      })
                    : null,
                title: const Text('更正上一次提交'),
                subtitle: amendAvailable
                    ? null
                    : Text(
                        hasFixedScope ? '范围提交不支持同时更正上一次提交。' : '当前分支没有可更正的提交。',
                      ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: canSubmit && !isBusy
              ? () => _submit(canSubmit: canSubmit)
              : null,
          icon: const Icon(GitDesktopIcons.commit),
          label: const Text('提交'),
        ),
      ],
    );
  }
}

final class PullRefreshResult {
  const PullRefreshResult({required this.branchesByRemote, this.remoteUrl});

  final Map<String, List<String>> branchesByRemote;
  final String? remoteUrl;
}

/// A compact pull configuration dialog modeled after Sourcetree's native
/// pull sheet. It deliberately keeps the working branch read-only: pulling
/// always updates the currently checked-out branch.
class PullDialog extends StatefulWidget {
  const PullDialog({
    super.key,
    required this.remoteNames,
    required this.branchesByRemote,
    required this.selectedRemote,
    required this.localBranch,
    this.upstreamRemote,
    this.upstreamBranch,
    required this.remoteUrl,
    this.onRefresh,
    this.onRemoteChanged,
  });

  final List<String> remoteNames;
  final Map<String, List<String>> branchesByRemote;
  final String selectedRemote;
  final String? upstreamRemote;
  final String? upstreamBranch;
  final String localBranch;
  final String? remoteUrl;
  final Future<PullRefreshResult> Function(String remoteName)? onRefresh;
  final Future<String?> Function(String remoteName)? onRemoteChanged;

  @override
  State<PullDialog> createState() => _PullDialogState();
}

class _PullDialogState extends State<PullDialog> {
  late String _remote;
  String? _branch;
  late Map<String, List<String>> _branchesByRemote;
  String? _remoteUrl;
  var _isRefreshing = false;
  String? _refreshError;
  var _commitMerge = false;
  var _includeMergedCommits = false;
  var _createMergeCommit = false;
  var _rebase = false;

  @override
  void initState() {
    super.initState();
    _branchesByRemote = {
      for (final entry in widget.branchesByRemote.entries)
        entry.key: List<String>.of(entry.value),
    };
    _remoteUrl = widget.remoteUrl;
    _remote = widget.remoteNames.contains(widget.selectedRemote)
        ? widget.selectedRemote
        : widget.remoteNames.first;
    _branch = _defaultBranch(_remote);
    unawaited(_loadRemoteUrl(_remote));
  }

  List<String> _branchesFor(String remote) {
    final branches = _branchesByRemote[remote];
    if (branches == null || branches.isEmpty) {
      return <String>[widget.localBranch];
    }
    return branches;
  }

  /// 中文：只默认选择上游或同名分支；两者都不存在时留空，避免误合并无关分支。
  ///
  /// English: Defaults only to the upstream or a same-named branch. Otherwise
  /// nothing is selected, so an unrelated branch is never merged by accident.
  String? _defaultBranch(String remote) {
    final branches = _branchesFor(remote);
    final upstream = widget.upstreamBranch;
    if (remote == widget.upstreamRemote && branches.contains(upstream)) {
      return upstream;
    }
    return branches.contains(widget.localBranch) ? widget.localBranch : null;
  }

  Future<void> _refresh() async {
    final callback = widget.onRefresh;
    if (_isRefreshing || callback == null) return;
    setState(() {
      _isRefreshing = true;
      _refreshError = null;
    });
    try {
      final result = await callback(_remote);
      if (!mounted) return;
      setState(() {
        _branchesByRemote = {
          for (final entry in result.branchesByRemote.entries)
            entry.key: List<String>.of(entry.value)..sort(),
        };
        _remoteUrl = result.remoteUrl;
        final branches = _branchesFor(_remote);
        if (!branches.contains(_branch)) _branch = _defaultBranch(_remote);
      });
    } on Object {
      if (mounted) {
        setState(() => _refreshError = '刷新失败，请检查网络或 Git 凭据。');
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _loadRemoteUrl(String remote) async {
    final callback = widget.onRemoteChanged;
    if (callback == null) return;
    try {
      final url = await callback(remote);
      if (!mounted || _remote != remote) return;
      setState(() => _remoteUrl = url);
    } on Object {
      if (mounted && _remote == remote) setState(() => _remoteUrl = null);
    }
  }

  void _submit() {
    final branch = _branch;
    if (branch == null) return;
    Navigator.of(context).pop(
      GitPullOptions(
        remoteName: _remote,
        remoteBranch: branch,
        commitMerge: _commitMerge,
        includeMergedCommits: _includeMergedCommits,
        createMergeCommit: _createMergeCommit,
        rebase: _rebase,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branches = _branchesFor(_remote);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
      actionsPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PullRow(
              label: '从仓库拉取：',
              child: _PullSelect<String>(
                value: _remote,
                items: widget.remoteNames,
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _remote = value;
                    _branch = _defaultBranch(value);
                  });
                  unawaited(_loadRemoteUrl(value));
                },
              ),
            ),
            const SizedBox(height: 7),
            _PullRow(
              label: '',
              child: Text(
                _remoteUrl ?? '未读取到远端地址',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _PullRow(
              label: '要拉取的远程分支：',
              child: Row(
                children: [
                  Expanded(
                    child: _PullSelect<String>(
                      value: _branch,
                      items: branches,
                      onChanged: (value) {
                        if (value != null) setState(() => _branch = value);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: widget.onRefresh == null ? null : _refresh,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(54, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text('刷新'),
                  ),
                ],
              ),
            ),
            if (_refreshError != null) ...[
              const SizedBox(height: 4),
              Text(
                _refreshError!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 10),
            _PullRow(
              label: '拉取到本地分支：',
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.localBranch,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withAlpha(90),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withAlpha(110),
                ),
                borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
              ),
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    _PullCheckbox(
                      value: _commitMerge,
                      label: '立即提交合并的改动',
                      onChanged: (value) =>
                          setState(() => _commitMerge = value ?? false),
                    ),
                    _PullCheckbox(
                      value: _includeMergedCommits,
                      label: '包括被合并提交的信息内容',
                      onChanged: (value) => setState(
                        () => _includeMergedCommits = value ?? false,
                      ),
                    ),
                    _PullCheckbox(
                      value: _createMergeCommit,
                      label: '无论是否可以快速更新都创建新的提交',
                      onChanged: (value) =>
                          setState(() => _createMergeCommit = value ?? false),
                    ),
                    _PullCheckbox(
                      value: _rebase,
                      label: '用变基代替合并（警告：请确保您还没有推送您的变更）',
                      onChanged: (value) =>
                          setState(() => _rebase = value ?? false),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _branch == null ? null : _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _PullRow extends StatelessWidget {
  const _PullRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 112, child: Text(label, textAlign: TextAlign.right)),
        const SizedBox(width: 10),
        Expanded(child: child),
      ],
    );
  }
}

class _PullSelect<T> extends StatelessWidget {
  const _PullSelect({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T? value;
  final List<T> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outline),
        borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          hint: const Text('请选择'),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          icon: const Icon(GitDesktopIcons.chevronUpDown, size: 18),
          items: [
            for (final item in items)
              DropdownMenuItem<T>(value: item, child: Text('$item')),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _PullCheckbox extends StatelessWidget {
  const _PullCheckbox({
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 28,
      child: CheckboxListTile(
        value: value,
        onChanged: onChanged,
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ),
    );
  }
}
