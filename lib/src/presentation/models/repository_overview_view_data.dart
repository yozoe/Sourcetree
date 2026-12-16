import '../design_sizes.dart';

/// Pure Dart view data consumed by the repository overview presentation.
///
/// These types deliberately have no Flutter dependency so the application
/// layer can map Git snapshots into immutable UI input without importing
/// widgets.
enum RepositoryOverviewState { noRepository, loading, ready, error }

/// 中文：提交图循环使用的车道颜色数量，与设计规范的车道色板一致。
/// English: Number of cycled lane colors, matching the design-system palette.
const int commitGraphLaneColorCount = 8;

enum RepositoryAction {
  openRepository,
  cloneRepository,
  cancelClone,
  cancelFetch,
  cancelPull,
  cancelStash,
  continueRebase,
  abortRebase,
  continueSequencer,
  abortSequencer,
  cancelPush,
  initializeRepository,
  fetch,
  pull,
  push,
  showOperationLog,
  createBranch,
  createTag,
  mergeBranch,
  stash,
  commit,
  refresh,
  retry,
}

enum RepositoryRefKind {
  workspace,
  localBranch,
  remote,
  remoteBranch,
  tag,
  stash,
}

/// Actions available from the context menu of one repository reference.
enum RepositoryRefContextAction {
  fetchOrigin,
  pullCurrentBranch,
  pushCurrentBranch,
  pushBranch,
  removeRemote,
  copyRemoteUrl,
  refresh,
  checkout,
  mergeIntoCurrent,
  createBranchFromReference,
  renameLocalBranch,
  deleteLocalBranch,
  createStash,
  manageStashes,
}

/// Actions exposed from the context menu of one historical commit.
enum RepositoryCommitContextAction {
  checkout,
  merge,
  createBranch,
  tag,
  copyCommitHash,
  pushRevision,
  rebase,
  interactiveRebase,
  reset,
  revert,
  createPatch,
  cherryPick,
}

/// Actions shown in the context menu of a historical commit file.
///
/// 中文：历史提交文件右键菜单中展示的动作。已交付动作由应用层执行只读 Git
/// 查询、受控写入或原生文件操作；尚未交付的动作必须在可见标签中直接标注
/// “（待实现）”。
enum RepositoryCommitFileContextAction {
  viewSelectedFileLog,
  reviewSelectedItem,
  resetToCommit,
  openCurrentVersion,
  openSelectedVersion,
  revealInFinder,
  copyPath,
  quickLook,
  externalDiff,
}

enum RepositoryChangeKind {
  modified,
  added,
  deleted,
  renamed,
  copied,
  untracked,
  conflicted,
}

/// Actions available from the context menu of a conflicted working-tree file.
enum RepositoryConflictAction {
  launchInternalDiffTool,
  useOurs,
  useTheirs,
  restartMerge,
  markResolved,
  markUnresolved,
}

enum DiffLineKind { fileHeader, hunkHeader, context, addition, deletion, note }

final class RepositoryOverviewViewData {
  const RepositoryOverviewViewData._({
    required this.state,
    this.repository,
    this.title,
    this.message,
    this.technicalDetails,
    this.canCancelOperation = false,
  });

  const RepositoryOverviewViewData.noRepository({
    String? title,
    String? message,
  }) : this._(
         state: RepositoryOverviewState.noRepository,
         title: title,
         message: message,
       );

  const RepositoryOverviewViewData.loading({
    String? title,
    String? message,
    RepositoryViewData? staleRepository,
    bool canCancelOperation = false,
  }) : this._(
         state: RepositoryOverviewState.loading,
         repository: staleRepository,
         title: title,
         message: message,
         canCancelOperation: canCancelOperation,
       );

  const RepositoryOverviewViewData.ready(RepositoryViewData repository)
    : this._(state: RepositoryOverviewState.ready, repository: repository);

