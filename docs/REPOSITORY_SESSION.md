# 仓库会话：状态、并发与刷新

本文说明一个仓库窗口里的应用层状态如何组织：Git 操作怎么排队和取消、过期的异步结果怎么丢弃、
外部变化怎么触发刷新，以及窗口关闭时怎么收尾。描述的是当前实现。

相关代码：

| 内容 | 位置 |
| --- | --- |
| 会话控制器 | `lib/src/app/repository_session.dart`（`RepositorySessionController`、`RepositorySessionState`） |
| 任务跟踪与关闭屏障 | `lib/src/app/repository_session_tasks.dart` |
| 文件变化监听 | `lib/src/app/repository_change_monitor.dart` |
| 状态到界面数据的映射 | `lib/src/app/repository_view_mapper.dart` |
| 跨窗口仓库列表 | `lib/src/app/repository_library_controller.dart`、`repository_session_store.dart` |
| 测试 | `test/app/repository_session_test.dart`、`repository_change_monitor_test.dart`、`repository_shutdown_test.dart` |

窗口和 Flutter Engine 的关系见 [MACOS_WINDOW_MODEL.md](MACOS_WINDOW_MODEL.md)，
Git 子进程本身见 [GIT_EXECUTION.md](GIT_EXECUTION.md)。

## 1. 归属

- 每个仓库窗口有独立的 Flutter Engine，Engine 内有一个 Riverpod `RepositorySessionController`。
  一个控制器只管理一个仓库，不同窗口之间不共享 Git 状态。
- 控制器对外发布不可变的 `RepositorySessionState`：仓库信息、工作区状态、分支/远端/标签/贮藏、
  已加载的历史、当前选择、Diff，以及各类后台任务的运行标记和提示文本。
- 界面只读这份状态，经 `repository_view_mapper.dart` 转成展示数据（包括提交图，见
  [COMMIT_GRAPH.md](COMMIT_GRAPH.md)）。界面上的操作都调用控制器的方法，控制器再调用 Reader/Writer。
- 只服务于单个组件、短生命周期的展示状态（悬停、展开、列宽拖动中）留在 Widget 内。

## 2. 打开仓库与读取

`openRepository` 的读取顺序：

1. 探测仓库（`GitRepositoryInspector.inspect`），得到命令目录和仓库身份。
2. 按当前历史范围（所有分支、当前分支或指定的本地分支）固定一份历史引用快照（`readHistoryRevisionSnapshot`）。
3. 并发读取：工作区状态、远端 URL、正在进行的操作（合并/变基/遴选等）、本地分支、远端名、
   远端分支、标签、贮藏，以及第一页历史。
4. 全部成功后一次性发布新状态；任一读取失败进入错误状态，并保留技术详情供展开查看。

历史按每页 100 条分页，`loadMoreHistory` 基于同一份快照继续读取并按对象 ID 去重后追加。

`setHistoryScope` 切换历史范围时执行一次保留浏览位置的完整刷新。`state.historyScope` 始终是已加载
历史的范围，读取成功后才与提交列表一起更新；读取失败保留原范围，打开另一个仓库，或所选分支已不存在时恢复为所有分支。
有 Git 操作运行时不切换。

刷新有两个层级：

| 刷新 | 读取内容 | 使用场景 |
| --- | --- | --- |
| 完整刷新（`refresh`） | 重新执行上面的全部读取 | 写操作完成后、引用或配置变化、用户手动刷新、窗口回到前台 |
| 工作区刷新（`_refreshWorkingTreeFromGit`） | 工作区状态、正在进行的操作、当前选中文件的 Diff | 普通文件变化 |

完整刷新带 `preserveHistoryView: true` 时（自动刷新和手动刷新），保留已选提交、文件、Diff
和已加载的历史页数；写操作之后的刷新默认回到最新提交。

## 3. 过期结果：代际（generation）

异步读取可能在用户切换选择或仓库刷新之后才返回。控制器为每类读取维护一个递增的代际计数：

| 代际 | 覆盖内容 |
| --- | --- |
| `_repositoryGeneration` | 打开/刷新仓库 |
| `_historyGeneration` | 历史分页 |
| `_diffGeneration` | 工作区文件 Diff |
| `_commitGeneration` | 选中提交的详情与文件列表 |
| `_commitDiffGeneration` | 提交中文件的 Diff |

