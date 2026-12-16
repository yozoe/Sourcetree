import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/git_desktop_theme.dart';
import 'package:git_desktop/src/app/repository_push_dialog.dart';
import 'package:git_desktop/src/git/git.dart';

void main() {
  final branches = [
    for (var i = 0; i < 18; i++)
      GitLocalBranch(name: 'branch-$i', objectId: 'abc'),
    const GitLocalBranch(
      name: 'topic',
      objectId: 'abc',
      upstream: 'origin/releases/stable',
    ),
  ];
  Future<void> openDialog(
    WidgetTester tester,
    GitBranchStatus head, {
    String? initialBranch,
    ValueChanged<GitPushOptions?>? returned,
    Size size = const Size(720, 560),
    double scale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildGitDesktopTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('打开'),
              onPressed: () async {
                final options = await showDialog<GitPushOptions>(
                  context: context,
                  builder: (_) => RepositoryPushDialog(
                    localBranches: branches,
                    head: head,
                    initialBranch: initialBranch,
                    remoteNames: const ['origin', 'fork'],
                    remoteBranchesByRemote: const {},
                    selectedRemote: 'origin',
                    initialRemoteUrl: 'remote',
                    onRemoteChanged: (_) async => 'other remote',
                  ),
                );
                returned?.call(options);
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  Finder check(String name) =>
      find.byWidgetPredicate((w) => w is Checkbox && w.semanticLabel == name);
  final submit = find.widgetWithText(FilledButton, '推送');
  test('resolves a tracking ref against complete configured remote names', () {
    expect(
      pushTrackingRemote('team/fork/release/v2', ['origin', 'team/fork']),
      'team/fork',
    );
    expect(
      pushTrackingRemote('team/fork/release/v2', ['team', 'team/fork']),
      isNull,
    );
  });
  testWidgets('preselects the right-clicked branch above HEAD', (tester) async {
    GitPushOptions? result;
    await openDialog(
      tester,
      const GitBranchStatus(head: 'branch-3'),
      initialBranch: 'topic',
      returned: (value) => result = value,
    );
    final top = tester.getTopLeft(check('推送分支 topic')).dy;
    expect(top, lessThan(tester.getTopLeft(check('推送分支 branch-3')).dy));
    expect(
      tester.getTopLeft(check('推送分支 branch-3')).dy,
      lessThan(tester.getTopLeft(check('推送分支 branch-0')).dy),
    );
    expect(tester.widget<Checkbox>(check('推送分支 topic')).value, true);
    expect(tester.widget<Checkbox>(check('推送分支 branch-3')).value, false);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(result!.branches.single.localBranch, 'topic');
    expect(result!.branches.single.remoteBranch, 'releases/stable');
  });
  testWidgets(
    'preselects only HEAD in the first visible row with its upstream',
    (tester) async {
      GitPushOptions? result;
      await openDialog(
        tester,
        const GitBranchStatus(head: 'topic'),
        returned: (value) => result = value,
      );
      expect(
        tester.getTopLeft(check('推送分支 topic')).dy,
        lessThan(tester.getTopLeft(check('推送分支 branch-0')).dy),
      );
      expect(tester.widget<Checkbox>(check('推送分支 topic')).value, true);
      expect(tester.widget<Checkbox>(check('全选分支')).value, null);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'releases/stable',
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(result!.branches.single.localBranch, 'topic');
      expect(result!.branches.single.remoteBranch, 'releases/stable');
      expect(result!.branches.single.trackRemote, true);
      expect(result!.pushTags, false);
    },
  );
  testWidgets(
    'changing remote keeps manual selection and uses matching destinations',
    (tester) async {
      GitPushOptions? result;
      await openDialog(
        tester,
        const GitBranchStatus(head: 'topic'),
        returned: (value) => result = value,
      );
      await tester.tap(check('推送分支 topic'));
      await tester.tap(check('推送分支 branch-0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('origin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('fork').last);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(result!.remoteName, 'fork');
      expect(result!.branches.single.localBranch, 'branch-0');
      expect(result!.branches.single.remoteBranch, 'branch-0');
      expect(result!.branches.single.trackRemote, false);
    },
  );
  testWidgets(
    'header toggles all branches and tags can be pushed separately in a short window',
    (tester) async {
      GitPushOptions? result;
      await openDialog(
        tester,
        const GitBranchStatus(head: 'topic'),
        size: const Size(634, 393),
        returned: (value) => result = value,
      );
      await tester.tap(check('全选分支'));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(check('全选分支')).value, true);
      await tester.tap(check('全选分支'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);
      await tester.tap(find.text('推送所有标签'));
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(result!.branches, isEmpty);
      expect(result!.pushTags, true);
    },
  );

  for (final head in [
    const GitBranchStatus(isDetached: true),
    const GitBranchStatus(isUnborn: true, head: 'topic'),
    const GitBranchStatus(head: 'not-in-refs'),
  ]) {
    testWidgets(
      'no inferred selection for ${head.head}, detached=${head.isDetached}',
      (tester) async {
        await openDialog(tester, head, size: const Size(480, 400), scale: 2);
        expect(tester.widget<Checkbox>(check('全选分支')).value, false);
        expect(tester.widget<FilledButton>(submit).onPressed, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
