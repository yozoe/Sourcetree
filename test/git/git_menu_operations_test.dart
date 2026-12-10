import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/git/git.dart';

import '../support/git_test_repository.dart';

void main() {
  late GitTestRepository fixture;
  late GitRepository repository;
  final runner = GitRunner();
  final reader = GitRepositoryReader(runner);
  final writer = GitRepositoryWriter(runner);

  Future<String> git(List<String> arguments, {Directory? directory}) async =>
      (await fixture.runGit(
        arguments,
        workingDirectory: directory,
      )).stdout.toString().trimRight();

  Future<String> commitFile(String path, String content, String subject) async {
    await fixture.writeFile(path, content);
    await fixture.commit(subject);
    return git(['rev-parse', 'HEAD']);
  }

  Matcher failsWith(GitErrorKind kind) => throwsA(
    isA<GitCommandException>().having((error) => error.kind, 'kind', kind),
  );

  setUp(() async {
    fixture = await GitTestRepository.create();
    await commitFile('base.txt', 'base\n', 'Base');
    repository = (await GitRepositoryInspector(
      runner,
    ).inspect(fixture.workingDirectory.path))!;
  });

  tearDown(() => fixture.dispose());

  /// Creates one unpushed local commit and one unfetched remote commit.
  /// 中文：在本地和远端各创建一个对方没有的提交。
  Future<void> diverge({String remotePath = 'remote.txt'}) async {
    final origin = await fixture.createBareOrigin();
    await fixture.runGit(['push', '--set-upstream', 'origin', 'main']);
    final other = await GitTestRepository.cloneFrom(origin);
    addTearDown(other.dispose);
    await other.writeFile(remotePath, 'remote\n');
    await other.commit('Remote');
    await other.runGit(['push', 'origin', 'main']);
    await commitFile('local.txt', 'local\n', 'Local');
  }

  group('pull', () {
    for (final config in const [
      <String>[],
      ['pull.rebase', 'true'],
      ['pull.ff', 'only'],
    ]) {
      test('merges diverged branches with config $config', () async {
        await diverge();
        if (config.isNotEmpty) await fixture.runGit(['config', ...config]);
        await writer.pull(
          repository,
          options: const GitPullOptions(
            remoteName: 'origin',
            remoteBranch: 'main',
            commitMerge: true,
          ),
        );
        expect((await git(['log', '-1', '--format=%P'])).split(' '), [
          hasLength(40),
          hasLength(40),
        ]);
      });
    }

    test('leaves the merge uncommitted with the dialog defaults', () async {
      await diverge();
      await writer.pull(
        repository,
        options: const GitPullOptions(
          remoteName: 'origin',
          remoteBranch: 'main',
        ),
      );
      expect(
        await reader.readOperationState(repository),
        GitRepositoryOperationState.merge,
      );
      expect(await git(['log', '-1', '--format=%s']), 'Local');
    });

    test('classifies merge conflicts reported on stdout', () async {
      await diverge(remotePath: 'local.txt');
      await expectLater(
        writer.pull(
          repository,
          options: const GitPullOptions(
            remoteName: 'origin',
            remoteBranch: 'main',
          ),
        ),
        failsWith(GitErrorKind.conflicts),
      );
    });
  });

  test('refuses to export a merge commit as a patch', () async {
    await fixture.runGit(['switch', '-c', 'feature']);
    await commitFile('feature.txt', 'feature\n', 'Feature');
    await fixture.runGit(['switch', 'main']);
    await commitFile('main.txt', 'main\n', 'Main');
    await fixture.runGit(['merge', '--no-ff', '-m', 'Merge', 'feature']);
    final output = File('${fixture.rootDirectory.path}/merge.patch');

    await expectLater(
      writer.createPatch(
        repository,
        objectId: await git(['rev-parse', 'HEAD']),
        outputPath: output.path,
      ),
      throwsA(
        isA<GitException>().having(
          (error) => error.message,
          'message',
          contains('合并提交'),
        ),
      ),
    );
    expect(await output.exists(), isFalse);
  });

  test('interactive rebase skips merges and keeps the branch linear', () async {
    final base = await git(['rev-parse', 'HEAD']);
    await fixture.runGit(['switch', '-c', 'feature']);
    await commitFile('feature.txt', 'feature\n', 'Feature');
    await fixture.runGit(['switch', 'main']);
    await commitFile('main.txt', 'main\n', 'Main');
    await fixture.runGit(['merge', '--no-ff', '-m', 'Merge', 'feature']);

    final todo = await reader.readInteractiveRebaseTodo(
      repository,
      upstreamObjectId: base,
    );
    expect(
      todo.map((instruction) => instruction.subject),
      unorderedEquals(['Feature', 'Main']),
    );
    await writer.interactiveRebaseOnto(
      repository,
      objectId: base,
      instructions: todo,
    );
    expect(
      await reader.readOperationState(repository),
      GitRepositoryOperationState.none,
    );
    expect(await git(['rev-list', '--merges', 'HEAD']), isEmpty);
    expect(await git(['show', 'HEAD:feature.txt']), 'feature');
    expect(await git(['show', 'HEAD:main.txt']), 'main');
  });

  test('handles a branch and a tag that share one name', () async {
    final origin = await fixture.createBareOrigin();
    await fixture.runGit(['branch', 'v1']);
    await fixture.runGit(['tag', 'v1']);
    await fixture.runGit([
      'push',
      'origin',
      'refs/heads/v1:refs/heads/v1',
      'refs/tags/v1:refs/tags/v1',
    ]);

    expect(
      (await reader.readLocalBranches(repository)).map((branch) => branch.name),
      ['main', 'v1'],
    );
    await writer.switchToLocalBranch(repository, name: 'v1');
    expect(await git(['symbolic-ref', 'HEAD']), 'refs/heads/v1');
    await commitFile('v1.txt', 'v1\n', 'V1');
    await writer.switchToLocalBranch(repository, name: 'main');
    await writer.mergeLocalBranch(repository, sourceName: 'v1');
    expect(await git(['show', 'HEAD:v1.txt']), 'v1');
    expect(await git(['log', '-1', '--format=%s']), "Merge branch 'v1'");
    await writer.deleteLocalBranch(repository, name: 'v1', force: false);
    await writer.deleteRemoteBranch(repository, remoteName: 'origin/v1');
    expect(
      await git(['for-each-ref', '--format=%(refname)'], directory: origin),
      'refs/tags/v1',
    );
  });

  test('uses the short branch name in a merge message', () async {
    await fixture.runGit(['switch', '-c', 'feature/name']);
    await commitFile('feature.txt', 'feature\n', 'Feature');
    await fixture.runGit(['switch', 'main']);
    await writer.mergeLocalBranch(repository, sourceName: 'feature/name');
    expect(
      await git(['log', '-1', '--format=%s']),
      "Merge branch 'feature/name'",
    );
  });

  test('pushes only the selected revision and never forces it', () async {
    final origin = await fixture.createBareOrigin();
    final selected = await commitFile('one.txt', '1\n', 'One');
    await commitFile('two.txt', '2\n', 'Two');
    final older = await git(['rev-parse', 'HEAD~2']);

    Future<void> push(String objectId) => writer.pushRevision(
      repository,
      remoteName: 'origin',
      remoteBranch: 'main',
      objectId: objectId,
    );

    await push(selected);
    expect(await git(['rev-parse', 'main'], directory: origin), selected);
    await expectLater(push(older), throwsA(isA<GitCommandException>()));
    expect(await git(['rev-parse', 'main'], directory: origin), selected);
  });

  test('passes the credential environment to remote ref writes', () async {
    if (Platform.isWindows) return;
    final log = File('${fixture.rootDirectory.path}/askpass.log');
    final helper = File('${fixture.rootDirectory.path}/fake-git');
    await helper.writeAsString(
      '#!/bin/sh\necho "\$GIT_ASKPASS" >> "${log.path}"\n',
    );
    await Process.run('chmod', ['+x', helper.path]);
    final fakeWriter = GitRepositoryWriter(GitRunner(executable: helper.path));
    const environment = {'GIT_ASKPASS': 'prompt-helper'};

    await fakeWriter.pushTag(
      repository,
      remoteName: 'origin',
      tagName: 'v1',
      environment: environment,
    );
    await fakeWriter.deleteRemoteTag(
      repository,
      remoteName: 'origin',
      tagName: 'v1',
      environment: environment,
    );
    await fakeWriter.deleteRemoteBranch(
      repository,
      remoteName: 'origin/topic',
      environment: environment,
    );
    expect(await log.readAsLines(), List.filled(3, 'prompt-helper'));
  });

  group('empty commits', () {
    test('skips a cherry-pick whose change already exists', () async {
      await fixture.runGit(['switch', '-c', 'feature']);
      final picked = await commitFile('base.txt', 'same\n', 'Feature');
      await fixture.runGit(['switch', 'main']);
      final head = await commitFile('base.txt', 'same\n', 'Main');

      await expectLater(
        writer.cherryPickCommit(repository, objectId: picked),
        failsWith(GitErrorKind.emptyCommit),
      );
      await writer.skipCherryPick(repository);
      expect(
        await reader.readOperationState(repository),
        GitRepositoryOperationState.none,
      );
      expect(await git(['rev-parse', 'HEAD']), head);
    });

    test('skips a revert resolved to the current content', () async {
      final reverted = await commitFile('base.txt', 'one\n', 'One');
      final head = await commitFile('base.txt', 'two\n', 'Two');
      await expectLater(
        writer.revertCommit(repository, objectId: reverted),
        failsWith(GitErrorKind.conflicts),
      );
      await fixture.writeFile('base.txt', 'two\n');
      await fixture.runGit(['add', 'base.txt']);

      await writer.skipRevert(repository);
      expect(
        await reader.readOperationState(repository),
        GitRepositoryOperationState.none,
      );
      expect(await git(['rev-parse', 'HEAD']), head);
    });

    test('reports a revert that has nothing to undo', () async {
      final changed = await commitFile('base.txt', 'changed\n', 'Change');
      await commitFile('base.txt', 'base\n', 'Undo');
      await expectLater(
        writer.revertCommit(repository, objectId: changed),
        failsWith(GitErrorKind.emptyCommit),
      );
    });
  });

  group('stash conflicts', () {
    for (final staged in [false, true]) {
      test('surface as conflicts and keep the stash, staged=$staged', () async {
        await fixture.writeFile('base.txt', 'stashed\n');
        if (staged) await fixture.runGit(['add', 'base.txt']);
        await fixture.runGit(['stash', 'push']);
        await commitFile('base.txt', 'committed\n', 'Committed');

        await expectLater(
          writer.popStash(repository, stashReference: 'stash@{0}'),
          failsWith(GitErrorKind.conflicts),
        );
        expect(
          (await reader.readStatus(repository)).conflictedEntries,
          hasLength(1),
        );
        expect(await reader.readStashes(repository), hasLength(1));
      });
    }
  });

  group('stash whose staged state no longer applies', () {
    /// Stashes a staged edit plus a later working-tree edit, then commits the
    /// staged edit so that only the working-tree part can still be restored.
    Future<void> stashThenCommitStagedPart() async {
      const lines = ['one', 'two', 'three', 'four', 'five', 'six', 'seven'];
      String text(Map<int, String> edits) =>
          '${[for (final (i, line) in lines.indexed) edits[i] ?? line].join('\n')}\n';
      await commitFile('multi.txt', text({}), 'Multi');
      await fixture.writeFile('multi.txt', text({0: 'ONE'}));
      await fixture.runGit(['add', 'multi.txt']);
      await fixture.writeFile('multi.txt', text({0: 'ONE', 6: 'SEVEN'}));
      await fixture.runGit(['stash', 'push']);
      // A change in the staged hunk's context makes `--index` unrestorable,
      // while the content still merges cleanly.
      await commitFile('multi.txt', text({2: 'THREE'}), 'Three');
    }

    for (final pop in [false, true]) {
      test('restores the content and keeps the stash, pop=$pop', () async {
        await stashThenCommitStagedPart();

        final restoredIndex = pop
            ? await writer.popStash(repository, stashReference: 'stash@{0}')
            : await writer.applyStash(repository, stashReference: 'stash@{0}');

        expect(restoredIndex, isFalse);
        expect(
          await File(
            '${fixture.workingDirectory.path}/multi.txt',
          ).readAsString(),
          'ONE\ntwo\nTHREE\nfour\nfive\nsix\nSEVEN\n',
        );
        final status = await reader.readStatus(repository);
        expect(status.entries.where((entry) => entry.hasStagedChange), isEmpty);
        expect(await reader.readStashes(repository), hasLength(1));
      });
    }
  });

  test('unstages an unborn-branch file edited after staging', () async {
    final unborn = await GitTestRepository.create();
    addTearDown(unborn.dispose);
    await unborn.writeFile('new.txt', 'staged\n');
    await unborn.runGit(['add', 'new.txt']);
    await unborn.writeFile('new.txt', 'edited\n');
    final target = (await GitRepositoryInspector(
      runner,
    ).inspect(unborn.workingDirectory.path))!;

    await writer.unstagePath(
      target,
      GitPath.fromString('new.txt'),
      isUnbornBranch: true,
    );
    expect(
      (await reader.readStatus(target)).entries.single.kind,
      GitFileStatusKind.untracked,
    );
    expect(
      await File('${unborn.workingDirectory.path}/new.txt').readAsString(),
      'edited\n',
    );
  });

  for (final key in ['diff.noprefix', 'diff.mnemonicPrefix']) {
    test('stages a nested hunk when $key is enabled', () async {
      await commitFile('dir/nested.txt', 'before\n', 'Nested');
      await fixture.runGit(['config', key, 'true']);
      await fixture.writeFile('dir/nested.txt', 'after\n');

      await writer.stageDiffHunk(
        repository,
        diff: await reader.readUnifiedDiff(repository, path: 'dir/nested.txt'),
        hunkIndex: 0,
      );
      expect(await git(['show', ':dir/nested.txt']), 'after');
    });
  }
}