  const RepositoryOverviewViewData.error({
    String? title,
    required String message,
    String? technicalDetails,
    RepositoryViewData? staleRepository,
  }) : this._(
         state: RepositoryOverviewState.error,
         repository: staleRepository,
         title: title,
         message: message,
         technicalDetails: technicalDetails,
       );

  final RepositoryOverviewState state;
  final RepositoryViewData? repository;
  final String? title;
  final String? message;
  final String? technicalDetails;
  final bool canCancelOperation;
}

/// 中文：历史列表显示的范围：所有分支、当前分支或指定的本地分支。
/// English: Range shown in the history list: every branch, the current branch
/// or one chosen local branch.
final class RepositoryHistoryScope {
  const RepositoryHistoryScope._(this._includesAllBranches, this.branchName);

  /// 中文：只显示名为 [name] 的本地分支可追溯到的提交。
  /// English: Only commits reachable from the local branch called [name].
  const RepositoryHistoryScope.branch(String name) : this._(false, name);

  /// 中文：所有分支。
  /// English: Every branch.
  static const allBranches = RepositoryHistoryScope._(true, null);

  /// 中文：随检出变化的当前 HEAD。
  /// English: The current HEAD, following checkouts.
  static const currentBranch = RepositoryHistoryScope._(false, null);

  final bool _includesAllBranches;

  /// 中文：指定的本地分支名；所有分支和当前分支时为 null。
  /// English: The chosen local branch, or null for all and current branch.
  final String? branchName;

  @override
  bool operator ==(Object other) =>
      other is RepositoryHistoryScope &&
      other._includesAllBranches == _includesAllBranches &&
      other.branchName == branchName;

  @override
  int get hashCode => Object.hash(_includesAllBranches, branchName);
}

final class RepositoryViewData {
  const RepositoryViewData({
    required this.name,
    required this.path,
    required this.currentBranch,
    this.primaryLocalBranch,
    this.headOid,
    this.ahead = 0,
    this.behind = 0,
    this.isDetachedHead = false,
    this.isRefreshing = false,
    this.isWorkingTreeBusy = false,
    this.isFetching = false,
    this.isPulling = false,
    this.isPushing = false,
    this.isStashing = false,
    this.isMergeInProgress = false,
    this.isRebaseInProgress = false,
    this.isCherryPickInProgress = false,
    this.isRevertInProgress = false,
    this.isWorkingTreeClean = true,
    this.isUncommittedChangesSelected = false,
    this.refs = const [],
    this.commits = const [],
    this.historyScope = RepositoryHistoryScope.allBranches,
    this.canChangeHistoryScope = true,
    this.hasMoreHistory = false,
    this.isHistoryLoading = false,
    this.historyLoadError,
    this.focusedRefCommitId,
    this.changes = const [],
    this.selectedCommit,
    this.commitChanges = const [],
    this.selectedCommitFile,
    this.commitDiff = const DiffViewData.empty(),
    this.isCommitLoading = false,
    this.selectedChange,
    this.diff = const DiffViewData.empty(),
    this.footer = const RepositoryFooterViewData(),
    this.disabledActions = const {},
    this.searchQuery = '',
  });

  final String name;
  final String path;
  final String currentBranch;
  final String? primaryLocalBranch;
  final String? headOid;
  final int ahead;
  final int behind;
  final bool isDetachedHead;
  final bool isRefreshing;

  /// Whether a staging or working-tree write is awaiting Git status refresh.
  /// 中文：暂存或工作区写入是否正在等待 Git 状态刷新。
  final bool isWorkingTreeBusy;
  final bool isFetching;
  final bool isPulling;
  final bool isPushing;
  final bool isStashing;
  final bool isMergeInProgress;
  final bool isRebaseInProgress;
  final bool isCherryPickInProgress;
  final bool isRevertInProgress;
  final bool isWorkingTreeClean;

  /// Whether the synthetic uncommitted row is selected in the history graph.
  /// 中文：历史图顶部的“Uncommitted changes”虚拟行是否处于选中状态。
  final bool isUncommittedChangesSelected;
  final List<RepositoryRefViewData> refs;
  final List<CommitViewData> commits;
  final RepositoryHistoryScope historyScope;

