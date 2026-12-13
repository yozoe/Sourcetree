import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/app/repository_session.dart';
import 'package:git_desktop/src/app/repository_view_mapper.dart';
import 'package:git_desktop/src/git/git.dart';

import '../support/git_test_repository.dart';

void main() {
  late GitTestRepository fixture;
  late ProviderContainer container;
  late RepositorySessionController controller;

  RepositorySessionState state() => container.read(repositorySessionProvider);

  Future<String> git(List<String> arguments, {Directory? directory}) async =>
      (await fixture.runGit(
        arguments,
        workingDirectory: directory,
      )).stdout.toString().trimRight();

  Future<String> commitFile(String path, String content, String subject) async {
    await fixture.writeFile(path, content);
    return fixture.commit(subject);
  }

  Future<void> open() =>
      controller.openRepository(fixture.workingDirectory.path);

  setUp(() async {
    fixture = await GitTestRepository.create();
    await commitFile('base.txt', 'base\ncontent\nfor rename\n', 'Base');
    container = ProviderContainer();
    controller = container.read(repositorySessionProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await fixture.dispose();
  });

  for (final group in [false, true]) {
    test('unstages both sides of a rename, group=$group', () async {
      await fixture.runGit(['mv', 'base.txt', 'renamed.txt']);
      await open();
      final change = mapRepositoryOverview(state()).repository!.changes.single;
      if (group) {
        await controller.toggleStageGroup([change], stage: false);
      } else {
        await controller.toggleStage(change);
      }
      expect(await git(['diff', '--cached', '--name-only']), isEmpty);
      expect(state().status!.stagedEntries, isEmpty);
    });
  }

  test('pushes only the selected revision', () async {
    final origin = await fixture.createBareOrigin();
    final selected = await commitFile('one.txt', '1\n', 'One');
    await commitFile('two.txt', '2\n', 'Two');
    await open();

    GitPushRevisionOptions options(
      String objectId, {
      String remote = 'origin',
    }) => GitPushRevisionOptions(
      remoteName: remote,
      remoteBranch: 'main',
      objectId: objectId,
    );
    expect(await controller.pushRevision(options('0' * 40)), isFalse);
    expect(
      await controller.pushRevision(options(selected, remote: 'missing')),
      isFalse,
    );
    expect(await controller.pushRevision(options(selected)), isTrue);
    expect(await git(['rev-parse', 'main'], directory: origin), selected);
    expect(state().isPushRunning, isFalse);
  });

  test('tags HEAD when it is older than the loaded history', () async {
    final head = await git(['rev-parse', 'HEAD']);
    var tip = head;
    for (var index = 0; index < 102; index++) {
      tip = await git([
        'commit-tree',
        '-p',
        tip,
        '-m',
        'Newer $index',
        'HEAD^{tree}',
      ]);
    }
    await fixture.runGit(['branch', 'newer', tip]);
    await open();
    expect(state().commits.any((commit) => commit.objectId == head), isFalse);

    expect(
      await controller.createTag(
        GitCreateTagOptions(name: 'v1', objectId: head),
      ),
      isTrue,
    );
    expect(await git(['rev-parse', 'v1']), head);
  });

  test('writes remote tags and branches and clears push progress', () async {
    final origin = await fixture.createBareOrigin();
    await fixture.runGit(['push', 'origin', 'main', 'main:topic']);
    await fixture.runGit(['fetch', 'origin']);
    await open();
    final progress = <bool>[];
    final subscription = container.listen(
      repositorySessionProvider.select((value) => value.isPushRunning),
      (_, next) => progress.add(next),
    );
    addTearDown(subscription.close);

    expect(
      await controller.createTag(
        GitCreateTagOptions(
          name: 'v1',
          objectId: await git(['rev-parse', 'HEAD']),
          pushRemoteName: 'origin',
        ),
      ),
      isTrue,
    );
    expect(await git(['tag'], directory: origin), 'v1');
    expect(
      await controller.deleteTag(
        const GitDeleteTagOptions(name: 'v1', deleteRemoteName: 'origin'),
      ),
      isTrue,
    );
    expect(await git(['tag'], directory: origin), isEmpty);
    expect(
      await controller.deleteBranches(remoteBranchNames: ['origin/topic']),
      isTrue,
    );
    expect(
      await git(['branch', '--format=%(refname:short)'], directory: origin),
      'main',
    );
    expect(progress, [true, false, true, false, true, false]);
  });

  for (final rebase in [false, true]) {
    test('explains a conflicting pull, rebase=$rebase', () async {
      final origin = await fixture.createBareOrigin();
      await fixture.runGit(['push', '--set-upstream', 'origin', 'main']);
      final other = await GitTestRepository.cloneFrom(origin);
      addTearDown(other.dispose);
      await other.writeFile('base.txt', 'remote\n');
      await other.commit('Remote');
      await other.runGit(['push', 'origin', 'main']);
      await commitFile('base.txt', 'local\n', 'Local');
      await open();

      expect(
        await controller.pullWithOptions(
          GitPullOptions(
            remoteName: 'origin',
            remoteBranch: 'main',
            rebase: rebase,
          ),
        ),
        isFalse,
      );
      expect(state().operations.first.message, contains(rebase ? '变基' : '合并'));
      expect(state().operations.first.message, contains('冲突'));
    });
  }

  test('reports an uncommitted pull and a paused edit step', () async {
    final origin = await fixture.createBareOrigin();
    await fixture.runGit(['push', '--set-upstream', 'origin', 'main']);
    final other = await GitTestRepository.cloneFrom(origin);
    addTearDown(other.dispose);
    await other.writeFile('remote.txt', 'remote\n');
    await other.commit('Remote');
    await other.runGit(['push', 'origin', 'main']);
    final base = await git(['rev-parse', 'HEAD']);
    final local = await commitFile('local.txt', 'local\n', 'Local');
    await open();

    expect(
      await controller.pullWithOptions(
        const GitPullOptions(remoteName: 'origin', remoteBranch: 'main'),
      ),
      isTrue,
    );
    expect(state().operations.first.message, contains('尚未提交'));
    expect(await controller.abortMerge(), isTrue);

    expect(
      await controller.interactiveRebaseOntoCommit(
        base,
        instructions: [
          GitInteractiveRebaseInstruction(
            objectId: local,
            subject: 'Local',
            action: GitInteractiveRebaseAction.edit,
          ),
        ],
      ),
      isTrue,
    );
    expect(state().operationState, GitRepositoryOperationState.rebase);
    expect(state().operations.first.message, rebasePausedMessage);
    expect(await controller.continueRebase(), isTrue);
    expect(state().operations.first.message, '已继续变基。');
  });

  test('offers to skip an empty cherry-pick and keeps other edits', () async {
    await commitFile('notes.txt', 'notes\n', 'Notes');
    await fixture.runGit(['switch', '-c', 'feature']);
    final picked = await commitFile('base.txt', 'same\n', 'Feature');
    await fixture.runGit(['switch', 'main']);
    final head = await commitFile('base.txt', 'same\n', 'Main');
    await open();
    await controller.refresh();

    expect(await controller.cherryPickCommit(picked), isFalse);
    expect(state().operations.first.message, emptyPausedCommitMessage);
    await fixture.writeFile('notes.txt', 'edited\n');
    await controller.refresh();
    expect(state().isPausedCommitEmpty, isTrue);
    expect(await controller.skipCherryPick(), isTrue);
    expect(state().operationState, GitRepositoryOperationState.none);
    expect(await git(['rev-parse', 'HEAD']), head);
    expect(
      await File('${fixture.workingDirectory.path}/notes.txt').readAsString(),
      'edited\n',
    );
  });
}
