# 工作区、暂存区与 Diff

本文说明“文件状态”页背后的实现：工作区状态怎么读、Diff 怎么生成、按文件和按区块暂存/丢弃怎么执行，
以及提交和删除文件的安全边界。描述的是当前实现。

相关代码：

| 内容 | 位置 |
| --- | --- |
| 状态与 Diff 读取 | `lib/src/git/git_repository.dart`（`readStatus`、`readUnifiedDiff`、`readUntrackedFileDiff`） |
| 状态解析 | `lib/src/git/git_status_parser.dart` |
| 暂存、丢弃、提交 | `lib/src/git/git_repository_writer.dart`（`stagePaths`、`unstagePaths`、`stageDiffHunk`、`revertDiffHunk`、`commit`、`removeWorkingTreePath`） |
| 会话层流程 | `lib/src/app/repository_session.dart`（`removeChanges` 等） |
| 界面 | `lib/src/presentation/repository_overview.dart`（文件列表 `_ChangeList`、Diff 视图） |
| 冲突处理 | `lib/src/presentation/internal_conflict_resolver_dialog.dart` |

## 1. 读取工作区状态

```text
git --no-optional-locks -c color.status=false status --porcelain=v2 -z --branch --show-stash --untracked-files=all
```

- `--no-optional-locks`：读取时不顺带写 `index`，不会和用户在终端里同时运行的 Git 抢锁。
- `--porcelain=v2 -z`：稳定的机器格式，路径以 NUL 分隔，任意文件名（含空格、换行、非 UTF-8 字节）都能正确解析。
- `--branch`：同时得到当前分支、上游和 ahead/behind；`--show-stash` 得到贮藏数量。
- `--untracked-files=all`：未跟踪目录下的每个文件单独列出，和 Sourcetree 的文件列表一致。

每个条目解析成暂存区（index）和工作区（work tree）两侧的状态，界面据此分成“已暂存”和“未暂存”两个列表；
同一文件两侧都有改动时会同时出现在两个列表里。重命名、复制、未合并（冲突）条目单独识别。

文件列表只构建可见行，右键菜单在打开时才构建，所选文件的结果在选择或列表变化前会缓存，文件很多时仍能立即响应。

## 2. 读取 Diff

已跟踪文件：

```text
git --no-optional-locks --literal-pathspecs diff --no-color --no-ext-diff --no-textconv
    --src-prefix=a/ --dst-prefix=b/ --unified=<N> [--cached] -- <路径>
```

未跟踪文件：同样的参数加 `--no-index -- /dev/null <路径>`，生成“整个文件为新增”的补丁，不修改索引。

- 未暂存列表读工作区对索引的 Diff，已暂存列表加 `--cached` 读索引对 HEAD 的 Diff。
- `--no-ext-diff`、`--no-textconv` 和固定前缀保证输出是 `git apply` 能直接使用的标准补丁，
  不受用户的外部 Diff 工具和 `diff.noprefix` 配置影响。
- 上下文默认 3 行；输出上限默认 4 MB，超出时标记为已截断，界面提示文件过大，并禁用区块操作。
- 每份 Diff 只解析一次，会话更新时复用同一行列表和行宽测量结果；测宽时，控制字符相同的 ASCII 行只测最长的一行，
  这依赖正文使用等宽字体。
- Diff 保留原始字节（`GitUnifiedDiff.bytes`），区块操作直接使用这些字节，不经过文本重新编码。
- 每次读取有自己的代际和取消令牌，快速切换文件时旧的读取会被丢弃或终止
  （见 [REPOSITORY_SESSION.md](REPOSITORY_SESSION.md)）。

## 3. 按文件暂存与取消暂存

| 操作 | 命令 |
| --- | --- |
| 暂存 | `git --literal-pathspecs add -- <路径...>` |
| 取消暂存 | `git --literal-pathspecs restore --staged -- <路径...>` |
| 取消暂存（还没有任何提交的仓库） | `git --literal-pathspecs rm --cached --force --ignore-unmatch -- <路径...>` |
| 停止跟踪 | `git rm --cached`，文件保留在磁盘上，确认后执行 |

多选时一次 Git 调用处理所有路径，不会出现“只完成一部分”的情况。

## 4. 按区块暂存、取消暂存和丢弃