  /// 中文：是否可切换历史范围；有 Git 操作运行时为 false。
  /// English: Whether the history scope can change; false while a Git operation
  /// runs.
  final bool canChangeHistoryScope;
  final bool hasMoreHistory;
  final bool isHistoryLoading;
  final String? historyLoadError;
  final String? focusedRefCommitId;
  final List<RepositoryChangeViewData> changes;
  final CommitDetailsViewData? selectedCommit;
  final List<CommitFileViewData> commitChanges;
  final CommitFileViewData? selectedCommitFile;
  final DiffViewData commitDiff;
  final bool isCommitLoading;
  final RepositoryChangeViewData? selectedChange;
  final DiffViewData diff;
  final RepositoryFooterViewData footer;
  final Set<RepositoryAction> disabledActions;
  final String searchQuery;

  int get stagedChangeCount => changes
      .where((RepositoryChangeViewData change) => change.isStaged)
      .length;

  int get unstagedChangeCount => changes.length - stagedChangeCount;

  /// Whether a live repository task currently owns the workspace mutation
  /// boundary.
  ///
  /// 中文：当前是否有仍在运行的仓库任务占用工作区写入边界。
  bool get hasRunningRepositoryTask =>
      isRefreshing ||
      isWorkingTreeBusy ||
      isFetching ||
      isPulling ||
      isPushing ||
      isStashing ||
      footer.operationLabel != null;

  /// Whether a repository task or recoverable Git operation currently owns
  /// the workspace mutation boundary.
  ///
  /// 中文：当前是否有仓库任务或可恢复 Git 操作占用工作区写入边界。
  bool get blocksRepositoryMutations =>
      hasRunningRepositoryTask ||
      isMergeInProgress ||
      isRebaseInProgress ||
      isCherryPickInProgress ||
      isRevertInProgress;
}

final class RepositoryRefViewData {
  const RepositoryRefViewData({
    required this.id,
    required this.label,
    required this.kind,
    this.secondaryLabel,
    this.isCurrent = false,
    this.isSelected = false,
    this.ahead = 0,
    this.behind = 0,
    this.childCount,
    this.stashReference,
    this.isSymbolicRemote = false,
  });

  final String id;
  final String label;
  final RepositoryRefKind kind;
  final String? secondaryLabel;
  final bool isCurrent;
  final bool isSelected;
  final int ahead;
  final int behind;
  final int? childCount;

  /// Git's immutable-as-displayed stash selector for a listed stash item.
  /// 中文：左侧已贮藏列表项对应的 Git 贮藏引用；根入口没有该值。
  final String? stashReference;

  /// Whether this is a symbolic remote-tracking ref such as `origin/HEAD`.
  /// 中文：是否为 `origin/HEAD` 这类远端符号引用。
  final bool isSymbolicRemote;
}

/// A small topology input used to calculate graph lanes for a history view.
final class CommitGraphNode {
  const CommitGraphNode({required this.oid, this.parents = const []});

  final String oid;
  final List<String> parents;
}

/// 中文：不属于任何分支颜色的连线，用于工作区和折叠栏。
/// English: Color index for connections outside the branch palette, used by the
/// workspace rail and the folded column.
const int commitGraphNeutralColorIndex = -1;

