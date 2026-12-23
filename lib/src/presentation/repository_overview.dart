import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design_tokens.dart';
import 'models/repository_overview_view_data.dart';
import 'workspace_layout_memory.dart';

export 'models/repository_overview_view_data.dart';

/// Handles a toolbar or menu action selected in the repository overview.
///
/// 中文：处理仓库概览中选定的工具栏或菜单操作。
typedef RepositoryActionCallback = void Function(RepositoryAction action);
typedef RepositoryRefCallback = void Function(RepositoryRefViewData ref);
typedef RepositoryRefContextActionCallback =
    void Function(RepositoryRefViewData ref, RepositoryRefContextAction action);
typedef RepositoryCommitCallback = void Function(CommitViewData commit);
typedef RepositoryCommitActivationCallback =
    void Function(CommitViewData commit);
typedef RepositoryCommitContextActionCallback =
    void Function(CommitViewData commit, RepositoryCommitContextAction action);
typedef RepositoryChangeCallback =
    void Function(RepositoryChangeViewData? change);
typedef RepositoryUncommittedChangesCallback = FutureOr<void> Function();
typedef RepositoryChangeStageCallback =
    void Function(RepositoryChangeViewData change);
typedef RepositoryChangeFilesCallback =
    FutureOr<void> Function(List<RepositoryChangeViewData> changes);
typedef RepositoryChangeGroupStageCallback =
    FutureOr<void> Function(List<RepositoryChangeViewData> changes, bool stage);
typedef RepositoryDiffHunkActionCallback =
    FutureOr<void> Function(RepositoryDiffHunkAction action, int hunkIndex);
typedef RepositoryConflictActionCallback =
    void Function(
      RepositoryChangeViewData change,
      RepositoryConflictAction action,
    );
typedef RepositoryCommitFileCallback = void Function(CommitFileViewData? file);

/// Delivers a context-menu choice for one historical commit file.
///
/// 中文：传递历史提交文件的一项右键菜单选择；视图层不执行 Git、文件或外部
/// 应用操作，由应用层决定如何处理已交付能力或安全提示待实现动作。
typedef RepositoryCommitFileContextActionCallback =
    void Function(
      CommitFileViewData file,
      RepositoryCommitFileContextAction action,
    );

/// Interaction surface for [RepositoryOverview].
///
/// Callbacks are intentionally event-only: Git execution, confirmation and
/// state changes stay in the application layer.
final class RepositoryOverviewCallbacks {
  const RepositoryOverviewCallbacks({
    this.onAction,
    this.onSearchChanged,
    this.onLoadMoreHistory,
    this.onHistoryScopeChanged,
    this.onRefSelected,
    this.onRefActivated,
    this.onRefContextAction,
    this.onCommitSelected,
    this.onCommitActivated,
    this.onCommitContextAction,
    this.onUncommittedChangesSelected,
    this.onChangeSelected,
    this.onChangeSelectionChanged,
    this.onChangeStageToggled,
    this.onChangeGroupStageToggled,
    this.onConflictAction,
    this.onChangeRevealInFinder,
    this.onChangeOpenTerminal,
    this.onChangeQuickLook,
    this.onChangeViewFileHistory,
    this.onChangeReview,
    this.onChangeIgnore,
    this.onChangeExternalDiff,
    this.onCreatePatch,
    this.onApplyPatch,
    this.onChangeRemove,
    this.onChangeStopTracking,
    this.onChangeReset,
    this.onDiffHunkAction,
    this.onCommitFileSelected,
    this.onCommitFileContextAction,
    this.onLayoutChanged,
  });

  final RepositoryActionCallback? onAction;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onLoadMoreHistory;
  final ValueChanged<RepositoryHistoryScope>? onHistoryScopeChanged;
  final RepositoryRefCallback? onRefSelected;
  final RepositoryRefCallback? onRefActivated;
  final RepositoryRefContextActionCallback? onRefContextAction;
  final RepositoryCommitCallback? onCommitSelected;
  final RepositoryCommitActivationCallback? onCommitActivated;
  final RepositoryCommitContextActionCallback? onCommitContextAction;
  final RepositoryUncommittedChangesCallback? onUncommittedChangesSelected;
  final RepositoryChangeCallback? onChangeSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onChangeSelectionChanged;
  final RepositoryChangeStageCallback? onChangeStageToggled;
  final RepositoryChangeGroupStageCallback? onChangeGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onChangeRevealInFinder;
  final RepositoryChangeFilesCallback? onChangeOpenTerminal;
  final RepositoryChangeFilesCallback? onChangeQuickLook;
  final RepositoryChangeFilesCallback? onChangeViewFileHistory;
  final RepositoryChangeFilesCallback? onChangeReview;
  final RepositoryChangeFilesCallback? onChangeIgnore;
  final RepositoryChangeFilesCallback? onChangeExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onChangeRemove;
  final RepositoryChangeFilesCallback? onChangeStopTracking;
  final RepositoryChangeFilesCallback? onChangeReset;
  final RepositoryDiffHunkActionCallback? onDiffHunkAction;
  final RepositoryCommitFileCallback? onCommitFileSelected;
  final RepositoryCommitFileContextActionCallback? onCommitFileContextAction;
  final ValueChanged<RepositoryOverviewLayout>? onLayoutChanged;
}

/// High-density, responsive desktop repository workspace.
///
/// Layout behavior:
/// - >= 1180 px: resizable refs, history/changes and details columns.
/// - 760–1179 px: refs plus history with a lower tabbed inspector.
/// - < 760 px: one pane at a time, selected with an accessible compact switcher.
class RepositoryOverview extends StatefulWidget {
  const RepositoryOverview({
    super.key,
    required this.data,
    this.callbacks = const RepositoryOverviewCallbacks(),
    this.initialLayout = const RepositoryOverviewLayout(),
    this.toolbarTrailing,
  });

  final RepositoryOverviewViewData data;
  final RepositoryOverviewCallbacks callbacks;
  final RepositoryOverviewLayout initialLayout;

  /// 中文：放在主操作栏末端的非 Git 控件，例如显示模式设置；不参与仓库状态。
  ///
  /// English: Optional non-Git control placed at the trailing edge of the main
  /// toolbar, such as display settings; it does not participate in repository
  /// state.
  final Widget? toolbarTrailing;

  /// 中文：创建关联的状态对象。
  /// English: Creates the associated state object.
  @override
  State<RepositoryOverview> createState() => _RepositoryOverviewState();
}

enum _InspectorTab { changes, details }

enum _CompactPane { refs, history, changes, details }

class _RepositoryOverviewState extends State<RepositoryOverview> {
  late RepositoryOverviewLayout _localLayout = widget.initialLayout;

  /// Reads the restored layout, falling back to this view's initial dimensions.
  /// 中文：读取已恢复的布局，缺失项使用视图初始尺寸。
  RepositoryOverviewLayout get _layout {
    final memory = WorkspaceLayoutMemory.of(context);
    if (memory == null) return _localLayout;
    return widget.initialLayout.copyWith(
      navigationWidth: memory['navigationWidth'],
      detailsWidth: memory['detailsWidth'],
      changesHeight: memory['changesHeight'],
    );
  }

  _InspectorTab _inspectorTab = _InspectorTab.changes;
  _CompactPane _compactPane = _CompactPane.history;
  String? _selectedRefId;

