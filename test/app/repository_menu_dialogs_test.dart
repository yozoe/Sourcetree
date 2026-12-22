import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/git_desktop_app.dart';
import 'package:git_desktop/src/app/git_desktop_theme.dart';
import 'package:git_desktop/src/app/repository_push_dialog.dart';
import 'package:git_desktop/src/app/repository_session.dart';
import 'package:git_desktop/src/app/repository_view_mapper.dart';
import 'package:git_desktop/src/git/git.dart';
import 'package:git_desktop/src/presentation/presentation.dart';

import '../support/git_test_repository.dart';

void main() {
  /// Opens [dialog] and returns a reader for the value it was closed with.
  /// 中文：打开对话框，并返回读取其关闭结果的函数。
  Future<Object? Function()> show(WidgetTester tester, Widget dialog) async {
    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Object? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGitDesktopTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('打开'),
              onPressed: () async => result = await showDialog<Object>(
                context: context,
                builder: (_) => dialog,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Future<Object? Function()> showPull(
    WidgetTester tester, {
    required List<String> branches,
    String? upstreamBranch,
  }) => show(
    tester,
    PullDialog(
      remoteNames: const ['origin'],
      branchesByRemote: {'origin': branches},
      selectedRemote: 'origin',
      upstreamRemote: upstreamBranch == null ? null : 'origin',
      upstreamBranch: upstreamBranch,
      localBranch: 'topic',
      remoteUrl: null,
    ),
  );

  final confirm = find.widgetWithText(FilledButton, '确定');

  for (final (upstream, expected) in [
    ('release', 'release'),
    (null, 'topic'),
  ]) {
    testWidgets('pull defaults to $expected with upstream $upstream', (
      tester,
    ) async {
      final result = await showPull(
        tester,
        branches: ['aaa', 'release', 'topic'],
        upstreamBranch: upstream,
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect((result()! as GitPullOptions).remoteBranch, expected);
    });
  }

  testWidgets('pull requires a choice when no branch matches', (tester) async {
    final result = await showPull(tester, branches: ['aaa', 'release']);
    expect(find.text('请选择'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.tap(find.text('请选择'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.tap(find.text('release').last);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect((result()! as GitPullOptions).remoteBranch, 'release');
  });

  group('branch and tag panels', () {
    final signature = GitSignature(
      name: 'tester',
      email: 'tester@example.invalid',
      when: DateTime.utc(2026),
    );
    final head = 'a' * 40;
    final older = 'abcd${'0' * 36}';
    GitCommit commit(String objectId, String subject) => GitCommit(
      objectId: objectId,
      parentIds: const [],
      author: signature,
      committer: signature,
      subject: subject,
      body: '',
    );
    final session = RepositorySessionState(
      phase: RepositorySessionPhase.ready,
      status: GitStatusSnapshot(
        branch: GitBranchStatus(objectId: head, head: 'main'),
        entries: const [],
      ),
      localBranches: [GitLocalBranch(name: 'main', objectId: head)],
      remoteNames: const ['origin', 'mirror'],
      tags: [
        GitTag(
          name: 'v1',
          targetObjectId: older,
          targetObjectType: 'commit',
          isAnnotated: false,
        ),
      ],
      commits: [commit(head, 'Head commit'), commit(older, 'Older commit')],
    );
    Finder key(String value) => find.byKey(ValueKey<String>(value));
    bool enabled(WidgetTester tester, String value) =>
        tester.widget<FilledButton>(key(value)).onPressed != null;
    Future<void> type(WidgetTester tester, String field, String text) async {
      await tester.enterText(key(field), text);
      await tester.pumpAndSettle();
    }

    testWidgets('creates a branch from the working-copy parent', (
      tester,
    ) async {
      final result = await show(tester, BranchManagerDialog(session: session));
      expect(enabled(tester, 'branch-manager-create'), isFalse);
      await type(tester, 'branch-manager-name', 'main');
      expect(find.text('分支 main 已存在。'), findsOneWidget);
      expect(enabled(tester, 'branch-manager-create'), isFalse);

      await type(tester, 'branch-manager-name', 'topic');
      await tester.tap(key('branch-manager-create'));
      await tester.pumpAndSettle();
      final created = result()! as BranchManagerResult;
      expect(created.branchName, 'topic');
      expect(created.sourceCommitId, isNull);
      expect(created.checkout, isTrue);
    });

    testWidgets('resolves a typed commit id for a new branch', (tester) async {
      final result = await show(tester, BranchManagerDialog(session: session));
      await type(tester, 'branch-manager-name', 'topic');
      await type(tester, 'commit-source-id', 'beef');
      expect(enabled(tester, 'branch-manager-create'), isFalse);
      await type(tester, 'commit-source-id', 'ABCD');
      expect(find.text('Older commit'), findsOneWidget);
      await tester.tap(key('branch-manager-create'));
      await tester.pumpAndSettle();
      expect((result()! as BranchManagerResult).sourceCommitId, older);
    });

    testWidgets('tags the working-copy parent by default', (tester) async {
      final result = await show(tester, TagDialog(session: session));
      await type(tester, 'tag-dialog-name', 'v1');
      expect(find.text('标签 v1 已存在。'), findsOneWidget);
      expect(enabled(tester, 'tag-dialog-create'), isFalse);

      await type(tester, 'tag-dialog-name', 'v2');
      await tester.tap(key('tag-dialog-push'));
      await tester.pumpAndSettle();
      await tester.tap(key('tag-dialog-create'));
      await tester.pumpAndSettle();
      final options = (result()! as CreateTagDialogResult).options;
      expect(options.name, 'v2');
      expect(options.objectId, head);
      expect(options.pushRemoteName, 'origin');
    });

    testWidgets('preselects the commit a tag was requested for', (
      tester,
    ) async {
      final result = await show(
        tester,
        TagDialog(session: session, initialCommitId: older),
      );
      await type(tester, 'tag-dialog-name', 'v2');
      await tester.tap(key('tag-dialog-create'));
      await tester.pumpAndSettle();
      final options = (result()! as CreateTagDialogResult).options;
      expect(options.objectId, older);
      expect(options.pushRemoteName, isNull);
    });

    for (final (name, dialog) in [
      ('branch', BranchManagerDialog(session: session)),
      ('tag', TagDialog(session: session)),
    ]) {
      testWidgets('$name panel fits a small window with large text', (
        tester,
      ) async {
        await show(
          tester,
          MediaQuery(
            data: const MediaQueryData(
              size: Size(420, 420),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Center(
              child: SizedBox(width: 420, height: 420, child: dialog),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('取消'), findsOneWidget);
      });
    }
  });

  testWidgets('interactive rebase drops a commit exactly where requested', (
    tester,
  ) async {
    await show(
      tester,
      const InteractiveRebaseDialog(
        branchName: 'main',
        upstreamCommit: CommitViewData(
          oid: 'base',
          shortOid: 'base',
          subject: 'Base',
          author: 'tester',
          relativeDate: '今天',
        ),
        initialInstructions: [
          GitInteractiveRebaseInstruction(objectId: 'aaaaaaaaaa', subject: 'A'),
          GitInteractiveRebaseInstruction(objectId: 'bbbbbbbbbb', subject: 'B'),
          GitInteractiveRebaseInstruction(objectId: 'cccccccccc', subject: 'C'),
        ],
      ),
    );
    List<String> order() {
      final subjects = ['A', 'B', 'C'];
      double top(String subject) =>
          tester.getTopLeft(find.textContaining(RegExp('^$subject\$'))).dy;
      return subjects..sort((a, b) => top(a).compareTo(top(b)));
    }

    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    expect(order(), ['B', 'A', 'C']);
    list.onReorderItem!(2, 0);
    await tester.pumpAndSettle();
    expect(order(), ['C', 'B', 'A']);

    // A real drag guards the framework's index convention as well.
    final handles = find.byType(ReorderableDragStartListener);
    final rowHeight =
        tester.getCenter(handles.at(1)).dy - tester.getCenter(handles.at(0)).dy;
    final gesture = await tester.startGesture(tester.getCenter(handles.at(0)));
    await tester.pump(const Duration(milliseconds: 50));
    for (var step = 0; step < 12; step++) {
      await gesture.moveBy(Offset(0, rowHeight / 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(order(), ['B', 'C', 'A']);
  });

  testWidgets('revision push returns the selected commit and destination', (
    tester,
  ) async {
    final result = await show(
      tester,
      const PushRevisionDialog(
        objectId: 'abcdef',
        shortObjectId: 'abc',
        subject: 'Subject',
        remoteNames: ['fork', 'origin'],
        upstream: 'fork/release/v2',
        localBranch: 'topic',
      ),
    );
    final submit = find.widgetWithText(FilledButton, '推送');
    expect(find.textContaining('之后的提交不会推送'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' ');
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'release/v2');
    await tester.pump();

    await tester.tap(find.text('fork'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('origin').last);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final options = result()! as GitPushRevisionOptions;
    expect(options.objectId, 'abcdef');
    expect(options.remoteName, 'origin');
    expect(options.remoteBranch, 'topic');
  });

  testWidgets('disables patch export for a merge commit', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: const RepositoryOverviewViewData.ready(
            RepositoryViewData(
              name: 'example',
              path: '/tmp/example',
              currentBranch: 'main',
              commits: [
                CommitViewData(
                  oid: 'merge',
                  shortOid: 'merge',
                  subject: 'Merge subject',
                  author: 'tester',
                  relativeDate: '今天',
                  parents: ['one', 'two'],
                ),
              ],
            ),
          ),
          callbacks: RepositoryOverviewCallbacks(
            onCommitContextAction: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merge subject').first, buttons: 2);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PopupMenuItem<RepositoryCommitContextAction>>(
            find.widgetWithText(
              PopupMenuItem<RepositoryCommitContextAction>,
              '创建补丁…',
            ),
          )
          .enabled,
      isFalse,
    );
  });

  for (final (command, name, warning) in [
    ('rebase', '变基', '未提交修改'),
    ('cherry-pick', '遴选', '已暂存的改动'),
  ]) {
    testWidgets('confirms what aborting a $command discards', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GitDesktopApp(isWorkspaceWindow: true),
        ),
      );
      late GitTestRepository repository;
      await tester.runAsync(() async {
        repository = await GitTestRepository.create();
        await repository.writeFile('a.txt', 'base\n');
        await repository.commit('Base');
        await repository.runGit(['switch', '-c', 'feature']);
        await repository.writeFile('a.txt', 'feature\n');
        await repository.commit('Feature');
        await repository.runGit(['switch', 'main']);
        await repository.writeFile('a.txt', 'main\n');
        await repository.commit('Main');
        await repository.runGit([command, 'feature'], throwOnError: false);
        await container
            .read(repositorySessionProvider.notifier)
            .openRepository(repository.workingDirectory.path);
      });
      addTearDown(() => tester.runAsync(repository.dispose));
      await tester.pumpAndSettle();

      final operation = container
          .read(repositorySessionProvider)
          .operationState;
      expect(operation, isNot(GitRepositoryOperationState.none));
      await tester.tap(find.widgetWithText(OutlinedButton, '放弃$name'));
      await tester.pumpAndSettle();
      // The prompt was opened from the real async zone and resumes there.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.textContaining('丢失且无法恢复'), findsOneWidget);
      expect(find.textContaining(warning), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(
        container.read(repositorySessionProvider).operationState,
        operation,
      );
    });
  }

  for (final clipboardWorks in [true, false]) {
    testWidgets('copies a remote URL, clipboard works: $clipboardWorks', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (!clipboardWorks) throw PlatformException(code: 'unavailable');
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GitDesktopApp(isWorkspaceWindow: true),
        ),
      );
      late GitTestRepository repository;
      await tester.runAsync(() async {
        repository = await GitTestRepository.create();
        await repository.runGit([
          'remote',
          'add',
          'origin',
          'https://alice:secret@example.invalid/a.git',
        ]);
        await container
            .read(repositorySessionProvider.notifier)
            .openRepository(repository.workingDirectory.path);
      });
      addTearDown(() => tester.runAsync(repository.dispose));
      await tester.pumpAndSettle();

      await tester.tap(find.text('origin'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制远端地址'));
      await tester.pumpAndSettle();

      expect(copied, clipboardWorks ? 'https://example.invalid/a.git' : null);
      expect(
        find.text(clipboardWorks ? '已复制 origin 的地址。' : '无法复制 origin 的地址，请重试。'),
        findsOneWidget,
      );
    });
  }

  testWidgets('the refresh menu action runs once while Git is being read', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var refreshes = 0;
    final container = ProviderContainer(
      overrides: [
        repositoryRefreshHookForTestingProvider.overrideWithValue(
          () async => refreshes++,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const GitDesktopApp(isWorkspaceWindow: true),
      ),
    );
    const channel = MethodChannel('com.yeknom.git_desktop/window');
    Future<void> sendRefresh() =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            const MethodCall('workspaceAction', {'action': 'refresh'}),
          ),
          (_) {},
        );
    late GitTestRepository repository;
    await tester.runAsync(() async {
      repository = await GitTestRepository.create();
      await repository.writeFile('a.txt', 'base\n');
      await repository.commit('Base');
      await container
          .read(repositorySessionProvider.notifier)
          .openRepository(repository.workingDirectory.path);
      await repository.writeFile('a.txt', 'changed\n');

      final first = sendRefresh();
      while (container.read(repositorySessionProvider).phase !=
          RepositorySessionPhase.loading) {
        await Future<void>.delayed(Duration.zero);
      }
      await sendRefresh();
      expect(refreshes, 1);
      await first;
      expect(
        container.read(repositorySessionProvider).status!.displayEntries,
        hasLength(1),
      );

      await sendRefresh();
      expect(refreshes, 2);
    });
    addTearDown(() => tester.runAsync(repository.dispose));
    await tester.pumpAndSettle();
  });

  testWidgets('pushes a branch that is not checked out from its menu', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const GitDesktopApp(isWorkspaceWindow: true),
      ),
    );
    late GitTestRepository repository;
    late String topic;
    String remoteTopic() => container
        .read(repositorySessionProvider)
        .remoteBranches
        .singleWhere((branch) => branch.name == 'origin/topic')
        .objectId;
    await tester.runAsync(() async {
      repository = await GitTestRepository.create();
      await repository.writeFile('a.txt', 'base\n');
      await repository.commit('Base');
      await repository.createBareOrigin();
      await repository.runGit(['push', '--set-upstream', 'origin', 'main']);
      await repository.runGit(['switch', '--create', 'topic']);
      await repository.runGit(['push', '--set-upstream', 'origin', 'topic']);
      await repository.writeFile('topic.txt', 'topic\n');
      topic = await repository.commit('Topic');
      await repository.runGit(['switch', 'main']);
      await container
          .read(repositorySessionProvider.notifier)
          .openRepository(repository.workingDirectory.path);
    });
    addTearDown(() => tester.runAsync(repository.dispose));
    await tester.pumpAndSettle();
    expect(remoteTopic(), isNot(topic));

    await tester.tap(find.text('topic').first, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    // Real Git runs outside fake time: alternate real waits with frames until
    // [done] holds, and name the stalled step instead of a later mismatch.
    Future<void> waitFor(String step, bool Function() done) async {
      final clock = Stopwatch()..start();
      while (!done()) {
        if (clock.elapsed > const Duration(seconds: 30)) {
          fail('Timed out after 30s waiting for: $step');
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    await tester.tap(find.text('推送此分支…'));
    final submit = find.widgetWithText(FilledButton, '推送');
    await waitFor('the push panel to open', () => submit.evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    bool checked(String name) => tester
        .widget<Checkbox>(
          find.byWidgetPredicate(
            (w) => w is Checkbox && w.semanticLabel == '推送分支 $name',
          ),
        )
        .value!;
    expect(checked('topic'), isTrue);
    expect(checked('main'), isFalse);

    await tester.tap(submit);
    bool settled() {
      final state = container.read(repositorySessionProvider);
      return !state.isPushRunning &&
          state.phase == RepositorySessionPhase.ready &&
          remoteTopic() == topic;
    }

    await waitFor('git push to update origin/topic', settled);
    expect(remoteTopic(), topic);
    expect(
      container.read(repositorySessionProvider).status!.branch.head,
      'main',
    );
    // Unmount first, then let the snack bar and process-tracking timers end.
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  });

  group('confirmed file actions', () {
    late GitTestRepository repository;
    late ProviderContainer container;

    Future<void> openWorkspace(
      WidgetTester tester,
      Future<void> Function() prepare,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GitDesktopApp(isWorkspaceWindow: true),
        ),
      );
      await tester.runAsync(() async {
        repository = await GitTestRepository.create();
        await prepare();
        await container
            .read(repositorySessionProvider.notifier)
            .openRepository(repository.workingDirectory.path);
      });
      addTearDown(() => tester.runAsync(repository.dispose));
      await tester.pumpAndSettle();
    }

    RepositorySessionState session() =>
        container.read(repositorySessionProvider);
    File file() => File('${repository.workingDirectory.path}/a.txt');
    RepositoryOverviewCallbacks overview(WidgetTester tester) => tester
        .widget<RepositoryOverview>(find.byType(RepositoryOverview))
        .callbacks;

    Future<void> waitFor(
      WidgetTester tester,
      String step,
      bool Function() done,
    ) async {
      final clock = Stopwatch()..start();
      while (!done()) {
        if (clock.elapsed > const Duration(seconds: 20)) {
          fail('Timed out waiting for: $step');
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('choosing a conflict side needs confirmation', (tester) async {
      await openWorkspace(tester, () async {
        await repository.writeFile('a.txt', 'base\n');
        await repository.commit('Base');
        await repository.runGit(['switch', '--create', 'topic']);
        await repository.writeFile('a.txt', 'topic\n');
        await repository.commit('Topic');
        await repository.runGit(['switch', 'main']);
        await repository.writeFile('a.txt', 'main\n');
        await repository.commit('Main');
        await repository.runGit(['merge', 'topic'], throwOnError: false);
        await repository.writeFile('a.txt', 'merged by hand\n');
      });
      final change = mapRepositoryOverview(
        session(),
      ).repository!.changes.single;
      void choose() => overview(tester).onConflictAction!(
        change,
        RepositoryConflictAction.useOurs,
      );

      choose();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
      expect(file().readAsStringSync(), 'merged by hand\n');
      expect(session().status!.conflictedEntries, hasLength(1));

      choose();
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('confirm-conflict-overwrite')),
      );
      await waitFor(
        tester,
        'the conflict to be resolved',
        () => session().status!.conflictedEntries.isEmpty,
      );
      expect(file().readAsStringSync(), 'main\n');
      await close(tester);
    });

    testWidgets('a hunk discard is dropped when the file changes behind it', (
      tester,
    ) async {
      String body(Set<int> edited, {bool inserted = false}) => [
        if (inserted) 'inserted',
        for (var line = 1; line <= 40; line++)
          edited.contains(line) ? 'edit $line' : 'line $line',
        '',
      ].join('\n');
      await openWorkspace(tester, () async {
        await repository.writeFile('a.txt', body({}));
        await repository.commit('Base');
        await repository.writeFile('a.txt', body({20, 36}));
      });
      final controller = container.read(repositorySessionProvider.notifier);
      final change = mapRepositoryOverview(
        session(),
      ).repository!.changes.single;
      await tester.runAsync(() => controller.selectChange(change));
      await tester.pumpAndSettle();
      expect(session().diff, isNotNull);

      overview(tester).onDiffHunkAction!(RepositoryDiffHunkAction.discard, 1);
      await tester.pumpAndSettle();
      // A new first hunk makes index 1 point at a different edit.
      final next = body({20, 36}, inserted: true);
      await tester.runAsync(() async {
        await file().writeAsString(next);
        await controller.selectChange(change);
      });
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '放弃区块'));
      await waitFor(
        tester,
        'the refusal message',
        () => find.textContaining('区块或文件状态已变化').evaluate().isNotEmpty,
      );
      expect(file().readAsStringSync(), next);
      await close(tester);
    });
  });
}