/// 中文：按 Git 给出的父子顺序排布提交图车道。新路径使用本行刚空出的车道或
/// 加在最右侧，已有路径保持竖直；
/// 合并来源已有路径时直接接入，路径结束后右侧车道在下一行向左补位。
/// [hasWorkspaceNode] 为真时，最左车道从工作区节点连到已加载的 HEAD。
///
/// English: Lays out graph lanes in Git's child-before-parent order. New paths
/// reuse a lane freed on the same row or open on the far right, so existing paths stay vertical, merge parents join a
/// path that already leads to them, and lanes close up on the row after a path
/// ends. With [hasWorkspaceNode], the leftmost lane connects the workspace node
/// to a loaded HEAD.
List<CommitGraphViewData> buildCommitGraph(
  List<CommitGraphNode> nodes, {
  required String? headId,
  bool isDetachedHead = false,
  bool hasWorkspaceNode = false,
}) {
  final hasLoadedHead =
      headId != null && nodes.any((node) => node.oid == headId);
  final connectsWorkspace = hasWorkspaceNode && hasLoadedHead;
  // An attached HEAD owns the first color; side branches never reuse it.
  final headColorIndex = hasLoadedHead && !isDetachedHead ? 0 : null;
  final firstSideColor = headColorIndex == null ? 0 : 1;
  const colorCount = commitGraphLaneColorCount;
  var nextColor = firstSideColor;

  // A null entry is a lane freed on the previous row.
  var lanes = <_CommitGraphPath?>[
    if (connectsWorkspace)
      (target: headId, colorIndex: commitGraphNeutralColorIndex),
  ];

  int takeColor(List<_CommitGraphPath?> active) {
    final used = {for (final path in active) ?path?.colorIndex};
    var color = nextColor;
    for (var attempt = firstSideColor; attempt < colorCount; attempt++) {
      if (!used.contains(color)) break;
      color = color + 1 < colorCount ? color + 1 : firstSideColor;
    }
    nextColor = color + 1 < colorCount ? color + 1 : firstSideColor;
    return color;
  }

  final result = <CommitGraphViewData>[];
  for (final node in nodes) {
    final next = <_CommitGraphPath?>[];
    final rails = <CommitGraphRail>[];
    final incoming = <CommitGraphEdge>[];
    int? nodeLane;
    for (var lane = 0; lane < lanes.length; lane++) {
      final path = lanes[lane];
      if (path == null) continue;
      if (path.target == node.oid) {
        incoming.add((lane: lane, colorIndex: path.colorIndex));
        if (nodeLane != null) {
          // Keep the slot for a new path here, or close it on the next row.
          next.add(null);
          continue;
        }
        nodeLane = next.length;
      } else {
        rails.add((
          fromLane: lane,
          toLane: next.length,
          colorIndex: path.colorIndex,
        ));
      }
      next.add(path);
    }
    if (nodeLane == null) {
      nodeLane = next.length;
      next.add(null);
    }

    final incomingColors = incoming
        .map((edge) => edge.colorIndex)
        .where((color) => color != commitGraphNeutralColorIndex);
    final colorIndex =
        headColorIndex != null &&
            (node.oid == headId || incomingColors.contains(headColorIndex))
        ? headColorIndex
        : incomingColors.firstOrNull ?? takeColor(next);

    final parents = <CommitGraphEdge>[];
    final parentIds = node.parents.toSet().toList(growable: false);
    next[nodeLane] = parentIds.isEmpty
        ? null
        : (target: parentIds.first, colorIndex: colorIndex);
    if (parentIds.isNotEmpty) {
      parents.add((lane: nodeLane, colorIndex: colorIndex));
    }
    for (final parentId in parentIds.skip(1)) {
      var lane = next.indexWhere(
        (path) =>
            path != null &&
            path.target == parentId &&
            path.colorIndex != commitGraphNeutralColorIndex,
      );
      if (lane < 0) {
        final path = (
          target: parentId,
          colorIndex: parentId == headId && headColorIndex != null
              ? headColorIndex
              : takeColor(next),
        );
        lane = next.indexOf(null);
        if (lane < 0) {
          lane = next.length;
          next.add(path);
        } else {
          next[lane] = path;
        }
      }
      parents.add((lane: lane, colorIndex: next[lane]!.colorIndex));
    }

    result.add(
      CommitGraphViewData(
        lane: nodeLane,
        colorIndex: colorIndex,
        rails: rails,
        incoming: incoming,
        parents: parents,
        hasWorkspaceNode: connectsWorkspace,
      ),
    );
    lanes = next;
  }
  return result;
}

typedef _CommitGraphPath = ({String target, int colorIndex});