  /// 中文：响应上层组件配置更新。
  /// English: Responds to updated widget configuration.
  @override
  void didUpdateWidget(RepositoryOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLayout != widget.initialLayout) {
      _localLayout = widget.initialLayout;
    }
    final previousRepository = oldWidget.data.repository;
    final repository = widget.data.repository;
    final previousModelSelection = previousRepository?.refs
        .where((ref) => ref.isSelected)
        .firstOrNull
        ?.id;
    final modelSelection = repository?.refs
        .where((ref) => ref.isSelected)
        .firstOrNull
        ?.id;
    if (previousRepository?.path != repository?.path ||
        previousModelSelection != modelSelection ||
        (repository != null &&
            _selectedRefId != null &&
            !repository.refs.any((ref) => ref.id == _selectedRefId))) {
      _selectedRefId = modelSelection;
    }
  }

  /// 中文：仅更新引用列表的选中态，不触发分支切换。
  /// English: Updates only the selected ref without switching branches. The
  /// stash root requests creation, while an individual stash selects its
  /// persistent workspace preview on every enabled activation.
  void _selectReference(RepositoryRefViewData reference) {
    if (reference.kind == RepositoryRefKind.stash) {
      setState(() {
        _selectedRefId = reference.id;
        if (reference.stashReference != null) {
          _compactPane = _CompactPane.changes;
        }
      });
      widget.callbacks.onRefSelected?.call(reference);
      return;
    }
    if (_selectedRefId == reference.id) return;
    setState(() => _selectedRefId = reference.id);
    widget.callbacks.onRefSelected?.call(reference);
  }

  /// 中文：双击激活引用，并将切换意图交给应用层。
  /// English: Activates a ref on double-click and delegates switching.
  void _activateReference(RepositoryRefViewData reference) {
    if (_selectedRefId != reference.id) {
      setState(() => _selectedRefId = reference.id);
    }
    widget.callbacks.onRefActivated?.call(reference);
  }

  /// 中文：选中历史顶部的未提交改动行，并保留提交图与下方改动面板。
  ///
  /// English: Selects the synthetic uncommitted row while keeping the history
  /// graph and the lower changes pane visible.
  void _selectUncommittedChanges() {
    widget.callbacks.onUncommittedChangesSelected?.call();
  }

  /// 中文：更新可调整面板的布局并通知上层回调保存新尺寸。
  ///
  /// English: Updates the resizable-pane layout and notifies the parent
  /// callback so the new dimensions can be retained.
  void _updateLayout(RepositoryOverviewLayout next) {
    final previous = _layout;
    WorkspaceLayoutMemory.of(context)?.record({
      if (next.navigationWidth != previous.navigationWidth)
        'navigationWidth': next.navigationWidth,
      if (next.detailsWidth != previous.detailsWidth)
        'detailsWidth': next.detailsWidth,
      if (next.changesHeight != previous.changesHeight)
        'changesHeight': next.changesHeight,
    });
    setState(() => _localLayout = next);
    widget.callbacks.onLayoutChanged?.call(next);
  }

  /// 中文：判断当前是否正在预览左侧选中的单条贮藏。
  /// English: Returns whether the workspace is previewing one selected stash.
  bool _isStashPreview(RepositoryViewData repository) => repository.refs.any(
    (reference) => reference.stashReference != null && reference.isSelected,
  );

  /// 中文：构建占满引用导航右侧的贮藏文件与 Diff 预览。
  /// English: Builds the stash file and Diff preview across the full workspace
  /// area to the right of the refs navigation.
  Widget _buildStashPreview(RepositoryViewData repository) =>
      _CommitChangesPane(
        repository: repository,
        onSelected: widget.callbacks.onCommitFileSelected,
        onContextAction: widget.callbacks.onCommitFileContextAction,
        title: '贮藏改动',
        layoutKey: 'stashFilesWidth',
      );

  /// 中文：构建占满引用导航右侧的工作区文件状态与提交入口。
  /// English: Builds the working-tree file status and commit entry across the
  /// full workspace area to the right of the refs navigation.
  Widget _buildWorkspacePreview(RepositoryViewData repository) =>
      _WorkspaceChangesView(
        repository: repository,
        onSelected: widget.callbacks.onChangeSelected,
        onSelectionChanged: widget.callbacks.onChangeSelectionChanged,
        onStageToggled: widget.callbacks.onChangeStageToggled,
        onGroupStageToggled: widget.callbacks.onChangeGroupStageToggled,
        onConflictAction: widget.callbacks.onConflictAction,
        onRevealInFinder: widget.callbacks.onChangeRevealInFinder,
        onOpenTerminal: widget.callbacks.onChangeOpenTerminal,
        onQuickLook: widget.callbacks.onChangeQuickLook,
        onViewFileHistory: widget.callbacks.onChangeViewFileHistory,
        onReview: widget.callbacks.onChangeReview,
        onIgnore: widget.callbacks.onChangeIgnore,
        onExternalDiff: widget.callbacks.onChangeExternalDiff,
        onCreatePatch: widget.callbacks.onCreatePatch,
        onApplyPatch: widget.callbacks.onApplyPatch,
        onRemove: widget.callbacks.onChangeRemove,
        onStopTracking: widget.callbacks.onChangeStopTracking,
        onReset: widget.callbacks.onChangeReset,
        onHunkAction: widget.callbacks.onDiffHunkAction,
        onCommit: widget.callbacks.onAction == null
            ? null
            : () => widget.callbacks.onAction!(RepositoryAction.commit),
      );

  /// 中文：判断当前是否正在查看工作区文件状态。
  /// English: Returns whether the workspace file-status ref is selected.
  bool _isWorkspacePreview(RepositoryViewData repository) => repository.refs
      .any((reference) => reference.id == 'workspace' && reference.isSelected);

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final RepositoryViewData? repository = widget.data.repository;

    if (widget.data.state == RepositoryOverviewState.noRepository) {
      return _NoRepositoryView(
        data: widget.data,
        onAction: widget.callbacks.onAction,
      );
    }

    if (repository == null &&
        widget.data.state == RepositoryOverviewState.loading) {
      return _LoadingView(
        data: widget.data,
        onAction: widget.callbacks.onAction,
      );
    }

    if (repository == null &&
        widget.data.state == RepositoryOverviewState.error) {
      return _ErrorView(data: widget.data, onAction: widget.callbacks.onAction);
    }

    if (repository == null) {
      return _ErrorView(
        data: const RepositoryOverviewViewData.error(message: '仓库视图缺少可显示的数据。'),
        onAction: widget.callbacks.onAction,
      );
    }

    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            _RepositoryToolbar(
              repository: repository,
              callbacks: widget.callbacks,
              trailing: widget.toolbarTrailing,
            ),
            if (widget.data.state == RepositoryOverviewState.error)
              _StaleDataErrorBanner(
                message: widget.data.message ?? '刷新仓库失败',
                onRetry: widget.callbacks.onAction == null
                    ? null
                    : () => widget.callbacks.onAction!(RepositoryAction.retry),
              ),
            Expanded(
              child: Stack(
                children: [
                  LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                          if (constraints.maxWidth >= 1180) {
                            return _buildWide(repository, constraints);
                          }
                          if (constraints.maxWidth >= 760) {
                            return _buildMedium(repository, constraints);
                          }
                          return _buildCompact(repository);
                        },
                  ),
                  if (widget.data.state == RepositoryOverviewState.loading)
                    const _StaleDataLoadingOverlay(),
                ],
              ),
            ),
            _RepositoryStatusBar(
              data: repository.footer,
              onAction: widget.callbacks.onAction,
            ),
          ],
        ),
      ),
    );
  }

  /// 中文：构建宽屏三栏布局：引用导航、历史/改动区域和提交详情，并约束可拖拽尺寸。
  ///
  /// English: Builds the wide three-column layout—refs, history/changes, and
  /// commit details—while clamping resizable dimensions.
  Widget _buildWide(RepositoryViewData repository, BoxConstraints constraints) {
    final double navigationWidth = _layout.navigationWidth.clamp(
      176,
      math.min(320, constraints.maxWidth * .28),
    );
    final double detailsWidth = _layout.detailsWidth.clamp(
      280,
      math.min(480, constraints.maxWidth * .38),
    );
    final double changesHeight = _layout.changesHeight.clamp(
      168,
      math.max(168, constraints.maxHeight * .62),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: navigationWidth,
          child: _RefsNavigation(
            repository: repository,
            selectedRefId: _selectedRefId,
            onSelected: _selectReference,
            onActivated: _activateReference,
            onContextAction: widget.callbacks.onRefContextAction,
            onAction: widget.callbacks.onAction,
          ),
        ),
        _ResizeDivider(
          axis: Axis.vertical,
          semanticsLabel: '调整引用导航宽度',
          onDelta: (double delta) => _updateLayout(
            _layout.copyWith(navigationWidth: navigationWidth + delta),
          ),
        ),
        Expanded(
          child: _isStashPreview(repository)
              ? _buildStashPreview(repository)
              : _isWorkspacePreview(repository)
              ? _buildWorkspacePreview(repository)
              : Column(
                  children: [
                    Expanded(
                      child: _HistoryPane(
                        repository: repository,
                        onLoadMore: widget.callbacks.onLoadMoreHistory,
                        onScopeChanged: widget.callbacks.onHistoryScopeChanged,
                        onSelected: widget.callbacks.onCommitSelected,
                        onActivated: widget.callbacks.onCommitActivated,
                        onContextAction: widget.callbacks.onCommitContextAction,
                        onUncommittedChangesSelected: _selectUncommittedChanges,
                      ),
                    ),
                    _HistorySplitBar(
                      query: repository.searchQuery,
                      onSearchChanged: widget.callbacks.onSearchChanged,
                      semanticsLabel: '调整改动面板高度',
                      onDelta: (double delta) => _updateLayout(
                        _layout.copyWith(changesHeight: changesHeight - delta),
                      ),
                    ),
                    SizedBox(
                      height: changesHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _SelectedChangesPane(
                              repository: repository,
                              onSelected: widget.callbacks.onChangeSelected,
                              onSelectionChanged:
                                  widget.callbacks.onChangeSelectionChanged,
                              onStageToggled:
                                  widget.callbacks.onChangeStageToggled,
                              onGroupStageToggled:
                                  widget.callbacks.onChangeGroupStageToggled,
                              onConflictAction:
                                  widget.callbacks.onConflictAction,
                              onRevealInFinder:
                                  widget.callbacks.onChangeRevealInFinder,
                              onOpenTerminal:
                                  widget.callbacks.onChangeOpenTerminal,
                              onQuickLook: widget.callbacks.onChangeQuickLook,
                              onViewFileHistory:
                                  widget.callbacks.onChangeViewFileHistory,
                              onReview: widget.callbacks.onChangeReview,
                              onIgnore: widget.callbacks.onChangeIgnore,
                              onExternalDiff:
                                  widget.callbacks.onChangeExternalDiff,
                              onCreatePatch: widget.callbacks.onCreatePatch,
                              onApplyPatch: widget.callbacks.onApplyPatch,
                              onRemove: widget.callbacks.onChangeRemove,
                              onStopTracking:
                                  widget.callbacks.onChangeStopTracking,
                              onReset: widget.callbacks.onChangeReset,
                              onHunkAction: widget.callbacks.onDiffHunkAction,
                              onCommitFileSelected:
                                  widget.callbacks.onCommitFileSelected,
                              onCommitFileContextAction:
                                  widget.callbacks.onCommitFileContextAction,
                            ),
                          ),
                          _ResizeDivider(
                            axis: Axis.vertical,
                            semanticsLabel: '调整提交详情宽度',
                            onDelta: (double delta) => _updateLayout(
                              _layout.copyWith(
                                detailsWidth: detailsWidth - delta,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: detailsWidth,
                            child: _CommitDetailsPane(
                              details: repository.selectedCommit,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// 中文：构建中等宽度布局，在历史下方以选项卡承载改动和详情检查器。
  ///
  /// English: Builds the medium-width layout with a tabbed changes/details
  /// inspector below history.
  Widget _buildMedium(
    RepositoryViewData repository,
    BoxConstraints constraints,
  ) {
    final double navigationWidth = _layout.navigationWidth.clamp(
      176,
      math.min(280, constraints.maxWidth * .34),
    );
    final double changesHeight = _layout.changesHeight.clamp(
      180,
      math.max(180, constraints.maxHeight * .58),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: navigationWidth,
          child: _RefsNavigation(
            repository: repository,
            selectedRefId: _selectedRefId,
            onSelected: _selectReference,
            onActivated: _activateReference,
            onContextAction: widget.callbacks.onRefContextAction,
            onAction: widget.callbacks.onAction,
          ),
        ),
        _ResizeDivider(
          axis: Axis.vertical,
          semanticsLabel: '调整引用导航宽度',
          onDelta: (double delta) => _updateLayout(
            _layout.copyWith(navigationWidth: navigationWidth + delta),
          ),
        ),
        Expanded(
          child: _isStashPreview(repository)
              ? _buildStashPreview(repository)
              : _isWorkspacePreview(repository)
              ? _buildWorkspacePreview(repository)
              : Column(
                  children: [
                    Expanded(
                      child: _HistoryPane(
                        repository: repository,
                        onLoadMore: widget.callbacks.onLoadMoreHistory,
                        onScopeChanged: widget.callbacks.onHistoryScopeChanged,
                        onSelected: widget.callbacks.onCommitSelected,
                        onActivated: widget.callbacks.onCommitActivated,
                        onContextAction: widget.callbacks.onCommitContextAction,
                        onUncommittedChangesSelected: _selectUncommittedChanges,
                      ),
                    ),
                    _HistorySplitBar(
                      query: repository.searchQuery,
                      onSearchChanged: widget.callbacks.onSearchChanged,
                      semanticsLabel: '调整检查器高度',
                      onDelta: (double delta) => _updateLayout(
                        _layout.copyWith(changesHeight: changesHeight - delta),
                      ),
                    ),
                    SizedBox(
                      height: changesHeight,
                      child: _TabbedInspector(
                        selectedTab: _inspectorTab,
                        onTabChanged: (_InspectorTab tab) {
                          setState(() => _inspectorTab = tab);
                        },
                        repository: repository,
                        onChangeSelected: widget.callbacks.onChangeSelected,
                        onChangeSelectionChanged:
                            widget.callbacks.onChangeSelectionChanged,
                        onChangeStageToggled:
                            widget.callbacks.onChangeStageToggled,
                        onChangeGroupStageToggled:
                            widget.callbacks.onChangeGroupStageToggled,
                        onConflictAction: widget.callbacks.onConflictAction,
                        onRevealInFinder:
                            widget.callbacks.onChangeRevealInFinder,
                        onOpenTerminal: widget.callbacks.onChangeOpenTerminal,
                        onQuickLook: widget.callbacks.onChangeQuickLook,
                        onViewFileHistory:
                            widget.callbacks.onChangeViewFileHistory,
                        onReview: widget.callbacks.onChangeReview,
                        onIgnore: widget.callbacks.onChangeIgnore,
                        onExternalDiff: widget.callbacks.onChangeExternalDiff,
                        onCreatePatch: widget.callbacks.onCreatePatch,
                        onApplyPatch: widget.callbacks.onApplyPatch,
                        onRemove: widget.callbacks.onChangeRemove,
                        onStopTracking: widget.callbacks.onChangeStopTracking,
                        onReset: widget.callbacks.onChangeReset,
                        onHunkAction: widget.callbacks.onDiffHunkAction,
                        onCommitFileSelected:
                            widget.callbacks.onCommitFileSelected,
                        onCommitFileContextAction:
                            widget.callbacks.onCommitFileContextAction,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  /// 中文：为窄屏选择当前紧凑面板，并配合底部导航在引用、历史、改动和详情之间切换。
  ///
  /// English: Selects the active compact pane for narrow screens, switching
  /// among refs, history, changes, and details through bottom navigation.
  Widget _buildCompact(RepositoryViewData repository) {
    if (_isWorkspacePreview(repository)) {
      return _buildWorkspacePreview(repository);
    }
    final Widget pane = switch (_compactPane) {
      _CompactPane.refs => _RefsNavigation(
        repository: repository,
        selectedRefId: _selectedRefId,
        onSelected: _selectReference,
        onActivated: _activateReference,
        onContextAction: widget.callbacks.onRefContextAction,
        onAction: widget.callbacks.onAction,
      ),
      _CompactPane.history => _HistoryPane(
        repository: repository,
        onLoadMore: widget.callbacks.onLoadMoreHistory,
        onScopeChanged: widget.callbacks.onHistoryScopeChanged,
        onSelected: widget.callbacks.onCommitSelected,
        onActivated: widget.callbacks.onCommitActivated,
        onContextAction: widget.callbacks.onCommitContextAction,
        onUncommittedChangesSelected: _selectUncommittedChanges,
        showSearch: true,
        onSearchChanged: widget.callbacks.onSearchChanged,
      ),
      _CompactPane.changes => _SelectedChangesPane(
        repository: repository,
        onSelected: widget.callbacks.onChangeSelected,
        onSelectionChanged: widget.callbacks.onChangeSelectionChanged,
        onStageToggled: widget.callbacks.onChangeStageToggled,
        onGroupStageToggled: widget.callbacks.onChangeGroupStageToggled,
        onConflictAction: widget.callbacks.onConflictAction,
        onRevealInFinder: widget.callbacks.onChangeRevealInFinder,
        onOpenTerminal: widget.callbacks.onChangeOpenTerminal,
        onQuickLook: widget.callbacks.onChangeQuickLook,
        onViewFileHistory: widget.callbacks.onChangeViewFileHistory,
        onReview: widget.callbacks.onChangeReview,
        onIgnore: widget.callbacks.onChangeIgnore,
        onExternalDiff: widget.callbacks.onChangeExternalDiff,
        onCreatePatch: widget.callbacks.onCreatePatch,
        onApplyPatch: widget.callbacks.onApplyPatch,
        onRemove: widget.callbacks.onChangeRemove,
        onStopTracking: widget.callbacks.onChangeStopTracking,
        onReset: widget.callbacks.onChangeReset,
        onHunkAction: widget.callbacks.onDiffHunkAction,
        onCommitFileSelected: widget.callbacks.onCommitFileSelected,
        onCommitFileContextAction: widget.callbacks.onCommitFileContextAction,
      ),
      _CompactPane.details => _CommitDetailsPane(
        details: repository.selectedCommit,
      ),
    };

    return Column(
      children: [
        _CompactPaneSwitcher(
          selected: _compactPane,
          onSelected: (_CompactPane pane) {
            setState(() => _compactPane = pane);
          },
          changeCount: repository.changes.length,
        ),
        Expanded(child: pane),
      ],
    );
  }
}

class _RepositoryToolbar extends StatelessWidget {
  const _RepositoryToolbar({
    required this.repository,
    required this.callbacks,
    this.trailing,
  });

  final RepositoryViewData repository;
  final RepositoryOverviewCallbacks callbacks;
  final Widget? trailing;

  /// 中文：构建仓库操作栏，展示当前仓库、分支及可执行的 Git 操作。
  /// 可选尾部控件不参与 Git 状态或操作。
  ///
  /// English: Builds the repository action bar with current repository,
  /// branch, and executable Git actions. An optional trailing control does not
  /// participate in Git state or operations.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Material(
      color: GitDesktopColors.of(context).bgToolbar,
      child: Container(
        key: const ValueKey<String>('repository-toolbar'),
        height: _scaledDenseHeight(context, GitDesktopSize.toolbarButton),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool showPath = constraints.maxWidth >= 680;

            return Row(
              children: [
                const SizedBox(width: GitDesktopSpace.s12),
                Icon(
                  GitDesktopIcons.repository,
                  size: GitDesktopSize.iconLg,
                  color: colors.onSurfaceVariant,
                  semanticLabel: 'Git 仓库',
                ),
                const SizedBox(width: GitDesktopSpace.s8),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          repository.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (showPath)
                          Text(
                            repository.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: GitDesktopSpace.s8),
                _BranchChip(repository: repository),
                const SizedBox(width: GitDesktopSpace.s8),
                VerticalDivider(
                  width: 17,
                  indent: 10,
                  endIndent: 10,
                  color: colors.outlineVariant,
                ),
                Expanded(
                  child: Row(
                    children: [
                      _ToolbarAction(
                        action: RepositoryAction.commit,
                        icon: GitDesktopIcons.commit,
                        label: '提交',
                        repository: repository,
                        onAction: callbacks.onAction,
                        badge: repository.changes.length,
                      ),
                      _ToolbarAction(
                        action: repository.isStashing
                            ? RepositoryAction.cancelStash
                            : RepositoryAction.stash,
                        icon: repository.isStashing
                            ? GitDesktopIcons.cancel
                            : GitDesktopIcons.stash,
                        label: repository.isStashing ? '取消贮藏' : '贮藏',
                        repository: repository,
                        onAction: callbacks.onAction,
                        isBusy: repository.isStashing,
                      ),
                      if (repository.isRebaseInProgress &&
                          !repository.isPulling) ...[
                        _ToolbarAction(
                          action: RepositoryAction.continueRebase,
                          icon: GitDesktopIcons.play,
                          label: '继续变基',
                          repository: repository,
                          onAction: callbacks.onAction,
                        ),
                        _ToolbarAction(
                          action: RepositoryAction.abortRebase,
                          icon: GitDesktopIcons.stop,
                          label: '中止变基',
                          repository: repository,
                          onAction: callbacks.onAction,
                        ),
                      ] else if ((repository.isCherryPickInProgress ||
                              repository.isRevertInProgress) &&
                          !repository.isPulling) ...[
                        _ToolbarAction(
                          action: RepositoryAction.continueSequencer,
                          icon: GitDesktopIcons.play,
                          label: repository.isCherryPickInProgress
                              ? '继续遴选'
                              : '继续回滚',
                          repository: repository,
                          onAction: callbacks.onAction,
                        ),
                        _ToolbarAction(
                          action: RepositoryAction.abortSequencer,
                          icon: GitDesktopIcons.stop,
                          label: repository.isCherryPickInProgress
                              ? '中止遴选'
                              : '中止回滚',
                          repository: repository,
                          onAction: callbacks.onAction,
                        ),
                      ] else
                        _ToolbarAction(
                          action: repository.isPulling
                              ? RepositoryAction.cancelPull
                              : RepositoryAction.pull,
                          icon: repository.isPulling
                              ? GitDesktopIcons.cancel
                              : GitDesktopIcons.pull,
                          label: repository.isPulling ? '取消拉取' : '拉取',
                          repository: repository,
                          onAction: callbacks.onAction,
                          isBusy: repository.isPulling,
                        ),
                      _ToolbarAction(
                        action: repository.isPushing
                            ? RepositoryAction.cancelPush
                            : RepositoryAction.push,
                        icon: repository.isPushing
                            ? GitDesktopIcons.cancel
                            : GitDesktopIcons.push,
                        label: repository.isPushing ? '取消推送' : '推送',
                        repository: repository,
                        onAction: callbacks.onAction,
                        // Sourcetree shows the number of commits
                        // that are ahead of the tracked remote on
                        // the Push action. Keep the badge tied to
                        // Git's ahead count; uncommitted file
                        // changes belong to the Commit badge.
                        badge: repository.ahead,
                        isBusy: repository.isPushing,
                      ),
                      _ToolbarAction(
                        action: repository.isFetching
                            ? RepositoryAction.cancelFetch
                            : RepositoryAction.fetch,
                        icon: repository.isFetching
                            ? GitDesktopIcons.cancel
                            : GitDesktopIcons.fetch,
                        label: repository.isFetching ? '取消获取' : '获取',
                        repository: repository,
                        onAction: callbacks.onAction,
                        isBusy: repository.isFetching,
                      ),
                      _ToolbarAction(
                        action: RepositoryAction.createBranch,
                        icon: GitDesktopIcons.branch,
                        label: '分支',
                        repository: repository,
                        onAction: callbacks.onAction,
                      ),
                      _ToolbarAction(
                        action: RepositoryAction.mergeBranch,
                        icon: GitDesktopIcons.merge,
                        label: '合并',
                        repository: repository,
                        onAction: callbacks.onAction,
                      ),
                      _ToolbarAction(
                        action: RepositoryAction.refresh,
                        icon: GitDesktopIcons.refresh,
                        label: '刷新',
                        repository: repository,
                        onAction: callbacks.onAction,
                        isBusy: repository.isRefreshing,
                      ),
                      _ToolbarAction(
                        action: RepositoryAction.openRepository,
                        icon: GitDesktopIcons.folderOpen,
                        label: '打开仓库',
                        repository: repository,
                        onAction: callbacks.onAction,
                      ),
                    ],
                  ),
                ),
                if (trailing case final trailing?) ...[
                  VerticalDivider(
                    width: 1,
                    indent: 10,
                    endIndent: 10,
                    color: colors.outlineVariant,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: trailing,
                  ),
                ],
                const SizedBox(width: 10),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BranchChip extends StatelessWidget {
  const _BranchChip({required this.repository});

  final RepositoryViewData repository;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final tokens = GitDesktopColors.of(context);
    final foreground = repository.isDetachedHead
        ? tokens.warning
        : tokens.accentText;
    final String branchLabel = repository.isDetachedHead
        ? 'HEAD ${repository.headOid ?? repository.currentBranch}'
        : repository.currentBranch;
    final String trackingLabel = [
      if (repository.ahead > 0) '↑${repository.ahead}',
      if (repository.behind > 0) '↓${repository.behind}',
    ].join(' ');

    return Semantics(
      label: repository.isDetachedHead
          ? '游离 HEAD，$branchLabel'
          : '当前分支 $branchLabel',
      child: Tooltip(
        message: trackingLabel.isEmpty
            ? branchLabel
            : '$branchLabel，$trackingLabel',
        child: Container(
          constraints: const BoxConstraints(maxWidth: 190),
          padding: const EdgeInsets.symmetric(
            horizontal: GitDesktopSpace.s8,
            vertical: GitDesktopSpace.s4,
          ),
          decoration: BoxDecoration(
            color: repository.isDetachedHead
                ? tokens.warningSoft
                : tokens.accentSoft,
            borderRadius: BorderRadius.circular(GitDesktopRadius.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                repository.isDetachedHead
                    ? GitDesktopIcons.detachedHead
                    : GitDesktopIcons.branch,
                size: GitDesktopSize.iconSm,
                color: foreground,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  branchLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trackingLabel.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(
                  trackingLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarAction extends StatelessWidget {
  const _ToolbarAction({
    required this.action,
    required this.icon,
    required this.label,
    required this.repository,
    required this.onAction,
    this.badge = 0,
    this.isBusy = false,
  });

  final RepositoryAction action;
  final IconData icon;
  final String label;
  final RepositoryViewData repository;
  final RepositoryActionCallback? onAction;
  final int badge;
  final bool isBusy;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final tokens = GitDesktopColors.of(context);
    final bool enabled =
        onAction != null && !repository.disabledActions.contains(action);
    final Widget iconWidget = isBusy
        ? const SizedBox.square(
            dimension: GitDesktopSize.iconMd,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Badge(
            backgroundColor: tokens.accentSoft,
            textColor: tokens.accentText,
            isLabelVisible: badge > 0,
            // Keep the count beside the glyph instead of covering it.
            offset: const Offset(GitDesktopSpace.s12, -GitDesktopSpace.s4),
            label: Text('$badge'),
            child: Icon(icon, size: GitDesktopSize.iconLg),
          );

    return Expanded(
      child: Tooltip(
        key: ValueKey<String>('repository-action-${action.name}'),
        message: label,
        child: Semantics(
          button: true,
          label: label,
          enabled: enabled,
          child: SizedBox.expand(
            child: TextButton(
              onPressed: enabled ? () => onAction!(action) : null,
              style: TextButton.styleFrom(
                textStyle: Theme.of(context).textTheme.labelMedium,
                foregroundColor: tokens.textMuted,
                disabledForegroundColor: tokens.textSubtle,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(
                  vertical: GitDesktopSpace.s4,
                  horizontal: GitDesktopSpace.s2,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  iconWidget,
                  const SizedBox(height: GitDesktopSpace.s2),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistorySearchField extends StatefulWidget {
  const _HistorySearchField({required this.query, required this.onChanged});

  final String query;
  final ValueChanged<String>? onChanged;

  @override
  State<_HistorySearchField> createState() => _HistorySearchFieldState();
}

class _HistorySearchFieldState extends State<_HistorySearchField> {
  static const _debounceDuration = Duration(milliseconds: 220);
  late final TextEditingController _controller;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(_HistorySearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _controller.text && !(_debounce?.isActive ?? false)) {
      _controller.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  /// 中文：防抖提交历史搜索，避免每次按键都触发提交列表映射。
  /// English: Debounces commit-history search updates so each keystroke does
  /// not trigger a full commit-list mapping.
  void _scheduleSearch(String value) {
    _debounce?.cancel();
    final callback = widget.onChanged;
    if (callback == null) return;
    _debounce = Timer(_debounceDuration, () {
      if (mounted) widget.onChanged?.call(value);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return Semantics(
      textField: true,
      label: '搜索提交历史',
      child: TextFormField(
        key: const ValueKey<String>('history-search-field'),
        controller: _controller,
        onChanged: _scheduleSearch,
        enabled: widget.onChanged != null,
        style: Theme.of(context).textTheme.bodySmall,
        decoration: const InputDecoration(
          hintText: '搜索提交',
          prefixIcon: Icon(GitDesktopIcons.search, size: 17),
          prefixIconConstraints: BoxConstraints(minWidth: 34, minHeight: 32),
          isDense: true,
          contentPadding: EdgeInsets.only(right: 10),
          border: OutlineInputBorder(),
        ),
      ),
    );
  }
}

class _CompactHistorySearchBar extends StatelessWidget {
  const _CompactHistorySearchBar({
    required this.query,
    required this.onChanged,
  });

  final String query;
  final ValueChanged<String>? onChanged;

  /// 中文：在紧凑布局中保留提交搜索入口。
  /// English: Keeps commit search available in compact layouts.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      height: _scaledDenseHeight(context, 42),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: _HistorySearchField(query: query, onChanged: onChanged),
    );
  }
}

class _SelectionPane extends StatelessWidget {
  const _SelectionPane({required this.child, this.color});

  final Widget child;
  final Color? color;

  /// 中文：为窗格提供焦点感知的选中底色，子控件保留自己的键盘焦点。
  /// English: Supplies the pane selection color while preserving descendant keyboard focus.
  @override
  Widget build(BuildContext context) {
    final tokens = GitDesktopColors.of(context);
    return Focus(
      skipTraversal: true,
      child: Builder(
        builder: (context) {
          final focus = Focus.of(context);
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (focus.hasFocus) return;
              // A child such as a resize handle may already have requested focus.
              scheduleMicrotask(() {
                if (context.mounted && !focus.hasFocus) focus.requestFocus();
              });
            },
            child: ListTileTheme.merge(
              selectedTileColor: focus.hasFocus
                  ? tokens.bgSelected
                  : tokens.bgSelectedMuted,
              child: Material(color: color ?? tokens.bgPanel, child: child),
            ),
          );
        },
      ),
    );
  }
}

class _RefsNavigation extends StatelessWidget {
  const _RefsNavigation({
    required this.repository,
    required this.selectedRefId,
    required this.onSelected,
    required this.onActivated,
    required this.onContextAction,
    required this.onAction,
  });

  final RepositoryViewData repository;
  final String? selectedRefId;
  final RepositoryRefCallback? onSelected;
  final RepositoryRefCallback? onActivated;
  final RepositoryRefContextActionCallback? onContextAction;
  final RepositoryActionCallback? onAction;

  /// 中文：返回“分支”和“标签”分组标题共用的新建菜单项，并沿用仓库的禁用状态。
  /// English: Returns the create items shared by the branch and tag headers,
  /// honoring the repository's disabled actions.
  List<_SectionMenuItem> _createItemsFor(RepositoryRefKind kind) {
    if (kind != RepositoryRefKind.localBranch &&
        kind != RepositoryRefKind.tag) {
      return const [];
    }
    bool enabled(RepositoryAction action) =>
        !repository.blocksRepositoryMutations &&
        !repository.disabledActions.contains(action);
    return [
      _SectionMenuItem(
        action: RepositoryAction.createBranch,
        label: '创建分支…',
        icon: GitDesktopIcons.branch,
        enabled: enabled(RepositoryAction.createBranch),
      ),
      _SectionMenuItem(
        action: RepositoryAction.createTag,
        label: '创建标签…',
        icon: GitDesktopIcons.tag,
        enabled: enabled(RepositoryAction.createTag),
      ),
    ];
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final Map<RepositoryRefKind, List<RepositoryRefViewData>> sections = {
      for (final RepositoryRefKind kind in RepositoryRefKind.values)
        kind: repository.refs
            .where((RepositoryRefViewData ref) => ref.kind == kind)
            .toList(growable: false),
    };
    // Keep only tree-shaped sections eager (local branches and remotes need
    // their directory rows). Flat sections are built by the sliver lazily so
    // large tag/stash lists do not allocate every row during one build.
    final localBranchNodes = _buildLocalBranchTree(
      sections[RepositoryRefKind.localBranch]!,
    );
    final GitDesktopColors tokens = GitDesktopColors.of(context);
    final remoteTiles = _buildRemoteTiles(
      sections[RepositoryRefKind.remote]!,
      sections[RepositoryRefKind.remoteBranch]!,
      tokens,
    );

    return _SelectionPane(
      color: tokens.bgSidebar,
      child: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(
            child: _PaneHeader(title: '仓库', icon: GitDesktopIcons.folderOpen),
          ),
          // Tags sit between branches and remotes and stay listed while empty,
          // so the section is discoverable before the first tag exists.
          for (final RepositoryRefKind kind in const [
            RepositoryRefKind.workspace,
            RepositoryRefKind.localBranch,
            RepositoryRefKind.tag,
            RepositoryRefKind.remote,
          ])
            if (kind == RepositoryRefKind.localBranch
                ? localBranchNodes.isNotEmpty
                : kind == RepositoryRefKind.remote
                ? remoteTiles.isNotEmpty
                : kind == RepositoryRefKind.tag
                ? repository.refs.isNotEmpty
                : sections[kind]!.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _SectionHeader(
                  title: _refKindLabel(kind),
                  // Workspace rows already use the workspace glyph.
                  icon: kind == RepositoryRefKind.workspace
                      ? GitDesktopIcons.repository
                      : _refKindIcon(kind),
                  count: sections[kind]!.length,
                  menuItems: _createItemsFor(kind),
                  onAction: onAction,
                ),
              ),
              SliverList.builder(
                itemCount: kind == RepositoryRefKind.localBranch
                    ? localBranchNodes.length
                    : kind == RepositoryRefKind.remote
                    ? remoteTiles.length
                    : sections[kind]!.length,
                itemBuilder: (BuildContext context, int index) =>
                    kind == RepositoryRefKind.localBranch
                    ? _buildLocalBranchTile(localBranchNodes[index], tokens)
                    : kind == RepositoryRefKind.remote
                    ? remoteTiles[index]
                    : _buildRefTile(
                        sections[kind]![index],
                        tokens: tokens,
                        showIcon: kind != RepositoryRefKind.tag,
                      ),
              ),
            ],
          if (sections[RepositoryRefKind.stash]!.isNotEmpty)
            SliverList.builder(
              itemCount: sections[RepositoryRefKind.stash]!.length,
              itemBuilder: (BuildContext context, int index) => _buildRefTile(
                sections[RepositoryRefKind.stash]![index],
                tokens: tokens,
                indent:
                    sections[RepositoryRefKind.stash]![index].stashReference ==
                        null
                    ? 0
                    : 1,
              ),
            ),
          if (repository.refs.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: _PaneEmptyState(
                icon: GitDesktopIcons.branch,
                title: '暂无引用',
                message: '分支、远端和标签会显示在这里。',
              ),
            ),
        ],
      ),
    );
  }

  /// 中文：按需构建本地分支分区的顶层行；滚动到该行时才创建 Widget。
  /// English: Builds a top-level local-branch row on demand when sliver
  /// layout requests it.
  Widget _buildLocalBranchTile(
    _RefNavigationTreeNode node,
    GitDesktopColors tokens,
  ) {
    if (node.children.isEmpty) {
      return _buildRefTile(
        node.reference!,
        tokens: tokens,
        label: node.label,
        showIcon: false,
      );
    }
    return _RefDirectoryTile(
      key: ValueKey<String>('ref-directory:${node.path}'),
      node: node,
      depth: 0,
      colorFor: (ref) => _refGraphColor(repository, ref, tokens),
      isSelected: _isReferenceSelected,
      onSelected: onSelected,
      onActivated: onActivated,
      activationEnabled: !repository.blocksRepositoryMutations,
      contextItemsFor: _contextItemsFor,
      onContextAction: onContextAction,
    );
  }

  /// 中文：按远端名称归组远端跟踪引用，并显示可展开的远端父节点。
  /// English: Groups remote-tracking refs under expandable configured remotes.
  List<Widget> _buildRemoteTiles(
    List<RepositoryRefViewData> remotes,
    List<RepositoryRefViewData> remoteBranches,
    GitDesktopColors tokens,
  ) {
    return [
      for (final remote in remotes)
        _RemoteDirectoryTile(
          key: ValueKey<String>('remote-directory:${remote.id}'),
          remote: remote,
          isSelected:
              _isReferenceSelected(remote) ||
              remoteBranches.any(
                (branch) =>
                    branch.label.startsWith('${remote.label}/') &&
                    _isReferenceSelected(branch),
              ),
          contextItems: _contextItemsFor(remote),
          onContextAction: onContextAction == null
              ? null
              : (RepositoryRefContextAction action) =>
                    onContextAction!(remote, action),
          onSelected: onSelected == null ? null : () => onSelected!(remote),
          children:
              remoteBranches
                  .where(
                    (branch) => branch.label.startsWith('${remote.label}/'),
                  )
                  .toList(growable: false)
                ..sort((a, b) => a.label.compareTo(b.label)),
          childBuilder: (branch) => _buildRefTile(
            branch,
            tokens: tokens,
            label: branch.label.substring(remote.label.length + 1),
            indent: 1,
            showIcon: false,
          ),
        ),
    ];
  }

  /// 中文：创建保持选择、双击和右键行为的引用行。
  ///
  /// English: Creates a reference row while preserving selection, activation,
  /// and context-menu behavior.
  _RefTile _buildRefTile(
    RepositoryRefViewData ref, {
    required GitDesktopColors tokens,
    String? label,
    int indent = 0,
    bool showIcon = true,
  }) {
    final stashActionDisabled =
        ref.kind == RepositoryRefKind.stash &&
        ref.stashReference == null &&
        repository.disabledActions.contains(RepositoryAction.stash);
    final selectionCallback = onSelected == null || stashActionDisabled
        ? null
        : () => onSelected!(ref);
    return _RefTile(
      ref: ref,
      label: label,
      indent: indent,
      showIcon: showIcon,
      graphColor: _refGraphColor(repository, ref, tokens),
      isSelected: _isReferenceSelected(ref),
      onPointerDown: selectionCallback,
      onTap: ref.kind == RepositoryRefKind.stash ? null : selectionCallback,
      onDoubleTap:
          ref.kind == RepositoryRefKind.stash ||
              ref.isSymbolicRemote ||
              repository.blocksRepositoryMutations ||
              onActivated == null ||
              stashActionDisabled
          ? null
          : () => onActivated!(ref),
      contextItems: _contextItemsFor(ref),
      onContextAction: onContextAction == null
          ? null
          : (RepositoryRefContextAction action) =>
                onContextAction!(ref, action),
    );
  }

  /// 中文：判断一个引用是否应以当前选中状态显示。
  /// English: Determines whether a reference should render as selected.
  bool _isReferenceSelected(RepositoryRefViewData ref) =>
      selectedRefId == ref.id || (selectedRefId == null && ref.isSelected);

  /// 中文：查找远端分支所属的已配置远端名称。
  /// English: Finds the configured remote that owns a remote-tracking ref.
  String? _remoteNameFor(RepositoryRefViewData ref) {
    if (ref.kind == RepositoryRefKind.remote) return ref.label;
    if (ref.kind != RepositoryRefKind.remoteBranch) return null;
    final names =
        repository.refs
            .where((candidate) => candidate.kind == RepositoryRefKind.remote)
            .map((candidate) => candidate.label)
            .where((name) => ref.label.startsWith('$name/'))
            .toList(growable: false)
          ..sort((a, b) => b.length.compareTo(a.length));
    return names.firstOrNull;
  }

  /// 中文：根据引用类型及当前仓库状态构建右键菜单，并禁用不能安全执行的操作。
  ///
  /// English: Builds context-menu items from the reference kind and repository
  /// state, disabling operations that are not currently safe to run.
  List<_RefContextMenuItem> _contextItemsFor(RepositoryRefViewData ref) {
    final disabledActions = repository.disabledActions;
    final isBusy = repository.blocksRepositoryMutations;
    final canFetch =
        !isBusy && !disabledActions.contains(RepositoryAction.fetch);
    final canPull = !isBusy && !disabledActions.contains(RepositoryAction.pull);
    final canPush = !isBusy && !disabledActions.contains(RepositoryAction.push);
    // Pushing another branch does not depend on HEAD, only on a usable remote.
    final canPushOtherBranch =
        !isBusy &&
        !repository.isRefreshing &&
        repository.refs.any((ref) => ref.kind == RepositoryRefKind.remote);
    final hasConflicts = repository.changes.any(
      (change) => change.kind == RepositoryChangeKind.conflicted,
    );
    final canSwitch = !isBusy && !hasConflicts;
    final canMerge =
        !isBusy && !disabledActions.contains(RepositoryAction.mergeBranch);
    final canCreate =
        !isBusy && !disabledActions.contains(RepositoryAction.createBranch);
    final canManageLocalBranch = canCreate && !hasConflicts;
    final canManageRemote = !isBusy;
    final remoteName = _remoteNameFor(ref);
    if (ref.id == 'history') {
      return [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ];
    }
    if (ref.id == 'HEAD') {
      return [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ];
    }
    if (ref.kind == RepositoryRefKind.remoteBranch && ref.isSymbolicRemote) {
      return [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ];
    }
    return switch (ref.kind) {
      RepositoryRefKind.workspace => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.createStash,
          label: '贮藏当前改动',
          icon: GitDesktopIcons.stash,
          enabled:
              !isBusy &&
              !disabledActions.contains(RepositoryAction.stash) &&
              repository.changes.isNotEmpty &&
              !repository.changes.any(
                (change) => change.kind == RepositoryChangeKind.conflicted,
              ),
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.fetchOrigin,
          label: '获取 origin',
          icon: GitDesktopIcons.fetch,
          enabled: canFetch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
      RepositoryRefKind.localBranch when ref.isCurrent => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.fetchOrigin,
          label: '获取 origin',
          icon: GitDesktopIcons.fetch,
          enabled: canFetch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.pullCurrentBranch,
          label: '拉取当前分支',
          icon: GitDesktopIcons.pull,
          enabled: canPull,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.pushCurrentBranch,
          label: '推送当前分支',
          icon: GitDesktopIcons.push,
          enabled: canPush,
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.createBranchFromReference,
          label: '从此分支创建新分支',
          icon: GitDesktopIcons.branch,
          enabled: canCreate,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.renameLocalBranch,
          label: '重命名此分支',
          icon: GitDesktopIcons.rename,
          enabled: canManageLocalBranch,
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
      RepositoryRefKind.localBranch => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.createBranchFromReference,
          label: '从此分支创建新分支',
          icon: GitDesktopIcons.branch,
          enabled: canCreate,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.renameLocalBranch,
          label: '重命名分支',
          icon: GitDesktopIcons.rename,
          enabled: canManageLocalBranch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.deleteLocalBranch,
          label: '删除分支',
          icon: GitDesktopIcons.delete,
          enabled: canManageLocalBranch,
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.checkout,
          label: '切换到此分支',
          icon: GitDesktopIcons.checkout,
          enabled: canSwitch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.mergeIntoCurrent,
          label: '合并到当前分支',
          icon: GitDesktopIcons.merge,
          enabled: canMerge,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.pushBranch,
          label: '推送此分支…',
          icon: GitDesktopIcons.push,
          enabled: canPushOtherBranch,
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
      RepositoryRefKind.remoteBranch => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.checkout,
          label: '创建本地跟踪分支并切换',
          icon: GitDesktopIcons.checkout,
          enabled: canSwitch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.fetchOrigin,
          label: remoteName == null ? '获取远端' : '获取 $remoteName',
          icon: GitDesktopIcons.fetch,
          enabled: canFetch,
        ),
        const _RefContextMenuItem.divider(),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
      RepositoryRefKind.remote => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.fetchOrigin,
          label: '从 ${ref.label} 获取',
          icon: GitDesktopIcons.fetch,
          enabled: canFetch,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.pullCurrentBranch,
          label: '从 ${ref.label} 拉取…',
          icon: GitDesktopIcons.pull,
          enabled: canPull,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.pushCurrentBranch,
          label: '推送到 ${ref.label}…',
          icon: GitDesktopIcons.push,
          enabled: canPush,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.copyRemoteUrl,
          label: '复制远端地址',
          icon: GitDesktopIcons.remote,
          enabled: ref.secondaryLabel != null,
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.removeRemote,
          label: '移除 ${ref.label}',
          icon: GitDesktopIcons.removeCircle,
          enabled: canManageRemote,
        ),
      ],
      RepositoryRefKind.stash => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.manageStashes,
          label: '管理贮藏',
          icon: GitDesktopIcons.stash,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
      _ => [
        _RefContextMenuItem(
          action: RepositoryRefContextAction.refresh,
          label: '刷新仓库',
          icon: GitDesktopIcons.refresh,
          enabled: !disabledActions.contains(RepositoryAction.refresh),
        ),
      ],
    };
  }
}

final class _RefContextMenuItem {
  const _RefContextMenuItem({
    required this.action,
    required this.label,
    required this.icon,
    required this.enabled,
  }) : isDivider = false;

  const _RefContextMenuItem.divider()
    : action = null,
      label = '',
      icon = null,
      enabled = false,
      isDivider = true;

  final RepositoryRefContextAction? action;
  final String label;
  final IconData? icon;
  final bool enabled;
  final bool isDivider;
}

/// 中文：返回引用类型在导航栏中展示的本地化名称。
///
/// English: Returns the localized name shown in navigation for a ref type.
String _refKindLabel(RepositoryRefKind kind) {
  return switch (kind) {
    RepositoryRefKind.workspace => '工作区',
    RepositoryRefKind.localBranch => '分支',
    RepositoryRefKind.remote => '远端',
    RepositoryRefKind.remoteBranch => '远端',
    RepositoryRefKind.tag => '标签',
    RepositoryRefKind.stash => '贮藏',
  };
}

/// 中文：返回与引用类型对应的导航图标。
///
/// English: Returns the navigation icon associated with a ref type.
IconData _refKindIcon(RepositoryRefKind kind) {
  return switch (kind) {
    RepositoryRefKind.workspace => GitDesktopIcons.workspace,
    RepositoryRefKind.localBranch => GitDesktopIcons.branch,
    RepositoryRefKind.remote => GitDesktopIcons.remote,
    RepositoryRefKind.remoteBranch => GitDesktopIcons.remote,
    RepositoryRefKind.tag => GitDesktopIcons.tag,
    RepositoryRefKind.stash => GitDesktopIcons.stash,
  };
}

/// 中文：返回左侧引用图标复用的提交图车道颜色；游离 HEAD 使用警告色，
/// 远端分支使用远端引用色，其他非分支引用保持主题中性色。
///
/// English: Returns the commit-graph lane color reused by a sidebar ref icon.
/// A detached HEAD uses the warning color, remote branches the remote-ref
/// color, and other non-branch refs keep the theme's neutral color.
Color? _refGraphColor(
  RepositoryViewData repository,
  RepositoryRefViewData ref,
  GitDesktopColors tokens,
) {
  if (ref.id == 'HEAD') return tokens.warning;
  if (ref.kind == RepositoryRefKind.remoteBranch) return tokens.refRemoteFg;
  final List<Color> lanes = tokens.lanes;
  CommitViewData? commit;
  for (final candidate in repository.commits) {
    if (candidate.refs.contains(ref.label)) {
      commit = candidate;
      break;
    }
  }
  if (commit != null) {
    return lanes[commit.graph.colorIndex.abs() % lanes.length];
  }
  if (ref.kind == RepositoryRefKind.localBranch) {
    final localBranches = repository.refs
        .where(
          (candidate) =>
              candidate.kind == RepositoryRefKind.localBranch &&
              candidate.id != 'HEAD',
        )
        .toList(growable: false);
    final isPrimary =
        ref.label == repository.primaryLocalBranch ||
        (repository.primaryLocalBranch == null &&
            ref.label == repository.currentBranch);
    if (isPrimary) return lanes.first;
    final index = localBranches.indexWhere(
      (candidate) => candidate.id == ref.id,
    );
    if (index >= 0) {
      return lanes[(index + 1) % lanes.length];
    }
  }
  return null;
}

/// A directory node derived from slash-delimited local branch names.
///
/// 中文：由带斜杠的本地分支名派生的目录节点；叶节点持有真实 Git 引用。
final class _RefNavigationTreeNode {
  _RefNavigationTreeNode({required this.label, required this.path});

  final String label;
  final String path;
  RepositoryRefViewData? reference;
  final Map<String, _RefNavigationTreeNode> children =
      <String, _RefNavigationTreeNode>{};
}

/// 中文：按 `/` 将本地分支构造成稳定顺序的目录树。
///
/// English: Builds a stable-order directory tree by splitting local branch
/// names on `/`.
List<_RefNavigationTreeNode> _buildLocalBranchTree(
  List<RepositoryRefViewData> references,
) {
  final roots = <String, _RefNavigationTreeNode>{};
  for (final ref in references) {
    final segments = ref.label
        .split('/')
        .where((String segment) => segment.isNotEmpty)
        .toList(growable: false);
    if (segments.isEmpty) continue;

    Map<String, _RefNavigationTreeNode> siblings = roots;
    _RefNavigationTreeNode? node;
    var path = '';
    for (final segment in segments) {
      path = path.isEmpty ? segment : '$path/$segment';
      node = siblings.putIfAbsent(
        segment,
        () => _RefNavigationTreeNode(label: segment, path: path),
      );
      siblings = node.children;
    }
    node!.reference = ref;
  }
  return roots.values.toList(growable: false);
}

/// Displays one virtual branch directory and its nested local branch entries.
///
/// 中文：显示一个虚拟分支目录及其嵌套的本地分支条目。
final class _RefDirectoryTile extends StatefulWidget {
  const _RefDirectoryTile({
    super.key,
    required this.node,
    required this.depth,
    required this.colorFor,
    required this.isSelected,
    required this.onSelected,
    required this.onActivated,
    required this.activationEnabled,
    required this.contextItemsFor,
    required this.onContextAction,
  });

  final _RefNavigationTreeNode node;
  final int depth;
  final Color? Function(RepositoryRefViewData ref) colorFor;
  final bool Function(RepositoryRefViewData ref) isSelected;
  final RepositoryRefCallback? onSelected;
  final RepositoryRefCallback? onActivated;
  final bool activationEnabled;
  final List<_RefContextMenuItem> Function(RepositoryRefViewData ref)
  contextItemsFor;
  final RepositoryRefContextActionCallback? onContextAction;

  /// 中文：创建目录节点的可折叠状态。
  /// English: Creates the collapsible state for a directory node.
  @override
  State<_RefDirectoryTile> createState() => _RefDirectoryTileState();
}

/// Displays one configured remote and its remote-tracking refs.
///
/// 中文：显示一个可展开的远端及其远端跟踪引用，并为远端名称提供紧凑右键菜单。
final class _RemoteDirectoryTile extends StatefulWidget {
  const _RemoteDirectoryTile({
    super.key,
    required this.remote,
    required this.children,
    required this.childBuilder,
    required this.isSelected,
    required this.contextItems,
    required this.onContextAction,
    required this.onSelected,
  });

  final RepositoryRefViewData remote;
  final List<RepositoryRefViewData> children;
  final Widget Function(RepositoryRefViewData ref) childBuilder;
  final bool isSelected;
  final List<_RefContextMenuItem> contextItems;
  final ValueChanged<RepositoryRefContextAction>? onContextAction;
  final VoidCallback? onSelected;

  @override
  State<_RemoteDirectoryTile> createState() => _RemoteDirectoryTileState();
}

class _RemoteDirectoryTileState extends State<_RemoteDirectoryTile> {
  var _isExpanded = true;

  /// 中文：切换远端分组的展开状态，并将选择交给共享的引用状态。
  /// English: Toggles the remote group and delegates selection to shared ref
  /// state.
  void _toggleExpanded() {
    widget.onSelected?.call();
    setState(() => _isExpanded = !_isExpanded);
  }

  /// 中文：以紧凑、无图标样式显示远端名称的右键操作。
  /// English: Shows the compact, text-first context menu for a remote name.
  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final handler = widget.onContextAction;
    if (handler == null || widget.contextItems.isEmpty) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selection = await showMenu<RepositoryRefContextAction>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final item in widget.contextItems)
          if (item.isDivider)
            const PopupMenuDivider()
          else
            PopupMenuItem<RepositoryRefContextAction>(
              value: item.action,
              enabled: item.enabled,
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(item.label),
            ),
      ],
    );
    if (selection != null) handler(selection);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSelected = widget.isSelected;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _isExpanded,
          selected: isSelected,
          label: '远端 ${widget.remote.label}',
          child: Tooltip(
            message: widget.remote.secondaryLabel ?? widget.remote.label,
            waitDuration: const Duration(milliseconds: 650),
            child: GestureDetector(
              onLongPressStart: (details) =>
                  unawaited(_showContextMenu(context, details.globalPosition)),
              child: InkWell(
                onTap: _toggleExpanded,
                onSecondaryTapDown: (details) => unawaited(
                  _showContextMenu(context, details.globalPosition),
                ),
                child: Container(
                  height: _scaledDenseHeight(context, GitDesktopSize.rowList),
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  color: isSelected
                      ? ListTileTheme.of(context).selectedTileColor
                      : null,
                  child: Row(
                    children: [
                      Icon(
                        _isExpanded
                            ? GitDesktopIcons.chevronDown
                            : GitDesktopIcons.chevronRight,
                        size: 16,
                        color: isSelected
                            ? colors.onSecondaryContainer
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          widget.remote.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isSelected
                                ? colors.onSecondaryContainer
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_isExpanded)
          for (final child in widget.children) widget.childBuilder(child),
      ],
    );
  }
}

class _RefDirectoryTileState extends State<_RefDirectoryTile> {
  var _isExpanded = true;

  /// 中文：切换目录的展开状态，不影响其子分支的选择状态。
  /// English: Toggles directory expansion without changing child selection.
  void _toggleExpanded() => setState(() => _isExpanded = !_isExpanded);

  /// 中文：构建目录标题及其已展开的嵌套分支。
  /// English: Builds the directory header and, when expanded, its nested
  /// branches.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final leftInset = 14.0 + widget.depth * 18;
    final childDepth = widget.depth + 1;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _isExpanded,
          label: '分支目录 ${widget.node.path}',
          child: Tooltip(
            message: widget.node.path,
            waitDuration: const Duration(milliseconds: 650),
            child: InkWell(
              onTap: _toggleExpanded,
              child: Container(
                height: _scaledDenseHeight(context, GitDesktopSize.rowList),
                padding: EdgeInsets.only(left: leftInset, right: 8),
                child: Row(
                  children: [
                    Icon(
                      _isExpanded
                          ? GitDesktopIcons.chevronDown
                          : GitDesktopIcons.chevronRight,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      _isExpanded
                          ? GitDesktopIcons.folderOpen
                          : GitDesktopIcons.folder,
                      size: 15,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.node.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_isExpanded) ...[
          if (widget.node.reference case final ref?)
            _RefTile(
              ref: ref,
              label: widget.node.label,
              indent: childDepth,
              showIcon: false,
              graphColor: widget.colorFor(ref),
              isSelected: widget.isSelected(ref),
              onPointerDown: widget.onSelected == null
                  ? null
                  : () => widget.onSelected!(ref),
              onTap: widget.onSelected == null
                  ? null
                  : () => widget.onSelected!(ref),
              onDoubleTap:
                  widget.onActivated == null || !widget.activationEnabled
                  ? null
                  : () => widget.onActivated!(ref),
              contextItems: widget.contextItemsFor(ref),
              onContextAction: widget.onContextAction == null
                  ? null
                  : (RepositoryRefContextAction action) =>
                        widget.onContextAction!(ref, action),
            ),
          for (final child in widget.node.children.values)
            if (child.children.isEmpty)
              _RefTile(
                ref: child.reference!,
                label: child.label,
                indent: childDepth,
                showIcon: false,
                graphColor: widget.colorFor(child.reference!),
                isSelected: widget.isSelected(child.reference!),
                onPointerDown: widget.onSelected == null
                    ? null
                    : () => widget.onSelected!(child.reference!),
                onTap: widget.onSelected == null
                    ? null
                    : () => widget.onSelected!(child.reference!),
                onDoubleTap:
                    widget.onActivated == null || !widget.activationEnabled
                    ? null
                    : () => widget.onActivated!(child.reference!),
                contextItems: widget.contextItemsFor(child.reference!),
                onContextAction: widget.onContextAction == null
                    ? null
                    : (RepositoryRefContextAction action) =>
                          widget.onContextAction!(child.reference!, action),
              )
            else
              _RefDirectoryTile(
                key: ValueKey<String>('ref-directory:${child.path}'),
                node: child,
                depth: childDepth,
                colorFor: widget.colorFor,
                isSelected: widget.isSelected,
                onSelected: widget.onSelected,
                onActivated: widget.onActivated,
                activationEnabled: widget.activationEnabled,
                contextItemsFor: widget.contextItemsFor,
                onContextAction: widget.onContextAction,
              ),
        ],
      ],
    );
  }
}

class _RefTile extends StatelessWidget {
  const _RefTile({
    required this.ref,
    this.label,
    this.indent = 0,
    this.showIcon = true,
    this.graphColor,
    required this.isSelected,
    required this.onPointerDown,
    required this.onTap,
    required this.onDoubleTap,
    required this.contextItems,
    required this.onContextAction,
  });

  final RepositoryRefViewData ref;
  final String? label;
  final int indent;
  final bool showIcon;
  final Color? graphColor;
  final bool isSelected;
  final VoidCallback? onPointerDown;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final List<_RefContextMenuItem> contextItems;
  final ValueChanged<RepositoryRefContextAction>? onContextAction;

  /// 中文：在指针位置显示引用的上下文菜单，并将选中动作交给上层应用执行。
  ///
  /// English: Shows this reference's context menu at the pointer position and
  /// forwards its selected action to the application layer.
  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final handler = onContextAction;
    if (handler == null || contextItems.isEmpty) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selection = await showMenu<RepositoryRefContextAction>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final item in contextItems)
          if (item.isDivider)
            const PopupMenuDivider()
          else
            PopupMenuItem<RepositoryRefContextAction>(
              value: item.action,
              enabled: item.enabled,
              child: Row(
                children: [
                  Icon(item.icon, size: 18),
                  const SizedBox(width: 10),
                  Text(item.label),
                ],
              ),
            ),
      ],
    );
    if (selection != null) handler(selection);
  }

  /// 中文：构建引用导航行，在分支名称右侧显示领先和落后的计数标签。
  /// English: Builds the reference row with an ahead/behind badge beside the branch name.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String tracking = [
      if (ref.ahead > 0) '↑${ref.ahead}',
      if (ref.behind > 0) '↓${ref.behind}',
    ].join(' ');
    final displayLabel = label ?? ref.label;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter): ?onDoubleTap,
        if (onContextAction != null && contextItems.isNotEmpty) ...{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
              unawaited(_showContextMenu(context, _globalCenter(context))),
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              unawaited(_showContextMenu(context, _globalCenter(context))),
        },
      },
      child: Semantics(
        button: true,
        enabled: onPointerDown != null || onTap != null,
        onTap: onTap ?? onPointerDown,
        onLongPress: onContextAction == null || contextItems.isEmpty
            ? null
            : () =>
                  unawaited(_showContextMenu(context, _globalCenter(context))),
        selected: isSelected,
        label: '${_refKindLabel(ref.kind)} $displayLabel',
        child: Opacity(
          opacity: onPointerDown == null && onTap == null ? 0.5 : 1,
          child: Tooltip(
            message: ref.secondaryLabel ?? ref.label,
            waitDuration: const Duration(milliseconds: 650),
            child: GestureDetector(
              onLongPressStart: (details) =>
                  unawaited(_showContextMenu(context, details.globalPosition)),
              child: Listener(
                onPointerDown: (event) {
                  if (event.buttons == kPrimaryButton) onPointerDown?.call();
                },
                child: InkWell(
                  onTap: onTap,
                  onDoubleTap: onDoubleTap,
                  onSecondaryTapDown: (details) => unawaited(
                    _showContextMenu(context, details.globalPosition),
                  ),
                  child: Container(
                    height: _scaledDenseHeight(context, GitDesktopSize.rowList),
                    padding: EdgeInsets.only(left: 14 + indent * 18, right: 8),
                    color: isSelected
                        ? ListTileTheme.of(context).selectedTileColor
                        : null,
                    child: Row(
                      children: [
                        if (showIcon || ref.id == 'HEAD' || ref.isCurrent)
                          Icon(
                            key: ValueKey<String>('ref-nav-icon:${ref.id}'),
                            ref.isCurrent
                                ? GitDesktopIcons.head
                                : _refKindIcon(ref.kind),
                            size: 15,
                            color:
                                graphColor ??
                                (ref.isCurrent
                                    ? colors.primary
                                    : colors.onSurfaceVariant),
                          )
                        else
                          const SizedBox(width: 15),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            displayLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: ref.isCurrent
                                  ? FontWeight.w600
                                  : null,
                              color: isSelected
                                  ? colors.onSecondaryContainer
                                  : null,
                            ),
                          ),
                        ),
                        if (tracking.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          DecoratedBox(
                            key: ValueKey<String>(
                              'ref-tracking-badge:${ref.id}',
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(
                                GitDesktopRadius.xs,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              child: Text(
                                tracking,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ] else if (ref.childCount case final int count)
                          Text(
                            '$count',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 中文：返回组件渲染区域中心的全局坐标，供键盘和辅助功能定位上下文菜单。
/// English: Returns the global center of a rendered widget for keyboard and
/// accessibility context-menu placement.
Offset _globalCenter(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.hasSize) return Offset.zero;
  return renderObject.localToGlobal(renderObject.size.center(Offset.zero));
}

// Sourcetree's history uses compact 24px rows: this keeps the commit graph
// readable while giving each history entry a little more breathing room.
const double _historyRowHeight = GitDesktopSize.rowHistory;

/// 中文：按系统文字缩放提升紧凑控件的最小高度，避免大字号被裁切。
///
/// English: Raises compact control heights with the system text scale while
/// allowing the rows to keep enlarged text visible.
double _scaledDenseHeight(BuildContext context, double base) {
  final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
  return base * scale;
}

const double _historyDescriptionMinimumWidth = 0;
const double _historyGraphMinimumWidth = 0;
const double _historyCommitMinimumWidth = 0;
const double _historyAuthorMinimumWidth = 0;
const double _historyDateMinimumWidth = 0;

const double _historyColumnHandleWidth = 5;

/// 中文：返回提交图最左侧车道中心，使工作区节点与游离 HEAD 基点严格对齐。
///
/// English: Returns the leftmost graph-lane center shared by the workspace
/// marker and a detached-HEAD base node.
double _historyGraphLaneStart(bool compact) => compact ? 6 : 8;

/// 中文：返回与参照图一致的紧凑提交车道间距。
/// English: Returns the compact commit-lane spacing used by the reference UI.
double _historyGraphLaneSpacing(bool compact) => compact ? 9 : 11;

// Room right of the last lane center for its node and the folded marker.
const double _historyGraphTrailingWidth = 7;

/// 中文：返回完整显示指定数量车道所需的图栏宽度。
/// English: Returns the column width that shows the given lanes in full.
double _historyGraphWidthFor(int laneCount, bool compact) =>
    _historyGraphLaneStart(compact) +
    _historyGraphLaneSpacing(compact) * (laneCount - 1) +
    _historyGraphTrailingWidth;

/// 中文：返回图栏宽度可容纳的车道数，至少保留一条车道和一个折叠栏。
/// English: Returns how many lanes fit the column, keeping at least one lane
/// plus the folded column.
int _historyGraphLaneCapacity(double width, bool compact) => math.max(
  2,
  ((width - _historyGraphLaneStart(compact) - _historyGraphTrailingWidth) /
              _historyGraphLaneSpacing(compact))
          .floor() +
      1,
);

final class _HistoryColumnWidths {
  const _HistoryColumnWidths({
    required this.availableWidth,
    required this.graph,
    required this.graphMinimum,
    required this.commit,
    required this.commitMinimum,
    required this.commitMaximum,
    required this.author,
    required this.authorMinimum,
    required this.date,
    required this.dateMinimum,
  });

  final double availableWidth;
  final double graph;
  final double graphMinimum;
  final double commit;
  final double commitMinimum;
  final double commitMaximum;
  final double author;
  final double authorMinimum;
  final double date;
  final double dateMinimum;

  /// 中文：返回扣除固定列、分隔线和行内边距后的描述列宽度。
  /// English: Returns the description width remaining after columns, dividers and row padding.
  double get description => math.max(
    0,
    availableWidth -
        graph -
        commit -
        author -
        date -
        4 * _historyColumnHandleWidth -
        16,
  );
}

/// Reuses the workspace's Sourcetree-style commit history table in focused
/// workflows such as patch creation.
/// 中文：在创建补丁等聚焦流程中复用工作区的 Sourcetree 风格提交历史表格。
class RepositoryHistoryPane extends StatelessWidget {
  const RepositoryHistoryPane({
    super.key,
    required this.repository,
    required this.onSelected,
    this.onActivated,
    this.onLoadMore,
    this.onContextAction,
    this.selectedCommitIds,
    this.showPaneHeader = true,
    this.includeUncommittedChanges = true,
  });

  final RepositoryViewData repository;
  final RepositoryCommitCallback? onSelected;
  final RepositoryCommitActivationCallback? onActivated;
  final RepositoryCommitContextActionCallback? onContextAction;
  final VoidCallback? onLoadMore;
  final Set<String>? selectedCommitIds;
  final bool showPaneHeader;
  final bool includeUncommittedChanges;

  @override
  Widget build(BuildContext context) => _HistoryPane(
    repository: repository,
    onSelected: onSelected,
    onActivated: onActivated,
    onContextAction: onContextAction,
    onLoadMore: onLoadMore,
    onUncommittedChangesSelected: null,
    selectedCommitIds: selectedCommitIds,
    showPaneHeader: showPaneHeader,
    includeUncommittedChanges: includeUncommittedChanges,
  );
}

class _HistoryPane extends StatefulWidget {
  const _HistoryPane({
    required this.repository,
    required this.onSelected,
    required this.onActivated,
    required this.onUncommittedChangesSelected,
    this.onLoadMore,
    this.onScopeChanged,
    this.onContextAction,
    this.showSearch = false,
    this.onSearchChanged,
    this.selectedCommitIds,
    this.showPaneHeader = true,
    this.includeUncommittedChanges = true,
  });

  final RepositoryViewData repository;
  final RepositoryCommitCallback? onSelected;
  final RepositoryCommitActivationCallback? onActivated;
  final RepositoryCommitContextActionCallback? onContextAction;
  final VoidCallback? onUncommittedChangesSelected;
  final VoidCallback? onLoadMore;

  /// 中文：切换历史范围；为空时不显示范围下拉。
  /// English: Changes the history scope; null hides the scope menu.
  final ValueChanged<RepositoryHistoryScope>? onScopeChanged;
  final bool showSearch;
  final ValueChanged<String>? onSearchChanged;
  final Set<String>? selectedCommitIds;
  final bool showPaneHeader;
  final bool includeUncommittedChanges;

  @override
  State<_HistoryPane> createState() => _HistoryPaneState();
}

class _HistoryPaneState extends State<_HistoryPane> {
  final ScrollController _scrollController = ScrollController();
  final bool _showRemoteRefs = true;
  final bool _compactGraph = false;
  double? _graphColumnWidth;
  double? _commitColumnWidth;
  double? _authorColumnWidth;
  double? _dateColumnWidth;

  List<CommitViewData>? _historyGraphCommits;
  String? _historyGraphHeadId;
  bool? _historyGraphDetachedHead;
  bool? _historyGraphShowsWorkspace;
  bool _connectsWorkspace = false;
  int _graphLaneCount = 1;
  Map<String, CommitGraphViewData> _fallbackGraphCache =
      const <String, CommitGraphViewData>{};

  @override
  void initState() {
    super.initState();
    _scheduleFocusedRefScroll();
  }

  @override
  void didUpdateWidget(_HistoryPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository.historyScope != widget.repository.historyScope) {
      _scheduleScopeChangeScroll();
    }
    final focusedId = widget.repository.focusedRefCommitId;
    final selectedId = widget.repository.selectedCommit?.oid;
    if (focusedId != null &&
        selectedId == focusedId &&
        (oldWidget.repository.focusedRefCommitId != focusedId ||
            oldWidget.repository.selectedCommit?.oid != selectedId)) {
      _scheduleFocusedRefScroll();
    }
  }

  /// 中文：范围切换后行号全部变化，因此跳到仍选中的提交；没有选中项时回到顶部。
  /// English: A scope change renumbers every row, so jump to the commit that is
  /// still selected, or to the top without one.
  void _scheduleScopeChangeScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final objectId = widget.repository.selectedCommit?.oid;
      final index = _visibleCommits(
        widget.repository,
      ).indexWhere((commit) => commit.oid == objectId);
      final row = index <= 0
          ? 0
          : index + (widget.repository.isWorkingTreeClean ? 0 : 1);
      _scrollController.jumpTo(
        (row * _scaledDenseHeight(context, _historyRowHeight)).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        ),
      );
    });
  }

  /// 中文：在历史列表完成布局后，将选中分支的尖端提交滚动到可见区域顶部。
  /// English: Scrolls the selected branch tip to the top after history layout.
  void _scheduleFocusedRefScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final objectId = widget.repository.focusedRefCommitId;
      if (objectId == null) return;
      final index = _visibleCommits(
        widget.repository,
      ).indexWhere((commit) => commit.oid == objectId);
      if (index < 0) return;
      final rowIndex = index + (widget.repository.isWorkingTreeClean ? 0 : 1);
      final target = (rowIndex * _scaledDenseHeight(context, _historyRowHeight))
          .clamp(0.0, _scrollController.position.maxScrollExtent);
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 中文：构建历史列表，窗口缩放和列宽调整复用已计算的提交图数据。
  /// English: Builds history using cached graph data during window and column resizing.
  @override
  Widget build(BuildContext context) {
    final historyRowHeight = _scaledDenseHeight(context, _historyRowHeight);
    final showUncommittedChanges =
        widget.includeUncommittedChanges &&
        !widget.repository.isWorkingTreeClean;
    final commits = _visibleCommits(widget.repository);
    _updateHistoryGraphCache(
      commits,
      headId: widget.repository.headOid,
      isDetachedHead: widget.repository.isDetachedHead,
      showWorkspaceNode: showUncommittedChanges,
    );
    final fallbackGraphs = _fallbackGraphCache;
    final uncommittedChangesSelected =
        widget.repository.isUncommittedChangesSelected;
    final historyRowCount = commits.length + (showUncommittedChanges ? 1 : 0);
    final showLoadMoreRow =
        widget.repository.hasMoreHistory ||
        widget.repository.isHistoryLoading ||
        widget.repository.historyLoadError != null;
    final historyListItemCount = historyRowCount + (showLoadMoreRow ? 1 : 0);
    return _SelectionPane(
      child: Column(
        children: [
          if (widget.showPaneHeader)
            _PaneHeader(
              title: '历史',
              icon: GitDesktopIcons.history,
              trailing: '${commits.length} 个提交',
              accessory: widget.onScopeChanged == null
                  ? null
                  : _HistoryScopeMenu(
                      scope: widget.repository.historyScope,
                      branchNames: [
                        for (final ref in widget.repository.refs)
                          if (ref.kind == RepositoryRefKind.localBranch &&
                              ref.id != 'HEAD')
                            ref.label,
                      ],
                      enabled: widget.repository.canChangeHistoryScope,
                      onChanged: widget.onScopeChanged!,
                    ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final widths = _historyColumnWidths(
                  constraints.maxWidth,
                  compact: _compactGraph,
                );
                final laneCapacity = _historyGraphLaneCapacity(
                  widths.graph,
                  _compactGraph,
                );
                final foldGraph = _graphLaneCount > laneCapacity;
                return Column(
                  children: [
                    if (widget.showSearch)
                      _CompactHistorySearchBar(
                        query: widget.repository.searchQuery,
                        onChanged: widget.onSearchChanged,
                      ),
                    _HistoryColumnHeader(
                      widths: widths,
                      onGraphDelta: (delta) =>
                          _resizeGraphColumn(widths, delta),
                      onDescriptionDelta: (delta) =>
                          _resizeDescriptionColumn(widths, delta),
                      onCommitDelta: (delta) =>
                          _resizeCommitColumn(widths, delta),
                      onAuthorDelta: (delta) =>
                          _resizeAuthorColumn(widths, delta),
                    ),
                    Expanded(
                      child: historyRowCount == 0 && !showLoadMoreRow
                          ? const _PaneEmptyState(
                              icon: GitDesktopIcons.commit,
                              title: '暂无提交',
                              message: '空仓库的首次提交会显示在这里。',
                            )
                          : Stack(
                              children: [
                                NotificationListener<ScrollNotification>(
                                  onNotification: (notification) {
                                    if (notification
                                            is ScrollUpdateNotification &&
                                        widget.repository.hasMoreHistory &&
                                        !widget.repository.isHistoryLoading &&
                                        widget.repository.historyLoadError ==
                                            null &&
                                        notification.metrics.extentAfter <=
                                            historyRowHeight * 2) {
                                      widget.onLoadMore?.call();
                                    }
                                    return false;
                                  },
                                  child: ListView.builder(
                                    controller: _scrollController,
                                    itemExtent: historyRowHeight,
                                    itemCount: historyListItemCount,
                                    itemBuilder: (BuildContext context, int index) {
                                      if (index == historyRowCount) {
                                        return _HistoryLoadMoreRow(
                                          isLoading: widget
                                              .repository
                                              .isHistoryLoading,
                                          error: widget
                                              .repository
                                              .historyLoadError,
                                          onPressed: widget.onLoadMore,
                                        );
                                      }
                                      if (showUncommittedChanges &&
                                          index == 0) {
                                        return _UncommittedChangesRow(
                                          isSelected:
                                              uncommittedChangesSelected,
                                          compactGraph: _compactGraph,
                                          connectsToHead: _connectsWorkspace,
                                          widths: widths,
                                          onTap: widget
                                              .onUncommittedChangesSelected,
                                        );
                                      }
                                      final commitIndex =
                                          index -
                                          (showUncommittedChanges ? 1 : 0);
                                      final CommitViewData commit =
                                          commits[commitIndex];
                                      final fullGraph =
                                          fallbackGraphs[commit.oid] ??
                                          commit.graph;
                                      final graph = foldGraph
                                          ? foldCommitGraphRow(
                                              fullGraph,
                                              visibleLanes: laneCapacity,
                                            )
                                          : fullGraph;
                                      return _CommitRow(
                                        commit: commit.copyWith(
                                          graph: graph,
                                          isSelected:
                                              widget.selectedCommitIds
                                                  ?.contains(commit.oid) ??
                                              commit.isSelected,
                                        ),
                                        currentBranch:
                                            widget.repository.currentBranch,
                                        primaryLocalBranch: widget
                                            .repository
                                            .primaryLocalBranch,
                                        ahead: widget.repository.ahead,
                                        showRemoteRefs: _showRemoteRefs,
                                        compactGraph: _compactGraph,
                                        widths: widths,
                                        onTap: widget.onSelected == null
                                            ? null
                                            : () => widget.onSelected!(commit),
                                        onDoubleTap:
                                            widget
                                                    .repository
                                                    .blocksRepositoryMutations ||
                                                widget.onActivated == null
                                            ? null
                                            : () => widget.onActivated!(commit),
                                        onContextAction:
                                            widget.onContextAction == null
                                            ? null
                                            : (action) =>
                                                  widget.onContextAction!(
                                                    commit,
                                                    action,
                                                  ),
                                        mutationActionsEnabled: !widget
                                            .repository
                                            .blocksRepositoryMutations,
                                      );
                                    },
                                  ),
                                ),
                                _HistoryResizeOverlay(
                                  widths: widths,
                                  onGraphDelta: (delta) =>
                                      _resizeGraphColumn(widths, delta),
                                  onDescriptionDelta: (delta) =>
                                      _resizeDescriptionColumn(widths, delta),
                                  onCommitDelta: (delta) =>
                                      _resizeCommitColumn(widths, delta),
                                  onAuthorDelta: (delta) =>
                                      _resizeAuthorColumn(widths, delta),
                                ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Resolves preferred history widths and shrinks them to the current viewport.
  /// 中文：读取历史列宽偏好，并按当前视口收缩。
  _HistoryColumnWidths _historyColumnWidths(
    double availableWidth, {
    required bool compact,
  }) {
    final memory = WorkspaceLayoutMemory.of(context);
    final graphMinimum = _historyGraphMinimumWidth;
    final commitMinimum = _historyCommitMinimumWidth;
    final authorMinimum = _historyAuthorMinimumWidth;
    final dateMinimum = _historyDateMinimumWidth;
    final commitPreferred =
        ((memory == null ? _commitColumnWidth : memory['historyCommit']) ??
                (compact ? 82 : 108))
            .clamp(commitMinimum, availableWidth)
            .toDouble();
    final authorPreferred =
        ((memory == null ? _authorColumnWidth : memory['historyAuthor']) ??
                (compact ? 130 : 180))
            .clamp(authorMinimum, availableWidth)
            .toDouble();
    final datePreferred =
        ((memory == null ? _dateColumnWidth : memory['historyDate']) ??
                (compact ? 75 : 86))
            .clamp(dateMinimum, availableWidth)
            .toDouble();
    // Without a saved width the graph grows to show every lane, but leaves the
    // description at least as much of the space that the other columns spare.
    final spareWidth =
        availableWidth -
        commitPreferred -
        authorPreferred -
        datePreferred -
        (_historyColumnHandleWidth * 4) -
        16;
    final graphDefault = compact ? 70.0 : 96.0;
    final graphAutomatic = math.max(
      graphDefault,
      math.min(_historyGraphWidthFor(_graphLaneCount, compact), spareWidth / 2),
    );
    final graphPreferred =
        ((memory == null ? _graphColumnWidth : memory['historyGraph']) ??
                graphAutomatic)
            .clamp(graphMinimum, availableWidth)
            .toDouble();
    final preferredFixedWidth =
        graphPreferred + commitPreferred + authorPreferred + datePreferred;
    final availableFixedWidth = math.max(
      0,
      availableWidth -
          (_historyColumnHandleWidth * 4) -
          16 -
          _historyDescriptionMinimumWidth,
    );
    final minimumFixedWidth =
        graphMinimum + commitMinimum + authorMinimum + dateMinimum;
    final shrinkRatio = preferredFixedWidth <= minimumFixedWidth
        ? 0.0
        : preferredFixedWidth <= availableFixedWidth
        ? 1.0
        : ((availableFixedWidth - minimumFixedWidth) /
                  (preferredFixedWidth - minimumFixedWidth))
              .clamp(0.0, 1.0)
              .toDouble();
    final graph = graphMinimum + (graphPreferred - graphMinimum) * shrinkRatio;
    final commit =
        commitMinimum + (commitPreferred - commitMinimum) * shrinkRatio;
    final author =
        authorMinimum + (authorPreferred - authorMinimum) * shrinkRatio;
    final date = dateMinimum + (datePreferred - dateMinimum) * shrinkRatio;
    final fixedWidth =
        graph +
        author +
        date +
        (_historyColumnHandleWidth * 4) +
        16 +
        _historyDescriptionMinimumWidth;
    final double commitMaximum = math
        .max(commitMinimum, availableWidth - fixedWidth)
        .toDouble();
    return _HistoryColumnWidths(
      availableWidth: availableWidth,
      graph: graph,
      graphMinimum: graphMinimum,
      commit: commit,
      commitMinimum: commitMinimum,
      commitMaximum: commitMaximum,
      author: author,
      authorMinimum: authorMinimum,
      date: date,
      dateMinimum: dateMinimum,
    );
  }

  /// Resizes the description column by saving the adjacent commit width.
  /// 中文：通过保存相邻提交列的宽度来调整描述列。
  void _resizeDescriptionColumn(_HistoryColumnWidths widths, double delta) {
    // The description column fills the remaining space, so changing its
    // trailing edge changes the adjacent commit column in the opposite
    // direction.
    final currentCommit = widths.commit;
    final currentGraph = widths.graph;
    final currentAuthor = widths.author;
    final currentDate = widths.date;
    final commitMaximum = _commitMaximumFor(
      widths,
      graph: currentGraph,
      author: currentAuthor,
      date: currentDate,
    );
    final nextCommit = (currentCommit - delta)
        .clamp(widths.commitMinimum, commitMaximum)
        .toDouble();
    WorkspaceLayoutMemory.of(context)?.record({'historyCommit': nextCommit});
    setState(() => _commitColumnWidth = nextCommit);
  }

  double _commitMaximumFor(
    _HistoryColumnWidths widths, {
    required double graph,
    required double author,
    required double date,
  }) {
    return math
        .max(
          widths.commitMinimum,
          widths.availableWidth -
              graph -
              author -
              date -
              (_historyColumnHandleWidth * 4) -
              16 -
              _historyDescriptionMinimumWidth,
        )
        .toDouble();
  }

  /// Saves the graph column width within the remaining history space.
  /// 中文：在历史可用空间内调整并保存图表列宽。
  void _resizeGraphColumn(_HistoryColumnWidths widths, double delta) {
    final currentGraph = widths.graph;
    final maxGraph = math.max(
      widths.graphMinimum,
      widths.availableWidth -
          (widths.commit + widths.author + widths.date) -
          (_historyColumnHandleWidth * 4) -
          16 -
          _historyDescriptionMinimumWidth,
    );
    final nextGraph = (currentGraph + delta)
        .clamp(widths.graphMinimum, maxGraph)
        .toDouble();
    WorkspaceLayoutMemory.of(context)?.record({'historyGraph': nextGraph});
    setState(() => _graphColumnWidth = nextGraph);
  }

  /// Saves the two widths affected by the commit/author divider.
  /// 中文：一并保存提交与作者分隔线两侧的宽度。
  void _resizeCommitColumn(_HistoryColumnWidths widths, double delta) {
    // Keep the divider under the pointer by resizing both adjacent columns.
    final currentCommit = widths.commit;
    final currentAuthor = widths.author;
    final appliedDelta = delta
        .clamp(
          widths.commitMinimum - currentCommit,
          currentAuthor - widths.authorMinimum,
        )
        .toDouble();
    WorkspaceLayoutMemory.of(context)?.record({
      'historyCommit': currentCommit + appliedDelta,
      'historyAuthor': currentAuthor - appliedDelta,
    });
    setState(() {
      _commitColumnWidth = currentCommit + appliedDelta;
      _authorColumnWidth = currentAuthor - appliedDelta;
    });
  }

  /// Saves the two widths affected by the author/date divider.
  /// 中文：一并保存作者与日期分隔线两侧的宽度。
  void _resizeAuthorColumn(_HistoryColumnWidths widths, double delta) {
    // Keep the divider under the pointer by resizing both adjacent columns.
    final currentAuthor = widths.author;
    final currentDate = widths.date;
    final appliedDelta = delta
        .clamp(
          widths.authorMinimum - currentAuthor,
          currentDate - widths.dateMinimum,
        )
        .toDouble();
    WorkspaceLayoutMemory.of(context)?.record({
      'historyAuthor': currentAuthor + appliedDelta,
      'historyDate': currentDate - appliedDelta,
    });
    setState(() {
      _authorColumnWidth = currentAuthor + appliedDelta;
      _dateColumnWidth = currentDate - appliedDelta;
    });
  }

  /// 中文：返回 Git 已按所选范围和拓扑顺序加载的提交；范围由 Git 读取决定，不在此过滤。
  ///
  /// English: Returns the commits Git loaded for the selected scope in topology
  /// order. Git applies the scope; nothing is filtered here.
  List<CommitViewData> _visibleCommits(RepositoryViewData repository) =>
      repository.commits;

  /// Recomputes graph rows only when history, HEAD or the workspace row changes.
  ///
  /// The mapper's graph covers the full history, so it is kept even while a
  /// search hides rows. The workspace lane is only drawn when the workspace
  /// row is shown and HEAD is visible; otherwise it is removed from the mapped
  /// rows. Only hand-authored data without a graph is laid out here.
  /// 中文：仅在历史、HEAD 或工作区行变化时更新提交图。映射层的提交图基于完整历史，
  /// 搜索隐藏行时仍沿用；只有显示工作区行且 HEAD 可见时才保留工作区车道，否则从映射
  /// 结果中移除该车道。只有没有提交图的手工数据才在此重新排布。
  void _updateHistoryGraphCache(
    List<CommitViewData> commits, {
    required String? headId,
    required bool isDetachedHead,
    required bool showWorkspaceNode,
  }) {
    if (identical(_historyGraphCommits, commits) &&
        _historyGraphHeadId == headId &&
        _historyGraphDetachedHead == isDetachedHead &&
        _historyGraphShowsWorkspace == showWorkspaceNode) {
      return;
    }
    _historyGraphCommits = commits;
    _historyGraphHeadId = headId;
    _historyGraphDetachedHead = isDetachedHead;
    _historyGraphShowsWorkspace = showWorkspaceNode;
    final loadedHeadId = commits
        .where((commit) => commit.oid == headId || commit.isHead)
        .firstOrNull
        ?.oid;
    final mappedWorkspace = commits.any(
      (commit) => commit.graph.hasWorkspaceNode,
    );
    final connectsWorkspace = showWorkspaceNode && loadedHeadId != null;
    final needsLayout =
        commits.every(
          (commit) =>
              commit.graph.lane == 0 &&
              commit.graph.rails.isEmpty &&
              commit.graph.incoming.isEmpty &&
              commit.graph.parents.isEmpty,
        ) ||
        (!mappedWorkspace && connectsWorkspace);
    final stripsWorkspace = mappedWorkspace && !connectsWorkspace;
    final graphs = needsLayout
        ? buildCommitGraph(
            [
              for (final commit in commits)
                CommitGraphNode(oid: commit.oid, parents: commit.parents),
            ],
            headId: loadedHeadId,
            isDetachedHead: isDetachedHead,
            hasWorkspaceNode: connectsWorkspace,
          )
        : [
            for (final commit in commits)
              stripsWorkspace
                  ? removeCommitGraphWorkspaceLane(commit.graph)
                  : commit.graph,
          ];
    _fallbackGraphCache = needsLayout || stripsWorkspace
        ? {
            for (var index = 0; index < commits.length; index++)
              commits[index].oid: graphs[index],
          }
        : const <String, CommitGraphViewData>{};
    _connectsWorkspace = graphs.any((graph) => graph.hasWorkspaceNode);
    _graphLaneCount = commitGraphLaneCount(graphs);
  }
}

class _HistoryLoadMoreRow extends StatelessWidget {
  const _HistoryLoadMoreRow({
    required this.isLoading,
    required this.error,
    required this.onPressed,
  });

  final bool isLoading;
  final String? error;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (isLoading) {
      return Center(
        child: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 1.8,
            color: colors.primary,
          ),
        ),
      );
    }

    final hasError = error != null;
    return Semantics(
      button: true,
      label: hasError ? '加载更多提交失败，点击重试' : '加载更多提交',
      child: InkWell(
        onTap: onPressed,
        child: Center(
          child: Text(
            hasError ? '加载失败，点击重试' : '加载更多提交',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: hasError ? colors.error : colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _UncommittedChangesRow extends StatelessWidget {
  const _UncommittedChangesRow({
    required this.isSelected,
    required this.compactGraph,
    required this.connectsToHead,
    required this.widths,
    required this.onTap,
  });

  final bool isSelected;
  final bool compactGraph;
  final bool connectsToHead;
  final _HistoryColumnWidths widths;
  final VoidCallback? onTap;

  /// 中文：在历史顶部展示不属于真实提交的工作区改动入口。
  /// English: Shows the non-commit workspace entry at the top of history.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '工作区未提交的更改，今天',
      child: Tooltip(
        message: '查看工作区未提交的更改',
        waitDuration: const Duration(milliseconds: 750),
        child: InkWell(
          onTap: onTap,
          child: Container(
            key: const ValueKey<String>('uncommitted-changes-row'),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            color: isSelected
                ? ListTileTheme.of(context).selectedTileColor
                : null,
            child: Row(
              children: [
                SizedBox(
                  width: widths.graph,
                  height: _scaledDenseHeight(context, _historyRowHeight),
                  child: CustomPaint(
                    painter: _UncommittedGraphPainter(
                      color: colors.onSurfaceVariant,
                      selected: isSelected,
                      compact: compactGraph,
                      connectsToHead: connectsToHead,
                    ),
                  ),
                ),
                const SizedBox(width: _historyColumnHandleWidth),
                Expanded(
                  child: Text(
                    '未提交的更改',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                SizedBox(
                  width: widths.commit,
                  child: Text(
                    '*',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: _historyColumnHandleWidth),
                SizedBox(width: widths.author),
                const SizedBox(width: _historyColumnHandleWidth),
                SizedBox(
                  width: widths.date,
                  child: Text(
                    '今天',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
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

class _UncommittedGraphPainter extends CustomPainter {
  const _UncommittedGraphPainter({
    required this.color,
    required this.selected,
    required this.compact,
    required this.connectsToHead,
  });

  final Color color;
  final bool selected;
  final bool compact;
  final bool connectsToHead;

  /// 中文：绘制工作区节点，仅在可见历史包含 HEAD 时向下连接。
  /// English: Paints the workspace node, connecting down only to a visible HEAD.
  @override
  void paint(Canvas canvas, Size size) {
    final x = _historyGraphLaneStart(compact);
    final y = size.height / 2;
    final rail = Paint()..color = color;
    if (connectsToHead) {
      canvas.drawRect(Rect.fromLTRB(x - 1, y, x + 1, size.height), rail);
    }
    canvas.drawCircle(
      Offset(x, y),
      5,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
    if (selected) {
      canvas.drawCircle(
        Offset(x, y),
        6.5,
        Paint()
          ..color = color.withValues(alpha: .42)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  /// 中文：节点样式或 HEAD 连接变化时重新绘制。
  /// English: Repaints when node styling or the HEAD connection changes.
  @override
  bool shouldRepaint(_UncommittedGraphPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.selected != selected ||
      oldDelegate.compact != compact ||
      oldDelegate.connectsToHead != connectsToHead;
}

/// Displays the history column labels while retaining keyboard-accessible
/// drag targets for adjusting their widths.
///
/// 中文：显示历史列表的列名，并保留可访问的列宽拖拽边界。
final class _HistoryColumnHeader extends StatelessWidget {
  const _HistoryColumnHeader({
    required this.widths,
    required this.onGraphDelta,
    required this.onDescriptionDelta,
    required this.onCommitDelta,
    required this.onAuthorDelta,
  });

  final _HistoryColumnWidths widths;
  final ValueChanged<double> onGraphDelta;
  final ValueChanged<double> onDescriptionDelta;
  final ValueChanged<double> onCommitDelta;
  final ValueChanged<double> onAuthorDelta;

  /// 中文：构建历史列表表头。
  /// English: Builds the history list column header.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      key: const ValueKey<String>('history-column-header'),
      height: _scaledDenseHeight(context, 25),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(
          top: BorderSide(color: colors.outlineVariant),
          bottom: BorderSide(color: colors.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: widths.graph,
            child: Text('图表', style: theme.textTheme.labelSmall),
          ),
          _ResizeDivider(
            axis: Axis.vertical,
            semanticsLabel: '表头调整图表列宽度',
            onDelta: onGraphDelta,
          ),
          Expanded(child: Text('描述', style: theme.textTheme.labelSmall)),
          _ResizeDivider(
            axis: Axis.vertical,
            semanticsLabel: '表头调整描述列宽度',
            onDelta: onDescriptionDelta,
          ),
          SizedBox(
            width: widths.commit,
            child: Text('提交', style: theme.textTheme.labelSmall),
          ),
          _ResizeDivider(
            axis: Axis.vertical,
            semanticsLabel: '表头调整提交列宽度',
            onDelta: onCommitDelta,
          ),
          SizedBox(
            width: widths.author,
            child: Text('作者', style: theme.textTheme.labelSmall),
          ),
          _ResizeDivider(
            axis: Axis.vertical,
            semanticsLabel: '表头调整作者列宽度',
            onDelta: onAuthorDelta,
          ),
          SizedBox(
            width: widths.date,
            child: Text(
              '日期',
              textAlign: TextAlign.start,
              style: theme.textTheme.labelSmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps compact history rows free of table chrome while retaining the
/// keyboard-accessible drag targets used to adjust their columns.
///
/// 中文：在不显示历史行装饰的前提下保留可访问的历史列拖拽边界。
final class _HistoryResizeOverlay extends StatelessWidget {
  const _HistoryResizeOverlay({
    required this.widths,
    required this.onGraphDelta,
    required this.onDescriptionDelta,
    required this.onCommitDelta,
    required this.onAuthorDelta,
  });

  final _HistoryColumnWidths widths;
  final ValueChanged<double> onGraphDelta;
  final ValueChanged<double> onDescriptionDelta;
  final ValueChanged<double> onCommitDelta;
  final ValueChanged<double> onAuthorDelta;

  /// 中文：构建覆盖历史内容的四个列宽调整边界。
  /// English: Builds the four column-resize boundaries over the history body.
  @override
  Widget build(BuildContext context) {
    final graphDivider = 8 + widths.graph;
    final descriptionDivider =
        graphDivider + _historyColumnHandleWidth + widths.description;
    final commitDivider =
        descriptionDivider + _historyColumnHandleWidth + widths.commit;
    final authorDivider =
        commitDivider + _historyColumnHandleWidth + widths.author;

    return Positioned.fill(
      child: Stack(
        children: [
          _HistoryResizeHandle(
            left: graphDivider,
            semanticsLabel: '调整图表列宽度',
            onDelta: onGraphDelta,
          ),
          _HistoryResizeHandle(
            left: descriptionDivider,
            semanticsLabel: '调整描述列宽度',
            onDelta: onDescriptionDelta,
          ),
          _HistoryResizeHandle(
            left: commitDivider,
            semanticsLabel: '调整提交列宽度',
            onDelta: onCommitDelta,
          ),
          _HistoryResizeHandle(
            left: authorDivider,
            semanticsLabel: '调整作者列宽度',
            onDelta: onAuthorDelta,
          ),
        ],
      ),
    );
  }
}

/// Provides one invisible, mouse-discoverable resize target in history.
///
/// 中文：提供一个不干扰紧凑视觉的历史列宽拖拽目标。
final class _HistoryResizeHandle extends StatelessWidget {
  const _HistoryResizeHandle({
    required this.left,
    required this.semanticsLabel,
    required this.onDelta,
  });

  final double left;
  final String semanticsLabel;
  final ValueChanged<double> onDelta;

  /// 中文：构建定位的列宽拖拽目标。
  /// English: Builds the positioned column-resize drag target.
  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: _historyColumnHandleWidth,
      child: _ResizeDivider(
        axis: Axis.vertical,
        semanticsLabel: semanticsLabel,
        onDelta: onDelta,
        showIndicator: false,
      ),
    );
  }
}

class _CommitRow extends StatelessWidget {
  const _CommitRow({
    required this.commit,
    required this.currentBranch,
    required this.primaryLocalBranch,
    required this.ahead,
    required this.onTap,
    this.onDoubleTap,
    this.onContextAction,
    required this.mutationActionsEnabled,
    required this.showRemoteRefs,
    required this.compactGraph,
    required this.widths,
  });

  final CommitViewData commit;
  final String currentBranch;
  final String? primaryLocalBranch;
  final int ahead;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final ValueChanged<RepositoryCommitContextAction>? onContextAction;
  final bool mutationActionsEnabled;
  final bool showRemoteRefs;
  final bool compactGraph;
  final _HistoryColumnWidths widths;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final visibleRefs = _commitReferences()
        .where(
          (ref) =>
              showRemoteRefs || ref.kind != CommitReferenceKind.remoteBranch,
        )
        .take(3)
        .toList(growable: false);
    final mergeIconWidth = commit.isMerge
        ? math.min(18.0, widths.description)
        : 0.0;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter): ?onDoubleTap,
        if (onContextAction != null) ...{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
              unawaited(_showContextMenu(context, _globalCenter(context))),
          const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
              unawaited(_showContextMenu(context, _globalCenter(context))),
        },
      },
      child: Semantics(
        button: true,
        selected: commit.isSelected,
        onLongPress: onContextAction == null
            ? null
            : () =>
                  unawaited(_showContextMenu(context, _globalCenter(context))),
        label:
            '${commit.subject}，${commit.author}，${commit.relativeDate}，提交 ${commit.shortOid}',
        child: Tooltip(
          message: [
            commit.subject,
            commit.oid,
            if (commit.graph.foldedPathCount > 0)
              '··· 另有 ${commit.graph.foldedPathCount} 条分支线未显示，拖宽图表列可查看',
          ].join('\n'),
          waitDuration: const Duration(milliseconds: 750),
          child: InkWell(
            onTap: onTap,
            onDoubleTap: onDoubleTap,
            onSecondaryTapDown: onContextAction == null
                ? null
                : (details) => unawaited(
                    _showContextMenu(context, details.globalPosition),
                  ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              color: commit.isSelected
                  ? ListTileTheme.of(context).selectedTileColor
                  : null,
              child: Row(
                children: [
                  SizedBox(
                    width: widths.graph,
                    height: _scaledDenseHeight(context, _historyRowHeight),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey<String>('commit-graph-canvas'),
                        painter: _CommitGraphPainter(
                          graph: commit.graph,
                          colors: GitDesktopColors.of(context).lanes,
                          workspaceRailColor: colors.onSurfaceVariant,
                          backgroundColor: commit.isSelected
                              ? ListTileTheme.of(context).selectedTileColor!
                              : GitDesktopColors.of(context).bgPanel,
                          selected: commit.isSelected,
                          compact: compactGraph,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: _historyColumnHandleWidth),
                  Expanded(
                    child: Row(
                      children: [
                        if (visibleRefs.isNotEmpty)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth:
                                  (widths.description - mergeIconWidth) * 2 / 3,
                            ),
                            child: SingleChildScrollView(
                              key: ValueKey(commit.oid),
                              scrollDirection: Axis.horizontal,
                              primary: false,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final ref in visibleRefs) ...[
                                    _RefLabel(
                                      label: ref.label,
                                      kind: _commitRefKind(ref),
                                      graphColor: _laneColor(
                                        GitDesktopColors.of(context),
                                        commit.graph.colorIndex,
                                      ),
                                    ),
                                    const SizedBox(width: GitDesktopSpace.s4),
                                    if (ahead > 0 &&
                                        _commitRefKind(ref) ==
                                            _CommitRefKind
                                                .primaryLocalBranch) ...[
                                      _AheadLabel(count: ahead),
                                      const SizedBox(width: GitDesktopSpace.s4),
                                    ],
                                  ],
                                ],
                              ),
                            ),
                          ),
                        if (commit.isMerge)
                          SizedBox(
                            width: mergeIconWidth,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: Icon(
                                GitDesktopIcons.merge,
                                size: 13,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            commit.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: commit.isHead
                                  ? FontWeight.w600
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: _historyColumnHandleWidth),
                  SizedBox(
                    width: widths.commit,
                    child: Text(
                      commit.shortOid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFamily: 'monospace',
                        fontSize: 11,
                        height: 16 / 11,
                      ),
                    ),
                  ),
                  const SizedBox(width: _historyColumnHandleWidth),
                  SizedBox(
                    width: widths.author,
                    child: Text(
                      commit.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: _historyColumnHandleWidth),
                  SizedBox(
                    width: widths.date,
                    child: Text(
                      commit.relativeDate,
                      textAlign: TextAlign.start,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 中文：在指针位置显示提交操作菜单，提交写入仍交由应用层处理。
  /// English: Shows the commit action menu at the pointer; the app layer owns
  /// the actual Git mutation.
  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final handler = onContextAction;
    if (handler == null) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = RelativeRect.fromRect(
      globalPosition & const Size(1, 1),
      Offset.zero & overlay.size,
    );
    final action = await showMenu<RepositoryCommitContextAction>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: position,
      items: [
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.checkout,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('检出…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.merge,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('合并…'),
        ),
        PopupMenuDivider(),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.tag,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('标签…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.createBranch,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('分支…'),
        ),
        PopupMenuDivider(),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.copyCommitHash,
          height: 30,
          child: Text('复制 SHA-1 到剪贴板'),
        ),
        PopupMenuDivider(),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.pushRevision,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('推送修订版本…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.rebase,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('变基…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.interactiveRebase,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('交互式变基…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.reset,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('将当前分支重置到此次提交'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.revert,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('提交回滚'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.createPatch,
          // Git cannot express a merge commit as a patch.
          enabled: mutationActionsEnabled && commit.parents.length < 2,
          height: 30,
          child: Text('创建补丁…'),
        ),
        PopupMenuItem<RepositoryCommitContextAction>(
          value: RepositoryCommitContextAction.cherryPick,
          enabled: mutationActionsEnabled,
          height: 30,
          child: Text('遴选'),
        ),
      ],
    );
    if (action != null) handler(action);
  }

  /// 中文：按真实引用来源区分 HEAD、远端、标签、主本地分支和其他本地分支标签。
  ///
  /// English: Classifies a ref label as HEAD, remote, tag, primary local, or
  /// other local using repository metadata rather than its display name.
  _CommitRefKind _commitRefKind(CommitReferenceViewData ref) {
    if (ref.kind == CommitReferenceKind.head) return _CommitRefKind.head;
    if (ref.kind == CommitReferenceKind.remoteBranch) {
      return _CommitRefKind.remoteBranch;
    }
    if (ref.kind == CommitReferenceKind.tag) return _CommitRefKind.tag;
    if (ref.label == primaryLocalBranch || ref.label == currentBranch) {
      return _CommitRefKind.primaryLocalBranch;
    }
    return _CommitRefKind.localBranch;
  }

  /// Builds typed commit references, including compatibility for presentation
  /// callers created before typed ref metadata was introduced.
  List<CommitReferenceViewData> _commitReferences() {
    if (commit.references.isNotEmpty) return commit.references;
    return [
      for (final ref in commit.refs)
        CommitReferenceViewData(
          label: ref,
          kind: ref == 'HEAD'
              ? CommitReferenceKind.head
              : commit.remoteRefs.contains(ref)
              ? CommitReferenceKind.remoteBranch
              : commit.tagRefs.contains(ref)
              ? CommitReferenceKind.tag
              : CommitReferenceKind.localBranch,
        ),
    ];
  }
}

class _CommitGraphPainter extends CustomPainter {
  const _CommitGraphPainter({
    required this.graph,
    required this.colors,
    required this.workspaceRailColor,
    required this.backgroundColor,
    required this.selected,
    required this.compact,
  });

  /// 中文：折叠端与行边界的间隙，避免相邻两行互不相关的路径首尾相接。
  /// English: Gap between a folded end and the row edge, so unrelated paths on
  /// adjacent rows never appear joined.
  static const double _foldedEndInset = 4;

  final CommitGraphViewData graph;
  final List<Color> colors;
  final Color workspaceRailColor;
  final Color backgroundColor;
  final bool selected;
  final bool compact;

  /// 中文：按颜色索引循环取车道色；中性索引使用工作区连线颜色。
  ///
  /// English: Cycles through lane colors, using the workspace rail color for the
  /// neutral index.
  Color _color(int index) => index == commitGraphNeutralColorIndex
      ? workspaceRailColor
      : colors[index % colors.length];

  /// 中文：将车道索引转换为图画布中的 X 坐标。
  /// English: Converts a lane index to a graph-canvas X coordinate.
  double _laneX(int lane) =>
      _historyGraphLaneStart(compact) +
      lane * _historyGraphLaneSpacing(compact);

  /// 中文：判断车道是否为代表多条路径的折叠栏。
  /// English: Whether a lane is the folded column standing for several paths.
  bool _isFolded(int lane) => lane == graph.foldedLane;

  /// 中文：依次绘制经过的路径、当前提交的连线和节点，使连线在交叉处位于上层。
  ///
  /// English: Paints crossing paths, then this commit's connections, then its
  /// node, so connections stay on top where lines cross.
  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final bend = size.height / 3;
    final nodeX = _laneX(graph.lane);
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);
    // CustomPaint does not clip by default. Keep very narrow columns from
    // painting over the description.
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    for (final rail in graph.rails) {
      final fromX = _laneX(rail.fromLane);
      final toX = _laneX(rail.toLane);
      _drawLine(canvas, [
        Offset(fromX, _isFolded(rail.fromLane) ? _foldedEndInset : 0),
        if (fromX != toX) ...[
          Offset(fromX, centerY - bend),
          Offset(toX, centerY),
        ],
        Offset(toX, size.height),
      ], _color(rail.colorIndex));
    }
    final node = Offset(nodeX, centerY);
    // Clear every gap first so one connection never cuts another.
    for (final edge in graph.incoming) {
      _drawCrossingGap(canvas, node, Offset(_laneX(edge.lane), centerY - bend));
    }
    for (final edge in graph.parents) {
      _drawCrossingGap(canvas, node, Offset(_laneX(edge.lane), centerY + bend));
    }
    for (final edge in graph.incoming) {
      final x = _laneX(edge.lane);
      final color = _color(edge.colorIndex);
      if (x == nodeX) {
        _drawLine(canvas, [Offset(x, 0), node], color);
      } else {
        final turn = Offset(x, centerY - bend);
        _drawLine(canvas, [
          Offset(x, _isFolded(edge.lane) ? _foldedEndInset : 0),
          turn,
          node,
        ], color);
      }
    }
    for (final edge in graph.parents) {
      final x = _laneX(edge.lane);
      final color = _color(edge.colorIndex);
      if (x == nodeX) {
        _drawLine(canvas, [node, Offset(x, size.height)], color);
      } else {
        final turn = Offset(x, centerY + bend);
        _drawLine(canvas, [
          node,
          turn,
          if (!_isFolded(edge.lane)) Offset(x, size.height),
        ], color);
      }
    }

    final isFoldedNode = _isFolded(graph.lane);
    if (graph.foldedPathCount > 0 && !isFoldedNode) {
      for (var dot = -1; dot <= 1; dot++) {
        canvas.drawCircle(
          Offset(_laneX(graph.foldedLane!) + dot * 4, centerY),
          1,
          Paint()..color = workspaceRailColor,
        );
      }
    }
    // Solid nodes use the design-system diameter so they stand out from the
    // 2px rails as clearly as Sourcetree's dots do.
    const nodeRadius = GitDesktopSize.nodeSize / 2;
    if (selected) {
      canvas.drawCircle(
        Offset(nodeX, centerY),
        nodeRadius + 1.5,
        Paint()
          ..color = backgroundColor.withValues(alpha: .9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
    canvas.drawCircle(
      Offset(nodeX, centerY),
      isFoldedNode ? 3 : nodeRadius,
      Paint()
        ..color = _color(graph.colorIndex)
        ..style = isFoldedNode ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = 2,
    );
    canvas.restore();
  }

  /// 中文：绘制 2 像素连线；竖线对齐像素，转折处使用圆角。
  /// English: Draws a two-pixel connection with pixel-aligned vertical rails and
  /// rounded corners where it turns.
  void _drawLine(Canvas canvas, List<Offset> points, Color color) {
    if (points.length == 2 && points.first.dx == points.last.dx) {
      canvas.drawRect(
        Rect.fromLTRB(
          points.first.dx - 1,
          points.first.dy,
          points.first.dx + 1,
          points.last.dy,
        ),
        Paint()..color = color,
      );
      return;
    }
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// 中文：在连线穿过其他车道处留出背景色间隙，不切断两端所在的车道。
  ///
  /// English: Leaves a background gap where a connection crosses other lanes,
  /// without cutting the lanes at either end.
  void _drawCrossingGap(Canvas canvas, Offset node, Offset turn) {
    final distance = (turn.dx - node.dx).abs();
    const clearance = 4.0;
    if (distance <= _historyGraphLaneSpacing(compact)) return;
    canvas.drawLine(
      Offset.lerp(node, turn, clearance / distance)!,
      Offset.lerp(node, turn, 1 - clearance / distance)!,
      Paint()
        ..color = backgroundColor
        ..strokeWidth = 5,
    );
  }

  /// 中文：判断绘制结果是否需要刷新。
  /// English: Determines whether the painting needs refreshing.
  @override
  bool shouldRepaint(_CommitGraphPainter oldDelegate) {
    return oldDelegate.graph != graph ||
        oldDelegate.selected != selected ||
        oldDelegate.compact != compact ||
        oldDelegate.colors != colors ||
        oldDelegate.workspaceRailColor != workspaceRailColor ||
        oldDelegate.backgroundColor != backgroundColor;
  }
}

/// 中文：按提交图颜色索引返回设计规范中的车道颜色，超过八条时循环复用。
///
/// English: Returns the design-system lane color for a commit-graph color
/// index, cycling once the eight lanes are used.
Color _laneColor(GitDesktopColors tokens, int colorIndex) =>
    tokens.lanes[colorIndex.abs() % tokens.lanes.length];

enum _CommitRefKind { primaryLocalBranch, localBranch, remoteBranch, tag, head }

class _RefLabel extends StatelessWidget {
  const _RefLabel({required this.label, required this.kind, this.graphColor});

  final String label;
  final _CommitRefKind kind;
  final Color? graphColor;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final GitDesktopColors tokens = GitDesktopColors.of(context);
    final bool dark = colors.brightness == Brightness.dark;
    final localColor =
        graphColor ??
        (kind == _CommitRefKind.primaryLocalBranch
            ? tokens.lane1
            : tokens.lane3);
    final localForeground = dark
        ? Color.alphaBlend(tokens.text.withValues(alpha: .42), localColor)
        : Color.alphaBlend(tokens.text.withValues(alpha: .25), localColor);
    final (
      Color background,
      Color foreground,
      Color border,
      IconData icon,
    ) = switch (kind) {
      _CommitRefKind.primaryLocalBranch => (
        Color.alphaBlend(
          localColor.withValues(alpha: dark ? .34 : .16),
          tokens.bgPanel,
        ),
        localForeground,
        localColor,
        GitDesktopIcons.branch,
      ),
      _CommitRefKind.localBranch => (
        Color.alphaBlend(
          localColor.withValues(alpha: dark ? .32 : .15),
          tokens.bgPanel,
        ),
        localForeground,
        localColor,
        GitDesktopIcons.branch,
      ),
      _CommitRefKind.remoteBranch => (
        tokens.refRemoteBg,
        tokens.refRemoteFg,
        tokens.refRemoteFg,
        GitDesktopIcons.remote,
      ),
      _CommitRefKind.tag => (
        tokens.refTagBg,
        tokens.refTagFg,
        tokens.refTagFg,
        GitDesktopIcons.tag,
      ),
      _CommitRefKind.head => (
        tokens.warningSoft,
        tokens.warning,
        tokens.warning,
        GitDesktopIcons.detachedHead,
      ),
    };
    return Container(
      key: ValueKey<String>('commit-ref-$label'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: GitDesktopSize.iconSm, color: foreground),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AheadLabel extends StatelessWidget {
  const _AheadLabel({required this.count});

  final int count;

  /// 中文：以设计规范强调色显示当前分支领先的提交数标签。
  /// English: Shows the ahead count on the design-system accent color.
  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('commit-ahead-label'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: GitDesktopColors.of(context).accent,
        borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
      ),
      child: Text(
        '超前$count个版本',
        maxLines: 1,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: GitDesktopColors.of(context).textOnAccent,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SelectedChangesPane extends StatelessWidget {
  const _SelectedChangesPane({
    required this.repository,
    required this.onSelected,
    required this.onSelectionChanged,
    required this.onStageToggled,
    required this.onGroupStageToggled,
    required this.onConflictAction,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onHunkAction,
    required this.onCommitFileSelected,
    required this.onCommitFileContextAction,
  });

  final RepositoryViewData repository;
  final RepositoryChangeCallback? onSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onSelectionChanged;
  final RepositoryChangeStageCallback? onStageToggled;
  final RepositoryChangeGroupStageCallback? onGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final RepositoryDiffHunkActionCallback? onHunkAction;
  final RepositoryCommitFileCallback? onCommitFileSelected;
  final RepositoryCommitFileContextActionCallback? onCommitFileContextAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    if (repository.selectedCommit != null) {
      return _CommitChangesPane(
        repository: repository,
        onSelected: onCommitFileSelected,
        onContextAction: onCommitFileContextAction,
        onHunkAction: onHunkAction,
      );
    }
    return _ChangesPane(
      repository: repository,
      onSelected: onSelected,
      onSelectionChanged: onSelectionChanged,
      onStageToggled: onStageToggled,
      onGroupStageToggled: onGroupStageToggled,
      onConflictAction: onConflictAction,
      onRevealInFinder: onRevealInFinder,
      onOpenTerminal: onOpenTerminal,
      onQuickLook: onQuickLook,
      onViewFileHistory: onViewFileHistory,
      onReview: onReview,
      onIgnore: onIgnore,
      onExternalDiff: onExternalDiff,
      onCreatePatch: onCreatePatch,
      onApplyPatch: onApplyPatch,
      onRemove: onRemove,
      onStopTracking: onStopTracking,
      onReset: onReset,
      onHunkAction: onHunkAction,
    );
  }
}

/// Reuses the workspace's selected-commit file list, Diff preview and
/// context-menu callback.
///
/// 中文：复用工作区中所选提交的文件列表、Diff 预览和右键菜单回调；回调为空时
/// 仍展示菜单结构，但不会执行文件操作。
class RepositoryCommitChangesPane extends StatelessWidget {
  const RepositoryCommitChangesPane({
    super.key,
    required this.repository,
    required this.onSelected,
    this.onContextAction,
    this.onHunkAction,
    this.title = '提交改动',
  });

  final RepositoryViewData repository;
  final RepositoryCommitFileCallback? onSelected;
  final RepositoryCommitFileContextActionCallback? onContextAction;
  final RepositoryDiffHunkActionCallback? onHunkAction;
  final String title;

  @override
  Widget build(BuildContext context) => _CommitChangesPane(
    repository: repository,
    onSelected: onSelected,
    onContextAction: onContextAction,
    onHunkAction: onHunkAction,
    title: title,
  );
}

class _CommitChangesPane extends StatefulWidget {
  const _CommitChangesPane({
    required this.repository,
    required this.onSelected,
    this.onContextAction,
    this.onHunkAction,
    this.title = '提交改动',
    this.layoutKey = 'commitFilesWidth',
  });

  final RepositoryViewData repository;
  final RepositoryCommitFileCallback? onSelected;
  final RepositoryCommitFileContextActionCallback? onContextAction;
  final RepositoryDiffHunkActionCallback? onHunkAction;
  final String title;
  final String layoutKey;

  @override
  State<_CommitChangesPane> createState() => _CommitChangesPaneState();
}

class _CommitChangesPaneState extends State<_CommitChangesPane> {
  double? _fileListWidth;

  /// 中文：构建文件和 Diff 面板，并恢复拖动后的列表宽度。
  /// English: Builds the file and Diff panes with the saved list width.
  @override
  Widget build(BuildContext context) {
    final memory = WorkspaceLayoutMemory.of(context);
    final repository = widget.repository;
    final files = repository.commitChanges;
    final widthKey = widget.layoutKey;
    return Material(
      color: GitDesktopColors.of(context).bgPanel,
      child: Column(
        children: [
          _PaneHeader(
            title: widget.title,
            icon: GitDesktopIcons.diff,
            trailing: repository.isCommitLoading
                ? '正在读取…'
                : '${files.length} 个文件',
          ),
          Expanded(
            child: repository.isCommitLoading && files.isEmpty
                ? const Center(child: CircularProgressIndicator.adaptive())
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final list = _CommitFileList(
                        files: files,
                        onSelected: widget.onSelected,
                        onContextAction: widget.onContextAction,
                        canResetToCommit: !repository.blocksRepositoryMutations,
                      );
                      if (constraints.maxWidth < 530) {
                        return repository.selectedCommitFile == null
                            ? list
                            : _DiffPreview(
                                diff: repository.commitDiff,
                                onHunkAction: widget.onHunkAction,
                                onBack: widget.onSelected == null
                                    ? null
                                    : () => widget.onSelected!(null),
                              );
                      }
                      final defaultWidth = math.min(
                        286.0,
                        constraints.maxWidth * .38,
                      );
                      final maximumWidth = math.max(
                        180.0,
                        constraints.maxWidth - 300,
                      );
                      final fileListWidth =
                          ((memory == null
                                      ? _fileListWidth
                                      : memory[widthKey]) ??
                                  defaultWidth)
                              .clamp(180.0, maximumWidth)
                              .toDouble();
                      return Row(
                        children: [
                          SizedBox(width: fileListWidth, child: list),
                          _ResizeDivider(
                            axis: Axis.vertical,
                            semanticsLabel: '调整提交文件列表宽度',
                            onDelta: (delta) {
                              final width = (fileListWidth + delta)
                                  .clamp(180.0, maximumWidth)
                                  .toDouble();
                              memory?.record({widthKey: width});
                              setState(() => _fileListWidth = width);
                            },
                          ),
                          Expanded(
                            child: _DiffPreview(
                              diff: repository.commitDiff,
                              onHunkAction: widget.onHunkAction,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _CommitFileList extends StatelessWidget {
  const _CommitFileList({
    required this.files,
    required this.onSelected,
    required this.onContextAction,
    required this.canResetToCommit,
  });

  final List<CommitFileViewData> files;
  final RepositoryCommitFileCallback? onSelected;
  final RepositoryCommitFileContextActionCallback? onContextAction;
  final bool canResetToCommit;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    if (files.isEmpty) {
      return const _PaneEmptyState(
        icon: GitDesktopIcons.success,
        title: '没有文件改动',
        message: '此提交没有可显示的文件差异。',
      );
    }
    return _SelectionPane(
      child: ListView.builder(
        itemExtent: _scaledDenseHeight(context, GitDesktopSize.rowList),
        itemCount: files.length,
        itemBuilder: (context, index) => _CommitFileTile(
          file: files[index],
          onTap: onSelected == null ? null : () => onSelected!(files[index]),
          onContextAction: onContextAction,
          canResetToCommit: canResetToCommit,
        ),
      ),
    );
  }
}

class _CommitFileTile extends StatelessWidget {
  const _CommitFileTile({
    required this.file,
    required this.onTap,
    required this.onContextAction,
    required this.canResetToCommit,
  });

  final CommitFileViewData file;
  final VoidCallback? onTap;
  final RepositoryCommitFileContextActionCallback? onContextAction;
  final bool canResetToCommit;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fileName = file.path.split('/').last;
    final slash = file.path.lastIndexOf('/');
    final parentPath = slash <= 0 ? '' : file.path.substring(0, slash);
    final supportsResetToCommit =
        file.isPathValidUtf8 &&
        switch (file.kind) {
          RepositoryChangeKind.added ||
          RepositoryChangeKind.modified ||
          RepositoryChangeKind.deleted => true,
          _ => false,
        };
    final supportsExternalDiff =
        file.isPathValidUtf8 &&
        switch (file.kind) {
          RepositoryChangeKind.added ||
          RepositoryChangeKind.modified ||
          RepositoryChangeKind.deleted ||
          RepositoryChangeKind.renamed ||
          RepositoryChangeKind.copied => true,
          _ => false,
        };
    void invoke(RepositoryCommitFileContextAction action) =>
        onContextAction?.call(file, action);
    return MenuAnchor(
      consumeOutsideTap: true,
      useRootOverlay: true,
      menuChildren: [
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '查看选中的修改日志…' : '查看选中的修改日志…（待实现）',
          RepositoryCommitFileContextAction.viewSelectedFileLog,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '审查选定的项目' : '审查选定的项目（待实现）',
          RepositoryCommitFileContextAction.reviewSelectedItem,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        _commitFileContextMenuItem(
          supportsResetToCommit ? '重置到提交…' : '重置到提交…（待实现）',
          RepositoryCommitFileContextAction.resetToCommit,
          invoke,
          enabled: supportsResetToCommit && canResetToCommit,
        ),
        const Divider(height: 1),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '打开当前版本' : '打开当前版本（待实现）',
          RepositoryCommitFileContextAction.openCurrentVersion,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 && file.kind != RepositoryChangeKind.deleted
              ? '打开已选定版本'
              : '打开已选定版本（待实现）',
          RepositoryCommitFileContextAction.openSelectedVersion,
          invoke,
          enabled:
              file.isPathValidUtf8 && file.kind != RepositoryChangeKind.deleted,
        ),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '在 Finder 中显示' : '在 Finder 中显示（待实现）',
          RepositoryCommitFileContextAction.revealInFinder,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '复制路径到剪贴板' : '复制路径到剪贴板（待实现）',
          RepositoryCommitFileContextAction.copyPath,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        _commitFileContextMenuItem(
          file.isPathValidUtf8 ? '快速查看' : '快速查看（待实现）',
          RepositoryCommitFileContextAction.quickLook,
          invoke,
          enabled: file.isPathValidUtf8,
        ),
        const Divider(height: 1),
        _commitFileContextMenuItem(
          supportsExternalDiff ? '外部差异比对' : '外部差异比对（待实现）',
          RepositoryCommitFileContextAction.externalDiff,
          invoke,
          enabled: supportsExternalDiff,
        ),
        SubmenuButton(
          menuChildren: const [
            MenuItemButton(onPressed: null, child: Text('暂无可用操作（待实现）')),
          ],
          child: const Text('自定义操作（待实现）'),
        ),
      ],
      builder: (context, controller, child) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () {
            onTap?.call();
            controller.open();
          },
          const SingleActivator(LogicalKeyboardKey.contextMenu): () {
            onTap?.call();
            controller.open();
          },
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (details) {
            onTap?.call();
            controller.open(position: details.localPosition);
          },
          child: child,
        ),
      ),
      child: Semantics(
        button: true,
        selected: file.isSelected,
        label: '${_changeKindLabel(file.kind)}，${file.path}',
        child: Tooltip(
          message: file.path,
          waitDuration: const Duration(milliseconds: 650),
          child: InkWell(
            onTap: onTap,
            child: Container(
              color: file.isSelected
                  ? ListTileTheme.of(context).selectedTileColor
                  : null,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  _ChangeStatusBadge(kind: file.kind),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        if (parentPath.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              parentPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (file.additions != null || file.deletions != null)
                    _ChangeCounts(
                      additions: file.additions,
                      deletions: file.deletions,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Builds one labelled action in the historical-file context menu.
///
/// 中文：构建历史文件右键菜单中的一个动作；视图层仅传递选择，具体业务操作
/// 始终由应用层处理。
MenuItemButton _commitFileContextMenuItem(
  String label,
  RepositoryCommitFileContextAction action,
  ValueChanged<RepositoryCommitFileContextAction> onPressed, {
  bool enabled = true,
}) => MenuItemButton(
  onPressed: enabled ? () => onPressed(action) : null,
  child: Text(label),
);

class _ChangesPane extends StatefulWidget {
  const _ChangesPane({
    required this.repository,
    required this.onSelected,
    required this.onSelectionChanged,
    required this.onStageToggled,
    required this.onGroupStageToggled,
    required this.onConflictAction,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onHunkAction,
  });

  final RepositoryViewData repository;
  final RepositoryChangeCallback? onSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onSelectionChanged;
  final RepositoryChangeStageCallback? onStageToggled;
  final RepositoryChangeGroupStageCallback? onGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final RepositoryDiffHunkActionCallback? onHunkAction;

  @override
  State<_ChangesPane> createState() => _ChangesPaneState();
}

class _ChangesPaneState extends State<_ChangesPane> {
  double? _fileListWidth;

  /// 中文：构建文件和 Diff 面板，并恢复拖动后的列表宽度。
  /// English: Builds the file and Diff panes with the saved list width.
  @override
  Widget build(BuildContext context) {
    final memory = WorkspaceLayoutMemory.of(context);
    final repository = widget.repository;
    return Material(
      color: GitDesktopColors.of(context).bgPanel,
      child: Column(
        children: [
          _PaneHeader(
            title: '文件状态',
            icon: GitDesktopIcons.diff,
            isBusy: repository.isWorkingTreeBusy,
            trailing:
                '${repository.stagedChangeCount} 已暂存 · ${repository.unstagedChangeCount} 未暂存',
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                if (constraints.maxWidth < 530) {
                  return repository.selectedChange == null
                      ? _ChangeList(
                          changes: repository.changes,
                          isWorkingTreeBusy: repository.isWorkingTreeBusy,
                          ordinaryMutationsEnabled:
                              !repository.blocksRepositoryMutations,
                          conflictActionsEnabled:
                              !repository.hasRunningRepositoryTask,
                          onSelected: widget.onSelected,
                          onSelectionChanged: widget.onSelectionChanged,
                          onStageToggled: widget.onStageToggled,
                          onGroupStageToggled: widget.onGroupStageToggled,
                          onConflictAction: widget.onConflictAction,
                          onRevealInFinder: widget.onRevealInFinder,
                          onOpenTerminal: widget.onOpenTerminal,
                          onQuickLook: widget.onQuickLook,
                          onViewFileHistory: widget.onViewFileHistory,
                          onReview: widget.onReview,
                          onIgnore: widget.onIgnore,
                          onExternalDiff: widget.onExternalDiff,
                          onCreatePatch: widget.onCreatePatch,
                          onApplyPatch: widget.onApplyPatch,
                          onRemove: widget.onRemove,
                          onStopTracking: widget.onStopTracking,
                          onReset: widget.onReset,
                        )
                      : _DiffPreview(
                          diff: repository.diff,
                          onHunkAction: repository.blocksRepositoryMutations
                              ? null
                              : widget.onHunkAction,
                          onBack: widget.onSelected == null
                              ? null
                              : () => widget.onSelected!(null),
                        );
                }
                final defaultWidth = math.min(
                  286.0,
                  constraints.maxWidth * .38,
                );
                final maximumWidth = math.max(
                  180.0,
                  constraints.maxWidth - 300,
                );
                final fileListWidth =
                    ((memory == null
                                ? _fileListWidth
                                : memory['workingFilesWidth']) ??
                            defaultWidth)
                        .clamp(180.0, maximumWidth)
                        .toDouble();
                return Row(
                  children: [
                    SizedBox(
                      width: fileListWidth,
                      child: _ChangeList(
                        changes: repository.changes,
                        isWorkingTreeBusy: repository.isWorkingTreeBusy,
                        ordinaryMutationsEnabled:
                            !repository.blocksRepositoryMutations,
                        conflictActionsEnabled:
                            !repository.hasRunningRepositoryTask,
                        onSelected: widget.onSelected,
                        onSelectionChanged: widget.onSelectionChanged,
                        onStageToggled: widget.onStageToggled,
                        onGroupStageToggled: widget.onGroupStageToggled,
                        onConflictAction: widget.onConflictAction,
                        onRevealInFinder: widget.onRevealInFinder,
                        onOpenTerminal: widget.onOpenTerminal,
                        onQuickLook: widget.onQuickLook,
                        onViewFileHistory: widget.onViewFileHistory,
                        onReview: widget.onReview,
                        onIgnore: widget.onIgnore,
                        onExternalDiff: widget.onExternalDiff,
                        onCreatePatch: widget.onCreatePatch,
                        onApplyPatch: widget.onApplyPatch,
                        onRemove: widget.onRemove,
                        onStopTracking: widget.onStopTracking,
                        onReset: widget.onReset,
                      ),
                    ),
                    _ResizeDivider(
                      axis: Axis.vertical,
                      semanticsLabel: '调整文件列表宽度',
                      onDelta: (delta) {
                        final width = (fileListWidth + delta)
                            .clamp(180.0, maximumWidth)
                            .toDouble();
                        memory?.record({'workingFilesWidth': width});
                        setState(() => _fileListWidth = width);
                      },
                    ),
                    Expanded(
                      child: _DiffPreview(
                        diff: repository.diff,
                        onHunkAction: repository.blocksRepositoryMutations
                            ? null
                            : widget.onHunkAction,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Full workspace surface used when the file-status ref is selected.
///
/// 中文：文件状态选中时使用的完整工作区界面，保留文件操作与 Diff，并提供
/// 不直接执行 Git 的提交入口。
class _WorkspaceChangesView extends StatelessWidget {
  const _WorkspaceChangesView({
    required this.repository,
    required this.onSelected,
    required this.onSelectionChanged,
    required this.onStageToggled,
    required this.onGroupStageToggled,
    required this.onConflictAction,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onHunkAction,
    required this.onCommit,
  });

  final RepositoryViewData repository;
  final RepositoryChangeCallback? onSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onSelectionChanged;
  final RepositoryChangeStageCallback? onStageToggled;
  final RepositoryChangeGroupStageCallback? onGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final RepositoryDiffHunkActionCallback? onHunkAction;
  final VoidCallback? onCommit;

  /// 中文：构建工作区文件、Diff 和提交信息入口。
  /// English: Builds the working-tree files, Diff, and commit-message entry.
  @override
  Widget build(BuildContext context) {
    final canCommit =
        onCommit != null &&
        !repository.disabledActions.contains(RepositoryAction.commit);
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: _ChangesPane(
            repository: repository,
            onSelected: onSelected,
            onSelectionChanged: onSelectionChanged,
            onStageToggled: onStageToggled,
            onGroupStageToggled: onGroupStageToggled,
            onConflictAction: onConflictAction,
            onRevealInFinder: onRevealInFinder,
            onOpenTerminal: onOpenTerminal,
            onQuickLook: onQuickLook,
            onViewFileHistory: onViewFileHistory,
            onReview: onReview,
            onIgnore: onIgnore,
            onExternalDiff: onExternalDiff,
            onCreatePatch: onCreatePatch,
            onApplyPatch: onApplyPatch,
            onRemove: onRemove,
            onStopTracking: onStopTracking,
            onReset: onReset,
            onHunkAction: onHunkAction,
          ),
        ),
        Material(
          color: colors.surfaceContainerLow,
          child: Container(
            height: 52,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.outlineVariant)),
            ),
            child: Semantics(
              button: true,
              enabled: canCommit,
              label: '打开提交面板',
              child: TextField(
                readOnly: true,
                enabled: canCommit,
                onTap: onCommit,
                decoration: const InputDecoration(
                  hintText: '提交信息',
                  prefixIcon: Icon(GitDesktopIcons.person, size: 19),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChangeList extends StatefulWidget {
  const _ChangeList({
    required this.changes,
    required this.isWorkingTreeBusy,
    required this.ordinaryMutationsEnabled,
    required this.conflictActionsEnabled,
    required this.onSelected,
    required this.onSelectionChanged,
    required this.onStageToggled,
    required this.onGroupStageToggled,
    required this.onConflictAction,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
  });

  final List<RepositoryChangeViewData> changes;
  final bool isWorkingTreeBusy;
  final bool ordinaryMutationsEnabled;
  final bool conflictActionsEnabled;
  final RepositoryChangeCallback? onSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onSelectionChanged;
  final RepositoryChangeStageCallback? onStageToggled;
  final RepositoryChangeGroupStageCallback? onGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;

  @override
  State<_ChangeList> createState() => _ChangeListState();
}

class _ChangeListState extends State<_ChangeList> {
  final Set<String> _selectedKeys = <String>{};
  double? _stagedHeight;

  @override
  void initState() {
    super.initState();
    _syncModelSelection();
    _notifySelectionAfterFrame();
  }

  /// 中文：同步新的文件列表与模型选择；只有文件列表或实际选择变化时才重新发布，
  /// 避免拖动分栏等纯布局重建在每一帧触发应用层的菜单状态计算。
  ///
  /// English: Syncs the new file list and model selection, publishing again
  /// only when the list or the effective selection changed, so layout-only
  /// rebuilds such as dragging a divider do not recompute menu state on every
  /// frame.
  @override
  void didUpdateWidget(_ChangeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedChangesCache = null;
    final previousKeys = {..._selectedKeys};
    final available = widget.changes.map(_changeSelectionKey).toSet();
    _selectedKeys.removeWhere((key) => !available.contains(key));
    final previousModelSelection = oldWidget.changes
        .where((change) => change.isSelected)
        .map(_changeSelectionKey)
        .toSet();
    final modelSelection = widget.changes
        .where((change) => change.isSelected)
        .map(_changeSelectionKey)
        .toSet();
    if (!previousModelSelection.containsAll(modelSelection) ||
        !modelSelection.containsAll(previousModelSelection)) {
      _selectedKeys
        ..clear()
        ..addAll(modelSelection);
    }
    if (!identical(oldWidget.changes, widget.changes) ||
        oldWidget.onSelectionChanged != widget.onSelectionChanged ||
        !setEquals(previousKeys, _selectedKeys)) {
      _notifySelectionAfterFrame();
    }
  }

  /// Publishes the effective local multi-selection after the current build.
  /// 中文：当前构建完成后发布文件列表的实际局部多选，供窗口级菜单状态使用。
  void _notifySelectionAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onSelectionChanged?.call(_selectedChanges);
    });
  }

  void _syncModelSelection() {
    _selectedKeys.addAll(
      widget.changes
          .where((change) => change.isSelected)
          .map(_changeSelectionKey),
    );
  }

  List<RepositoryChangeViewData>? _selectedChangesCache;

  /// 中文：按列表顺序返回所选文件。结果会缓存，修改 [_selectedKeys] 或文件列表后
  /// 必须把 [_selectedChangesCache] 置空。
  ///
  /// English: Returns the selected files in list order. The result is cached;
  /// clear [_selectedChangesCache] after changing [_selectedKeys] or the files.
  List<RepositoryChangeViewData> get _selectedChanges =>
      _selectedChangesCache ??= List.unmodifiable([
        for (final change in widget.changes)
          if (_selectedKeys.contains(_changeSelectionKey(change))) change,
      ]);

  void _selectChange(RepositoryChangeViewData change) {
    final key = _changeSelectionKey(change);
    if (!HardwareKeyboard.instance.isMetaPressed) {
      setState(() {
        _selectedChangesCache = null;
        _selectedKeys
          ..clear()
          ..add(key);
      });
      widget.onSelected?.call(change);
      widget.onSelectionChanged?.call(_selectedChanges);
      return;
    }

    setState(() {
      _selectedChangesCache = null;
      if (!_selectedKeys.add(key)) _selectedKeys.remove(key);
    });
    final selected = _selectedChanges;
    widget.onSelected?.call(
      _selectedKeys.contains(key)
          ? change
          : selected.isEmpty
          ? null
          : selected.last,
    );
    widget.onSelectionChanged?.call(_selectedChanges);
  }

  void _prepareContextMenu(RepositoryChangeViewData change) {
    final key = _changeSelectionKey(change);
    if (!_selectedKeys.contains(key)) {
      setState(() {
        _selectedChangesCache = null;
        _selectedKeys
          ..clear()
          ..add(key);
      });
    }
    widget.onSelected?.call(change);
    widget.onSelectionChanged?.call(_selectedChanges);
  }

  void _toggleSelectedStage(bool stage) {
    if (!widget.ordinaryMutationsEnabled) return;
    final selected = _selectedChanges
        .where((change) => change.canToggleStage && change.isStaged != stage)
        .toList(growable: false);
    if (selected.isEmpty) return;
    final result = widget.onGroupStageToggled?.call(selected, stage);
    if (result is Future<void>) unawaited(result);
  }

  /// Builds one scrollable working-tree status group.
  /// 中文：构建一个可滚动的工作区状态分组，并复用当前选择与文件操作回调。
  Widget _buildChangeGroup({
    required String title,
    required bool isChecked,
    required List<RepositoryChangeViewData> changes,
  }) => _ChangeGroupViewport(
    child: _ChangeGroup(
      title: title,
      isChecked: isChecked,
      changes: changes,
      isWorkingTreeBusy: widget.isWorkingTreeBusy,
      ordinaryMutationsEnabled: widget.ordinaryMutationsEnabled,
      conflictActionsEnabled: widget.conflictActionsEnabled,
      selectedKeys: _selectedKeys,
      selectedChanges: () => _selectedChanges,
      onSelected: _selectChange,
      onContextMenuRequested: _prepareContextMenu,
      onSelectedStageToggled: _toggleSelectedStage,
      onStageToggled: widget.onStageToggled,
      onGroupStageToggled: widget.onGroupStageToggled,
      onConflictAction: widget.onConflictAction,
      onRevealInFinder: widget.onRevealInFinder,
      onOpenTerminal: widget.onOpenTerminal,
      onQuickLook: widget.onQuickLook,
      onViewFileHistory: widget.onViewFileHistory,
      onReview: widget.onReview,
      onIgnore: widget.onIgnore,
      onExternalDiff: widget.onExternalDiff,
      onCreatePatch: widget.onCreatePatch,
      onApplyPatch: widget.onApplyPatch,
      onRemove: widget.onRemove,
      onStopTracking: widget.onStopTracking,
      onReset: widget.onReset,
    ),
  );

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    if (widget.changes.isEmpty) {
      return const _PaneEmptyState(
        icon: GitDesktopIcons.success,
        title: '工作区干净',
        message: '没有需要提交的文件改动。',
      );
    }

    final memory = WorkspaceLayoutMemory.of(context);
    final staged = widget.changes.where((change) => change.isStaged).toList();
    final unstaged = widget.changes
        .where((change) => !change.isStaged)
        .toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        const dividerHeight = 5.0;
        const minimumGroupHeight = 30.0;
        final availableHeight = constraints.maxHeight - dividerHeight;
        final maximumStagedHeight = math.max(
          minimumGroupHeight,
          availableHeight - minimumGroupHeight,
        );
        final defaultStagedHeight = staged.isEmpty
            ? math.min(136, maximumStagedHeight)
            : math.min(availableHeight * .42, maximumStagedHeight);
        final stagedHeight =
            ((memory == null ? _stagedHeight : memory['stagedHeight']) ??
                    defaultStagedHeight)
                .clamp(minimumGroupHeight, maximumStagedHeight)
                .toDouble();
        return Column(
          children: [
            SizedBox(
              height: stagedHeight,
              child: _buildChangeGroup(
                title: '已暂存文件',
                isChecked: true,
                changes: staged,
              ),
            ),
            _ResizeDivider(
              axis: Axis.horizontal,
              semanticsLabel: '调整已暂存文件区域高度',
              onDelta: (delta) {
                final height = (stagedHeight + delta)
                    .clamp(minimumGroupHeight, maximumStagedHeight)
                    .toDouble();
                memory?.record({'stagedHeight': height});
                setState(() => _stagedHeight = height);
              },
            ),
            Expanded(
              child: _buildChangeGroup(
                title: '未暂存文件',
                isChecked: false,
                changes: unstaged,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ChangeGroupViewport extends StatelessWidget {
  const _ChangeGroupViewport({required this.child});

  final Widget child;

  /// 中文：为该文件组提供独立选中态。
  /// English: Scopes selection to this file group.
  @override
  Widget build(BuildContext context) => _SelectionPane(child: child);
}

class _ChangeGroup extends StatelessWidget {
  const _ChangeGroup({
    required this.title,
    required this.isChecked,
    required this.changes,
    required this.isWorkingTreeBusy,
    required this.ordinaryMutationsEnabled,
    required this.conflictActionsEnabled,
    required this.selectedKeys,
    required this.selectedChanges,
    required this.onSelected,
    required this.onContextMenuRequested,
    required this.onSelectedStageToggled,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onStageToggled,
    required this.onGroupStageToggled,
    required this.onConflictAction,
  });

  final String title;
  final bool isChecked;
  final List<RepositoryChangeViewData> changes;
  final bool isWorkingTreeBusy;
  final bool ordinaryMutationsEnabled;
  final bool conflictActionsEnabled;
  final Set<String> selectedKeys;
  final ValueGetter<List<RepositoryChangeViewData>> selectedChanges;
  final ValueChanged<RepositoryChangeViewData> onSelected;
  final ValueChanged<RepositoryChangeViewData> onContextMenuRequested;
  final ValueChanged<bool> onSelectedStageToggled;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final RepositoryChangeStageCallback? onStageToggled;
  final RepositoryChangeGroupStageCallback? onGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;

  /// 中文：将工作区文件按暂存状态分组，保持与桌面 Git 客户端一致的扫描顺序；
  /// 只构建可见行，文件很多时也不影响响应速度。
  /// English: Groups workspace files by staging state for a desktop Git-client
  /// scanning order. Only visible rows are built, so large lists stay responsive.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return CustomScrollView(
      primary: false,
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            key: ValueKey<String>(
              isChecked ? 'staged-files-header' : 'unstaged-files-header',
            ),
            height: _scaledDenseHeight(context, 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                top: BorderSide(color: colors.outlineVariant),
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Checkbox(
                  value: isChecked && changes.isNotEmpty,
                  onChanged:
                      onGroupStageToggled == null ||
                          !ordinaryMutationsEnabled ||
                          changes.isEmpty ||
                          changes.every((change) => !change.canToggleStage)
                      ? null
                      : (_) {
                          final result = onGroupStageToggled!(
                            changes,
                            !isChecked,
                          );
                          if (result is Future<void>) unawaited(result);
                        },
                  visualDensity: const VisualDensity(
                    horizontal: -4,
                    vertical: -4,
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide(color: colors.onSurfaceVariant),
                  fillColor:
                      isWorkingTreeBusy && isChecked && changes.isNotEmpty
                      ? WidgetStatePropertyAll(colors.primary)
                      : null,
                  checkColor: isWorkingTreeBusy ? colors.onPrimary : null,
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  '${changes.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverFixedExtentList.builder(
          itemExtent: _scaledDenseHeight(context, GitDesktopSize.rowList),
          itemCount: changes.length,
          itemBuilder: (context, index) {
            final change = changes[index];
            return _ChangeTile(
              change: change,
              isSelected: selectedKeys.contains(_changeSelectionKey(change)),
              selectedChanges: selectedChanges,
              onTap: () => onSelected(change),
              onContextMenuRequested: () => onContextMenuRequested(change),
              onSelectedStageToggled: onSelectedStageToggled,
              ordinaryMutationsEnabled: ordinaryMutationsEnabled,
              conflictActionsEnabled: conflictActionsEnabled,
              onRevealInFinder: onRevealInFinder,
              onOpenTerminal: onOpenTerminal,
              onQuickLook: onQuickLook,
              onViewFileHistory: onViewFileHistory,
              onReview: onReview,
              onIgnore: onIgnore,
              onExternalDiff: onExternalDiff,
              onCreatePatch: onCreatePatch,
              onApplyPatch: onApplyPatch,
              onRemove: onRemove,
              onStopTracking: onStopTracking,
              onReset: onReset,
              onStageToggled: onStageToggled == null
                  ? null
                  : () => onStageToggled!(change),
              onConflictAction: onConflictAction == null
                  ? null
                  : (action) => onConflictAction!(change, action),
            );
          },
        ),
      ],
    );
  }
}

class _ChangeTile extends StatelessWidget {
  const _ChangeTile({
    required this.change,
    required this.isSelected,
    required this.selectedChanges,
    required this.onTap,
    required this.onContextMenuRequested,
    required this.onSelectedStageToggled,
    required this.ordinaryMutationsEnabled,
    required this.conflictActionsEnabled,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onStageToggled,
    required this.onConflictAction,
  });

  final RepositoryChangeViewData change;
  final bool isSelected;
  final ValueGetter<List<RepositoryChangeViewData>> selectedChanges;
  final VoidCallback? onTap;
  final VoidCallback onContextMenuRequested;
  final ValueChanged<bool> onSelectedStageToggled;
  final bool ordinaryMutationsEnabled;
  final bool conflictActionsEnabled;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final VoidCallback? onStageToggled;
  final ValueChanged<RepositoryConflictAction>? onConflictAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final String fileName = change.path.split('/').last;
    final int slash = change.path.lastIndexOf('/');
    final String parentPath = slash <= 0 ? '' : change.path.substring(0, slash);

    final content = Semantics(
      key: ValueKey<String>(
        'change-tile-${change.isStaged ? "staged" : "unstaged"}-${change.path}',
      ),
      button: true,
      selected: isSelected,
      label:
          '${change.isStaged ? "已暂存" : "未暂存"}，${_changeKindLabel(change.kind)}，${change.path}',
      child: Tooltip(
        message: change.path,
        waitDuration: const Duration(milliseconds: 650),
        child: InkWell(
          onTap: onTap,
          child: Container(
            color: isSelected
                ? ListTileTheme.of(context).selectedTileColor
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Tooltip(
                  message: !change.isActionEnabled
                      ? '正在更新文件状态'
                      : !change.canToggleStage
                      ? '冲突或无法安全表示的文件名不能在此暂存'
                      : change.isStaged
                      ? '取消暂存 ${change.path}'
                      : '暂存 ${change.path}',
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Checkbox(
                      value: change.isStaged,
                      onChanged:
                          !ordinaryMutationsEnabled ||
                              onStageToggled == null ||
                              !change.canToggleStage
                          ? null
                          : (_) => onStageToggled!(),
                      visualDensity: const VisualDensity(
                        horizontal: -4,
                        vertical: -4,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      side: BorderSide(color: colors.onSurfaceVariant),
                      fillColor: !change.isActionEnabled && change.isStaged
                          ? WidgetStatePropertyAll(colors.primary)
                          : null,
                      checkColor: !change.isActionEnabled
                          ? colors.onPrimary
                          : null,
                    ),
                  ),
                ),
                _ChangeStatusBadge(kind: change.kind),
                const SizedBox(width: 7),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      if (parentPath.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            parentPath,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (change.additions != null || change.deletions != null)
                  _ChangeCounts(
                    additions: change.additions,
                    deletions: change.deletions,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return MenuAnchor(
      consumeOutsideTap: true,
      useRootOverlay: true,
      // Built when the menu opens, not for every row on every rebuild.
      menuChildren: [
        Builder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _menuChildren(),
          ),
        ),
      ],
      builder: (context, controller, child) => CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): () {
            onContextMenuRequested();
            controller.open();
          },
          const SingleActivator(LogicalKeyboardKey.contextMenu): () {
            onContextMenuRequested();
            controller.open();
          },
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapDown: (details) {
            onContextMenuRequested();
            controller.open(position: details.localPosition);
          },
          child: child,
        ),
      ),
      child: content,
    );
  }

  /// 中文：按当前选择构建右键菜单项，仅在菜单打开时调用。
  /// English: Builds the context-menu items for the current selection; called
  /// only while the menu is open.
  List<Widget> _menuChildren() {
    // A deferred action is unavailable unless every current selection supports
    // it; mixed selections must not expose a partially applicable write path.
    // 待实现写操作只有在所有当前选择均适用时才可开放，混合选择不能暴露部分适用的写入路径。
    bool canStopTracking() =>
        ordinaryMutationsEnabled &&
        onStopTracking != null &&
        selectedChanges().isNotEmpty &&
        selectedChanges().every((item) => item.canStopTracking);
    bool canReset() =>
        ordinaryMutationsEnabled &&
        onReset != null &&
        selectedChanges().isNotEmpty &&
        selectedChanges().every((item) => item.canResetToHead);
    bool canRemove() =>
        ordinaryMutationsEnabled &&
        onRemove != null &&
        selectedChanges().isNotEmpty &&
        selectedChanges().every(
          (item) => item.isActionEnabled && item.isPathValidUtf8,
        );
    bool hasUnsupportedRemovePath() =>
        selectedChanges().any((item) => !item.isPathValidUtf8);
    bool canUseReadOnlyFileActions() =>
        selectedChanges().isNotEmpty &&
        selectedChanges().every(
          (item) => item.isActionEnabled && item.isPathValidUtf8,
        );
    bool canOpenTerminal() =>
        onOpenTerminal != null &&
        selectedChanges().length == 1 &&
        canUseReadOnlyFileActions();
    bool canViewFileHistory() =>
        onViewFileHistory != null &&
        selectedChanges().length == 1 &&
        canUseReadOnlyFileActions() &&
        selectedChanges().single.kind != RepositoryChangeKind.untracked;
    void invokeFileAction(RepositoryChangeFilesCallback callback) {
      final result = callback(selectedChanges());
      if (result is Future<void>) unawaited(result);
    }

    return [
      MenuItemButton(onPressed: onTap, child: const Text('在差异视图中选择')),
      MenuItemButton(
        onPressed: onRevealInFinder == null || !canUseReadOnlyFileActions()
            ? null
            : () {
                final result = onRevealInFinder!(selectedChanges());
                if (result is Future<void>) unawaited(result);
              },
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '在 Finder 中显示'
              : '在 Finder 中显示（待实现）',
        ),
      ),
      MenuItemButton(
        onPressed: canUseReadOnlyFileActions()
            ? () {
                final paths = selectedChanges()
                    .map((item) => item.path)
                    .join('\n');
                unawaited(Clipboard.setData(ClipboardData(text: paths)));
              }
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '复制路径到剪贴板'
              : '复制路径到剪贴板（待实现）',
        ),
      ),
      MenuItemButton(
        onPressed: canOpenTerminal()
            ? () => invokeFileAction(onOpenTerminal!)
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '在终端中打开'
              : '在终端中打开（待实现）',
        ),
      ),
      MenuItemButton(
        onPressed: onQuickLook != null && canUseReadOnlyFileActions()
            ? () => invokeFileAction(onQuickLook!)
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '快速查看'
              : '快速查看（待实现）',
        ),
      ),
      const Divider(height: 1),
      MenuItemButton(
        onPressed:
            conflictActionsEnabled &&
                onExternalDiff != null &&
                selectedChanges().length == 1 &&
                selectedChanges().single.isActionEnabled &&
                selectedChanges().single.isPathValidUtf8 &&
                selectedChanges().single.canExternalDiff &&
                selectedChanges().single.kind !=
                    RepositoryChangeKind.untracked &&
                selectedChanges().single.kind != RepositoryChangeKind.conflicted
            ? () => invokeFileAction(onExternalDiff!)
            : null,
        child: Text(
          selectedChanges().length == 1 &&
                  selectedChanges().single.isPathValidUtf8 &&
                  selectedChanges().single.canExternalDiff &&
                  selectedChanges().single.kind !=
                      RepositoryChangeKind.untracked &&
                  selectedChanges().single.kind !=
                      RepositoryChangeKind.conflicted
              ? '外部差异比对'
              : '外部差异比对（待实现）',
        ),
      ),
      MenuItemButton(
        onPressed:
            ordinaryMutationsEnabled &&
                onCreatePatch != null &&
                selectedChanges().isNotEmpty &&
                selectedChanges().every(
                  (item) =>
                      item.isActionEnabled &&
                      item.isPathValidUtf8 &&
                      item.kind != RepositoryChangeKind.untracked &&
                      item.kind != RepositoryChangeKind.conflicted,
                )
            ? () => invokeFileAction(onCreatePatch!)
            : null,
        child: Text(
          selectedChanges().any(
                (item) =>
                    !item.isPathValidUtf8 ||
                    item.kind == RepositoryChangeKind.untracked ||
                    item.kind == RepositoryChangeKind.conflicted,
              )
              ? '创建补丁…（待实现）'
              : '创建补丁…',
        ),
      ),
      MenuItemButton(
        onPressed: ordinaryMutationsEnabled ? onApplyPatch : null,
        child: const Text('应用补丁…'),
      ),
      const Divider(height: 1),
      MenuItemButton(
        onPressed:
            ordinaryMutationsEnabled &&
                selectedChanges().any(
                  (item) => !item.isStaged && item.canToggleStage,
                )
            ? () => onSelectedStageToggled(true)
            : null,
        child: const Text('添加到索引'),
      ),
      MenuItemButton(
        onPressed:
            ordinaryMutationsEnabled &&
                selectedChanges().any(
                  (item) => item.isStaged && item.canToggleStage,
                )
            ? () => onSelectedStageToggled(false)
            : null,
        child: const Text('从索引中取消暂存'),
      ),
      MenuItemButton(
        onPressed: canRemove()
            ? () {
                final result = onRemove!(selectedChanges());
                if (result is Future<void>) unawaited(result);
              }
            : null,
        child: Text(hasUnsupportedRemovePath() ? '移除（待实现）' : '移除'),
      ),
      MenuItemButton(
        onPressed: canStopTracking()
            ? () {
                final result = onStopTracking!(selectedChanges());
                if (result is Future<void>) unawaited(result);
              }
            : null,
        child: const Text('停止追踪'),
      ),
      MenuItemButton(
        onPressed: canReset()
            ? () {
                final result = onReset!(selectedChanges());
                if (result is Future<void>) unawaited(result);
              }
            : null,
        child: const Text('重置…'),
      ),
      MenuItemButton(
        onPressed:
            ordinaryMutationsEnabled &&
                onIgnore != null &&
                canUseReadOnlyFileActions() &&
                selectedChanges().every(
                  (item) =>
                      item.kind != RepositoryChangeKind.conflicted &&
                      !item.path.contains('\n') &&
                      !item.path.contains('\r'),
                )
            ? () => invokeFileAction(onIgnore!)
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '忽略…'
              : '忽略…（待实现）',
        ),
      ),
      const Divider(height: 1),
      if (change.kind == RepositoryChangeKind.conflicted &&
          conflictActionsEnabled &&
          change.isActionEnabled &&
          onConflictAction != null)
        SubmenuButton(
          leadingIcon: const Icon(GitDesktopIcons.merge, size: 18),
          menuChildren: _conflictMenuChildren(),
          child: const Text('解决冲突'),
        ),
      MenuItemButton(
        onPressed: canViewFileHistory()
            ? () => invokeFileAction(onViewFileHistory!)
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '查看选中的修改日志…'
              : '查看选中的修改日志…（待实现）',
        ),
      ),
      MenuItemButton(
        onPressed: onReview != null && canUseReadOnlyFileActions()
            ? () => invokeFileAction(onReview!)
            : null,
        child: Text(
          selectedChanges().every((item) => item.isPathValidUtf8)
              ? '审查选定的项目'
              : '审查选定的项目（待实现）',
        ),
      ),
    ];
  }

  List<Widget> _conflictMenuChildren() {
    final handler = onConflictAction!;
    return [
      MenuItemButton(
        onPressed: () =>
            handler(RepositoryConflictAction.launchInternalDiffTool),
        child: const Text('打开内部 Diff 工具'),
      ),
      MenuItemButton(
        onPressed: () => handler(RepositoryConflictAction.useOurs),
        child: const Text('使用当前基线版本解决（Git stage 2）'),
      ),
      MenuItemButton(
        onPressed: () => handler(RepositoryConflictAction.useTheirs),
        child: const Text('使用待应用版本解决（Git stage 3）'),
      ),
      const Divider(height: 1),
      MenuItemButton(
        onPressed: () => handler(RepositoryConflictAction.restartMerge),
        child: const Text('重新合并'),
      ),
      MenuItemButton(
        onPressed: () => handler(RepositoryConflictAction.markResolved),
        child: const Text('标记为已解决'),
      ),
      MenuItemButton(
        onPressed: () => handler(RepositoryConflictAction.markUnresolved),
        child: const Text('标记为未解决'),
      ),
    ];
  }
}

String _changeSelectionKey(RepositoryChangeViewData change) =>
    '${change.isStaged ? 'staged' : 'unstaged'}\u0000${change.path}';

/// 中文：返回文件改动类型在改动列表中展示的本地化标签。
///
/// English: Returns the localized label displayed for a file-change kind.
String _changeKindLabel(RepositoryChangeKind kind) {
  return switch (kind) {
    RepositoryChangeKind.modified => '已修改',
    RepositoryChangeKind.added => '已添加',
    RepositoryChangeKind.deleted => '已删除',
    RepositoryChangeKind.renamed => '已重命名',
    RepositoryChangeKind.copied => '已复制',
    RepositoryChangeKind.untracked => '未跟踪',
    RepositoryChangeKind.conflicted => '有冲突',
  };
}

class _ChangeCounts extends StatelessWidget {
  const _ChangeCounts({required this.additions, required this.deletions});
  final int? additions;
  final int? deletions;

  /// 中文：按 Git 提供的增删计数显示符号和颜色，未知值留空。
  /// English: Shows signed, color-coded Git counts, omitting unavailable values.
  @override
  Widget build(BuildContext context) {
    final tokens = GitDesktopColors.of(context);
    return Text.rich(
      TextSpan(
        children: [
          if (additions != null)
            TextSpan(
              text: '+$additions',
              style: TextStyle(color: tokens.gitAdded),
            ),
          if (additions != null && deletions != null) const TextSpan(text: ' '),
          if (deletions != null)
            TextSpan(
              text: '−$deletions',
              style: TextStyle(color: tokens.gitDeleted),
            ),
        ],
      ),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w400,
      ),
    );
  }
}

class _ChangeStatusBadge extends StatelessWidget {
  const _ChangeStatusBadge({required this.kind});

  final RepositoryChangeKind kind;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final GitDesktopColors tokens = GitDesktopColors.of(context);
    final (String, Color) display = switch (kind) {
      RepositoryChangeKind.modified => ('M', tokens.gitModified),
      RepositoryChangeKind.added => ('A', tokens.gitAdded),
      RepositoryChangeKind.deleted => ('D', tokens.gitDeleted),
      RepositoryChangeKind.renamed => ('R', tokens.gitRenamed),
      RepositoryChangeKind.copied => ('C', tokens.gitRenamed),
      RepositoryChangeKind.untracked => ('?', tokens.gitUntracked),
      RepositoryChangeKind.conflicted => ('U', tokens.gitConflict),
    };

    return Container(
      constraints: const BoxConstraints(
        minWidth: GitDesktopSize.iconLg,
        minHeight: GitDesktopSize.iconLg,
      ),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: display.$2.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
      ),
      child: Text(
        display.$1,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: display.$2,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

const _diffGutterWidth = 38.0;
const _diffMaxWidth = 32768.0;

/// 中文：Diff 正文使用的等宽字体。`monospace` 在 macOS 上不是有效字体名，会退回
/// 比例字体，因此只作为其他平台的后备。
/// English: Fixed-width fonts for Diff text. `monospace` is not a font name on
/// macOS and falls back to a proportional font, so it only serves other
/// platforms.
const _diffFontFamily = 'Menlo';
const _diffFontFamilyFallback = ['Consolas', 'monospace'];
const _hunkButtonPadding = 6.0;

/// 中文：返回区块按钮的可见文字，供显示和宽度测量共用。
/// English: Returns the hunk action label for both display and measurement.
String _hunkActionLabel(RepositoryDiffHunkAction action) => switch (action) {
  RepositoryDiffHunkAction.stage => '暂存区块',
  RepositoryDiffHunkAction.discard => '放弃区块',
  RepositoryDiffHunkAction.unstage => '取消暂存区块',
  RepositoryDiffHunkAction.revertCommitted => '回滚区块',
};

class _DiffPreview extends StatefulWidget {
  const _DiffPreview({required this.diff, this.onBack, this.onHunkAction});

  final DiffViewData diff;
  final VoidCallback? onBack;
  final RepositoryDiffHunkActionCallback? onHunkAction;

  /// 中文：创建当前预览独有的行宽缓存。
  /// English: Creates a width cache scoped to this mounted preview.
  @override
  State<_DiffPreview> createState() => _DiffPreviewState();
}

class _DiffPreviewState extends State<_DiffPreview> {
  (
    List<DiffLineViewData>,
    List<RepositoryDiffHunkAction>,
    TextStyle,
    TextStyle,
    TextScaler,
    TextDirection,
    Locale?,
    bool,
  )?
  _measurementKey;
  double _measuredWidth = 0;

  /// 中文：按实际字形测量正文及可见按钮；相同补丁和排版复用结果。
  /// English: Measures shaped text and visible actions once per line list and
  /// typography configuration.
  double _contentWidth(BuildContext context, TextStyle body, TextStyle button) {
    final diff = widget.diff;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final hasActions =
        widget.onHunkAction != null && diff.hunkActions.isNotEmpty;
    // The app layer reuses the line list while the patch is unchanged.
    final key = (
      diff.lines,
      diff.hunkActions,
      body,
      button,
      scaler,
      direction,
      locale,
      hasActions,
    );
    if (key == _measurementKey) return _measuredWidth;
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    );
    double measure(String text, TextStyle style) {
      painter.text = TextSpan(text: text, style: style);
      painter.layout();
      return painter.width.ceilToDouble();
    }

    var widest = 0.0;
    try {
      final actionsWidth = hasActions
          ? diff.hunkActions.fold(
              0.0,
              (width, action) =>
                  width +
                  measure(_hunkActionLabel(action), button) +
                  2 * _hunkButtonPadding,
            )
          : 0.0;
      for (final line in _widestLineCandidates(diff.lines)) {
        final buttons =
            line.kind == DiffLineKind.hunkHeader && line.hunkIndex != null
            ? actionsWidth
            : 0.0;
        widest = math.max(
          widest,
          2 * _diffGutterWidth + measure(line.text, body) + buttons,
        );
        if (widest >= _diffMaxWidth) break;
      }
    } finally {
      painter.dispose();
    }
    _measurementKey = key;
    return _measuredWidth = math.min(widest, _diffMaxWidth);
  }

  /// 中文：返回可能最宽的行。等宽字体下，控制字符相同的 ASCII 行只需测量最长的
  /// 一行；含其他字符的行和带按钮的区块头仍逐行测量。
  ///
  /// English: Returns the lines that can be the widest. With a fixed-width font,
  /// only the longest of the ASCII lines sharing the same control characters
  /// needs measuring. Lines with other characters and hunk headers, which carry
  /// buttons, are all kept.
  static Iterable<DiffLineViewData> _widestLineCandidates(
    List<DiffLineViewData> lines,
  ) {
    final others = <DiffLineViewData>[];
    final longest = <(int, int), DiffLineViewData>{};
    for (final line in lines) {
      var tabs = 0;
      var returns = 0;
      var isPlain = line.kind != DiffLineKind.hunkHeader;
      final text = line.text;
      for (var index = 0; isPlain && index < text.length; index++) {
        final unit = text.codeUnitAt(index);
        if (unit == 0x09) {
          tabs++;
        } else if (unit == 0x0D) {
          returns++;
        } else if (unit < 0x20 || unit > 0x7E) {
          isPlain = false;
        }
      }
      if (!isPlain) {
        others.add(line);
        continue;
      }
      final key = (tabs, returns);
      final current = longest[key];
      if (current == null || text.length > current.text.length) {
        longest[key] = line;
      }
    }
    return longest.values.followedBy(others);
  }

  /// 中文：在当前窗格焦点主题下显示文件差异。
  /// English: Builds the file diff inside its focus-aware pane.
  @override
  Widget build(BuildContext context) =>
      _SelectionPane(child: _buildPreview(context));

  /// 中文：根据当前文件差异构建预览或空状态，不持有资源。
  /// English: Renders the current file diff or its empty state.
  Widget _buildPreview(BuildContext context) {
    final diff = widget.diff;
    final onBack = widget.onBack;
    final onHunkAction = widget.onHunkAction;
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (diff.path == null) {
      return const _PaneEmptyState(
        icon: GitDesktopIcons.file,
        title: '选择文件以查看差异',
        message: '差异内容将在此处显示。',
      );
    }
    if (diff.isBinary || diff.isTooLarge) {
      return _PaneEmptyState(
        icon: diff.isBinary ? GitDesktopIcons.binary : GitDesktopIcons.warning,
        title: diff.isBinary ? '二进制文件' : '文件过大',
        message:
            diff.notice ??
            (diff.isBinary ? '此文件无法显示文本差异。' : '为保持界面响应，已跳过差异预览。'),
      );
    }

    final labelStyle = DefaultTextStyle.of(
      context,
    ).style.merge(Theme.of(context).textTheme.labelSmall);
    final bold = MediaQuery.boldTextOf(context);
    final bodyStyle = labelStyle.copyWith(
      fontFamily: _diffFontFamily,
      fontFamilyFallback: _diffFontFamilyFallback,
      fontSize: 12,
      height: 18 / 12,
      fontWeight: bold ? FontWeight.bold : FontWeight.w400,
    );
    final measuredWidth = _contentWidth(
      context,
      bodyStyle,
      bold ? labelStyle.copyWith(fontWeight: FontWeight.bold) : labelStyle,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: _scaledDenseHeight(context, 27),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: Row(
            children: [
              if (onBack != null) ...[
                Tooltip(
                  message: '返回文件列表',
                  child: InkWell(
                    onTap: onBack,
                    borderRadius: BorderRadius.circular(GitDesktopRadius.xs),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(GitDesktopIcons.arrowLeft, size: 15),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  diff.path!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(fontFamily: 'monospace'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: diff.lines.isEmpty
              ? const _PaneEmptyState(
                  icon: GitDesktopIcons.file,
                  title: '没有文本差异',
                  message: 'Git 没有返回可显示的补丁。',
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final contentWidth = math.max(
                      constraints.maxWidth,
                      measuredWidth,
                    );
                    return SingleChildScrollView(
                      key: const ValueKey('diff-horizontal-scroll'),
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: contentWidth,
                        height: constraints.maxHeight,
                        child: ListView.builder(
                          itemCount: diff.lines.length,
                          itemBuilder: (BuildContext context, int index) {
                            final line = diff.lines[index];
                            final canAct =
                                line.kind == DiffLineKind.hunkHeader &&
                                line.hunkIndex != null &&
                                diff.hunkActions.isNotEmpty &&
                                onHunkAction != null;
                            return SizedBox(
                              height: _scaledDenseHeight(
                                context,
                                line.kind == DiffLineKind.hunkHeader ? 26 : 20,
                              ),
                              child: _DiffLine(
                                line: line,
                                bodyStyle: bodyStyle,
                                hunkActions: canAct
                                    ? diff.hunkActions
                                    : const [],
                                onHunkAction: canAct ? onHunkAction : null,
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DiffLine extends StatelessWidget {
  const _DiffLine({
    required this.line,
    required this.bodyStyle,
    this.hunkActions = const [],
    this.onHunkAction,
  });

  final DiffLineViewData line;
  final TextStyle bodyStyle;
  final List<RepositoryDiffHunkAction> hunkActions;
  final RepositoryDiffHunkActionCallback? onHunkAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final GitDesktopColors tokens = GitDesktopColors.of(context);
    final Color? background = switch (line.kind) {
      DiffLineKind.addition => tokens.diffAddBg,
      DiffLineKind.deletion => tokens.diffDelBg,
      DiffLineKind.hunkHeader => tokens.diffHunkBg,
      DiffLineKind.fileHeader => tokens.bgHover,
      _ => null,
    };
    final Color foreground = switch (line.kind) {
      DiffLineKind.hunkHeader => tokens.textMuted,
      _ => tokens.text,
    };

    return Container(
      color: background,
      child: Row(
        children: [
          _LineNumber(value: line.oldLineNumber),
          _LineNumber(value: line.newLineNumber),
          Expanded(
            child: Text(
              line.text,
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
              style: bodyStyle.copyWith(color: foreground),
            ),
          ),
          if (onHunkAction != null && line.hunkIndex != null)
            for (final action in hunkActions)
              Tooltip(
                message: switch (action) {
                  RepositoryDiffHunkAction.stage => '只将这个未暂存区块加入索引',
                  RepositoryDiffHunkAction.discard => '放弃这个区块并恢复到索引版本',
                  RepositoryDiffHunkAction.unstage => '从索引中移除这个区块，保留工作区内容',
                  RepositoryDiffHunkAction.revertCommitted =>
                    '将已提交区块反向应用到当前工作区',
                },
                child: TextButton(
                  onPressed: () {
                    final result = onHunkAction!(action, line.hunkIndex!);
                    if (result is Future<void>) unawaited(result);
                  },
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 20),
                    padding: const EdgeInsets.symmetric(
                      horizontal: _hunkButtonPadding,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: Theme.of(context).textTheme.labelSmall,
                  ),
                  child: Text(_hunkActionLabel(action)),
                ),
              ),
        ],
      ),
    );
  }
}

class _LineNumber extends StatelessWidget {
  const _LineNumber({required this.value});

  final int? value;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      width: _diffGutterWidth,
      padding: const EdgeInsets.only(right: 5),
      alignment: Alignment.centerRight,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: .7),
        border: Border(right: BorderSide(color: colors.outlineVariant)),
      ),
      child: Text(
        value?.toString() ?? '',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: GitDesktopColors.of(context).textSubtle,
          fontWeight: FontWeight.w400,
          height: 16 / 11,
          fontFamily: 'monospace',
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Reuses the workspace's selected-commit metadata pane.
/// 中文：复用工作区中所选提交的元数据面板。
class RepositoryCommitDetailsPane extends StatelessWidget {
  const RepositoryCommitDetailsPane({super.key, required this.details});

  final CommitDetailsViewData? details;

  @override
  Widget build(BuildContext context) => _CommitDetailsPane(details: details);
}

class _CommitDetailsPane extends StatelessWidget {
  const _CommitDetailsPane({required this.details});

  final CommitDetailsViewData? details;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final CommitDetailsViewData? details = this.details;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: Column(
        children: [
          const _PaneHeader(title: '提交详情', icon: GitDesktopIcons.info),
          Expanded(
            child: details == null
                ? const _PaneEmptyState(
                    icon: GitDesktopIcons.commit,
                    title: '选择一个提交',
                    message: '作者、提交信息和统计会显示在这里。',
                  )
                : _CommitDetailsContent(details: details),
          ),
        ],
      ),
    );
  }
}

class _CommitDetailsContent extends StatelessWidget {
  const _CommitDetailsContent({required this.details});

  final CommitDetailsViewData details;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Text(
            details.subject,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          if (details.references.isNotEmpty || details.refs.isNotEmpty) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final CommitReferenceViewData ref in _detailReferences(
                  details,
                ))
                  _RefLabel(
                    label: ref.label,
                    kind: _detailsRefKind(ref),
                    graphColor: switch (details.graphColorIndex) {
                      final index? => _laneColor(
                        GitDesktopColors.of(context),
                        index,
                      ),
                      null => null,
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 13),
          _MetadataRow(
            label: '作者',
            value: details.authorEmail == null
                ? details.author
                : '${details.author} <${details.authorEmail}>',
          ),
          _MetadataRow(label: '日期', value: details.authoredAt),
          _MetadataRow(label: '提交', value: details.oid, monospace: true),
          if (details.parents.isNotEmpty)
            _MetadataRow(
              label: '父级',
              value: details.parents.join('\n'),
              monospace: true,
            ),
          if (details.body?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: 12),
            Divider(color: colors.outlineVariant),
            const SizedBox(height: 7),
            Text(
              details.body!,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
            ),
          ],
          const SizedBox(height: 14),
          Divider(color: colors.outlineVariant),
          const SizedBox(height: 8),
          Wrap(
            spacing: 13,
            runSpacing: 6,
            children: [
              _StatLabel(
                icon: GitDesktopIcons.file,
                value: '${details.changedFiles} 个文件',
                color: colors.onSurfaceVariant,
              ),
              _StatLabel(
                icon: GitDesktopIcons.add,
                value: '+${details.additions}',
                color: GitDesktopColors.of(context).gitAdded,
              ),
              _StatLabel(
                icon: GitDesktopIcons.remove,
                value: '−${details.deletions}',
                color: GitDesktopColors.of(context).gitDeleted,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 中文：按提交详情引用的真实来源复用历史行颜色语义。
  /// English: Reuses history-row colors from the typed commit-detail ref.
  _CommitRefKind _detailsRefKind(CommitReferenceViewData ref) {
    if (ref.kind == CommitReferenceKind.head) return _CommitRefKind.head;
    if (ref.kind == CommitReferenceKind.remoteBranch) {
      return _CommitRefKind.remoteBranch;
    }
    if (ref.kind == CommitReferenceKind.tag) return _CommitRefKind.tag;
    if (ref.label == details.primaryLocalBranch ||
        ref.label == details.currentBranch) {
      return _CommitRefKind.primaryLocalBranch;
    }
    return _CommitRefKind.localBranch;
  }

  /// Builds typed detail refs and supports legacy callers with string labels.
  List<CommitReferenceViewData> _detailReferences(
    CommitDetailsViewData details,
  ) {
    if (details.references.isNotEmpty) return details.references;
    return [
      for (final ref in details.refs)
        CommitReferenceViewData(
          label: ref,
          kind: ref == 'HEAD'
              ? CommitReferenceKind.head
              : details.remoteRefs.contains(ref)
              ? CommitReferenceKind.remoteBranch
              : details.tagRefs.contains(ref)
              ? CommitReferenceKind.tag
              : CommitReferenceKind.localBranch,
        ),
    ];
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 38,
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: monospace ? 'monospace' : null,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatLabel extends StatelessWidget {
  const _StatLabel({
    required this.icon,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String value;
  final Color color;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 3),
        Text(
          value,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

class _TabbedInspector extends StatelessWidget {
  const _TabbedInspector({
    required this.selectedTab,
    required this.onTabChanged,
    required this.repository,
    required this.onChangeSelected,
    required this.onChangeSelectionChanged,
    required this.onChangeStageToggled,
    required this.onChangeGroupStageToggled,
    required this.onConflictAction,
    required this.onRevealInFinder,
    required this.onOpenTerminal,
    required this.onQuickLook,
    required this.onViewFileHistory,
    required this.onReview,
    required this.onIgnore,
    required this.onExternalDiff,
    required this.onCreatePatch,
    required this.onApplyPatch,
    required this.onRemove,
    required this.onStopTracking,
    required this.onReset,
    required this.onHunkAction,
    required this.onCommitFileSelected,
    required this.onCommitFileContextAction,
  });

  final _InspectorTab selectedTab;
  final ValueChanged<_InspectorTab> onTabChanged;
  final RepositoryViewData repository;
  final RepositoryChangeCallback? onChangeSelected;
  final ValueChanged<List<RepositoryChangeViewData>>? onChangeSelectionChanged;
  final RepositoryChangeStageCallback? onChangeStageToggled;
  final RepositoryChangeGroupStageCallback? onChangeGroupStageToggled;
  final RepositoryConflictActionCallback? onConflictAction;
  final RepositoryChangeFilesCallback? onRevealInFinder;
  final RepositoryChangeFilesCallback? onOpenTerminal;
  final RepositoryChangeFilesCallback? onQuickLook;
  final RepositoryChangeFilesCallback? onViewFileHistory;
  final RepositoryChangeFilesCallback? onReview;
  final RepositoryChangeFilesCallback? onIgnore;
  final RepositoryChangeFilesCallback? onExternalDiff;
  final RepositoryChangeFilesCallback? onCreatePatch;
  final VoidCallback? onApplyPatch;
  final RepositoryChangeFilesCallback? onRemove;
  final RepositoryChangeFilesCallback? onStopTracking;
  final RepositoryChangeFilesCallback? onReset;
  final RepositoryDiffHunkActionCallback? onHunkAction;
  final RepositoryCommitFileCallback? onCommitFileSelected;
  final RepositoryCommitFileContextActionCallback? onCommitFileContextAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _DenseTabBar<_InspectorTab>(
          selected: selectedTab,
          tabs: const {
            _InspectorTab.changes: ('文件状态', GitDesktopIcons.diff),
            _InspectorTab.details: ('提交详情', GitDesktopIcons.info),
          },
          onSelected: onTabChanged,
        ),
        Expanded(
          child: switch (selectedTab) {
            _InspectorTab.changes => _SelectedChangesPane(
              repository: repository,
              onSelected: onChangeSelected,
              onSelectionChanged: onChangeSelectionChanged,
              onStageToggled: onChangeStageToggled,
              onGroupStageToggled: onChangeGroupStageToggled,
              onConflictAction: onConflictAction,
              onRevealInFinder: onRevealInFinder,
              onOpenTerminal: onOpenTerminal,
              onQuickLook: onQuickLook,
              onViewFileHistory: onViewFileHistory,
              onReview: onReview,
              onIgnore: onIgnore,
              onExternalDiff: onExternalDiff,
              onCreatePatch: onCreatePatch,
              onApplyPatch: onApplyPatch,
              onRemove: onRemove,
              onStopTracking: onStopTracking,
              onReset: onReset,
              onHunkAction: onHunkAction,
              onCommitFileSelected: onCommitFileSelected,
              onCommitFileContextAction: onCommitFileContextAction,
            ),
            _InspectorTab.details => _CommitDetailsPane(
              details: repository.selectedCommit,
            ),
          },
        ),
      ],
    );
  }
}

class _CompactPaneSwitcher extends StatelessWidget {
  const _CompactPaneSwitcher({
    required this.selected,
    required this.onSelected,
    required this.changeCount,
  });

  final _CompactPane selected;
  final ValueChanged<_CompactPane> onSelected;
  final int changeCount;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return _DenseTabBar<_CompactPane>(
      selected: selected,
      tabs: {
        _CompactPane.refs: const ('引用', GitDesktopIcons.branch),
        _CompactPane.history: const ('历史', GitDesktopIcons.history),
        _CompactPane.changes: (
          changeCount > 0 ? '改动 $changeCount' : '改动',
          GitDesktopIcons.diff,
        ),
        _CompactPane.details: const ('详情', GitDesktopIcons.info),
      },
      onSelected: onSelected,
    );
  }
}

class _DenseTabBar<T> extends StatelessWidget {
  const _DenseTabBar({
    required this.selected,
    required this.tabs,
    required this.onSelected,
  });

  final T selected;
  final Map<T, (String, IconData)> tabs;
  final ValueChanged<T> onSelected;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      child: Container(
        height: _scaledDenseHeight(context, 37),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          children: [
            for (final MapEntry<T, (String, IconData)> tab in tabs.entries)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: selected == tab.key,
                  label: tab.value.$1,
                  child: InkWell(
                    onTap: () => onSelected(tab.key),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            width: 2,
                            color: selected == tab.key
                                ? colors.primary
                                : Colors.transparent,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(tab.value.$2, size: 15),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              tab.value.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 中文：历史标题栏中的范围下拉，可选择所有分支、当前分支或任一本地分支。
/// English: Scope menu in the history header, offering all branches, the
/// current branch and every local branch.
class _HistoryScopeMenu extends StatelessWidget {
  const _HistoryScopeMenu({
    required this.scope,
    required this.branchNames,
    required this.enabled,
    required this.onChanged,
  });

  final RepositoryHistoryScope scope;
  final List<String> branchNames;
  final bool enabled;
  final ValueChanged<RepositoryHistoryScope> onChanged;

  /// 中文：返回范围的显示名称。
  /// English: Returns the display name of a scope.
  static String _label(RepositoryHistoryScope scope) => switch (scope) {
    RepositoryHistoryScope.allBranches => '所有分支',
    RepositoryHistoryScope(:final branchName?) => branchName,
    _ => '当前分支',
  };

  /// 中文：构建紧凑下拉按钮；有 Git 操作运行时禁用。
  /// English: Builds the compact menu button, disabled while Git is busy.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = enabled
        ? theme.colorScheme.onSurfaceVariant
        : theme.disabledColor;
    return PopupMenuButton<RepositoryHistoryScope>(
      key: const ValueKey<String>('history-scope-menu'),
      tooltip: '历史显示范围',
      enabled: enabled,
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(
        minWidth: GitDesktopSize.menuMinWidth,
        maxWidth: GitDesktopSize.menuMaxWidth,
      ),
      initialValue: scope,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final value in [
          RepositoryHistoryScope.allBranches,
          RepositoryHistoryScope.currentBranch,
          for (final name in branchNames) RepositoryHistoryScope.branch(name),
        ])
          PopupMenuItem<RepositoryHistoryScope>(
            value: value,
            height: GitDesktopSize.menuItem,
            child: Semantics(
              selected: value == scope,
              child: Row(
                children: [
                  SizedBox(
                    width: GitDesktopSize.iconMd,
                    child: value == scope
                        ? const Icon(
                            GitDesktopIcons.check,
                            size: GitDesktopSize.iconMd,
                          )
                        : null,
                  ),
                  const SizedBox(width: GitDesktopSpace.s8),
                  Flexible(
                    child: Text(
                      _label(value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: GitDesktopSpace.s6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _label(scope),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
            ),
            const SizedBox(width: GitDesktopSpace.s4),
            Icon(
              GitDesktopIcons.chevronUpDown,
              size: GitDesktopSize.iconSm,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}

class _PaneHeader extends StatelessWidget {
  const _PaneHeader({
    required this.title,
    required this.icon,
    this.trailing,
    this.accessory,
    this.isBusy = false,
  });

  final String title;
  final IconData icon;
  final String? trailing;

  /// 中文：紧跟标题的可选控件。
  /// English: Optional control placed right after the title.
  final Widget? accessory;
  final bool isBusy;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      height: _scaledDenseHeight(context, GitDesktopSize.rowList),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: colors.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: accessory == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(left: GitDesktopSpace.s6),
                      child: accessory,
                    ),
            ),
          ),
          if (isBusy) ...[
            SizedBox(
              key: const ValueKey<String>('working-tree-status-progress'),
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '正在更新',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ] else if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

final class _SectionMenuItem {
  const _SectionMenuItem({
    required this.action,
    required this.label,
    required this.icon,
    required this.enabled,
  });

  final RepositoryAction action;
  final String label;
  final IconData icon;
  final bool enabled;
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.icon,
    required this.count,
    this.menuItems = const [],
    this.onAction,
  });

  final String title;
  final IconData icon;
  final int count;
  final List<_SectionMenuItem> menuItems;
  final RepositoryActionCallback? onAction;

  /// 中文：在指定位置显示分组菜单，并把所选操作交给应用层。
  /// English: Shows the section menu at a position and forwards the selection
  /// to the application layer.
  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selection = await showMenu<RepositoryAction>(
      context: context,
      popUpAnimationStyle: AnimationStyle.noAnimation,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final item in menuItems)
          PopupMenuItem<RepositoryAction>(
            value: item.action,
            enabled: item.enabled,
            child: Row(
              children: [
                Icon(item.icon, size: 18),
                const SizedBox(width: 10),
                Text(item.label),
              ],
            ),
          ),
      ],
    );
    if (selection != null) onAction?.call(selection);
  }

  /// 中文：构建分组标题；有菜单项时支持右键、长按和键盘打开菜单。
  /// English: Builds the section title; when it has menu items, a right click,
  /// long press or keyboard shortcut opens the menu.
  @override
  Widget build(BuildContext context) {
    final header = _buildHeader(context);
    if (menuItems.isEmpty || onAction == null) return header;
    void openAtCenter() =>
        unawaited(_showContextMenu(context, _globalCenter(context)));
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.f10, shift: true):
            openAtCenter,
        const SingleActivator(LogicalKeyboardKey.contextMenu): openAtCenter,
      },
      child: InkWell(
        mouseCursor: SystemMouseCursors.basic,
        hoverColor: Colors.transparent,
        onLongPress: openAtCenter,
        onSecondaryTapDown: (details) =>
            unawaited(_showContextMenu(context, details.globalPosition)),
        child: header,
      ),
    );
  }

  /// 中文：构建分组图标、名称和数量。
  /// English: Builds the section icon, name and item count.
  Widget _buildHeader(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 4),
      child: Row(
        children: [
          Icon(
            icon,
            size: GitDesktopSize.iconSm,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: GitDesktopSpace.s6),
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                letterSpacing: .55,
              ),
            ),
          ),
          Text(
            '$count',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaneEmptyState extends StatelessWidget {
  const _PaneEmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: colors.onSurfaceVariant),
            const SizedBox(height: 9),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RepositoryStatusBar extends StatelessWidget {
  const _RepositoryStatusBar({required this.data, this.onAction});

  final RepositoryFooterViewData data;
  final RepositoryActionCallback? onAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool isRunning = data.operationLabel != null;

    return Semantics(
      liveRegion: isRunning || data.hasWarnings,
      label: data.operationLabel ?? data.message,
      child: Container(
        height: _scaledDenseHeight(context, 28),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          children: [
            if (isRunning) ...[
              SizedBox.square(
                dimension: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 1.7,
                  value: data.operationProgress,
                ),
              ),
              const SizedBox(width: 7),
            ] else
              Icon(
                data.hasWarnings
                    ? GitDesktopIcons.warning
                    : GitDesktopIcons.success,
                size: 14,
                color: data.hasWarnings
                    ? colors.error
                    : colors.onSurfaceVariant,
              ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                data.operationLabel ?? data.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
            ),
            if (data.operations.isNotEmpty)
              IconButton(
                onPressed: onAction == null
                    ? null
                    : () => onAction!(RepositoryAction.showOperationLog),
                icon: const Icon(GitDesktopIcons.log, size: 17),
                tooltip: '查看操作日志',
                visualDensity: VisualDensity.compact,
              ),
            if (data.gitVersion != null)
              Text(
                data.gitVersion!,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HistorySplitBar extends StatelessWidget {
  const _HistorySplitBar({
    required this.query,
    required this.onSearchChanged,
    required this.semanticsLabel,
    required this.onDelta,
  });

  final String query;
  final ValueChanged<String>? onSearchChanged;
  final String semanticsLabel;
  final ValueChanged<double> onDelta;

  /// 中文：构建位于历史与检查器之间、右侧承载搜索框的可拖拽工具条。
  /// English: Builds the draggable history/inspector bar with search aligned
  /// to its trailing edge.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeRow,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: (DragUpdateDetails details) =>
              onDelta(details.delta.dy),
          child: Semantics(
            label: semanticsLabel,
            slider: true,
            child: Container(
              key: const ValueKey<String>('history-split-bar'),
              height: _scaledDenseHeight(context, GitDesktopSize.rowList),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colors.outlineVariant),
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    GitDesktopIcons.dragPane,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const Spacer(),
                  SizedBox(
                    key: const ValueKey<String>('history-search-slot'),
                    width: 190,
                    height: _scaledDenseHeight(context, 28),
                    child: _HistorySearchField(
                      query: query,
                      onChanged: onSearchChanged,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ResizeDivider extends StatefulWidget {
  const _ResizeDivider({
    required this.axis,
    required this.semanticsLabel,
    required this.onDelta,
    this.showIndicator = true,
  });

  final Axis axis;
  final String semanticsLabel;
  final ValueChanged<double> onDelta;
  final bool showIndicator;

  /// 中文：创建负责分隔条键盘焦点生命周期的状态对象。
  /// English: Creates the state that owns the divider keyboard focus.
  @override
  State<_ResizeDivider> createState() => _ResizeDividerState();
}

class _ResizeDividerState extends State<_ResizeDivider> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'Resizable divider');
  bool _isFocused = false;

  /// 中文：释放分隔条拥有的键盘焦点节点。
  /// English: Disposes the keyboard focus node owned by this divider.
  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color dividerColor = _isFocused
        ? colors.primary
        : colors.outlineVariant;
    final bool vertical = widget.axis == Axis.vertical;

    void increase() => widget.onDelta(12);
    void decrease() => widget.onDelta(-12);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        SingleActivator(
          vertical
              ? LogicalKeyboardKey.arrowRight
              : LogicalKeyboardKey.arrowDown,
        ): increase,
        SingleActivator(
          vertical ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowUp,
        ): decrease,
      },
      child: Listener(
        onPointerDown: (_) => _focusNode.requestFocus(),
        child: Focus(
          focusNode: _focusNode,
          onFocusChange: (isFocused) {
            if (_isFocused != isFocused) {
              setState(() => _isFocused = isFocused);
            }
          },
          child: Semantics(
            label: widget.semanticsLabel,
            value: '当前尺寸',
            increasedValue: '增大',
            decreasedValue: '减小',
            slider: true,
            onIncrease: increase,
            onDecrease: decrease,
            child: MouseRegion(
              cursor: vertical
                  ? SystemMouseCursors.resizeColumn
                  : SystemMouseCursors.resizeRow,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: vertical
                    ? (DragUpdateDetails details) =>
                          widget.onDelta(details.delta.dx)
                    : null,
                onVerticalDragUpdate: vertical
                    ? null
                    : (DragUpdateDetails details) =>
                          widget.onDelta(details.delta.dy),
                child: Container(
                  width: vertical ? 5 : double.infinity,
                  height: vertical ? double.infinity : 5,
                  alignment: Alignment.center,
                  child: widget.showIndicator || _isFocused
                      ? Container(
                          width: vertical
                              ? (_isFocused ? 2 : 1)
                              : double.infinity,
                          height: vertical
                              ? double.infinity
                              : (_isFocused ? 2 : 1),
                          color: dividerColor,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoRepositoryView extends StatelessWidget {
  const _NoRepositoryView({required this.data, required this.onAction});

  final RepositoryOverviewViewData data;
  final RepositoryActionCallback? onAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return _StandaloneStateView(
      icon: GitDesktopIcons.repository,
      title: data.title ?? '开始使用 Git 仓库',
      message: data.message ?? '打开现有仓库、克隆远端项目，或创建一个新仓库。',
      actions: [
        _StateAction(
          label: '打开仓库',
          icon: GitDesktopIcons.folderOpen,
          action: RepositoryAction.openRepository,
          primary: true,
        ),
        _StateAction(
          label: '克隆仓库',
          icon: GitDesktopIcons.folderClone,
          action: RepositoryAction.cloneRepository,
        ),
        _StateAction(
          label: '初始化仓库',
          icon: GitDesktopIcons.folderAdd,
          action: RepositoryAction.initializeRepository,
        ),
      ],
      onAction: onAction,
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({required this.data, required this.onAction});

  final RepositoryOverviewViewData data;
  final RepositoryActionCallback? onAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return _RepositoryLoadingSkeleton(
      title: data.title ?? '正在读取仓库',
      message: data.message ?? '正在识别仓库并加载状态与提交历史…',
      canCancel: data.canCancelOperation,
      onCancel: onAction == null
          ? null
          : () => onAction!(RepositoryAction.cancelClone),
    );
  }
}

class _RepositoryLoadingSkeleton extends StatelessWidget {
  const _RepositoryLoadingSkeleton({
    required this.title,
    required this.message,
    required this.canCancel,
    required this.onCancel,
  });

  final String title;
  final String message;
  final bool canCancel;
  final VoidCallback? onCancel;

  /// 中文：构建预告仓库工作台真实分栏的首次加载骨架屏。
  /// English: Builds the initial-loading skeleton that previews the workspace panes.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return ColoredBox(
      key: const ValueKey<String>('repository-loading-skeleton'),
      color: colors.surface,
      child: SafeArea(
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Column(
            children: [
              _LoadingSkeletonToolbar(
                title: title,
                message: message,
                canCancel: canCancel,
                onCancel: onCancel,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    if (constraints.maxWidth >= 1180) {
                      return const Row(
                        children: [
                          SizedBox(
                            width: GitDesktopSize.sidebarWidth,
                            child: _LoadingSkeletonNavigationPane(),
                          ),
                          VerticalDivider(width: 1),
                          Expanded(child: _LoadingSkeletonHistoryPane()),
                          VerticalDivider(width: 1),
                          SizedBox(
                            width: 330,
                            child: _LoadingSkeletonDetailsPane(),
                          ),
                        ],
                      );
                    }
                    if (constraints.maxWidth >= 760) {
                      return const Row(
                        children: [
                          SizedBox(
                            width: GitDesktopSize.sidebarWidth,
                            child: _LoadingSkeletonNavigationPane(),
                          ),
                          VerticalDivider(width: 1),
                          Expanded(child: _LoadingSkeletonHistoryPane()),
                        ],
                      );
                    }
                    return const _LoadingSkeletonHistoryPane(compact: true);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingSkeletonToolbar extends StatelessWidget {
  const _LoadingSkeletonToolbar({
    required this.title,
    required this.message,
    required this.canCancel,
    required this.onCancel,
  });

  final String title;
  final String message;
  final bool canCancel;
  final VoidCallback? onCancel;

  /// 中文：构建带有实时加载说明和可选取消入口的紧凑骨架工具栏。
  /// English: Builds the compact skeleton toolbar with live loading context and cancellation.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    return Container(
      height: _scaledDenseHeight(context, GitDesktopSize.toolbarButton),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: GitDesktopColors.of(context).bgToolbar,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          _SkeletonBlock(width: 34, height: 34, radius: 8),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (canCancel)
            OutlinedButton.icon(
              key: const ValueKey<String>('loading-skeleton-cancel'),
              onPressed: onCancel,
              icon: const Icon(GitDesktopIcons.close, size: 16),
              label: const Text('取消克隆'),
            )
          else ...[
            const _SkeletonBlock(width: 48, height: 28, radius: 6),
            const SizedBox(width: 7),
            const _SkeletonBlock(width: 48, height: 28, radius: 6),
            const SizedBox(width: 7),
            const _SkeletonBlock(width: 48, height: 28, radius: 6),
          ],
        ],
      ),
    );
  }
}

class _LoadingSkeletonNavigationPane extends StatelessWidget {
  const _LoadingSkeletonNavigationPane();

  /// 中文：构建左侧引用导航的骨架占位。
  /// English: Builds skeleton placeholders for the repository reference navigation.
  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const ValueKey<String>('loading-skeleton-navigation'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      physics: const NeverScrollableScrollPhysics(),
      children: const [
        _SkeletonLine(widthFactor: .42, height: 10),
        SizedBox(height: 13),
        _SkeletonNavigationRow(widthFactor: .62),
        _SkeletonNavigationRow(widthFactor: .48),
        SizedBox(height: 20),
        _SkeletonLine(widthFactor: .34, height: 10),
        SizedBox(height: 13),
        _SkeletonNavigationRow(widthFactor: .74),
        _SkeletonNavigationRow(widthFactor: .58),
        _SkeletonNavigationRow(widthFactor: .67),
        SizedBox(height: 20),
        _SkeletonLine(widthFactor: .30, height: 10),
        SizedBox(height: 13),
        _SkeletonNavigationRow(widthFactor: .53),
        _SkeletonNavigationRow(widthFactor: .69),
      ],
    );
  }
}

class _LoadingSkeletonHistoryPane extends StatelessWidget {
  const _LoadingSkeletonHistoryPane({this.compact = false});

  final bool compact;

  /// 中文：构建提交 Graph、历史列和文件状态的响应式骨架。
  /// English: Builds a responsive skeleton for the graph, history, and file-status content.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey<String>('loading-skeleton-history'),
      children: [
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: const Row(
            children: [
              _SkeletonBlock(width: 72, height: 9),
              SizedBox(width: 18),
              Expanded(child: _SkeletonBlock(height: 9)),
              SizedBox(width: 22),
              _SkeletonBlock(width: 66, height: 9),
            ],
          ),
        ),
        Expanded(
          flex: compact ? 5 : 6,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            physics: const NeverScrollableScrollPhysics(),
            itemCount: compact ? 9 : 11,
            separatorBuilder: (_, _) => const SizedBox(height: 2),
            itemBuilder: (BuildContext context, int index) =>
                _SkeletonHistoryRow(index: index, compact: compact),
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(
          flex: compact ? 4 : 3,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    _SkeletonBlock(width: 88, height: 10),
                    Spacer(),
                    _SkeletonBlock(width: 52, height: 20, radius: 5),
                  ],
                ),
                const SizedBox(height: 13),
                const _SkeletonLine(widthFactor: .76),
                const SizedBox(height: 9),
                const _SkeletonLine(widthFactor: .58),
                const SizedBox(height: 9),
                const _SkeletonLine(widthFactor: .69),
                const Spacer(),
                Row(
                  children: const [
                    Expanded(child: _SkeletonBlock(height: 30, radius: 6)),
                    SizedBox(width: 8),
                    _SkeletonBlock(width: 82, height: 30, radius: 6),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _LoadingSkeletonDetailsPane extends StatelessWidget {
  const _LoadingSkeletonDetailsPane();

  /// 中文：构建右侧提交详情与 Diff 的骨架占位。
  /// English: Builds skeleton placeholders for commit details and diff content.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return ListView(
      key: const ValueKey<String>('loading-skeleton-details'),
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      children: [
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          child: const _SkeletonBlock(width: 82, height: 9),
        ),
        const Padding(
          padding: EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SkeletonLine(widthFactor: .72, height: 12),
              SizedBox(height: 10),
              _SkeletonLine(widthFactor: .46),
              SizedBox(height: 18),
              Row(
                children: [
                  _SkeletonBlock(width: 28, height: 28, radius: 14),
                  SizedBox(width: 9),
                  Expanded(child: _SkeletonLine(widthFactor: .55)),
                ],
              ),
              SizedBox(height: 22),
              _SkeletonLine(widthFactor: .91),
              SizedBox(height: 9),
              _SkeletonLine(widthFactor: .78),
              SizedBox(height: 9),
              _SkeletonLine(widthFactor: .84),
              SizedBox(height: 24),
              _SkeletonBlock(height: 1),
              SizedBox(height: 18),
              _SkeletonLine(widthFactor: .38, height: 10),
              SizedBox(height: 14),
              _SkeletonLine(widthFactor: .93),
              SizedBox(height: 8),
              _SkeletonLine(widthFactor: .87),
              SizedBox(height: 8),
              _SkeletonLine(widthFactor: .71),
            ],
          ),
        ),
      ],
    );
  }
}

class _SkeletonNavigationRow extends StatelessWidget {
  const _SkeletonNavigationRow({required this.widthFactor});

  final double widthFactor;

  /// 中文：构建一行引用导航占位。
  /// English: Builds one reference-navigation placeholder row.
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const _SkeletonBlock(width: 13, height: 13, radius: 3),
          const SizedBox(width: 9),
          Expanded(child: _SkeletonLine(widthFactor: widthFactor)),
        ],
      ),
    );
  }
}

class _SkeletonHistoryRow extends StatelessWidget {
  const _SkeletonHistoryRow({required this.index, required this.compact});

  final int index;
  final bool compact;

  /// 中文：构建一行带 Graph 节点的提交历史占位。
  /// English: Builds one commit-history placeholder row with a graph node.
  @override
  Widget build(BuildContext context) {
    final double descriptionWidth = <double>[.62, .78, .49, .70][index % 4];
    return SizedBox(
      height: 24,
      child: Row(
        children: [
          SizedBox(
            width: compact ? 42 : 58,
            child: Center(
              child: _SkeletonBlock(
                width: index.isEven ? 8 : 6,
                height: index.isEven ? 8 : 6,
                radius: 4,
                strong: index == 0,
              ),
            ),
          ),
          Expanded(child: _SkeletonLine(widthFactor: descriptionWidth)),
          if (!compact) ...[
            const SizedBox(width: 16),
            const _SkeletonBlock(width: 46, height: 8),
            const SizedBox(width: 16),
            const _SkeletonBlock(width: 54, height: 8),
            const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }
}

class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({required this.widthFactor, this.height = 8});

  final double widthFactor;
  final double height;

  /// 中文：按父容器比例构建文本行占位。
  /// English: Builds a text-line placeholder sized as a fraction of its parent.
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: _SkeletonBlock(height: height),
      ),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({
    this.width,
    required this.height,
    this.radius = 4,
    this.strong = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool strong;

  /// 中文：使用当前主题构建低对比度骨架块。
  /// English: Builds a low-contrast skeleton block from the active theme.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: colors.onSurfaceVariant.withValues(alpha: strong ? .18 : .10),
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.data, required this.onAction});

  final RepositoryOverviewViewData data;
  final RepositoryActionCallback? onAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final String technicalDetails = data.technicalDetails?.trim() ?? '';
    return _StandaloneStateView(
      icon: GitDesktopIcons.error,
      title: data.title ?? '无法打开仓库',
      message: data.message ?? '读取仓库时发生错误。',
      details: technicalDetails.isEmpty ? null : technicalDetails,
      actions: const [
        _StateAction(
          label: '重试',
          icon: GitDesktopIcons.refresh,
          action: RepositoryAction.retry,
          primary: true,
        ),
        _StateAction(
          label: '选择其他仓库',
          icon: GitDesktopIcons.folderOpen,
          action: RepositoryAction.openRepository,
        ),
      ],
      onAction: onAction,
    );
  }
}

class _StateAction {
  const _StateAction({
    required this.label,
    required this.icon,
    required this.action,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final RepositoryAction action;
  final bool primary;
}

class _StandaloneStateView extends StatelessWidget {
  const _StandaloneStateView({
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
    this.details,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? details;
  final List<_StateAction> actions;
  final RepositoryActionCallback? onAction;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return ColoredBox(
      color: colors.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                elevation: 0,
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(GitDesktopRadius.lg),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(
                            GitDesktopRadius.lg,
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: 28,
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                      if (details != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(maxHeight: 120),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(
                              GitDesktopRadius.sm,
                            ),
                          ),
                          child: SelectionArea(
                            child: SingleChildScrollView(
                              child: Text(
                                details!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 9,
                          runSpacing: 9,
                          children: [
                            for (final _StateAction action in actions)
                              action.primary
                                  ? FilledButton.icon(
                                      onPressed: onAction == null
                                          ? null
                                          : () => onAction!(action.action),
                                      icon: Icon(action.icon, size: 18),
                                      label: Text(action.label),
                                    )
                                  : OutlinedButton.icon(
                                      onPressed: onAction == null
                                          ? null
                                          : () => onAction!(action.action),
                                      icon: Icon(action.icon, size: 18),
                                      label: Text(action.label),
                                    ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StaleDataLoadingOverlay extends StatelessWidget {
  const _StaleDataLoadingOverlay();

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    return const Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: LinearProgressIndicator(minHeight: 2),
    );
  }
}

class _StaleDataErrorBanner extends StatelessWidget {
  const _StaleDataErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  /// 中文：构建当前组件的界面。
  /// English: Builds the current component UI.
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.errorContainer,
      elevation: 1,
      child: Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            children: [
              Icon(
                GitDesktopIcons.error,
                size: 17,
                color: colors.onErrorContainer,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onErrorContainer,
                  ),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('重试')),
            ],
          ),
        ),
      ),
    );
  }
}