区块操作都基于界面上已经读取到的那份 Diff 字节：从中取出文件头和所选区块，组成一个最小补丁，交给 `git apply`。
补丁不含其他区块，因此区块头两侧的起始行都改写为目标内容的真实行号，避免内容重复的文件匹配到别处；
同时使用 `--whitespace=nowarn`，不让 `apply.whitespace` 配置改写内容。

| 操作 | 命令 | 影响 |
| --- | --- | --- |
| 暂存区块 | `git apply --cached` | 只改索引，工作区文件不变 |
| 取消暂存区块 | `git apply --reverse --cached` | 只改索引 |
| 丢弃区块 | `git apply --reverse` | 改工作区文件 |
| 撤销已提交的区块 | `git apply --reverse` | 把历史中的改动反向应用到工作区，不改写历史 |

安全边界：

- 补丁上下文必须与当前文件一致。读取 Diff 后文件或索引又发生变化时，`git apply` 会拒绝，
  界面提示刷新后重试，不会把区块应用到错误的位置。
- 工作区和暂存区的区块在执行前会重读 Diff，与界面上的字节不一致时不执行；需要确认的操作还会核对确认前后是同一份 Diff。
- Diff 被截断、同时修改了文件模式（如可执行位）或文件类型（如变为符号链接）时，拒绝按区块操作，只能按整个文件处理。
- 暂存区块只接受未暂存列表的 Diff。
- 丢弃区块会改动工作区文件，执行前需要用户确认。

## 5. 丢弃与删除文件

- **丢弃改动**（恢复到 HEAD）：`git restore --source=HEAD --staged --worktree`，同时清掉这些路径的已暂存和未暂存内容，
  必须先经用户确认。
- **从某个提交恢复文件**：`git restore --source=<提交> --staged --worktree -- <路径>`，同时覆盖索引和工作区，执行前确认并重新核对所选历史。
- **删除文件**（例如删除未跟踪文件）：先重新读取状态，确认每个选中的行仍在原来的列表中，
  再逐个删除，不直接修改索引。macOS 上从固定的工作区目录描述符逐级打开父目录后删除，
  防止路径在确认后被替换成指向别处的符号链接；不支持删除整个目录。
- 应用不会执行 `git clean` 或 `git reset --hard`。

## 6. 提交

所有提交都是 `git commit --file=- ...`，提交信息通过标准输入传入，不出现在进程参数里，
也不会被当作命令行选项。按提交范围分三种：

| 范围 | 参数 | 说明 |
| --- | --- | --- |
| 当前索引 | （无） | 只提交已暂存的内容 |
| 全部已跟踪改动 | `--all` | 连同索引一起提交所有已跟踪文件的改动；未跟踪文件只有已暂存时才包含 |
| 指定文件 | `--literal-pathspecs ... --only -- <路径...>` | 只提交这些文件当前的完整内容，其他已暂存的文件不带入；未跟踪的路径先用 `git add --intent-to-add` 登记 |

- 不跳过 Git hooks（不加 `--no-verify`），hook 失败时其输出作为错误详情显示。
- “修改上一次提交”使用 `--amend`，会改写当前 HEAD。

## 7. 冲突

合并、变基、遴选、贮藏恢复产生冲突时，状态中会出现未合并条目，同时 `readOperationState`
识别出正在进行的操作（`MERGE_HEAD`、`rebase-merge/` 等）。界面提供：

- 选择使用“我方”或“对方”版本（`git checkout --ours/--theirs`）并标记为已解决，
  或用 `git checkout --merge` 恢复带冲突标记的合并结果；这些操作会覆盖手工合并内容，执行前需要确认。
  所选一侧在索引中没有对应阶段时，表示它删除了文件，改用 `git rm` 删除；
- 内置的冲突解决对话框，逐块选择或手工编辑；二进制文件只能整体选择一方。
  保存时结果仍含冲突标记会要求确认；文件与打开对话框时读取的字节不同则拒绝覆盖，并可复制编辑结果；
- 继续或中止当前操作。

## 8. 测试

- 状态解析：`test/git/git_status_parser_test.dart`，覆盖特殊文件名、重命名、未合并条目。
- 首个、中间和最后区块的暂存/丢弃、重复内容定位、上下文过期被拒绝、模式和类型变化被拒绝、提交范围：`test/git/git_repository_writer_test.dart` 等真实仓库测试。
- 大量文件时的按需构建和右键菜单、Diff 横向滚动范围，以及文件列表、多选、拖动和 Diff 视图：`test/presentation/repository_overview_uncommitted_test.dart`、`test/widget_test.dart`。