/// 中文：穿过一行的路径；[fromLane] 为行顶车道，[toLane] 为补位后的车道。
/// English: A path crossing one row, from its lane at the top to its lane after
/// closing up.
typedef CommitGraphRail = ({int fromLane, int toLane, int colorIndex});

/// 中文：提交节点与某条车道之间的连线。
/// English: A connection between a commit node and one lane.
typedef CommitGraphEdge = ({int lane, int colorIndex});

/// 中文：返回完整显示这些图行所需的车道数。
/// English: Returns how many lanes are needed to show these rows in full.
int commitGraphLaneCount(Iterable<CommitGraphViewData> rows) {
  var highest = 0;
  for (final row in rows) {
    for (final lane in [
      row.lane,
      for (final rail in row.rails) rail.fromLane,
      for (final edge in row.incoming) edge.lane,
      for (final edge in row.parents) edge.lane,
    ]) {
      if (lane > highest) highest = lane;
    }
  }
  return highest + 1;
}

/// 中文：去掉一行中从工作区连到 HEAD 的中性车道，其余路径保持原有拓扑并左移补位。
/// 用于不显示工作区行，或当前可见行中没有 HEAD 的场景；不需要重新计算整张图。
///
/// English: Removes the neutral workspace-to-HEAD lane from one row, shifting
/// the remaining paths left while keeping their topology. Used when the
/// workspace row is hidden or HEAD is not among the visible rows, without
/// recomputing the whole graph.
CommitGraphViewData removeCommitGraphWorkspaceLane(CommitGraphViewData graph) {
  if (!graph.hasWorkspaceNode) return graph;
  bool isWorkspace(int colorIndex) =>
      colorIndex == commitGraphNeutralColorIndex;
  // The workspace path always stays in lane 0. Above HEAD it fills lane 0 at
  // both edges of the row; on the HEAD row it only arrives from above.
  final shiftsTop =
      graph.rails.any(
        (rail) => isWorkspace(rail.colorIndex) && rail.fromLane == 0,
      ) ||
      graph.incoming.any(
        (edge) => isWorkspace(edge.colorIndex) && edge.lane == 0,
      );
  final shiftsBottom = graph.rails.any(
    (rail) => isWorkspace(rail.colorIndex) && rail.toLane == 0,
  );
  int top(int lane) => shiftsTop ? lane - 1 : lane;
  int bottom(int lane) => shiftsBottom ? lane - 1 : lane;
  return CommitGraphViewData(
    lane: bottom(graph.lane),
    colorIndex: graph.colorIndex,
    rails: [
      for (final rail in graph.rails)
        if (!isWorkspace(rail.colorIndex))
          (
            fromLane: top(rail.fromLane),
            toLane: bottom(rail.toLane),
            colorIndex: rail.colorIndex,
          ),
    ],
    incoming: [
      for (final edge in graph.incoming)
        if (!isWorkspace(edge.colorIndex))
          (lane: top(edge.lane), colorIndex: edge.colorIndex),
    ],
    parents: [
      for (final edge in graph.parents)
        (lane: bottom(edge.lane), colorIndex: edge.colorIndex),
    ],
  );
}

/// 中文：图栏只放得下 [visibleLanes] 条车道时，把最后一条及更右侧的路径收进折叠栏。
/// 折叠栏只标记“还有更多”，不把互不相关的路径画成同一条线；提交节点仍保持可见。
///
/// English: When the column fits only [visibleLanes] lanes, moves the last and
/// later paths into a folded column. It only marks that more paths exist and
/// never joins unrelated paths into one rail; commit nodes remain visible.
CommitGraphViewData foldCommitGraphRow(
  CommitGraphViewData graph, {
  required int visibleLanes,
}) {
  final foldedLane = visibleLanes - 1;
  final isFoldedNode = graph.lane >= foldedLane;

  List<CommitGraphEdge> foldEdges(List<CommitGraphEdge> edges) =>
      <CommitGraphEdge>{
        for (final edge in edges)
          if (edge.lane < foldedLane)
            edge
          else if (!isFoldedNode)
            (lane: foldedLane, colorIndex: commitGraphNeutralColorIndex),
      }.toList();

  return CommitGraphViewData(
    lane: isFoldedNode ? foldedLane : graph.lane,
    colorIndex: graph.colorIndex,
    rails: [
      for (final rail in graph.rails)
        if (rail.toLane < foldedLane)
          rail.fromLane < foldedLane
              ? rail
              : (
                  fromLane: foldedLane,
                  toLane: rail.toLane,
                  colorIndex: rail.colorIndex,
                ),
    ],
    incoming: foldEdges(graph.incoming),
    parents: foldEdges(graph.parents),
    hasWorkspaceNode: graph.hasWorkspaceNode,
    foldedLane: foldedLane,
    foldedPathCount: graph.rails
        .where((rail) => rail.toLane >= foldedLane)
        .length,
  );
}

