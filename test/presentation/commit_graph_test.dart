import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/git_desktop_theme.dart';
import 'package:git_desktop/src/presentation/presentation.dart';

CommitGraphNode _node(String oid, [String parents = '']) => CommitGraphNode(
  oid: oid,
  parents: parents.isEmpty ? const [] : parents.split(' '),
);

void main() {
  test('opens merge paths on the right and keeps existing paths vertical', () {
    final graph = buildCommitGraph([
      for (var i = 0; i < 6; i++) _node('r$i', 'r${i + 1} m$i'),
      _node('r6'),
      for (var i = 0; i < 6; i++) _node('m$i', i == 5 ? '' : 'm${i + 1}'),
    ], headId: 'm0');

    for (var i = 0; i < 6; i++) {
      expect(graph[i].lane, 0);
      expect(graph[i].parents.map((edge) => edge.lane), [0, i + 1]);
      expect(
        graph[i].rails.every((rail) => rail.fromLane == rail.toLane),
        isTrue,
      );
    }
  });

  test('lays out a release branch like Sourcetree without long rails', () {
    // Mirrors a real history in Sourcetree's order: a release branch merges
    // commits of the checked-out branch one by one, and a newer branch tip
    // with no loaded child merges the same branch before its commits appear.
    final graph = buildCommitGraph([
      _node('head', 'side-0'),
      _node('release-0', 'release-1 side-0'),
      _node('release-1', 'release-2 side-1'),
      _node('release-2', 'release-3 side-2'),
      _node('release-3', 'base'),
      _node('next-0', 'next-1 side-0'),
      _node('side-0', 'side-1'),
      _node('side-1', 'side-2'),
      _node('side-2', 'base'),
      _node('next-1', 'base'),
      _node('base'),
    ], headId: 'head');

    // Each merge opens one lane further right; the first joins the HEAD path.
    expect(graph.map((row) => row.lane), [0, 1, 1, 1, 1, 4, 0, 0, 0, 2, 0]);
    expect(graph[1].parents.map((edge) => edge.lane), [1, 0]);
    expect(graph[2].parents.map((edge) => edge.lane), [1, 2]);
    expect(graph[3].parents.map((edge) => edge.lane), [1, 3]);
    // A tip without a loaded child starts right of every active path.
    expect(graph[5].incoming, isEmpty);
    expect(graph[5].parents.map((edge) => edge.lane), [4, 0]);
    // Merged commits collect their staircase lane where they appear.
    expect(graph[7].incoming.map((edge) => edge.lane), [0, 2]);
    expect(graph[8].incoming.map((edge) => edge.lane), [0, 3]);
    expect(graph[10].incoming.map((edge) => edge.lane), [0, 1, 2]);
    // Paths close up one lane per row instead of crossing many lanes.
    for (final row in graph) {
      for (final rail in row.rails) {
        expect(rail.fromLane - rail.toLane, inInclusiveRange(0, 1));
      }
    }
  });

  test('joins a merge parent to the path that already leads to it', () {
    final graph = buildCommitGraph([
      _node('one', 'one-base shared'),
      _node('two', 'two-base shared'),
      _node('shared'),
      _node('one-base'),
      _node('two-base'),
    ], headId: 'one');

    expect(graph[0].parents[1].lane, 1);
    expect(graph[1].lane, 2);
    expect(graph[1].parents[1], graph[0].parents[1]);
    expect(graph[2].incoming, hasLength(1));
  });

  test('keeps sibling branches separate until their shared parent', () {
    final graph = buildCommitGraph([
      _node('main', 'base'),
      _node('red', 'base'),
      _node('green', 'base'),
      _node('base'),
    ], headId: 'main');

    expect(graph.map((row) => row.lane), [0, 1, 2, 0]);
    expect(graph.last.incoming.map((edge) => edge.lane), [0, 1, 2]);
    expect(graph.map((row) => row.colorIndex), [0, 1, 2, 0]);
  });

  test('reuses a freed lane and otherwise closes it on the next row', () {
    final reused = buildCommitGraph([
      _node('m0', 'm1 a'),
      _node('a', 'm1'),
      _node('m1', 'm2 b'),
      _node('b', 'm2'),
      _node('m2'),
    ], headId: 'm0');
    expect(reused.map((row) => row.lane), [0, 1, 0, 1, 0]);

    final closed = buildCommitGraph([
      _node('merge', 'main side-one side-two'),
      _node('side-one'),
      _node('side-two'),
      _node('main'),
    ], headId: 'merge');
    expect(closed[1].rails.map((rail) => rail.toLane), [0, 2]);
    expect(closed[2].incoming.single.lane, 2);
    expect(closed[2].lane, 1);
  });

  test('reserves the left lane only for a visible workspace node', () {
    final nodes = [
      _node('newer', 'base'),
      _node('head', 'base'),
      _node('base'),
    ];
    final clean = buildCommitGraph(nodes, headId: 'head');
    expect(clean.map((row) => row.lane), [0, 1, 0]);
    expect(clean.map((row) => row.colorIndex), [1, 0, 0]);

    final dirty = buildCommitGraph(
      nodes,
      headId: 'head',
      hasWorkspaceNode: true,
    );
    expect(dirty.map((row) => row.lane), [1, 0, 0]);
    expect(dirty.first.rails.single, (
      fromLane: 0,
      toLane: 0,
      colorIndex: commitGraphNeutralColorIndex,
    ));
    expect(dirty[1].incoming.single.colorIndex, commitGraphNeutralColorIndex);

    final unloaded = buildCommitGraph(
      nodes,
      headId: 'missing',
      hasWorkspaceNode: true,
    );
    expect(unloaded.any((row) => row.hasWorkspaceNode), isFalse);
    expect(unloaded.first.lane, 0);
  });

  test('folds only the paths that do not fit the visible lanes', () {
    final graph = buildCommitGraph([
      for (var i = 0; i < 12; i++)
        CommitGraphNode(oid: 'tip-$i', parents: const ['base']),
      const CommitGraphNode(oid: 'base'),
    ], headId: 'tip-0');

    expect(commitGraphLaneCount(graph), 12);
    expect(graph[11].lane, 11);
    expect(graph.every((row) => row.foldedLane == null), isTrue);

    final folded = [
      for (final row in graph) foldCommitGraphRow(row, visibleLanes: 8),
    ];
    expect(commitGraphLaneCount(folded), 8);
    expect(folded[6].lane, 6);
    expect(folded[11].lane, 7);
    expect(folded[11].foldedPathCount, 4);
    expect(folded.last.incoming.map((edge) => edge.lane), [
      0,
      1,
      2,
      3,
      4,
      5,
      6,
      7,
    ]);
  });

  test('never gives a side branch the current branch color', () {
    final graph = buildCommitGraph([
      for (var i = 0; i < 20; i++) ...[
        _node('m$i', 'm${i + 1} s$i'),
        _node('s$i', 'm${i + 1}'),
      ],
      _node('m20'),
    ], headId: 'm0');
    for (final row in graph) {
      expect(row.colorIndex == 0, row.lane == 0);
    }
  });

  test('traces every parent edge through random histories, with the '
      'workspace lane removed again', () {
    for (var seed = 0; seed < 2000; seed++) {
      final random = Random(seed);
      final count = 3 + random.nextInt(22);
      final nodes = [
        for (var i = 0; i < count; i++)
          CommitGraphNode(
            oid: '$i',
            parents: {
              for (var p = random.nextInt(5) == 0 ? 2 : 1; p > 0; p--)
                if (i + 1 < count)
                  '${min(count - 1, i + 1 + random.nextInt(4))}',
            }.toList(),
          ),
      ];
      final headId = '${random.nextInt(count)}';
      for (final graph in [
        buildCommitGraph(nodes, headId: headId),
        // Hiding the workspace row must leave a consistent graph.
        buildCommitGraph(
          nodes,
          headId: headId,
          hasWorkspaceNode: true,
        ).map(removeCommitGraphWorkspaceLane).toList(),
      ]) {
        expect(graph.any((row) => row.hasWorkspaceNode), isFalse);
        var open = <int, Set<(String, String)>>{};
        final edges = <(String, String)>{};
        for (var i = 0; i < count; i++) {
          final row = graph[i];
          final node = nodes[i];
          expect(
            {for (final edge in row.incoming) ...open[edge.lane]!},
            edges.where((edge) => edge.$2 == node.oid).toSet(),
            reason: 'seed $seed, row $i',
          );
          final next = <int, Set<(String, String)>>{};
          for (final rail in row.rails) {
            expect(next, isNot(contains(rail.toLane)));
            next[rail.toLane] = {...open[rail.fromLane]!};
          }
          // Every open path must be drawn, with none appearing from nowhere.
          expect({
            for (final rail in row.rails) rail.fromLane,
            for (final edge in row.incoming) edge.lane,
          }, open.keys.toSet());
          for (var k = 0; k < node.parents.length; k++) {
            final edge = (node.oid, node.parents[k]);
            edges.add(edge);
            next.putIfAbsent(row.parents[k].lane, () => {}).add(edge);
          }
          open = next;
        }
      }
    }
  });

  group('painting', () {
    /// Renders [nodes] and returns a probe for graph-column colors, addressed
    /// by row, lane and vertical fraction of that row.
    /// 中文：渲染提交图，并返回按行、车道和行内高度比例取色的函数。
    Future<Color Function(int row, double lane, double fraction)> paint(
      WidgetTester tester,
      List<CommitGraphNode> nodes, {
      double width = 600,
    }) async {
      await tester.binding.setSurfaceSize(Size(width, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final graph = buildCommitGraph(nodes, headId: nodes.first.oid);
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGitDesktopTheme(Brightness.light),
          home: RepaintBoundary(
            key: boundary,
            child: Scaffold(
              body: RepositoryHistoryPane(
                repository: RepositoryViewData(
                  name: 'example',
                  path: '/tmp/example',
                  currentBranch: 'main',
                  commits: [
                    for (var i = 0; i < nodes.length; i++)
                      CommitViewData(
                        oid: nodes[i].oid,
                        shortOid: nodes[i].oid,
                        subject: nodes[i].oid,
                        author: 'tester',
                        relativeDate: '今天',
                        parents: nodes[i].parents,
                        graph: graph[i],
                      ),
                  ],
                ),
                onSelected: (_) {},
                includeUncommittedChanges: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final image = (await tester.runAsync(
        () =>
            (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(),
      ))!;
      addTearDown(image.dispose);
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final canvases = find.byKey(
        const ValueKey<String>('commit-graph-canvas'),
      );
      return (row, lane, fraction) {
        final rect = tester.getRect(canvases.at(row));
        final x = (rect.left + 8 + lane * 11).floor();
        final y = (rect.top + rect.height * fraction).floor();
        final offset = (y * image.width + x) * 4;
        return Color.fromARGB(
          bytes.getUint8(offset + 3),
          bytes.getUint8(offset),
          bytes.getUint8(offset + 1),
          bytes.getUint8(offset + 2),
        );
      };
    }

    testWidgets('does not join unrelated commits in the folded column', (
      tester,
    ) async {
      final colorAt = await paint(tester, [
        for (var i = 0; i < 11; i++)
          CommitGraphNode(oid: 'tip-$i', parents: ['base-$i']),
        for (var i = 0; i < 11; i++) CommitGraphNode(oid: 'base-$i'),
      ]);
      final background = colorAt(0, 7, .5);
      for (var row = 7; row <= 10; row++) {
        expect(colorAt(row, 7, .05), background, reason: 'row $row top');
        expect(colorAt(row, 7, .95), background, reason: 'row $row bottom');
        expect(colorAt(row, 7, .5), background, reason: 'row $row is hollow');
      }
      expect(colorAt(11, 7, .5), isNot(background), reason: 'more marker');
      expect(colorAt(7, 6, .95), isNot(background), reason: 'visible rail');
    });

    testWidgets('reveals folded lanes as the window or column widens', (
      tester,
    ) async {
      final nodes = [
        for (var i = 0; i < 14; i++)
          CommitGraphNode(oid: 'tip-$i', parents: const ['base']),
        const CommitGraphNode(oid: 'base'),
      ];
      final canvas = find.byKey(const ValueKey<String>('commit-graph-canvas'));
      final hint = find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip && (widget.message?.contains('条分支线未显示') ?? false),
      );

      await paint(tester, nodes);
      expect(tester.getSize(canvas.first).width, 96);
      expect(hint, findsWidgets);

      // Dragging the divider in the same window makes room for every lane.
      await tester.drag(
        find.bySemanticsLabel('调整图表列宽度').first,
        const Offset(90, 0),
      );
      await tester.pump();
      expect(tester.getSize(canvas.first).width, greaterThan(158));
      expect(hint, findsNothing);

      // A wide window needs no manual resizing.
      await tester.pumpWidget(const SizedBox());
      final colorAt = await paint(tester, nodes, width: 1000);
      expect(tester.getSize(canvas.first).width, 158);
      expect(hint, findsNothing);
      expect(colorAt(13, 13, .5), isNot(colorAt(0, 13, .5)));
    });

    testWidgets('joins several branches without cutting any of them', (
      tester,
    ) async {
      final colorAt = await paint(tester, [
        _node('main', 'base'),
        for (var i = 0; i < 5; i++) _node('side-$i', 'base'),
        _node('base'),
      ]);
      final background = colorAt(0, 6, .5);
      // Each branch reaches its turn, and the bundle is solid near the node.
      for (var lane = 1; lane <= 5; lane++) {
        expect(colorAt(6, lane.toDouble(), .1), isNot(background));
        expect(
          colorAt(6, lane - .25, .5 - (1 / 3) * (lane - .25) / lane),
          isNot(background),
          reason: 'lane $lane after its turn',
        );
      }
    });

    testWidgets('leaves a gap where a merge crosses other paths', (
      tester,
    ) async {
      final colorAt = await paint(tester, [
        _node('r0', 'r1 m0'),
        _node('r1', 'r2 m1'),
        _node('r2', 'r3 m2'),
        for (final oid in ['r3', 'm0', 'm1', 'm2']) _node(oid),
      ]);
      final background = colorAt(0, 6, .5);
      final rail = colorAt(2, 1, .1);
      // The merge to lane 3 crosses lane 1 a third of the way down its bend.
      expect(rail, isNot(background));
      expect(colorAt(2, 1, .9), rail);
      expect(colorAt(2, 1, .5 + 1 / 9), isNot(rail));
      expect([
        for (var y = .5; y < .8; y += .04) colorAt(2, 1, y),
      ], contains(background));
    });
  });
}
