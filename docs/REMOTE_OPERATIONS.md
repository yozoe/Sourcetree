# 远端操作：Clone、Fetch、Pull、Push 与认证

本文说明与远端交互的操作如何执行：命令参数、并发与取消、结果不确定时如何核实，以及认证弹窗何时启用。
描述的是当前实现。AskPass 的安全设计与威胁模型见 [ASKPASS_IPC_EVALUATION.md](ASKPASS_IPC_EVALUATION.md)。

相关代码：

| 内容 | 位置 |
| --- | --- |
| 远端命令 | `lib/src/git/git_repository_writer.dart`（`cloneRepository`、`fetch`、`pull`、`pullFastForward`、`pushUpstream`、`pushBranches`、`pushRevision`、`pushTag`、`verifyUpstream`） |
| 会话层流程 | `lib/src/app/repository_session.dart`（`fetchWithOptions`、`pullWithOptions`、`pushWithOptions`、`_pushToRemote`、`_runWithAskPassSession`） |
| 推送对话框 | `lib/src/app/repository_push_dialog.dart` |
| AskPass 会话 | `lib/src/git/git_askpass_session.dart`、`macos/Runner/`（原生 helper 与弹窗） |
| 测试 | `test/app/repository_push_dialog_test.dart`、`test/app/repository_session_test.dart`、`test/git/`、`integration_test/macos_core_workflow_test.dart` |

## 1. 共同规则

- 每个远端操作都有自己的运行标记和取消令牌（见 [REPOSITORY_SESSION.md](REPOSITORY_SESSION.md)），
  工具栏显示进度和取消按钮；运行期间冲突的入口禁用，自动刷新延后。
- 同类操作不并行。推送进行中时，新的推送、推送/删除远端标签或分支都会被拒绝。
- 每个操作都会记入操作日志（`RepositoryOperationKind`），结果为成功、取消、失败或**不确定**。
- 操作结束（成功、失败或取消）后都会完整刷新仓库状态。
- 远端操作的输出上限为标准输出、标准错误各 1 MB。
- 子模块不会被递归处理：Fetch 带 `--no-recurse-submodules`，Pull 带 `-c submodule.recurse=false`。

## 2. Clone

`git clone -- <URL> <目录>`。URL 先规范化，并拒绝内嵌用户名或密码的地址；目标必须是不存在的路径
（其父目录存在）或空目录，避免覆盖现有文件。完成后打开克隆出的仓库。
取消时终止整棵进程树，不会自动删除已写入的目录。

## 3. Fetch

`git fetch --no-recurse-submodules [--prune] [--tags] (<远端> | --all)`

| 选项 | 参数 |
| --- | --- |
| 抓取所有远端 | `--all` |
| 删除远端已不存在的跟踪分支 | `--prune` |
| 抓取所有标签 | `--tags` |

Fetch 只更新远端跟踪引用，不改动本地分支和工作区。完成后完整刷新，ahead/behind 随之更新。

## 4. Pull

工具栏的快速拉取使用 `git pull --ff-only`：只在当前分支可以快进时执行，不会自动产生合并提交；
分叉时失败并提示用户改用拉取对话框。

拉取对话框按所选选项组装参数，并显式写出每一项，不受用户 `pull.rebase`、`pull.ff` 配置影响：

| 对话框选项 | 参数 |
| --- | --- |
| 使用变基 | `--rebase` |
| 否则（合并） | `--no-rebase`，再按“总是创建合并提交”选 `--no-ff` 或 `--ff` |
| 不立即提交合并结果 | `--no-commit` |
| 合并说明中包含被合并的提交 | `--log` |
| 远端和远端分支 | 作为最后两个参数传入，先校验名称 |

拉取产生冲突时，仓库进入合并或变基中的状态，界面显示冲突文件和继续/中止入口，
由用户决定如何处理。

## 5. Push

### 5.1 入口