/// A graph cell can be rendered without the presentation knowing Git topology.
///
/// 中文：一行提交图的完整绘制数据，界面无需了解 Git 拓扑。
final class CommitGraphViewData {
  const CommitGraphViewData({
    this.lane = 0,
    this.colorIndex = 0,
    this.rails = const [],
    this.incoming = const [],
    this.parents = const [],
    this.hasWorkspaceNode = false,
    this.foldedLane,
    this.foldedPathCount = 0,
  });

  /// 中文：提交节点所在车道。
  /// English: Lane of the commit node.
  final int lane;
  final int colorIndex;

  /// 中文：经过此行但不连接当前提交的路径。
  /// English: Paths crossing the row without touching this commit.
  final List<CommitGraphRail> rails;

  /// 中文：从上方到达当前提交的连线。
  /// English: Connections arriving at this commit from above.
  final List<CommitGraphEdge> incoming;

  /// 中文：从当前提交通往各父提交的连线。
  /// English: Connections leaving this commit toward its parents.
  final List<CommitGraphEdge> parents;

  /// 中文：整张图是否包含从工作区到 HEAD 的最左车道。
  /// English: Whether the graph includes the leftmost workspace-to-HEAD lane.
  final bool hasWorkspaceNode;

  /// 中文：代表多条折叠路径的物理车道；没有折叠时为空。
  /// English: Physical lane standing for several folded paths, or null when
  /// nothing is folded.
  final int? foldedLane;

  /// 中文：除当前提交外，经过此行的折叠路径数量。
  /// English: Number of folded paths crossing the row besides this commit.
  final int foldedPathCount;
}

/// The Git reference namespace associated with a commit label.
///
/// Names are intentionally not unique across Git namespaces: for example,
/// `refs/heads/v1.0` and `refs/tags/v1.0` may coexist.
enum CommitReferenceKind { head, localBranch, remoteBranch, tag }

/// One typed reference label attached to a commit.
final class CommitReferenceViewData {
  const CommitReferenceViewData({required this.label, required this.kind});

  final String label;
  final CommitReferenceKind kind;
}

final class CommitViewData {
  const CommitViewData({
    required this.oid,
    required this.shortOid,
    required this.subject,
    required this.author,
    required this.relativeDate,
    this.refs = const [],
    this.remoteRefs = const [],
    this.tagRefs = const [],
    this.references = const [],
    this.graph = const CommitGraphViewData(),
    this.isHead = false,
    this.isSelected = false,
    this.isMerge = false,
    this.parents = const [],
  });

  final String oid;
  final String shortOid;
  final String subject;
  final String author;
  final String relativeDate;
  final List<String> refs;
  final List<String> remoteRefs;

  /// Tag names in [refs], retained separately so tags keep their own visual
  /// identity instead of inheriting a local-branch icon.
  final List<String> tagRefs;

  /// Typed commit labels used by current repository data. [refs] remains for
  /// legacy presentation callers that only provide display text.
  final List<CommitReferenceViewData> references;
  final CommitGraphViewData graph;
  final bool isHead;
  final bool isSelected;
  final bool isMerge;
  final List<String> parents;

