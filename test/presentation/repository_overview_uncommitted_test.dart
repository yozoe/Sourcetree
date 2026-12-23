import 'package:flutter/material.dart';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/git_desktop_theme.dart';
import 'package:git_desktop/src/presentation/presentation.dart';

void main() {
  testWidgets('shows a three-pane skeleton while initially loading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.loading(
            title: '正在读取仓库',
            message: '/tmp/playground',
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('repository-loading-skeleton')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-navigation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-history')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-details')),
      findsOneWidget,
    );
    expect(find.text('正在读取仓库'), findsOneWidget);
    expect(find.text('/tmp/playground'), findsOneWidget);
    expect(find.byType(Card), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses a compact loading skeleton in a narrow dark window', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const RepositoryOverview(
          data: RepositoryOverviewViewData.loading(message: '/tmp/playground'),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-history')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-navigation')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-details')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps cancel clone available from the loading skeleton', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(900, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RepositoryAction? action;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.loading(
            message: '/tmp/playground',
            canCancelOperation: true,
          ),
          callbacks: RepositoryOverviewCallbacks(
            onAction: (RepositoryAction value) => action = value,
          ),
        ),
      ),
    );

    final Finder cancel = find.byKey(
      const ValueKey<String>('loading-skeleton-cancel'),
    );
    expect(cancel, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-navigation')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('loading-skeleton-details')),
      findsNothing,
    );

    await tester.tap(cancel);

    expect(action, RepositoryAction.cancelClone);
  });

  testWidgets('shows every toolbar action vertically without scrolling', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(760, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
            ),
          ),
          callbacks: const RepositoryOverviewCallbacks(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toolbar = find.byKey(const ValueKey<String>('repository-toolbar'));
    expect(toolbar, findsOneWidget);
    expect(tester.getSize(toolbar).height, GitDesktopSize.toolbarButton);
    expect(
      find.descendant(
        of: toolbar,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    for (final label in <String>[
      '提交',
      '贮藏',
      '拉取',
      '推送',
      '获取',
      '分支',
      '合并',
      '刷新',
      '打开仓库',
    ]) {
      expect(
        find.descendant(of: toolbar, matching: find.text(label)),
        findsOneWidget,
      );
    }

    final commitIcon = find.descendant(
      of: toolbar,
      matching: find.byIcon(GitDesktopIcons.commit),
    );
    final commitLabel = find.descendant(of: toolbar, matching: find.text('提交'));
    expect(
      tester.getTopLeft(commitIcon).dy,
      lessThan(tester.getTopLeft(commitLabel).dy),
    );
  });

  testWidgets('shows ahead commit count and enables push like Sourcetree', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RepositoryAction? action;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              ahead: 3,
              behind: 0,
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onAction: (value) => action = value,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pushButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '推送'),
    );
    expect(pushButton.onPressed, isNotNull);
    expect(find.widgetWithText(Badge, '3'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '推送'));
    expect(action, RepositoryAction.push);
  });

  testWidgets('groups diverged branch counts in a themed sidebar badge', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const overview = RepositoryOverview(
      data: RepositoryOverviewViewData.ready(
        RepositoryViewData(
          name: 'playground',
          path: '/tmp/playground',
          currentBranch: 'main',
          refs: [
            RepositoryRefViewData(
              id: 'refs/heads/main',
              label: 'main',
              kind: RepositoryRefKind.localBranch,
              isCurrent: true,
              ahead: 169,
              behind: 3,
            ),
            RepositoryRefViewData(
              id: 'refs/heads/synced',
              label: 'synced',
              kind: RepositoryRefKind.localBranch,
            ),
          ],
        ),
      ),
    );
    final badge = find.byKey(
      const ValueKey('ref-tracking-badge:refs/heads/main'),
    );
    for (final theme in [ThemeData.light(), ThemeData.dark()]) {
      await tester.pumpWidget(MaterialApp(theme: theme, home: overview));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: badge, matching: find.text('↑169 ↓3')),
        findsOneWidget,
      );
      final decoration =
          tester.widget<DecoratedBox>(badge).decoration as BoxDecoration;
      expect(decoration.color, theme.colorScheme.surfaceContainerHighest);
      expect(
        find.byKey(const ValueKey('ref-tracking-badge:refs/heads/synced')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('shows uncommitted changes above history without leaving it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var uncommittedChangesSelected = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildGitDesktopTheme(Brightness.light),
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              refs: [
                RepositoryRefViewData(
                  id: 'history',
                  label: '历史',
                  kind: RepositoryRefKind.workspace,
                  isSelected: true,
                ),
              ],
              changes: [
                RepositoryChangeViewData(
                  path: 'hello_sourcetree.py',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onUncommittedChangesSelected: () =>
                uncommittedChangesSelected = true,
          ),
        ),
      ),
    );

    expect(find.text('未提交的更改'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('uncommitted-changes-row')),
      findsOneWidget,
    );
    expect(find.text('暂无提交'), findsNothing);

    await tester.tap(find.text('未提交的更改'));
    await tester.pump();

    expect(uncommittedChangesSelected, isTrue);
    expect(find.text('历史'), findsWidgets);
    final label = find.text('未提交的更改');
    expect(tester.widget<Text>(label).style?.fontSize, 15);
    expect(tester.widget<Text>(label).style?.fontWeight, FontWeight.bold);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: label, matching: find.byType(RichText)),
    );
    final lastCharacter = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 5, extentOffset: 6),
        )
        .single;
    expect(lastCharacter.right, lessThanOrEqualTo(paragraph.size.width));
    expect(lastCharacter.bottom, lessThanOrEqualTo(paragraph.size.height));
  });

  for (final detached in [false, true]) {
    for (final headIndex in [0, 2, -1]) {
      testWidgets(
        'connects workspace to visible HEAD only (detached=$detached, head=$headIndex)',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(1280, 800));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final headOid = headIndex < 0 ? 'missing' : 'commit-$headIndex';
          final nodes = [
            const CommitGraphNode(oid: 'commit-0', parents: ['commit-1']),
            const CommitGraphNode(oid: 'commit-1', parents: ['commit-2']),
            const CommitGraphNode(oid: 'commit-2', parents: ['commit-3']),
            const CommitGraphNode(oid: 'commit-3'),
          ];
          final graphs = buildCommitGraph(
            nodes,
            headId: headOid,
            isDetachedHead: detached,
          );
          final theme = detached ? ThemeData.dark() : ThemeData.light();
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: RepositoryOverview(
                data: RepositoryOverviewViewData.ready(
                  RepositoryViewData(
                    name: 'graph-fixture',
                    path: '/graph-fixture',
                    currentBranch: detached ? 'HEAD' : 'main',
                    headOid: headOid,
                    isDetachedHead: detached,
                    isWorkingTreeClean: false,
                    commits: [
                      for (var index = 0; index < nodes.length; index++)
                        CommitViewData(
                          oid: nodes[index].oid,
                          shortOid: nodes[index].oid,
                          subject: 'Commit $index',
                          author: 'Test',
                          relativeDate: 'today',
                          parents: nodes[index].parents,
                          graph: graphs[index],
                          isHead: index == headIndex,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final workspace = tester.widget<CustomPaint>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('uncommitted-changes-row')),
                  matching: find.byType(CustomPaint),
                )
                .first,
          );
          final canvas = TestRecordingCanvas();
          workspace.painter!.paint(canvas, const Size(96, 24));
          final circle = canvas.invocations
              .firstWhere((call) => call.invocation.memberName == #drawCircle)
              .invocation;
          final x = (circle.positionalArguments[0] as Offset).dx;
          final railColor = theme.colorScheme.onSurfaceVariant;
          expect(
            (Canvas canvas) =>
                workspace.painter!.paint(canvas, const Size(96, 24)),
            headIndex < 0
                ? isNot(paints..rect(rect: Rect.fromLTRB(x - 1, 12, x + 1, 24)))
                : (paints..rect(
                    rect: Rect.fromLTRB(x - 1, 12, x + 1, 24),
                    color: railColor,
                  )),
          );
          final cells = tester
              .widgetList<CustomPaint>(
                find.byKey(const ValueKey('commit-graph-canvas')),
              )
              .toList();
          expect(cells, hasLength(nodes.length));
          for (var index = 0; index < cells.length; index++) {
            final commitCanvas = TestRecordingCanvas();
            cells[index].painter!.paint(commitCanvas, const Size(96, 24));
            final workspaceRails = commitCanvas.invocations
                .map((call) => call.invocation)
                .where(
                  (call) =>
                      call.memberName == #drawRect &&
                      (call.positionalArguments[1] as Paint).color.toARGB32() ==
                          railColor.toARGB32(),
                )
                .map((call) => call.positionalArguments[0] as Rect)
                .toList();
            expect(
              workspaceRails,
              index <= headIndex
                  ? contains(
                      Rect.fromLTRB(
                        x - 1,
                        0,
                        x + 1,
                        index == headIndex ? 12 : 24,
                      ),
                    )
                  : isEmpty,
              reason: 'Workspace rail on commit row $index',
            );
            if (headIndex < 0 && index == 0) {
              expect(
                commitCanvas.invocations
                    .where((call) => call.invocation.memberName == #drawRect)
                    .map((call) => call.invocation.positionalArguments[0]),
                isNot(contains(Rect.fromLTRB(x - 1, 0, x + 1, 12))),
              );
            }
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final hiddenBy in ['search', 'patch window']) {
    testWidgets('drops the workspace lane when the $hiddenBy hides it', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final nodes = [
        const CommitGraphNode(oid: 'side', parents: ['base']),
        const CommitGraphNode(oid: 'head', parents: ['base']),
        const CommitGraphNode(oid: 'base'),
      ];
      // The mapper lays out the full history with the workspace lane.
      final graphs = buildCommitGraph(
        nodes,
        headId: 'head',
        hasWorkspaceNode: true,
      );
      final searching = hiddenBy == 'search';
      final shown = [
        for (var index = 0; index < nodes.length; index++)
          // A search hides HEAD in the main window, and hides the side branch
          // while the patch window shows history without the workspace row.
          if (nodes[index].oid != (searching ? 'head' : 'side'))
            CommitViewData(
              oid: nodes[index].oid,
              shortOid: nodes[index].oid,
              subject: nodes[index].oid,
              author: 'Test',
              relativeDate: 'today',
              parents: nodes[index].parents,
              graph: graphs[index],
              isHead: nodes[index].oid == 'head',
            ),
      ];
      final theme = ThemeData.light();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: RepositoryHistoryPane(
              repository: RepositoryViewData(
                name: 'graph-fixture',
                path: '/graph-fixture',
                currentBranch: 'main',
                headOid: 'head',
                isWorkingTreeClean: false,
                commits: shown,
              ),
              onSelected: (_) {},
              includeUncommittedChanges: searching,
            ),
          ),
        ),
      );

      final railColor = theme.colorScheme.onSurfaceVariant.toARGB32();
      final cells = tester
          .widgetList<CustomPaint>(
            find.byKey(const ValueKey('commit-graph-canvas')),
          )
          .toList();
      expect(cells, hasLength(shown.length));
      for (final cell in cells) {
        final canvas = TestRecordingCanvas();
        cell.painter!.paint(canvas, const Size(96, 24));
        expect(
          canvas.invocations.where(
            (call) =>
                call.invocation.memberName == #drawRect &&
                (call.invocation.positionalArguments[1] as Paint).color
                        .toARGB32() ==
                    railColor,
          ),
          isEmpty,
        );
      }
      if (searching) {
        final workspace = tester.widget<CustomPaint>(
          find
              .descendant(
                of: find.byKey(const ValueKey('uncommitted-changes-row')),
                matching: find.byType(CustomPaint),
              )
              .first,
        );
        final canvas = TestRecordingCanvas();
        workspace.painter!.paint(canvas, const Size(96, 24));
        expect(
          canvas.invocations.where(
            (call) => call.invocation.memberName == #drawRect,
          ),
          isEmpty,
        );
      } else {
        // Search only hides rows: the hidden side branch still joins `base`.
        final canvas = TestRecordingCanvas();
        cells.last.painter!.paint(canvas, const Size(96, 24));
        expect(
          canvas.invocations.where(
            (call) => call.invocation.memberName == #drawPath,
          ),
          isNotEmpty,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('separates staged and unstaged files into labeled groups', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'hello_sourcetree.py',
                  kind: RepositoryChangeKind.added,
                  additions: 1,
                  isStaged: true,
                  isSelected: true,
                ),
              ],
              selectedChange: RepositoryChangeViewData(
                path: 'hello_sourcetree.py',
                kind: RepositoryChangeKind.added,
                isStaged: true,
                isSelected: true,
              ),
              diff: DiffViewData(
                path: 'hello_sourcetree.py',
                lines: [
                  DiffLineViewData(
                    kind: DiffLineKind.addition,
                    text: '+print("ready")',
                    newLineNumber: 1,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('A'), findsOneWidget);
    expect(find.text('+1', findRichText: true), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('+print("ready")')).style?.fontSize,
      12,
    );
    expect(find.text('已暂存文件'), findsOneWidget);
    expect(find.text('未暂存文件'), findsOneWidget);
    expect(find.byKey(const ValueKey('staged-files-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('unstaged-files-header')), findsOneWidget);
    expect(find.text('hello_sourcetree.py'), findsNWidgets(2));
  });

  testWidgets('stages an unstaged file from its checkbox', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RepositoryChangeViewData? toggled;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'hello.py',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeStageToggled: (change) async => toggled = change,
          ),
        ),
      ),
    );

    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();

    expect(toggled?.path, 'hello.py');
  });

  testWidgets('shows staging progress without greying a checked checkbox', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              isWorkingTreeBusy: true,
              changes: [
                RepositoryChangeViewData(
                  path: 'staged.txt',
                  kind: RepositoryChangeKind.modified,
                  isStaged: true,
                  canToggleStage: false,
                  isActionEnabled: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final stagedHeader = find.byKey(const ValueKey('staged-files-header'));
    final checkbox = tester.widget<Checkbox>(
      find.descendant(of: stagedHeader, matching: find.byType(Checkbox)),
    );
    final colors = Theme.of(tester.element(stagedHeader)).colorScheme;

    expect(checkbox.value, isTrue);
    expect(checkbox.onChanged, isNull);
    expect(
      checkbox.fillColor?.resolve(const {
        WidgetState.disabled,
        WidgetState.selected,
      }),
      colors.primary,
    );
    expect(
      find.byKey(const ValueKey('working-tree-status-progress')),
      findsOneWidget,
    );
    expect(find.text('正在更新'), findsOneWidget);
    expect(find.text('1 已暂存 · 0 未暂存'), findsNothing);
  });

  testWidgets('keeps empty staged group unchecked and resizable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'hello.py',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final stagedHeader = find.byKey(const ValueKey('staged-files-header'));
    expect(
      tester
          .widget<Checkbox>(
            find.descendant(of: stagedHeader, matching: find.byType(Checkbox)),
          )
          .value,
      isFalse,
    );

    final divider = find.bySemanticsLabel('调整已暂存文件区域高度');
    expect(divider, findsOneWidget);
    final before = tester.getTopLeft(find.text('未暂存文件')).dy;
    await tester.drag(divider, const Offset(0, 24));
    await tester.pump();
    expect(tester.getTopLeft(find.text('未暂存文件')).dy, greaterThan(before));

    final widthDivider = find.bySemanticsLabel('调整文件列表宽度');
    expect(widthDivider, findsOneWidget);
    final beforeWidth = tester.getCenter(widthDivider).dx;
    await tester.drag(widthDivider, const Offset(80, 0));
    await tester.pump();
    expect(tester.getCenter(widthDivider).dx, greaterThan(beforeWidth));
  });

  testWidgets('stages every unstaged file from the group checkbox', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? staged;
    var stage = false;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'one.py',
                  kind: RepositoryChangeKind.untracked,
                ),
                RepositoryChangeViewData(
                  path: 'two.py',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeGroupStageToggled: (changes, shouldStage) {
              staged = changes;
              stage = shouldStage;
            },
          ),
        ),
      ),
    );

    final header = find.byKey(const ValueKey('unstaged-files-header'));
    await tester.tap(
      find.descendant(of: header, matching: find.byType(Checkbox)),
    );
    await tester.pump();

    expect(stage, isTrue);
    expect(
      staged?.map((change) => change.path),
      containsAll(<String>['one.py', 'two.py']),
    );
  });

  testWidgets('offers conflict resolution actions from a file context menu', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RepositoryConflictAction? selectedAction;
    const conflict = RepositoryChangeViewData(
      path: 'hello_sourcetree.py',
      kind: RepositoryChangeKind.conflicted,
      canToggleStage: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isRebaseInProgress: true,
              isWorkingTreeClean: false,
              changes: [conflict],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onConflictAction: (_, action) => selectedAction = action,
          ),
        ),
      ),
    );

    expect(find.text('U'), findsOneWidget);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('hello_sourcetree.py')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('解决冲突'), findsOneWidget);
    expect(find.text('打开内部 Diff 工具'), findsNothing);

    await tester.tap(find.text('解决冲突'));
    await tester.pumpAndSettle();

    expect(find.text('打开内部 Diff 工具'), findsOneWidget);
    expect(find.textContaining('使用当前基线版本解决'), findsOneWidget);
    expect(find.textContaining('使用待应用版本解决'), findsOneWidget);
    expect(find.text('重新合并'), findsOneWidget);
    expect(find.text('标记为已解决'), findsOneWidget);
    expect(find.text('标记为未解决'), findsOneWidget);

    await tester.tap(find.textContaining('使用当前基线版本解决'));
    await tester.pumpAndSettle();
    expect(selectedAction, RepositoryConflictAction.useOurs);
  });

  testWidgets('paused operation blocks ordinary workspace writes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const tracked = RepositoryChangeViewData(
      path: 'tracked.dart',
      kind: RepositoryChangeKind.modified,
      isStaged: true,
      isSelected: true,
    );
    const conflict = RepositoryChangeViewData(
      path: 'conflict.dart',
      kind: RepositoryChangeKind.conflicted,
      canToggleStage: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isRebaseInProgress: true,
              isWorkingTreeClean: false,
              changes: [tracked, conflict],
              selectedChange: tracked,
              diff: DiffViewData(
                path: 'tracked.dart',
                hunkActions: [RepositoryDiffHunkAction.unstage],
                lines: [
                  DiffLineViewData(
                    kind: DiffLineKind.hunkHeader,
                    text: '@@ -1 +1 @@',
                    hunkIndex: 0,
                  ),
                ],
              ),
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeStageToggled: (_) {},
            onChangeGroupStageToggled: (_, _) {},
            onChangeRemove: (_) {},
            onChangeStopTracking: (_) {},
            onChangeReset: (_) {},
            onDiffHunkAction: (_, _) {},
            onConflictAction: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final stagedHeader = find.byKey(const ValueKey('staged-files-header'));
    expect(
      tester
          .widget<Checkbox>(
            find.descendant(of: stagedHeader, matching: find.byType(Checkbox)),
          )
          .onChanged,
      isNull,
    );
    final trackedTile = find.byKey(
      const ValueKey('change-tile-staged-tracked.dart'),
    );
    expect(
      tester
          .widget<Checkbox>(
            find.descendant(of: trackedTile, matching: find.byType(Checkbox)),
          )
          .onChanged,
      isNull,
    );
    expect(find.text('取消暂存区块'), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('tracked.dart').first),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    for (final label in ['从索引中取消暂存', '移除', '停止追踪', '重置…']) {
      expect(
        tester
            .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, label))
            .onPressed,
        isNull,
        reason: label,
      );
    }
  });

  testWidgets(
    'shows the historical-file context menu and forwards its action',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      CommitFileViewData? selectedFile;
      RepositoryCommitFileContextAction? selectedAction;
      const commitFile = CommitFileViewData(
        path: 'lib/main.dart',
        kind: RepositoryChangeKind.modified,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryOverview(
            data: const RepositoryOverviewViewData.ready(
              RepositoryViewData(
                name: 'playground',
                path: '/tmp/playground',
                currentBranch: 'main',
                selectedCommit: CommitDetailsViewData(
                  oid: '0123456789abcdef',
                  subject: 'Add historical file menu',
                  author: 'Test User',
                  authoredAt: '2026-08-25 12:00',
                ),
                commitChanges: [commitFile],
              ),
            ),
            callbacks: RepositoryOverviewCallbacks(
              onCommitFileSelected: (file) => selectedFile = file,
              onCommitFileContextAction: (file, action) {
                selectedFile = file;
                selectedAction = action;
              },
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      for (final label in <String>[
        '查看选中的修改日志…',
        '审查选定的项目',
        '重置到提交…',
        '打开当前版本',
        '打开已选定版本',
        '在 Finder 中显示',
        '复制路径到剪贴板',
        '快速查看',
        '外部差异比对',
        '自定义操作（待实现）',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(selectedFile, commitFile);

      await tester.tap(find.text('审查选定的项目'));
      await tester.pumpAndSettle();

      expect(selectedFile, commitFile);
      expect(
        selectedAction,
        RepositoryCommitFileContextAction.reviewSelectedItem,
      );

      final resetGesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await resetGesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('重置到提交…'));
      await tester.pumpAndSettle();

      expect(selectedFile, commitFile);
      expect(selectedAction, RepositoryCommitFileContextAction.resetToCommit);

      final copyGesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await copyGesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('复制路径到剪贴板'));
      await tester.pumpAndSettle();

      expect(selectedFile, commitFile);
      expect(selectedAction, RepositoryCommitFileContextAction.copyPath);

      final secondGesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await secondGesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开当前版本'));
      await tester.pumpAndSettle();

      expect(selectedFile, commitFile);
      expect(
        selectedAction,
        RepositoryCommitFileContextAction.openCurrentVersion,
      );

      final selectedVersionGesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await selectedVersionGesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开已选定版本'));
      await tester.pumpAndSettle();

      expect(
        selectedAction,
        RepositoryCommitFileContextAction.openSelectedVersion,
      );

      final externalDiffGesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await externalDiffGesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('外部差异比对'));
      await tester.pumpAndSettle();

      expect(selectedAction, RepositoryCommitFileContextAction.externalDiff);
    },
  );

  testWidgets('resizes the historical commit file list', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              selectedCommit: CommitDetailsViewData(
                oid: '0123456789abcdef',
                subject: 'Resizable commit changes',
                author: 'Test User',
                authoredAt: '2026-08-25 12:00',
              ),
              commitChanges: [
                CommitFileViewData(
                  path: 'lib/main.dart',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final divider = find.bySemanticsLabel('调整提交文件列表宽度');
    expect(divider, findsOneWidget);
    final before = tester.getCenter(divider).dx;
    await tester.drag(divider, const Offset(80, 0));
    await tester.pump();
    expect(tester.getCenter(divider).dx, greaterThan(before));
  });

  testWidgets('marks file history pending for a non-UTF-8 Git path', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RepositoryCommitFileContextAction? selectedAction;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              selectedCommit: CommitDetailsViewData(
                oid: '0123456789abcdef',
                subject: 'Non UTF-8 path',
                author: 'Test User',
                authoredAt: '2026-08-26 12:00',
              ),
              commitChanges: [
                CommitFileViewData(
                  path: 'invalid�.txt',
                  kind: RepositoryChangeKind.modified,
                  isPathValidUtf8: false,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onCommitFileContextAction: (_, action) => selectedAction = action,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('invalid�.txt')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    final pending = find.text('查看选中的修改日志…（待实现）');
    expect(pending, findsOneWidget);
    expect(find.text('审查选定的项目（待实现）'), findsOneWidget);
    expect(find.text('打开当前版本（待实现）'), findsOneWidget);
    expect(find.text('打开已选定版本（待实现）'), findsOneWidget);
    expect(find.text('在 Finder 中显示（待实现）'), findsOneWidget);
    expect(find.text('复制路径到剪贴板（待实现）'), findsOneWidget);
    expect(find.text('快速查看（待实现）'), findsOneWidget);
    final reset = tester.widget<MenuItemButton>(
      find.widgetWithText(MenuItemButton, '重置到提交…（待实现）'),
    );
    expect(reset.onPressed, isNull);
    await tester.tap(pending);
    await tester.pumpAndSettle();
    expect(selectedAction, isNull);
  });

  testWidgets('command-click keeps multiple working-tree files selected', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final selected = <String>[];
    List<RepositoryChangeViewData> menuSelection = const [];

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'one.py',
                  kind: RepositoryChangeKind.modified,
                ),
                RepositoryChangeViewData(
                  path: 'two.py',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeSelected: (change) {
              if (change != null) selected.add(change.path);
            },
            onChangeSelectionChanged: (changes) => menuSelection = changes,
          ),
        ),
      ),
    );

    await tester.tap(find.text('one.py'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.tap(find.text('two.py'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await tester.pump();

    expect(selected, containsAll(<String>['one.py', 'two.py']));
    expect(selected, hasLength(2));
    expect(
      menuSelection.map((change) => change.path),
      containsAll(<String>['one.py', 'two.py']),
    );
  });

  testWidgets('dragging a divider does not republish the file selection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var published = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'one.py',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeSelectionChanged: (_) => published++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('one.py'));
    await tester.pump();
    final before = published;
    expect(before, greaterThan(0));

    final gesture = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('调整引用导航宽度')),
    );
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(const Offset(4, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    final divider = find.bySemanticsLabel('调整文件列表宽度');
    if (divider.evaluate().isNotEmpty) {
      await tester.drag(divider, const Offset(30, 0));
      await tester.pump();
    }

    expect(published, before);
  });

  testWidgets('working-tree context menu routes delivered read-only actions', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final invoked = <String, List<String>>{};
    var applyPatchInvocations = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'lib/main.dart',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeOpenTerminal: (changes) => invoked['terminal'] = [
              for (final change in changes) change.path,
            ],
            onChangeQuickLook: (changes) => invoked['quickLook'] = [
              for (final change in changes) change.path,
            ],
            onChangeViewFileHistory: (changes) => invoked['history'] = [
              for (final change in changes) change.path,
            ],
            onChangeReview: (changes) =>
                invoked['review'] = [for (final change in changes) change.path],
            onChangeIgnore: (changes) =>
                invoked['ignore'] = [for (final change in changes) change.path],
            onChangeExternalDiff: (changes) => invoked['externalDiff'] = [
              for (final change in changes) change.path,
            ],
            onCreatePatch: (changes) => invoked['createPatch'] = [
              for (final change in changes) change.path,
            ],
            onApplyPatch: () => applyPatchInvocations += 1,
          ),
        ),
      ),
    );

    Future<void> invoke(String label) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('main.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await invoke('在终端中打开');
    await invoke('快速查看');
    await invoke('查看选中的修改日志…');
    await invoke('审查选定的项目');
    await invoke('忽略…');
    await invoke('外部差异比对');
    await invoke('创建补丁…');
    await invoke('应用补丁…');

    expect(invoked, <String, List<String>>{
      'terminal': ['lib/main.dart'],
      'quickLook': ['lib/main.dart'],
      'history': ['lib/main.dart'],
      'review': ['lib/main.dart'],
      'ignore': ['lib/main.dart'],
      'externalDiff': ['lib/main.dart'],
      'createPatch': ['lib/main.dart'],
    });
    expect(applyPatchInvocations, 1);
  });

  testWidgets('working-tree read-only actions reject unsupported selections', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'invalid�.txt',
                  kind: RepositoryChangeKind.modified,
                  isPathValidUtf8: false,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeOpenTerminal: (_) {},
            onChangeQuickLook: (_) {},
            onChangeViewFileHistory: (_) {},
            onChangeReview: (_) {},
            onChangeIgnore: (_) {},
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('invalid�.txt')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    for (final label in <String>[
      '在 Finder 中显示（待实现）',
      '复制路径到剪贴板（待实现）',
      '在终端中打开（待实现）',
      '快速查看（待实现）',
      '查看选中的修改日志…（待实现）',
      '审查选定的项目（待实现）',
      '忽略…（待实现）',
    ]) {
      final item = tester.widget<MenuItemButton>(
        find.widgetWithText(MenuItemButton, label),
      );
      expect(item.onPressed, isNull);
    }
  });

  testWidgets('working-tree multi-selection supports preview and review only', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<String>? previewed;
    List<String>? reviewed;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'one.dart',
                  kind: RepositoryChangeKind.modified,
                ),
                RepositoryChangeViewData(
                  path: 'two.dart',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeOpenTerminal: (_) {},
            onChangeQuickLook: (changes) =>
                previewed = [for (final change in changes) change.path],
            onChangeViewFileHistory: (_) {},
            onChangeReview: (changes) =>
                reviewed = [for (final change in changes) change.path],
          ),
        ),
      ),
    );

    await tester.tap(find.text('one.dart'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.tap(find.text('two.dart'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);

    Future<void> openMenu() async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('two.dart')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await openMenu();
    expect(
      tester
          .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, '在终端中打开'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<MenuItemButton>(
            find.widgetWithText(MenuItemButton, '查看选中的修改日志…'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('快速查看'));
    await tester.pumpAndSettle();

    await openMenu();
    await tester.tap(find.text('审查选定的项目'));
    await tester.pumpAndSettle();

    expect(previewed, ['one.dart', 'two.dart']);
    expect(reviewed, ['one.dart', 'two.dart']);
  });

  testWidgets('working-tree context menu stages all selected files', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? staged;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'one.py',
                  kind: RepositoryChangeKind.modified,
                ),
                RepositoryChangeViewData(
                  path: 'two.py',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeGroupStageToggled: (changes, stage) {
              staged = changes;
              expect(stage, isTrue);
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('one.py'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.tap(find.text('two.py'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('two.py')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('添加到索引'), findsOneWidget);
    await tester.tap(find.text('添加到索引'));
    await tester.pumpAndSettle();
    expect(
      staged?.map((change) => change.path),
      containsAll(<String>['one.py', 'two.py']),
    );
  });

  testWidgets('working-tree context menu removes files from either group', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? removed;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'scratch.txt',
                  kind: RepositoryChangeKind.untracked,
                ),
                RepositoryChangeViewData(
                  path: 'working.txt',
                  kind: RepositoryChangeKind.modified,
                ),
                RepositoryChangeViewData(
                  path: 'staged.txt',
                  kind: RepositoryChangeKind.modified,
                  isStaged: true,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeRemove: (changes) => removed = changes,
          ),
        ),
      ),
    );

    for (final path in ['scratch.txt', 'working.txt', 'staged.txt']) {
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(path)),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pumpAndSettle();

      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();

      expect(removed?.map((change) => change.path), [path]);
    }
  });

  testWidgets('marks removal pending for a non-UTF-8 working-tree path', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? removed;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'invalid�.txt',
                  kind: RepositoryChangeKind.untracked,
                  isPathValidUtf8: false,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeRemove: (changes) => removed = changes,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('invalid�.txt')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('移除（待实现）'), findsOneWidget);
    expect(find.text('移除'), findsNothing);
    await tester.tap(find.text('移除（待实现）'));
    await tester.pumpAndSettle();
    expect(removed, isNull);
  });

  testWidgets('working-tree context menu stops tracking selected files', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? stoppedTracking;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'config/local.json',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeStopTracking: (changes) => stoppedTracking = changes,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('local.json')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('停止追踪'));
    await tester.pumpAndSettle();

    expect(stoppedTracking?.map((change) => change.path), [
      'config/local.json',
    ]);
  });

  testWidgets('shows stage and discard actions for an unstaged hunk', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final actions = <(RepositoryDiffHunkAction, int)>[];

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'README.md',
                  kind: RepositoryChangeKind.modified,
                  isSelected: true,
                ),
              ],
              selectedChange: RepositoryChangeViewData(
                path: 'README.md',
                kind: RepositoryChangeKind.modified,
                isSelected: true,
              ),
              diff: DiffViewData(
                path: 'README.md',
                hunkActions: [
                  RepositoryDiffHunkAction.stage,
                  RepositoryDiffHunkAction.discard,
                ],
                lines: [
                  DiffLineViewData(
                    kind: DiffLineKind.hunkHeader,
                    text: '@@ -1 +1 @@',
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.deletion,
                    text: '-before',
                    oldLineNumber: 1,
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.addition,
                    text: '+after',
                    newLineNumber: 1,
                    hunkIndex: 0,
                  ),
                ],
              ),
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onDiffHunkAction: (action, hunkIndex) =>
                actions.add((action, hunkIndex)),
          ),
        ),
      ),
    );

    expect(find.text('暂存区块'), findsOneWidget);
    expect(find.text('放弃区块'), findsOneWidget);
    expect(find.text('取消暂存区块'), findsNothing);
    expect(find.text('回滚区块'), findsNothing);
    await tester.tap(find.text('暂存区块'));
    await tester.tap(find.text('放弃区块'));
    expect(actions, [
      (RepositoryDiffHunkAction.stage, 0),
      (RepositoryDiffHunkAction.discard, 0),
    ]);
  });

  testWidgets('shows only unstage for a staged hunk', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    (RepositoryDiffHunkAction, int)? selectedAction;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'README.md',
                  kind: RepositoryChangeKind.modified,
                  isStaged: true,
                  isSelected: true,
                ),
              ],
              selectedChange: RepositoryChangeViewData(
                path: 'README.md',
                kind: RepositoryChangeKind.modified,
                isStaged: true,
                isSelected: true,
              ),
              diff: DiffViewData(
                path: 'README.md',
                hunkActions: [RepositoryDiffHunkAction.unstage],
                lines: [
                  DiffLineViewData(
                    kind: DiffLineKind.hunkHeader,
                    text: '@@ -1 +1 @@',
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.deletion,
                    text: '-before',
                    oldLineNumber: 1,
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.addition,
                    text: '+after',
                    newLineNumber: 1,
                    hunkIndex: 0,
                  ),
                ],
              ),
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onDiffHunkAction: (action, hunkIndex) =>
                selectedAction = (action, hunkIndex),
          ),
        ),
      ),
    );

    expect(find.text('取消暂存区块'), findsOneWidget);
    expect(find.text('暂存区块'), findsNothing);
    expect(find.text('放弃区块'), findsNothing);
    expect(find.text('回滚区块'), findsNothing);
    await tester.tap(find.text('取消暂存区块'));
    expect(selectedAction, (RepositoryDiffHunkAction.unstage, 0));
  });

  testWidgets('shows only revert for a committed hunk', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    (RepositoryDiffHunkAction, int)? selectedAction;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              selectedCommit: CommitDetailsViewData(
                oid: '0123456789abcdef',
                subject: 'Committed change',
                author: 'Test User',
                authoredAt: '2026-08-26 12:00',
              ),
              commitChanges: [
                CommitFileViewData(
                  path: 'README.md',
                  kind: RepositoryChangeKind.modified,
                  isSelected: true,
                ),
              ],
              selectedCommitFile: CommitFileViewData(
                path: 'README.md',
                kind: RepositoryChangeKind.modified,
                isSelected: true,
              ),
              commitDiff: DiffViewData(
                path: 'README.md',
                hunkActions: [RepositoryDiffHunkAction.revertCommitted],
                lines: [
                  DiffLineViewData(
                    kind: DiffLineKind.hunkHeader,
                    text: '@@ -1 +1 @@',
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.deletion,
                    text: '-before',
                    oldLineNumber: 1,
                    hunkIndex: 0,
                  ),
                  DiffLineViewData(
                    kind: DiffLineKind.addition,
                    text: '+after',
                    newLineNumber: 1,
                    hunkIndex: 0,
                  ),
                ],
              ),
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onDiffHunkAction: (action, hunkIndex) =>
                selectedAction = (action, hunkIndex),
          ),
        ),
      ),
    );

    expect(find.text('回滚区块'), findsOneWidget);
    expect(find.text('暂存区块'), findsNothing);
    expect(find.text('放弃区块'), findsNothing);
    expect(find.text('取消暂存区块'), findsNothing);
    await tester.tap(find.text('回滚区块'));
    expect(selectedAction, (RepositoryDiffHunkAction.revertCommitted, 0));
  });

  testWidgets('context menu stops tracking selected staged new files', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? stoppedTracking;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'config/local.json',
                  kind: RepositoryChangeKind.added,
                  isStaged: true,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeStopTracking: (changes) => stoppedTracking = changes,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('local.json')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('停止追踪'));
    await tester.pumpAndSettle();

    expect(stoppedTracking?.map((change) => change.path), [
      'config/local.json',
    ]);
  });

  testWidgets('context menu resets selected staged tracked files', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? resetChanges;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'config/local.json',
                  kind: RepositoryChangeKind.modified,
                  isStaged: true,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeReset: (changes) => resetChanges = changes,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('local.json')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('重置…'));
    await tester.pumpAndSettle();

    expect(resetChanges?.map((change) => change.path), ['config/local.json']);
  });

  testWidgets('context menu resets selected unstaged tracked files', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    List<RepositoryChangeViewData>? resetChanges;

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'lib/services/lark_service.dart',
                  kind: RepositoryChangeKind.modified,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onChangeReset: (changes) => resetChanges = changes,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('lark_service.dart')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('重置…'));
    await tester.pumpAndSettle();

    expect(resetChanges?.map((change) => change.path), [
      'lib/services/lark_service.dart',
    ]);
  });

  testWidgets('context menu does not enable reset for a non-UTF-8 path', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'invalid-path',
                  kind: RepositoryChangeKind.modified,
                  isPathValidUtf8: false,
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(onChangeReset: (_) {}),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('invalid-path')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, '重置…'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('shows stop-tracking results in normal Git status groups', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              isWorkingTreeClean: false,
              changes: [
                RepositoryChangeViewData(
                  path: 'config/local.json',
                  kind: RepositoryChangeKind.deleted,
                  isStaged: true,
                ),
                RepositoryChangeViewData(
                  path: 'config/local.json',
                  kind: RepositoryChangeKind.untracked,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('已暂存文件'), findsOneWidget);
    expect(find.text('未暂存文件'), findsOneWidget);
    expect(find.text('已停止追踪（待提交）'), findsNothing);
    expect(find.text('local.json'), findsNWidgets(2));
  });

  group('large working trees', () {
    Finder tiles() => find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith('change-tile-');
    });
    Finder tile(int index) =>
        find.byKey(ValueKey('change-tile-unstaged-file$index.txt'));

    Future<void> pumpFiles(
      WidgetTester tester,
      RepositoryOverviewCallbacks callbacks,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryOverview(
            data: RepositoryOverviewViewData.ready(
              RepositoryViewData(
                name: 'playground',
                path: '/tmp/playground',
                currentBranch: 'main',
                isWorkingTreeClean: false,
                refs: const [
                  RepositoryRefViewData(
                    id: 'workspace',
                    label: '文件状态',
                    kind: RepositoryRefKind.workspace,
                    isSelected: true,
                  ),
                ],
                changes: [
                  for (var index = 0; index < 3000; index++)
                    RepositoryChangeViewData(
                      path: 'file$index.txt',
                      kind: RepositoryChangeKind.modified,
                    ),
                ],
              ),
            ),
            callbacks: callbacks,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> secondaryTap(WidgetTester tester, Finder finder) async {
      await tester.tap(
        finder,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('build only visible rows and reach the last one', (
      tester,
    ) async {
      final selected = <String?>[];
      await pumpFiles(
        tester,
        RepositoryOverviewCallbacks(
          onChangeSelected: (change) => selected.add(change?.path),
        ),
      );
      expect(tile(0), findsOneWidget);
      expect(tiles().evaluate().length, lessThan(80));

      final scrollable = tester.state<ScrollableState>(
        find.ancestor(of: tile(0), matching: find.byType(Scrollable)).first,
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tile(0), findsNothing);
      expect(tiles().evaluate().length, lessThan(80));
      await tester.tap(tile(2999));
      expect(selected, ['file2999.txt']);
    });

    testWidgets('context menu acts on the whole current selection', (
      tester,
    ) async {
      var reviewed = <String>[];
      await pumpFiles(
        tester,
        RepositoryOverviewCallbacks(
          onChangeSelected: (_) {},
          onChangeReview: (changes) =>
              reviewed = [for (final change in changes) change.path],
        ),
      );
      expect(find.text('审查选定的项目', skipOffstage: false), findsNothing);

      await tester.tap(tile(1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tap(tile(3));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await secondaryTap(tester, tile(3));
      await tester.tap(find.text('审查选定的项目'));
      await tester.pumpAndSettle();
      expect(reviewed, ['file1.txt', 'file3.txt']);

      // Right-clicking outside the selection selects that row first.
      await secondaryTap(tester, tile(5));
      await tester.tap(find.text('审查选定的项目'));
      await tester.pumpAndSettle();
      expect(reviewed, ['file5.txt']);
    });

    testWidgets('context menu works from the keyboard', (tester) async {
      final selected = <String?>[];
      await pumpFiles(
        tester,
        RepositoryOverviewCallbacks(
          onChangeSelected: (change) => selected.add(change?.path),
        ),
      );
      final row = find.descendant(
        of: tile(2),
        matching: find.text('file2.txt'),
      );
      Focus.of(tester.element(row)).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('在差异视图中选择'), findsOneWidget);
      selected.clear();

      await tester.tap(find.text('在差异视图中选择'));
      await tester.pumpAndSettle();
      expect(selected, ['file2.txt']);
      expect(find.text('在差异视图中选择'), findsNothing);
    });
  });

  for (final (name, widest) in [
    ('ASCII', '+${'a' * 200}'),
    ('CJK', '+${'宽' * 200}'),
    ('tabs', '+${'\t' * 100}${'a' * 100}'),
    ('emoji', '+${'😀' * 120}'),
  ]) {
    testWidgets('diff scroll range fits its widest line: $name', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const change = RepositoryChangeViewData(
        path: 'a.txt',
        kind: RepositoryChangeKind.modified,
        isSelected: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryOverview(
            data: RepositoryOverviewViewData.ready(
              RepositoryViewData(
                name: 'playground',
                path: '/tmp/playground',
                currentBranch: 'main',
                isWorkingTreeClean: false,
                changes: const [change],
                selectedChange: change,
                diff: DiffViewData(
                  path: 'a.txt',
                  lines: [
                    for (final text in [
                      '+${'b' * 60}',
                      '+\t${'b' * 50}',
                      '+${'短' * 10}',
                      widest,
                      '+short',
                    ])
                      DiffLineViewData(kind: DiffLineKind.addition, text: text),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(widest), matching: find.byType(RichText)),
      );
      final needed = paragraph.getMaxIntrinsicWidth(double.infinity);
      expect(needed, greaterThan(1200));
      expect(paragraph.size.width, greaterThanOrEqualTo(needed));
      expect(paragraph.size.width, lessThan(needed + 2));
    });
  }

  testWidgets('context menus open without an animation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'playground',
              path: '/tmp/playground',
              currentBranch: 'main',
              refs: [
                RepositoryRefViewData(
                  id: 'refs/heads/topic',
                  label: 'topic',
                  kind: RepositoryRefKind.localBranch,
                ),
                RepositoryRefViewData(
                  id: 'remotes/origin',
                  label: 'origin',
                  kind: RepositoryRefKind.remote,
                  secondaryLabel: 'https://example.com/a.git',
                ),
              ],
              commits: [
                CommitViewData(
                  oid: '0123456789abcdef',
                  shortOid: '01234567',
                  subject: 'Only commit',
                  author: 'Test User',
                  relativeDate: 'now',
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onAction: (_) {},
            onRefContextAction: (_, _) {},
            onCommitContextAction: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final items = find.byWidgetPredicate((widget) => widget is PopupMenuItem);
    for (final label in ['topic', 'origin', 'Only commit', '分支']) {
      // The toolbar also has a "分支" button; the sidebar heading comes last.
      await tester.tap(
        label == '分支' ? find.text(label).last : find.text(label).first,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      // Frames only: no time passes, so any animation would be unfinished.
      await tester.pump();
      await tester.pump();
      expect(items, findsWidgets, reason: label);
      final route = ModalRoute.of(tester.element(items.first))!;
      expect(route.animation!.isCompleted, isTrue, reason: label);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(items, findsNothing, reason: label);
    }
  });
}
