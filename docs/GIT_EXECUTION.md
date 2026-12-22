# Git 执行层

本文说明应用如何调用 Git：子进程怎么启动、输出怎么收集、怎么取消、失败怎么分类，
以及读写两侧共同遵守的参数安全规则。描述的是当前实现；修改这些规则时请同步更新本文。

相关代码：

| 内容 | 位置 |
| --- | --- |
| 子进程执行与错误分类 | `lib/src/git/git_runner.dart`（`GitRunner`、`GitInvocation`、`GitResult`） |
| 取消与进程树终止 | `lib/src/git/git_cancellation.dart` |
| 错误类型 | `lib/src/git/git_errors.dart` |
| 仓库探测与读取 | `lib/src/git/git_repository.dart`（`GitRepositoryInspector`、`GitRepositoryReader`） |
| 写操作 | `lib/src/git/git_repository_writer.dart`（`GitRepositoryWriter`） |
| 输出解析 | `lib/src/git/git_history_parser.dart`、`lib/src/git/git_status_parser.dart` |
| 仓库信任状态 | `lib/src/app/repository_trust.dart` |

## 1. 分层

```text
界面（presentation） → 会话（RepositorySessionController） → Reader / Writer → GitRunner → git 子进程
```

- 界面层不拼接、不执行 Git 命令，只调用会话层的方法。
- 会话层负责并发、刷新和错误提示（见 [REPOSITORY_SESSION.md](REPOSITORY_SESSION.md)）。
- `GitRepositoryReader` 只读，`GitRepositoryWriter` 负责写操作；两者都通过同一个 `GitRunner` 启动进程。
- Git CLI 是唯一事实来源。写操作完成后，会话层总是重新读取仓库状态，而不是在内存里推算结果。

## 2. 启动子进程

每次调用由一个不可变的 `GitInvocation` 描述：参数列表、工作目录、额外环境变量、
环境继承策略、标准输入、输出上限和取消令牌。

- **不经过 Shell。** `Process.start(..., runInShell: false)`，参数按字面传给 Git，
  路径和名称里的空格、引号、`$` 等字符都不会被 Shell 解释。
- **固定环境变量。** 每个进程都会带上：

  | 变量 | 值 | 作用 |
  | --- | --- | --- |
  | `GIT_PAGER` | `cat` | 不启动分页器 |
  | `GIT_TERMINAL_PROMPT` | `0` | 不在终端里询问用户名或密码 |
  | `GIT_ASKPASS`、`SSH_ASKPASS` | 空 | 不沿用启动环境（IDE、终端）里的凭据助手 |
  | `GIT_ASKPASS_REQUIRE`、`SSH_ASKPASS_REQUIRE` | `never` | 默认禁止弹出凭据询问 |
  | `LC_ALL`、`LANG` | `C` | 输出固定为英文，便于按文本分类错误 |
  | `NO_COLOR` | `1` | 不输出颜色控制符 |

  需要认证的远端操作会在单次调用里显式传入应用自己的 AskPass 环境，覆盖上面的默认值
  （见 [REMOTE_OPERATIONS.md](REMOTE_OPERATIONS.md)）。
- **按命令关闭颜色。** 读取类命令额外传 `-c color.ui=false`（状态命令还有 `color.status=false`），
  不受用户全局配置影响。
- **可执行文件** 默认是 `git`，从 `PATH` 查找。

## 3. 输出收集

- 标准输出和标准错误都按**原始字节**收集，不在收集阶段解码。路径、提交说明等可能不是 UTF-8，
  解析器按需处理；只有显示文本时才用 UTF-8 宽松解码（`allowMalformed: true`）。
- 每次调用都有输出上限（默认标准输出 16 MB、标准错误 2 MB，具体命令按需调小）。
  超出部分丢弃，并在结果里标记 `stdoutTruncated` / `stderrTruncated`，调用方据此报错，
  不会把截断的内容当作完整结果使用（例如补丁超过 16 MB 时直接拒绝）。
- 需要稳定解析的命令都用 NUL 分隔的格式：`git status --porcelain=v2 -z`、
  `git log -z --format=...%x00...`、`for-each-ref` 的 `%00` 分隔字段等。
- 涉及用户路径的命令使用 `--literal-pathspecs` 并在路径前加 `--`，
  文件名里的 `*`、`?`、`:` 等不会被当成通配符或魔术路径。

## 4. 取消

- 调用方传入 `GitCancellationToken`。令牌取消时，Runner 终止对应进程；
  进程启动前令牌已取消则直接抛出 `GitCancelledException`。
- **终止整棵进程树。** Git 常会再启动子进程（如 `ssh`、`git-remote-https`、hooks）。
  默认终止器在进程启动后就开始跟踪它的后代：启动阶段每 10ms 采样一次，之后每 100ms 一次，
  并记录每个进程的身份，避免误杀已退出后被复用的 PID。
