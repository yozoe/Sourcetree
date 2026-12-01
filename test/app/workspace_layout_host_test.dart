import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/workspace_layout_host.dart';
import 'package:git_desktop/src/presentation/presentation.dart';

const _windowChannel = MethodChannel('com.yeknom.git_desktop/window');
const _overview = RepositoryOverview(
  data: RepositoryOverviewViewData.ready(
    RepositoryViewData(
      name: 'example',
      path: '/example',
      currentBranch: 'main',
      selectedCommit: CommitDetailsViewData(
        oid: 'commit',
        subject: 'A commit',
        author: 'Author',
        authoredAt: '2026-11-11',
      ),
      commitChanges: [
        CommitFileViewData(path: 'file', kind: RepositoryChangeKind.modified),
      ],
    ),
  ),
);

/// Builds a new host around the same workbench, as on a window reopen.
/// 中文：为同一工作台构建新宿主，模拟重开窗口。
Widget _workspace(String path) => MaterialApp(
  home: WorkspaceLayoutHost(repositoryPath: path, child: _overview),
);

void main() {
  testWidgets('restores dragged navigation, history and file dividers', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1500, 900));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final saved = <String, Map<String, double>>{};
    var writes = 0;
    addTearDown(() async {
      messenger.setMockMethodCallHandler(_windowChannel, null);
      await tester.binding.setSurfaceSize(null);
    });
    messenger.setMockMethodCallHandler(_windowChannel, (call) async {
      final path = call.arguments['repositoryPath'] as String;
      final layout = saved.putIfAbsent(path, () => {});
      if (call.method == 'readWorkspaceLayout') return layout;
      expect(call.method, 'saveWorkspaceLayout');
      writes++;
      layout.addAll((call.arguments['changes'] as Map).cast<String, double>());
      return null;
    });

    final navigation = find.bySemanticsLabel('调整引用导航宽度');
    final graph = find.bySemanticsLabel('表头调整图表列宽度');
    final files = find.bySemanticsLabel('调整提交文件列表宽度');

    await tester.pumpWidget(_workspace('/example'));
    await tester.pumpAndSettle();
    final defaultNavigation = tester.getCenter(navigation).dx;
    await tester.drag(navigation, const Offset(30, 0));
    await tester.pump();
    await tester.drag(graph, const Offset(-24, 0));
    await tester.pump();
    await tester.drag(files, const Offset(20, 0));
    await tester.pump();

    expect(tester.getCenter(navigation).dx, greaterThan(defaultNavigation));
    expect(writes, 0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(writes, 1);
    expect(
      saved['/example']!.keys,
      containsAll(['navigationWidth', 'historyGraph', 'commitFilesWidth']),
    );
    final resized = [
      for (final handle in [navigation, graph, files])
        tester.getCenter(handle).dx,
    ];
    expect(resized.first, greaterThan(defaultNavigation));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_workspace('/example'));
    await tester.pumpAndSettle();
    for (final (index, handle) in [navigation, graph, files].indexed) {
      expect(tester.getCenter(handle).dx, closeTo(resized[index], .01));
    }
    await tester.pumpWidget(_workspace('/other'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(navigation).dx, defaultNavigation);
  });

  testWidgets('ignores a late preference read after the repository changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final firstRead = Completer<Map<String, double>>();
    addTearDown(() async {
      messenger.setMockMethodCallHandler(_windowChannel, null);
      await tester.binding.setSurfaceSize(null);
    });
    messenger.setMockMethodCallHandler(_windowChannel, (call) async {
      return call.arguments['repositoryPath'] == '/example'
          ? firstRead.future
          : {'navigationWidth': 260.0};
    });
    final navigation = find.bySemanticsLabel('调整引用导航宽度');

    await tester.pumpWidget(_workspace('/example'));
    await tester.pump();
    await tester.pumpWidget(_workspace('/other'));
    await tester.pumpAndSettle();
    final otherPosition = tester.getCenter(navigation).dx;
    firstRead.complete({'navigationWidth': 300.0});
    await tester.pumpAndSettle();
    expect(tester.getCenter(navigation).dx, otherPosition);
  });
}