  /// Copies this row while allowing reusable history surfaces to override its
  /// graph or local selection without changing Git-backed commit identity.
  /// 中文：复制提交行，并允许复用历史视图覆盖图线或局部选中态，不改变 Git 提交身份。
  CommitViewData copyWith({CommitGraphViewData? graph, bool? isSelected}) =>
      CommitViewData(
        oid: oid,
        shortOid: shortOid,
        subject: subject,
        author: author,
        relativeDate: relativeDate,
        refs: refs,
        remoteRefs: remoteRefs,
        tagRefs: tagRefs,
        references: references,
        graph: graph ?? this.graph,
        isHead: isHead,
        isSelected: isSelected ?? this.isSelected,
        isMerge: isMerge,
        parents: parents,
      );
}

final class CommitDetailsViewData {
  const CommitDetailsViewData({
    required this.oid,
    required this.subject,
    required this.author,
    required this.authoredAt,
    this.authorEmail,
    this.body,
    this.parents = const [],
    this.refs = const [],
    this.remoteRefs = const [],
    this.tagRefs = const [],
    this.references = const [],
    this.currentBranch,
    this.primaryLocalBranch,
    this.graphColorIndex,
    this.changedFiles = 0,
    this.additions = 0,
    this.deletions = 0,
  });

  final String oid;
  final String subject;
  final String author;
  final String? authorEmail;
  final String authoredAt;
  final String? body;
  final List<String> parents;
  final List<String> refs;
  final List<String> remoteRefs;

  /// Tag names in [refs], used to render tag badges distinctly from branches.
  final List<String> tagRefs;

  /// Typed commit labels, preserving distinct Git namespaces for equal names.
  final List<CommitReferenceViewData> references;
  final String? currentBranch;
  final String? primaryLocalBranch;

  /// 中文：提交在历史图中的颜色索引；提交不在已加载历史中时为空。
  /// English: Color index of this commit in the history graph, or null when it
  /// is not in the loaded history.
  final int? graphColorIndex;
  final int changedFiles;
  final int additions;
  final int deletions;
}

final class RepositoryChangeViewData {
  const RepositoryChangeViewData({
    required this.path,
    required this.kind,
    this.previousPath,
    this.isStaged = false,
    this.isSelected = false,
    this.isBinary = false,
    this.canToggleStage = true,
    this.isPathValidUtf8 = true,
    this.isActionEnabled = true,
    this.canExternalDiff = true,
    this.additions,
    this.deletions,
  });

  final String path;
  final String? previousPath;
  final RepositoryChangeKind kind;
  final bool isStaged;
  final bool isSelected;
  final bool isBinary;
  final bool canToggleStage;
  final bool isPathValidUtf8;
  final bool isActionEnabled;
  final bool canExternalDiff;
  final int? additions;
  final int? deletions;

  /// Whether this change can be removed from Git's index while retaining its
  /// working-tree file.
  /// 中文：该变更是否可从 Git 索引移除，同时保留工作区文件。普通已追踪
  /// 修改，以及已暂存但尚未提交的新增文件，都拥有可移除的索引条目。
  bool get canStopTracking =>
      isActionEnabled &&
      (kind == RepositoryChangeKind.modified ||
          (isStaged && kind == RepositoryChangeKind.added));

  /// Whether this tracked change can be restored to HEAD.
  ///
  /// 中文：该已跟踪改动是否可恢复到 HEAD。已暂存和未暂存的修改、删除均可
  /// 重置；新增文件没有 HEAD 版本，因此不通过此入口重置，避免把“恢复”误解为
  /// 删除未提交的新文件。
  bool get canResetToHead =>
      isActionEnabled &&
      isPathValidUtf8 &&
      (kind == RepositoryChangeKind.modified ||
          kind == RepositoryChangeKind.deleted);
}

/// A file changed by the selected historical commit.
final class CommitFileViewData {
  const CommitFileViewData({
    required this.path,
    required this.kind,
    this.previousPath,
    this.isSelected = false,
    this.isPathValidUtf8 = true,
    this.isBinary = false,
    this.additions,
    this.deletions,
  });