- 终止时先对整棵树发 `SIGTERM`，750ms 内没有退出再发 `SIGKILL`。
- 同一进程的多次取消只执行一次终止。`cancelAllAndWait` 可以在关闭窗口时终止当前 Runner
  启动的全部进程，最多等待 2 秒。
- 被取消的命令返回 `wasCancelled: true`，错误类型为 `cancelled`，`isSuccess` 为假。

## 5. 结果与错误分类

`GitResult` 保留命令、参数、工作目录、退出码、输出字节、截断标记、耗时和取消状态。
`throwIfFailed` 在失败或取消时抛出 `GitCommandException`，携带结果和操作名称。

失败原因由 `_classifyCommandFailure` 归类为 `GitErrorKind`：先看是否被取消，
再按标准错误中的关键词判断（文本已固定为英文）：

| 类型 | 典型场景 |
| --- | --- |
| `notARepository` | 目录不是 Git 仓库 |
| `unsafeRepository` | Git 因目录所有权拒绝访问（`safe.directory`） |
| `indexLocked` | `index.lock` 存在，另一个 Git 操作正在进行 |
| `authentication` / `authorization` | 认证失败 / 没有权限 |
| `network` | 无法连接远端 |
| `emptyCommit` | 遴选或回滚后没有可提交的内容 |
| `conflicts` | 合并、变基、遴选、贮藏恢复产生冲突 |
| `invalidRevision` | 引用或提交不存在 |
| `unknown` | 其他 |

标准错误无法判断时，还会检查标准输出：合并机制和 `git commit` 会把 `CONFLICT (...)`、
`Automatic merge failed`、`nothing to commit` 写到标准输出。

进程无法启动时抛出 `GitProcessStartException`，区分找不到 Git、工作目录不存在和没有权限。

会话层把这些类型转换成中文提示（`_friendlyError`），并对可能含有凭据的文本做脱敏后再显示。

## 6. 仓库探测

`GitRepositoryInspector.inspect` 用 `git rev-parse` 探测路径所在仓库，得到：

- 是否为裸仓库、是否在工作树内；
- 绝对路径的 `--git-dir`、`--git-common-dir` 和工作树根目录（`--show-toplevel`）。

`commandDirectory`（工作树根目录，裸仓库时为公共 Git 目录）是之后所有命令的工作目录。
链接工作树（linked worktree）通过 Git 目录与公共目录不同来识别。仓库身份由 Git 返回的目录决定，
不从路径前缀推断。

## 7. 写操作的参数安全

`GitRepositoryWriter` 在把用户输入放进命令前统一校验：

- **提交 ID**：必须是 7–64 位十六进制（`_requireCommitId`）。
- **分支、标签名**：不能为空，不能以 `-` 或 `/` 开头，不能以 `/` 或 `.` 结尾，
  不能含 `..`、`//`、空白、控制字符或 `~^:?*[\`。以 `-` 开头会被拒绝，因此不会被 Git 当成选项。
- **远端名**：不能为空、不能以 `-` 开头、不能含空白或 NUL。
- **贮藏引用**：只接受 Git 生成的 `stash@{N}`。
- 引用尽量写成完整形式（`refs/heads/<分支>`、`refs/tags/<标签>`），避免与同名标签或其他引用混淆；
  合并分支时，只有短名能唯一解析到该分支才使用短名（这样默认合并说明里是短名），否则使用完整引用并显式写入合并说明。
- 需要编辑器的命令不会打开交互式编辑器：使用 `-c core.editor=true`、`--no-edit`，
  交互式变基用 `GIT_SEQUENCE_EDITOR` 复制应用生成的 todo 文件；启动前核对当前分支和待重放提交与列表完全一致，否则拒绝执行。
- 生成补丁和 Diff 时显式指定 `--src-prefix=a/ --dst-prefix=b/`，不受用户 `diff.noprefix` 配置影响，
  保证补丁可以被 `git apply` 使用。
- 不会擅自执行 `reset --hard`、`clean`、强制推送、删除未合并分支或删除 `index.lock`。
  确实需要的操作（例如“重置”）必须先经过界面层的明确确认。

写入文件（例如导出补丁）时，在 macOS 上会先固定目标目录，写入前后都核对目录没有被替换，
已存在的同名文件不会被覆盖。

## 8. 仓库信任

`RepositoryTrustStatus` 记录用户对某个仓库的应用级信任选择（未确认、信任、受限），
按 Git 返回的公共目录和工作树根目录识别仓库，保存在应用自己的本地文件里，不修改 Git 配置。
它只决定应用自有的可执行扩展能否运行；Git 自身的行为（包括 hooks）仍按用户的 Git 配置执行，
应用不会额外关闭 hooks。

## 9. 测试

- `test/git/` 下的测试用临时目录创建真实 Git 仓库（`test/support/git_test_repository.dart`），
  覆盖读取、写入、取消、错误分类和各菜单操作，不依赖开发者本机的仓库、凭据或网络。
- 涉及真实子进程、AskPass 和平台通道的流程由 `integration_test/macos_core_workflow_test.dart` 覆盖。
