import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:git_desktop/src/app/git_askpass_prompt_coordinator.dart';
import 'package:git_desktop/src/app/git_desktop_app.dart';
import 'package:git_desktop/src/app/repository_push_dialog.dart';
import 'package:git_desktop/src/app/repository_session.dart';
import 'package:git_desktop/src/git/git.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/git_test_repository.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// 中文：持续刷新界面，直到真实 Git 或 helper 进程产生预期结果；超时则测试失败。
  ///
  /// English: Pumps until real Git or helper processes produce the expected
  /// result, failing the test after a bounded wait.
  Future<void> pumpUntil(
    WidgetTester tester,
    String description,
    bool Function() condition,
  ) async {
    final stopwatch = Stopwatch()..start();
    while (!condition()) {
      if (stopwatch.elapsed > const Duration(seconds: 15)) {
        fail('Timed out waiting for $description.');
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  testWidgets(
    'macOS workspace stages, commits, creates a branch and pushes through UI',
    (tester) async {
      final source = await GitTestRepository.create();
      addTearDown(source.dispose);
      await source.writeFile('README.md', '# Git Desktop\n');
      await source.commit('Initial commit');
      final origin = await source.createBareOrigin();
      await source.runGit(['push', '--set-upstream', 'origin', 'main']);

      final target = await GitTestRepository.cloneFrom(origin);
      addTearDown(target.dispose);
      await target.writeFile('workflow.md', 'validated by macOS UI E2E\n');

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GitDesktopApp(isWorkspaceWindow: true),
        ),
      );
      final controller = container.read(repositorySessionProvider.notifier);
      await controller.openRepository(target.workingDirectory.path);
      await tester.pumpAndSettle();

      RepositorySessionState session() =>
          container.read(repositorySessionProvider);
      bool isReady() => session().phase == RepositorySessionPhase.ready;

      await tester.tap(find.text('未提交的更改'));
      final stage = find.byTooltip('暂存 workflow.md');
      await pumpUntil(
        tester,
        'the uncommitted file',
        () => stage.evaluate().isNotEmpty,
      );
      await tester.tap(stage);
      await pumpUntil(
        tester,
        'the staged file',
        () => session().status!.stagedEntries.length == 1,
      );

      await tester.tap(find.byTooltip('提交'));
      await tester.pumpAndSettle();
      final commitDialog = find.byType(AlertDialog);
      expect(find.text('提交工作区改动'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: commitDialog, matching: find.byType(TextFormField)),
        'Validate macOS UI workflow',
      );
      await tester.tap(
        find.descendant(
          of: commitDialog,
          matching: find.widgetWithText(FilledButton, '提交'),
        ),
      );
      await pumpUntil(
        tester,
        'the new commit',
        () =>
            isReady() &&
            session().commits.first.subject == 'Validate macOS UI workflow',
      );
      expect(session().status!.branch.ahead, 1);

      await tester.tap(find.byTooltip('分支'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('branch-manager-name')),
        'feature/macos-e2e',
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, '检出新分支'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('branch-manager-create')),
      );
      await pumpUntil(
        tester,
        'the new branch',
        () =>
            isReady() &&
            session().localBranches.any(
              (branch) => branch.name == 'feature/macos-e2e',
            ),
      );
      expect(
        (await target.runGit([
          'branch',
          '--show-current',
        ])).stdout.toString().trim(),
        'main',
      );

      await tester.tap(find.byTooltip('推送'));
      final pushDialog = find.byType(RepositoryPushDialog);
      await pumpUntil(
        tester,
        'the push dialog',
        () => pushDialog.evaluate().isNotEmpty,
      );
      await tester.tap(
        find.descendant(
          of: pushDialog,
          matching: find.widgetWithText(FilledButton, '推送'),
        ),
      );
      await pumpUntil(
        tester,
        'the completed push',
        () => isReady() && session().status!.branch.ahead == 0,
      );

      final localHead = (await target.runGit([
        'rev-parse',
        'HEAD',
      ])).stdout.toString().trim();
      final remoteHead = (await source.runGit([
        'rev-parse',
        'refs/heads/main',
      ], workingDirectory: origin)).stdout.toString().trim();
      expect(remoteHead, localHead);
      expect(container.read(repositorySessionProvider).status!.branch.ahead, 0);
    },
  );

  testWidgets(
    'macOS app cancels a native AskPass request without revealing it',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GitDesktopApp(isWorkspaceWindow: true),
        ),
      );
      final coordinator = container.read(
        gitAskPassPromptCoordinatorProvider.notifier,
      );
      final session = await GitAskPassSession.start(
        onPrompt: coordinator.request,
      );
      addTearDown(session.close);
      final environment = session.environmentForBundledHelper();
      final helper = environment['GIT_ASKPASS']!;
      expect(File(helper).existsSync(), isTrue);

      final helperProcess = await Process.start(
        helper,
        const ['Password for https://user:token@example.test/private:'],
        environment: <String, String>{...Platform.environment, ...environment},
        runInShell: false,
      );
      await pumpUntil(
        tester,
        'the password prompt',
        () => find.text('需要密码').evaluate().isNotEmpty,
      );

      expect(find.textContaining('example.test'), findsNothing);
      expect(find.textContaining('user:token'), findsNothing);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(await helperProcess.exitCode, isNonZero);
      expect(session.status, GitAskPassSessionStatus.rejected);
    },
  );
}