  final String path;
  final String? previousPath;
  final RepositoryChangeKind kind;
  final bool isSelected;
  final bool isPathValidUtf8;
  final bool isBinary;
  final int? additions;
  final int? deletions;
}

/// One explicit operation offered for a unified-diff hunk.
///
/// The available set is derived from the Diff source: working-tree hunks can
/// be staged or discarded, staged hunks can be unstaged, and committed hunks
/// can be reverse-applied into the current working tree.
///
/// 中文：Unified Diff 区块可执行的一项明确操作。可用集合由 Diff 来源决定：
/// 未暂存区块可以暂存或放弃，已暂存区块可以取消暂存，已提交区块可以反向应用
/// 到当前工作区。
enum RepositoryDiffHunkAction { stage, discard, unstage, revertCommitted }

final class DiffViewData {
  const DiffViewData({
    required this.path,
    this.previousPath,
    this.lines = const [],
    this.isBinary = false,
    this.isTooLarge = false,
    this.hunkActions = const [],
    this.notice,
  });

  const DiffViewData.empty()
    : path = null,
      previousPath = null,
      lines = const [],
      isBinary = false,
      isTooLarge = false,
      hunkActions = const [],
      notice = null;

  final String? path;
  final String? previousPath;
  final List<DiffLineViewData> lines;
  final bool isBinary;
  final bool isTooLarge;
  final List<RepositoryDiffHunkAction> hunkActions;
  final String? notice;
}

final class DiffLineViewData {
  const DiffLineViewData({
    required this.kind,
    required this.text,
    this.oldLineNumber,
    this.newLineNumber,
    this.hunkIndex,
  });

  final DiffLineKind kind;
  final String text;
  final int? oldLineNumber;
  final int? newLineNumber;
  final int? hunkIndex;
}

final class RepositoryFooterViewData {
  const RepositoryFooterViewData({
    this.message = '就绪',
    this.operationLabel,
    this.operationProgress,
    this.operations = const [],
    this.hasWarnings = false,
    this.gitVersion,
  });

  final String message;
  final String? operationLabel;

  /// Progress in the inclusive range 0–1. Null represents indeterminate work.
  final double? operationProgress;
  final List<RepositoryOperationViewData> operations;
  final bool hasWarnings;
  final String? gitVersion;
}

enum RepositoryOperationState {
  running,
  succeeded,
  cancelled,
  failed,
  partiallySucceeded,
  uncertain,
}

/// A redacted, user-facing record of a repository operation.
///
/// Command arguments and raw Git output intentionally do not appear here so
/// remote URLs and credentials cannot leak through the UI.
final class RepositoryOperationViewData {
  const RepositoryOperationViewData({
    required this.id,
    required this.label,
    required this.state,
    required this.startedAt,
    this.completedAt,
    this.message,
  });

  final String id;
  final String label;
  final RepositoryOperationState state;
  final DateTime startedAt;
  final DateTime? completedAt;
  final String? message;
}

final class RepositoryOverviewLayout {
  const RepositoryOverviewLayout({
    this.navigationWidth = GitDesktopSize.sidebarWidth,
    this.detailsWidth = 352,
    this.changesHeight = 276,
  });

  final double navigationWidth;
  final double detailsWidth;
  final double changesHeight;

  /// 中文：以传入尺寸创建新的布局配置，未传入的尺寸沿用当前值。
  ///
  /// English: Creates a new layout configuration from supplied dimensions
  /// while retaining dimensions that are omitted.
  RepositoryOverviewLayout copyWith({
    double? navigationWidth,
    double? detailsWidth,
    double? changesHeight,
  }) {
    return RepositoryOverviewLayout(
      navigationWidth: navigationWidth ?? this.navigationWidth,
      detailsWidth: detailsWidth ?? this.detailsWidth,
      changesHeight: changesHeight ?? this.changesHeight,
    );
  }
}