| 入口 | 命令 |
| --- | --- |
| 工具栏“推送”（当前分支） | `pushUpstream`：`git push --porcelain [--set-upstream] -- <远端> refs/heads/<本地>:refs/heads/<远端分支>` |
| 推送对话框（多个分支） | `pushBranches`：每个勾选的分支一个 `refs/heads/<本地>:refs/heads/<目标>`，可选 `--tags`；勾选“跟踪”的分支推送后再设置上游 |
| 提交右键“推送到…” | `pushRevision`：只推送该提交及其祖先到指定远端分支 |
| “标签…”对话框，创建时勾选“推送标签” | `pushTag`：`refs/tags/<标签>` |

所有推送都**不带**强制参数，远端拒绝非快进更新时直接报错，由用户先拉取。
没有上游的分支首次推送时创建同名远端分支并设置上游。

### 5.2 推送对话框

- 列出本地分支，每行可勾选、可编辑目标分支名、可选“跟踪”。目标分支默认取该分支在所选远端上的上游，
  否则用同名分支。
- 切换远端时异步读取它的 URL，不改变已勾选的分支。
- 同一本地分支只能推送一次；名称在提交前按 [GIT_EXECUTION.md](GIT_EXECUTION.md) 的规则校验。
- 只有用户点击确认后才返回选项并开始推送。

### 5.3 执行与预检

`_pushToRemote` 在开始前：

1. 拒绝重复启动（已有推送或预检进行中）；
2. 重新读取远端列表，确认目标远端仍然存在；
3. 确认期间仓库没有被切换或重新打开（仓库代际未变）。

之后创建取消令牌、标记 `isPushRunning`，在 AskPass 会话中执行推送。

### 5.4 结果不确定时的核实

推送可能已经送达远端，但进程在报告结果前被取消或异常退出。这时：

1. 用 `git ls-remote` 只读地检查上游是否已包含 HEAD（或所选本地分支的提交）。
   这一步不修改远端跟踪引用，也可以被“取消”中止。
2. 刷新仓库状态。
3. 如果远端已包含目标提交，提示“推送进程未正常完成，但远端已包含目标分支提交。请 Fetch 刷新 ahead/behind”，
   并把操作记为成功；否则按原错误提示。

推送成功、但随后的本地刷新失败时，记为“不确定”，提示用户 Fetch 确认。

## 6. 认证

- 默认环境下 Git 不会在终端询问凭据，也不会使用启动环境里的 AskPass（见 [GIT_EXECUTION.md](GIT_EXECUTION.md)）。
  系统钥匙串等 Git credential helper 和 SSH Agent 照常可用。
- **只有用户主动发起的远端操作**（Clone、Fetch、Pull、Push、远端标签和分支写入）会通过
  `_runWithAskPassSession` 临时启用 AskPass：
  1. 为这次操作启动一个 `GitAskPassSession`：随机目录下仅当前用户可访问的 Unix socket，加上一次性随机 nonce；
  2. 子进程环境指向应用自带的签名 helper；
  3. Git 需要用户名或密码时，helper 通过 socket 把提示发给应用，应用弹出原生输入框；
  4. 答案只经 socket 返回 helper，不写日志、不持久化；
  5. 操作结束、取消或超时后关闭 socket，nonce 失效。
- 检查、刷新、推送核实等后台读取始终是非交互的，不会弹出认证。
- 只有正式打包、内含 helper 的 macOS 应用才启用 AskPass。开发和测试运行时不会指向猜测的 helper 路径，
  此时只能依靠已有的 credential helper 或 SSH Agent。
- 取消操作时，正在显示的认证弹窗一并关闭。
- 错误提示中的 URL、用户名、令牌等敏感文本会先脱敏再显示。

## 7. 测试

- 推送对话框的目标分支推断、远端切换、校验和确认：`test/app/repository_push_dialog_test.dart`。
- Fetch/Pull/Push 参数、拒绝重复推送、不确定推送的核实：`test/app/repository_session_test.dart` 与 `test/git/`，
  使用本地裸仓库作为远端，不依赖网络。
- AskPass 弹窗、取消和真实子进程：`integration_test/macos_core_workflow_test.dart`。