发起读取前先递增并记下代际；结果返回时，只有代际未变、控制器仍挂载（`ref.mounted`）、
仓库身份未变，才会写入状态。否则直接丢弃。这样快速切换提交或文件时，旧请求不会覆盖新结果。

## 4. 写操作的并发规则

- 工作区写操作（暂存、提交、丢弃、检出、合并、变基、重置等）开始时设置 `isWorkingTreeBusy`。
  忙碌期间其他写操作入口禁用，完整刷新和自动刷新也会等待。
- Fetch、Pull、Push、Clone、贮藏、复制、移动各有自己的运行标记和取消令牌
  （`isFetchRunning`、`_fetchCancellation` 等），界面据此显示进度和取消按钮，并禁用冲突的入口。
- 同一类后台操作不会并行：例如推送进行中时，新的推送和远端引用写入（推送/删除远端标签或分支）
  会被拒绝，提示“另一个推送仍在进行”。
- 每个写操作无论成功、失败还是取消，结束后都会重新读取 Git 状态，界面不在内存里推算结果。
- 写入成功、但随后的刷新失败时，提示“写入已完成，但刷新仓库状态失败；请手动刷新确认”，
  不会把写入报告为失败。

## 5. 外部变化与自动刷新

`RepositoryChangeMonitor` 监听工作区根目录和 Git 目录（含链接工作树的公共目录）：

- 文件事件只用作“需要重新读取”的信号，不作为仓库状态的依据。
- 事件按影响范围分两类：
  - **仓库元数据**：`HEAD`、`MERGE_HEAD`、`CHERRY_PICK_HEAD`、`REVERT_HEAD`、`packed-refs`、
    `config`、`config.worktree`，以及 `refs/`、`rebase-merge/`、`rebase-apply/`、`sequencer/` 下的变化；
  - **工作区**：其他工作区文件的变化。Git 目录中的其他文件（如 `index.lock`、对象文件）忽略。
- 防抖：最后一个事件后 400ms 触发；持续有事件时最迟 5 秒也会触发一次。
  一批事件中只要有一个是元数据变化，整批按元数据处理。

`requestAutomaticRefresh` 合并所有刷新请求，由 `_drainAutomaticRefresh` 串行执行：

- 元数据变化执行完整刷新，工作区变化只执行工作区刷新。
- 应用自己的写操作、Fetch/Pull/Push/Clone/贮藏运行时，或仓库不在就绪状态时，自动刷新每 200ms
  检查一次，等这些操作结束后再执行。
- 两次自动刷新之间至少间隔 1 秒；期间到来的请求合并成一次后续刷新。
- 窗口从后台回到前台时，按元数据变化请求一次完整刷新，弥补系统可能漏掉的文件事件。
- 监听启动失败不影响使用，聚焦刷新和手动刷新仍然可用。

## 6. 取消与关闭

所有会话层 Git 流程都经过 `_trackGitTask` 登记（`_trackBooleanGitTask`、`_trackVoidGitTask`、
`_trackRequiredGitTask` 是它的包装；嵌套调用复用外层任务，不重复登记）。

窗口关闭时，`_prepareForShutdown` 在一个总时限（默认 2 秒）内依次：

1. 标记正在关闭，之后不再启动新流程；
2. 递增全部代际，让在途读取的结果全部失效；
3. 取消全部取消令牌（Clone、Fetch、Pull、Push、推送校验、贮藏、复制、移动、历史改写、仓库详情）；
4. 停止文件监听；
5. 终止当前 Runner 启动的全部 Git 进程树；
6. 等待已登记的流程结束；
7. 再终止一次进程，覆盖流程在退出前发起的最后一次刷新。

超时后由原生窗口层的看门狗继续兜底。关闭一个仓库窗口不影响其他窗口。

## 7. 测试

- `test/app/repository_session_test.dart` 用临时真实仓库覆盖打开、分页、刷新、写操作后的重读、
  过期结果丢弃和错误提示。
- `repository_change_monitor_test.dart` 注入确定性的文件事件流，覆盖范围分类和防抖；
  `repository_shutdown_test.dart` 覆盖关闭屏障、在途任务和进程终止。
- 窗口生命周期和真实子进程由 `integration_test/macos_core_workflow_test.dart` 覆盖。
