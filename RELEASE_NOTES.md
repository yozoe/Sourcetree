# Release Notes

> 发布说明 / Release notes: 用户可见变化以中文记录，并提供英文对应摘要。

## Unreleased

- 分支、标签、远端、历史提交和侧栏分组标题的右键菜单现在立即弹出，不再有动画。
  Context menus for branches, tags, remotes, commits and sidebar headings now open instantly, without an animation.
- 改动文件很多时，文件列表不再卡顿：1000 个文件时点选一个文件，从卡住约 5 秒变为立即响应；全部暂存大量文件也更快。
  The changed-files list no longer freezes with many files: selecting one of 1,000 files used to block for about 5 seconds and is now immediate. Staging everything at once is also faster.
- 打开很大的差异后，搜索和刷新不再反复卡顿；差异正文现在真正使用等宽字体显示。
  Searching and refreshing no longer stall while a very large diff is open, and diff text now really uses a fixed-width font.
- 修复文件有多处改动时，放弃、暂存、取消暂存或回滚某个区块会连同它上面的区块一起处理的问题；此前放弃区块可能因此永久丢失其他改动。内容重复的文件也不再可能处理到错误位置。
  Fix discarding, staging, unstaging or reverting one hunk also affecting every hunk above it, which could permanently lose other edits when discarding. Files with repeated content can no longer be changed in the wrong place.
- 确认放弃或回滚区块期间，如果文件或提交已变化，操作会取消，不再作用到另一个区块。
  If the file or commit changes while you confirm a hunk discard or revert, nothing is changed instead of acting on a different hunk.
- 文件在普通文件与符号链接之间转换时，不再提供按区块操作，避免写入错误的暂存内容。
  Hunk actions are no longer offered when a file changes between a regular file and a symbolic link, which could stage wrong content.
- 编辑交互式变基列表期间，如果分支有了新提交或切换了分支，变基会被拒绝，不再丢掉新提交。
  An interactive rebase is refused if the branch gained commits or another branch was checked out while you edited the list, instead of dropping the new commits.
- 冲突处理更安全：选用某一侧或重新合并前会先确认；某一侧删除了文件时，选用它会真正删除文件；合并结果仍有冲突标记时会提醒；文件已被其他程序修改时不会覆盖，并可复制刚编辑的结果。
  Safer conflict handling: taking a side or redoing the merge asks first, taking a side that deleted the file really deletes it, saving text with conflict markers warns you, and a file changed by another program is not overwritten, with a button to copy your edited result.
- 仓库清单文件读取失败后，不再被已打开的窗口自动覆盖：能重新读取时合并原清单，无法解析时先保留一份副本。
  A repository list that failed to load is no longer overwritten by open windows: it is merged once readable, and an unreadable file is copied aside first.
- 未检出的本地分支右键菜单新增“推送此分支…”，打开推送面板并预选该分支，无需先切换过去。
  Local branches that are not checked out now have "Push This Branch…" in their context menu, which opens the push panel with that branch selected.
- 在仓库窗口按 ⌘R 可刷新当前仓库。
  Press ⌘R in a repository window to refresh it.
- “历史”标题旁新增范围下拉，可选择“所有分支”“当前分支”或任一本地分支；选择左侧范围外的分支会自动切回“所有分支”。
  A menu next to the History title shows all branches, the current branch or any local branch. Selecting a branch outside the current view switches back to all branches.
- 鼠标停在左侧的远端名称上会显示它的地址，右键可复制远端地址；地址中的密码和令牌会先去除。
  Hover a remote in the sidebar to see its URL, or right-click to copy it. Passwords and tokens are removed first.
- 右键左侧的“分支”或“标签”分组标题，可以创建分支或标签。两个弹窗改为更紧凑的布局：可以直接输入提交 ID，名称重复时会立即提示。
  Right-click the Branches or Tags heading in the sidebar to create a branch or tag. Both dialogs have a tighter layout, accept a typed commit ID and flag names that already exist.
- 左侧导航的“标签”移到“分支”和“远端”之间，没有标签时也会显示；分组标题前加上了对应图标。
  Tags now sit between Branches and Remotes in the sidebar and stay visible when the repository has none. Sidebar headings now have icons.
- 修复历史搜索隐藏当前提交时，“未提交的更改”下方的灰线悬空的问题；创建补丁窗口在有搜索词时也不再按过滤后的提交重新画图，连线与主窗口一致。
  Fix the workspace line dangling when a history search hides the current commit, and keep the Create Patch window's graph consistent with the main window while a search is active.
- 恢复贮藏时如果无法还原原有的暂存状态，会提示所有改动已变为未暂存；选择“弹出”时贮藏会保留，不再连同暂存信息一起删除。
  When a stash's staged state cannot be restored, you are now told that all changes are unstaged, and popping keeps the stash instead of deleting it.
- 已有推送进行时，推送或删除远端标签和远端分支会提示稍后再试，不再接管正在进行的推送的取消按钮和进度。
  Pushing or deleting remote tags and branches while another push runs now asks you to retry later instead of taking over that push's cancel button and progress.
- 修复在“文件状态”页拖动分栏时卡顿的问题：拖动只调整布局，不再每一帧重新计算菜单状态和整个仓库视图。
  Fix stutter when dragging dividers on the File Status page: dragging now only updates the layout instead of recomputing menu state and the whole repository view on every frame.
- 修复提交详情中的本地分支标签与历史列表颜色不一致的问题。
  Fix local branch labels in commit details using a different color from the history list.
- 提交图走线更整齐：合并出来的线加在右侧，已有的线保持竖直，不再逐行向右错位；指向同一来源的合并共用一条线；连线交叉处留出小间隙，便于分辨；工作区没有未提交更改时，左侧不再预留空车道。
  Cleaner commit graph lines: merge paths open on the right while existing paths stay vertical, merges from the same source share one path, crossings leave a small gap, and the left lane is no longer reserved when the working tree is clean.
- 提交图不再限制为 8 条线：拖宽图表列或窗口即可显示更多，手动调整过列宽时以该宽度为准。放不下的路径用“···”和空心圆表示，悬停可查看数量，不再把无关提交连成一条线；多个分支汇入同一提交时各自可辨；旁支不再与当前分支同色。
  The commit graph is no longer limited to eight lanes: widen the graph column or the window to see more. Paths that do not fit show as dots and hollow nodes instead of joining unrelated commits, joining branches stay distinct, and side branches never reuse the current branch color.
- 历史列表同时显示远端跟踪分支，提交顺序与 Sourcetree 打开“显示远端分支”时一致：被合并的提交紧跟在合并处附近，提交图不再出现贯穿大段历史的长台阶线；只存在于远端的提交也会列出。提交节点放大到 9px，与连线对比更清楚。
  History now includes remote-tracking branches, matching Sourcetree's order with remote branches shown: merged commits appear next to their merges, so the graph no longer stretches long staircase lines across unrelated history, and remote-only commits are listed. Commit dots are now 9px for clearer contrast with the lines.

- 修复拉取：本地与远端分叉时可以正常合并；默认分支改为上游或同名分支，都没有时须手动选择；遇到冲突或合并尚未提交时会给出对应提示。
  Pull now merges diverged branches, defaults only to the upstream or same-named branch, and explains conflicts and uncommitted merges.

- “推送修订版本…”现在只推送所选提交及其之前的提交，可指定远端和目标分支，不会强制覆盖。
  Push Revision now pushes only the selected commit and its ancestors to a chosen remote branch, without forcing.

- 修复交互式变基向下拖动时少移一位、范围内有合并提交时报错的问题。合并提交不会列出，变基后历史变为线性；停在“编辑”步骤时不再显示已完成。
  Interactive rebase reorders commits correctly, handles ranges with merges by making them linear, and reports when it pauses at an edit step.

- 中止变基、遴选或回滚前会如实说明哪些改动会丢失，暂停提示里的“放弃”也需要确认。没有可提交内容的遴选或回滚可以跳过。
  Aborting a rebase, cherry-pick or revert now states what will be lost and always asks first. Empty cherry-picks and reverts can be skipped.

- 推送标签、删除远端标签和删除远端分支时，需要认证会弹出输入框，也可以取消。
  Pushing tags and deleting remote tags or branches can now prompt for credentials and be cancelled.

- 修复多项 Git 操作：合并提交不再导出成其他提交的补丁；取消暂存重命名会同时还原旧路径；分支与标签同名时可正常切换、合并和删除；合并信息只显示分支名；首次提交前可取消暂存又被修改过的文件；启用 `diff.noprefix` 时可按区块暂存；贮藏无法还原暂存区时仍会恢复文件内容。
  Fixes for merge-commit patches, unstaging renames, branches and tags that share a name, merge messages, unstaging before the first commit, hunk staging with `diff.noprefix`, and restoring stashes whose index cannot be reapplied.

- 界面图标换成一套自绘的线性图标。“获取”改为云加下箭头，“刷新”保留环形箭头，两者不再相似；提交、分支、合并、变基、遴选和游离 HEAD 各有独立图标，工具栏数字角标不再遮挡图标。
  A new line icon set replaces the stock icons. Fetch is now a cloud with a down arrow, so it no longer resembles Refresh, and toolbar counts no longer cover their icons.

- 修复从其他应用切回或刷新仓库后，历史视图跳到最新提交并只剩第一页的问题；现在会保留所选提交、文件、Diff 和已加载的历史。
  Keep the selected commit, file, Diff and loaded history when returning from another app or refreshing the repository.

- 推送弹窗默认勾选当前本地分支并置顶，保留所选远端已有的上游映射。表头可全选分支，标签可单独勾选，点击“推送”才会执行。
  The push dialog preselects the checked-out branch, shows it first and uses its configured upstream on the selected remote.

- 提交历史顶部的“未提交的更改”改用更大的粗体字，方便从普通提交中找到工作区改动。
  The uncommitted changes entry now stands out in the history list with larger, bold text.

- 修复启动恢复覆盖手动合并标签的问题。历史中的短引用会给提交标题留出余量，长 Diff 行按实际字形计算滚动宽度，选中文件的增删计数在浅色与深色下更易辨认。
  Workspace restoration preserves manual tab merges. Short refs leave room for commit titles, diff scrolling accounts for glyph widths, and file counts retain contrast on selected rows.

- macOS 合并窗口中的仓库标签现在可以直接拖出标签栏。标签离开标签栏后立刻变成完整窗口并跟随指针，松手后停在当前位置，也可以不松手拖回标签行重新合并。拖动后台标签时原窗口保持当前仓库，按 Esc 放回原位。
  Dragging a tab out of the strip now turns it into a full window that follows the pointer. Drop it anywhere, drag it back onto a tab row to merge, or press Esc to put it back.
- 拖动 macOS 仓库窗口到另一个工作区时，目标标签会滑开，为拖入的仓库留出位置。左右移动可选择插在最前、中间或最后，松手后按预览顺序合并。拖离时标签收回，开启“减少动态效果”时直接切换布局。

- 空仓库首页采用分栏布局，主操作为打开本地仓库，克隆与初始化各有用途说明。小窗口与大字号下支持纵向排列和滚动。

- 工作区列表按焦点显示选中底色，引用与文件行更紧凑。窄列内可横向滚动查看完整引用徽标。默认侧栏宽 240px，Diff 正文使用 12px 等宽字体，文件增删计数带对应状态色。历史顶部入口改为“未提交的更改”，新增和冲突文件分别显示 Git 状态字母 A、U。

- 引入 Git Desktop 设计规范：界面改用冷灰中性色和单一青色强调色，文件状态、Diff、远端分支、标签和提交图车道都有独立语义色；按钮与输入框圆角调整为 5px，菜单 8px，弹窗 12px；弹窗标题去掉灰色底条；浅色与深色主题的文字对比度均不低于 4.5:1。
  Introduce the Git Desktop design system: cool neutral surfaces with a single cyan accent, dedicated colors for file status, diffs, remote branches, tags and graph lanes, 5px control radius, 8px menus, 12px dialogs, and dialog titles without the gray band. Text contrast is at least 4.5:1 in both themes.

- 应用图标中的分支图形略向右移，修正看起来偏左的问题。
  The branch mark in the app icon is shifted slightly right so it looks centered.

- 重新设计应用图标：深色底板上，青紫渐变主线分出一条粉色分支，节点带霓虹发光，小尺寸下仍清晰可辨。
  Redesign the app icon as a neon branch mark: a cyan-to-violet main line with a pink feature branch and glowing commit nodes.

- 窗口移动和分隔线拖动暂停后才保存布局，减少连续拖动时的卡顿。关闭或退出时保存最后一次调整。
  Batch layout saves after window and divider drags pause, and retain the final adjustment on close or quit.

- 重启后恢复仓库首页、各仓库独立窗口与合并标签组的大小、位置和显示器，并记住标签总览位置。原显示器断开时窗口会移到当前主屏可见区域。
  Restore window size, placement, and display for the repository browser, individual workspaces, and the merged group. The tab overview also remembers its position.
- 工作区的分栏、历史列宽、文件与 Diff 分隔线、暂存区高度，以及仓库详情和补丁弹窗布局现在按仓库记忆。
  Remember pane sizes, history columns, file/Diff splits, staging height, and resizable dialog layouts per repository.

- 左侧分支列表的领先和落后计数现在共用一个随浅色或深色主题变化的圆角标签背景。
  Ahead and behind counts in the branch sidebar now share a rounded badge in both themes.

- 修复当前分支 HEAD 不在历史首行时，顶部未提交更改节点下方的图线断层；连接沿最左车道延续到实际 HEAD，HEAD 不可见时不绘制悬空连接。
  Fix the workspace graph connection when the current branch HEAD appears below the first history row; connect only to a visible HEAD.

- 发布校验范围：AskPass helper/broker 现在随应用同时编译为 arm64 与 x86_64；Release 构建不注入
  `get-task-allow`，并通过嵌套代码签名完整性检查。本项目当前只验证本机 ad-hoc 构建，不进行外部发布签名。

- M3 开始收敛高风险写操作结果：批量删除本地或远端引用时，前序删除成功而后续失败会在操作日志中明确显示“部分完成”；Push 在进程异常或取消后无法确认远端是否已接收目标提交时会显示“结果不确定；请刷新确认”，不会伪造成功或自动重试。
- Fetch 全部远端时若前序远端已更新而后续失败，会记录结果不确定并要求刷新核对各远端引用；Pull、Push 和引用删除在写入完成但本地刷新失败时同样保留不确定状态。
- Commit All、Commit Selected、普通提交及 amend 现在也会写入操作日志；提交已完成但状态刷新失败时显示结果不确定，避免把已经创建的提交误报为失败。
- Merge 与历史提交合并现在也写入操作日志；冲突结果会保留 Git 的恢复状态并记录失败原因，刷新失败则显示结果不确定。
- Reset 和停止追踪等文件写操作现在写入独立的“文件操作”日志；写入后刷新失败会显示结果不确定，不会覆盖或清理用户文件。
- Diff 区块暂存、取消暂存和放弃现在也记录文件操作结果；过期上下文被 Git 拒绝时不会清空或伪造工作区状态。
- 添加/移除远端和创建本地分支现在分别写入远端配置、引用操作日志；刷新失败时显示结果不确定并保留可恢复状态。
- 标签创建/删除现在写入引用操作日志；远端或本地一侧先成功、另一侧失败时明确标记部分完成。
- 分支创建、切换、重命名、远端分支检出和提交检出现在写入引用操作日志；刷新失败时显示结果不确定。
- Clone 取消路径继续区分 Git 启动前的安全取消和运行中取消留下的部分 Git 数据，并在操作日志中记录“已取消”。
- 冲突文件解决和内部合并结果保存现在写入文件操作日志；冲突仍存在时不会伪造完成，会保留恢复入口。
- 历史提交文件恢复现在也写入文件操作日志；Git 已写入但状态刷新失败时明确记录结果不确定。
- Diff 区块暂存、放弃以及冲突 ours/theirs 选择的刷新失败边界现在有直接测试覆盖，并统一显示结果不确定。
- 变基、遴选和回滚的 Continue/Abort 写入成功但刷新失败边界现在也有直接测试覆盖。
- Rebase Continue 的刷新失败结果也已纳入同一组恢复验收。
- 仓库初始化现在也记录引用操作结果，初始化成功但打开状态刷新失败时会显示结果不确定。
- M3 高风险操作异常矩阵已完成：所有已交付 Git、文件、Diff 和冲突恢复入口均覆盖失败、取消、冲突、部分成功、结果不确定及刷新失败边界。
- 修复标签创建竞态：本地标签创建本身失败时记录为失败，只有本地标签已创建但后续远端推送失败时才记录为部分完成。
- Fetch、Pull、Push 和贮藏的运行中取消现在都有真实 Git runner 注入覆盖；取消会终止进程并记录“已取消”，写入完成但刷新失败会记录“结果不确定”并保留手动刷新路径。
- 合并、变基、遴选和回滚的写入后刷新失败现在也统一记录“结果不确定”，不把已改变但尚未重新读取的仓库状态误报为普通失败。
- 整文件暂存和取消暂存现在写入文件操作日志；刷新失败时保留不确定状态并要求重新确认索引。
- 忽略规则、工作区复制、移动和删除现在也写入文件操作日志；逐项失败、部分完成和刷新失败会保留实际结果。

- 完成 M1 原生菜单状态收尾：已交付的“仓库”“动作”“窗口”入口使用独立语义 action ID，并只作用于当前 key workspace；菜单 capability 快照按 Flutter Engine 隔离并携带单调递增 generation，迟到的旧快照会被拒绝。窗口切换、选择或 Git 能力变化、后台任务、窗口关闭和 Engine 销毁后，旧菜单状态不会重新启用操作；真正未交付的入口继续显示“（待实现）”并仅提示，不执行 Git、文件或窗口操作。


- 恢复历史提交“提交改动”区域的左右分栏拖动：文件列表与 Diff 之间新增可访问的调整手柄，支持拖动改变宽度并在窗口缩放时保持安全最小边界。

- 优化自动刷新：读取 Git 状态和工作区 Diff 期间保留当前提交改动、文件选择及 Diff 内容，数据准备完成后一次性替换；编辑器保存触发刷新时不再先显示空白区域，只有提交或文件确实失效时才清除对应内容。

- 工作区单文件“外部差异比对”现已接入 Apple FileMerge：已暂存行严格比较 `HEAD/index`，未暂存行严格比较 `index/worktree`；读取前刷新并复核 Git 状态，不运行仓库配置中的 external diff/textconv。

- 工作区文件右键菜单的“创建补丁…”现可将所选已跟踪文件相对 `HEAD` 的完整改动导出为二进制补丁；执行前重读 Git 状态，包含重命名旧路径，限制 16 MB 且不会覆盖已有目标。未跟踪、冲突和非 UTF-8 路径仍明确标注“（待实现）”。

- 历史文件右键菜单的“外部差异比对”现会将所选提交与第一父提交的原始文件内容交给 Apple FileMerge；新增或删除使用空内容作为缺失侧，每侧限制 16 MB，临时文件随工作区清理，且不会执行仓库配置中的外部命令。未安装 FileMerge 时会明确提示失败。

- 历史提交文件右键菜单的“打开已选定版本”现可二进制安全地打开该提交中的原始文件内容，不读取或覆盖当前工作树。超过 16 MB、输出截断、非 UTF-8 路径和删除记录会被拒绝；AppKit 使用权限为 `0700` 的临时目录与 `0600` 文件，并在工作区关闭时清理。

- 工作区文件右键菜单的“应用补丁…”现已接入既有补丁检查/应用面板，继续支持默认 `-p1`、显式 strip 层级和仅检查模式，并在仓库忙碌或等待冲突恢复时禁用。

- 工作区文件右键菜单的“忽略…”现已复用原生“动作”菜单的规则预览与安全写入流程，可选择共享 `.gitignore` 或本机 `.git/info/exclude`；确认前后都会按最新 Git 状态复核选择，且不会自动停止追踪已有文件。

- 工作区文件右键菜单的“在终端中打开”“快速查看”“查看选中的修改日志…”和“审查选定的项目”现已接入既有真实能力：终端与文件历史只接受安全的单选，Quick Look 与内置审查支持多选；执行前按最新 Git 视图复核选择，AppKit 文件动作再校验当前窗口归属、路径边界及全部目标存在性，不会部分处理失效多选。

- 历史提交文件右键菜单的“打开当前版本”“在 Finder 中显示”和“快速查看”现已接入 macOS 原生文件能力；操作只针对同一路径当前仍存在的工作树版本，Flutter 先复核历史选择，AppKit 再校验当前 Engine 的仓库归属、路径边界和执行时存在性，不会把历史 blob 误当作当前文件。

- 历史提交文件右键菜单的“复制路径到剪贴板”现可复制仓库相对路径；写入系统剪贴板前会复核当前提交和文件选择，非 UTF-8 路径继续禁用并明确标注“（待实现）”。

- 历史提交文件右键菜单的“重置到提交…”现已交付：确认框会显示来源提交、路径以及对已暂存/未暂存内容的覆盖影响；执行前重新读取 Git 状态、进行中操作并复核提交与路径选择，然后仅将该路径的提交版本写入 index 和 worktree，不移动 HEAD 或改写历史。目标提交已删除该路径时会恢复为删除状态；detached HEAD 可用，非 UTF-8 路径、冲突操作、后台任务和过期选择会被拒绝。

- macOS 原生“动作 → 提交…”现复用“提交选中项”流程，只预览和提交当前 key workspace 的可见文件选择；提交前重新读取 Git 状态并校验路径范围，其他已暂存文件保持不变，冲突、过期选择或后台任务期间入口禁用。

- macOS 原生“仓库 → 重置…”现可从已加载历史选择目标提交，“动作 → 重置到提交…”可直接使用当前可见历史选择；两者复用既有 soft/mixed/hard 应用层流程并默认 mixed，hard 会列出将永久丢失改动的已跟踪路径且必须再次勾选确认。“动作 → 重置…”则只对全部可恢复的工作区已跟踪修改或删除启用，经确认后将所选路径的 index 与 worktree 恢复到 HEAD。所有入口按当前 key workspace 隔离，并在后台任务、冲突操作、游离 HEAD 或过期选择下禁用。

- macOS“窗口 → 显示所有标签页”现会为当前合并工作区组打开原生、可键盘聚焦的标签总览；总览标记当前仓库，可切换到任一组成员，并在窗口组变更时自动关闭，不影响各标签的独立 Flutter Engine 和 Git 会话。

- macOS 原生“动作 → 审查选定项目”和历史文件右键审查现已接入内置只读 Diff：工作区支持多文件切换，历史文件按所选提交读取；快速切换或关闭弹窗会取消过期 Git 查询，且审查不会自动暂存、提交或改变主工作区选择。

- macOS 原生“动作 → 移动…”现可预览并移动当前工作区普通文件；同卷采用排他原子移动，跨卷先持久复制再校验并删除源文件。已有或竞态创建的目标不会被覆盖，源文件在跨卷复制期间变化或无法安全删除时会保留双方并明确反馈。

- macOS 原生“动作 → 复制…”现可把当前工作区选择复制到用户选择的目录；确认框会预览全部目标并在开始前拒绝同名冲突，执行时再次复核 Git 来源，采用可取消的临时文件与排他发布，绝不覆盖既有文件。当前安全边界仅包含普通文件，不复制符号链接或目录。

- macOS 原生“动作 → 忽略…”现提供变更预览，可按精确路径或文件扩展名生成规则，并选择共享的仓库 `.gitignore` 或仅本机生效的 `.git/info/exclude`；规则按字面路径转义、自动去重，执行前复核 Git 状态，且不会停止追踪已有文件或覆盖确认后发生的外部规则更新。

- macOS 原生“动作 → 查看选中的修改日志…”现已接入既有只读文件历史窗口，支持当前单个已跟踪工作区文件和历史提交文件；多选、未跟踪文件与非 UTF-8 路径保持禁用，查询不会改变主工作区选择。

- macOS 原生“动作”菜单的“继续/中止”现会根据当前仓库动态显示合并、变基、遴选或回滚，并只路由到当前 key workspace；存在未解决冲突时继续保持禁用，中止操作会先说明恢复影响并确认，完成或失败后均以刷新后的 Git 状态为准。

- macOS 原生“解决冲突”菜单现支持对当前单个冲突文件使用 Git stage 2、使用 stage 3 或将工作区结果标记为已解决；版本名称会按合并、变基、遴选或回滚显示真实来源，缺失的 stage 保持禁用，执行前重新读取 Git 状态并拒绝过期选择。

- macOS 原生“仓库 → 提交所有…”和“提交选中项…”已接入范围明确的提交流程：前者预览并提交全部已跟踪改动及已有暂存内容但排除纯未跟踪文件，后者只提交所选路径的完整工作区版本并保留其他已暂存文件；提交前会重读状态，失败后会显示刷新后的索引结果。

- macOS 原生“仓库 → 添加远程仓库…”已接入本地 Git 配置流程：表单校验远端名称重名，拒绝内嵌凭据、签名查询参数、remote-helper 与不受支持协议，明确添加操作不会自动连接、抓取或推送。

- macOS 原生“仓库 → 检出…”已交付紧凑目标选择面板，可搜索并按本地分支、已获取远端分支和已加载提交分组浏览；切换本地分支时由 Git 判断未提交改动能否安全携带，远端分支仅在工作区干净且不会与同名本地分支冲突时可选，提交目标会在确认后进入分离 HEAD。

- macOS 原生“仓库 → 交互式变基…”已接入现有 todo 编辑器：仅对当前 key workspace 生效，在工作区干净、HEAD 未游离、无其他写任务且选中了 HEAD 之前的可见提交时启用；执行前仍由 Flutter 与 Git 重新校验。

- 修复 macOS 原生“动作”菜单在切换到历史提交详情后仍使用已隐藏的工作区多选的问题；文件目标现以当前可见提交文件为准，批量“停止追踪”仅在所有工作区选中项都适用时启用。

- 修复启动恢复期间主动拆出的工作区可能被迟到的 Git 验证回调重新并入的问题；拆出操作现在会立即更新待恢复的合并成员集合。

- macOS 原生“窗口 → 移动到显示器”现在会在每次展开时动态列出在线屏幕并标记当前屏幕。选择其他屏幕后，首页或工作区窗口会保留其相对中心位置移动到目标屏幕，并限制在目标 `visibleFrame` 内；较小屏幕会安全收缩窗口，显示器热插拔后不会使用旧菜单目标。

- macOS 原生“窗口”菜单现可循环显示合并组的上一个/下一个工作区、显示或隐藏自绘标签栏，并通过“从组中移除窗口”或“将标签页移到新窗口”拆出当前工作区。拆出过程保留对应 Flutter Engine、Git 会话和窗口可见性；剩余两个以上窗口继续成组，只剩一个时解除该组。部分拆组现在会保存明确的组成员与顺序，重启后仍恢复为原来的标签组和独立窗口；旧版全部合并偏好会自动迁移。

- macOS 原生“动作”菜单的“打开”“在 Finder 中显示”“在终端中打开”和“快速查看”现已交付：只作用于当前前台工作区，支持工作区文件多选与历史文件的当前工作树路径；Flutter 先限制路径不得越出工作树，AppKit 执行时再检查存在性，失效的多选不会被部分执行。无文件选择时 Finder 和系统 Terminal 使用仓库根目录；自定义终端仍待后续设置集成。

- macOS 原生“动作 → 移除…”现已接入文件列表已有的批量删除流程：仅对当前前台工作区中全部可安全处理的选择启用，确认框列出目标并说明未提交内容不可恢复；执行前重读 Git 状态，结果区分成功、已不存在和失败，不会直接修改索引或提交历史。

- macOS 原生“窗口”菜单的“填充”“居中”及“移动与调整大小 → 靠左/靠右”现已交付：首页与仓库工作区都会依据当前显示器的 `visibleFrame` 调整，不遮挡菜单栏或 Dock，并在窄屏上遵守窗口最小宽度；调整后的内容尺寸按窗口类型保存。

- macOS 原生“动作”菜单的“添加到索引”和“从索引中取消暂存”现已交付：菜单按当前前台工作区的单选或多选文件集合动态启用，复用文件列表已有的批量暂存切换与 Git 状态刷新；混合选择只处理与菜单方向一致的文件，冲突、非 UTF-8、过期选择或后台任务占用期间保持禁用，并且不会作用于后台仓库。

- 左侧“分支”导航的本地分支叶节点默认移除带车道颜色的图标，减少视觉噪声；当前选中的分支仍保留蓝色圆点，目录折叠、选择、双击切换和右键操作保持不变，历史 Graph 与提交标签仍显示真实车道颜色。

- 修复自动刷新重复上报当前仓库时被误判为重复窗口并自动关闭的问题；已完成验证的工作区现在会忽略重复登记，仅未验证的临时窗口参与去重关闭。

- 修复应用重启发生在工作区验证回调完成之前时，已打开窗口未写入恢复列表、重启后只剩仓库管理页的问题；退出阶段现在也会保存已有路径的工作区。

- 修复应用重新运行时偶尔只恢复工作区、未恢复上次合并标签组的问题；退出清理开始前现在会再次保存已验证窗口的顺序和合并状态。

- 修复工作区切换或刷新后，迟到的旧仓库状态通知被误判为重复窗口并自动关闭当前 Tab 的问题。

- 修复 macOS 恢复合并工作区时，仓库验证超过 30 秒会自动关闭其中一个窗口的问题；超时现在只结束本批次的合并等待并保留窗口，迟到的验证仍可正常完成登记。

- 性能与稳定性：历史提交 Graph 的后备拓扑现在复用当前提交页缓存，引用导航的平面分区改为
  按需构建，本地分支顶层行和折叠远端不提前创建子项，提交历史搜索输入按 220ms 防抖合并，提交历史引用标签使用一次索引，提交面板仅监听提交所需字段，查询未变化时跳过重复状态发布，调整列宽或切换面板时减少全量重算；推送配置读取远端
  地址失败会正确结束加载并允许重试。Git 结果、状态边界和用户操作契约保持不变。

- 校对并补全核心 Git、AskPass、窗口桥接、会话存储和历史解析 API 的中英双语注释；README、实施规划、性能基线、AskPass、菜单、窗口模型、优化建议和本文件新增双语导语。
  English: Proofread and completed bilingual comments for core Git, AskPass, window-bridge, session-store, and history-parser APIs; added bilingual introductions to the README, implementation plan, performance baseline, AskPass, menu, window-model, optimization, and release-note documents.
- macOS 原生“仓库”菜单的“刷新”“抓取…”“拉取…”“推送…”和“提交…”现已交付：五者
  只作用于当前 key workspace；抓取、拉取、推送和提交复用既有对话框，并按 Flutter 的最新仓库
  capability 动态启用，避免后台任务、暂停操作、缺少远端/upstream 或无可推送/提交改动时误触发。
- 原生“仓库”菜单的“分支…”和“贮藏…”也已接入既有分支管理与贮藏创建流程，并按当前工作区
  capability 动态启用。
- 原生“仓库 → 合并…”现已接入既有本地分支合并流程：只对当前 key workspace 生效，选择界面明确展示来源与当前目标分支，并在附着 HEAD、有其他本地分支、无冲突且无后台写任务时启用；实际合并仍由 Git 校验，冲突保留为可继续处理的暂停状态。
- 原生“仓库 → 标签…”现已接入既有标签管理面板：优先使用当前选中提交、否则使用 HEAD 作为新标签默认目标，继续支持轻量/附注标签、可选远端推送、删除确认和部分成功反馈；没有有效提交目标或仓库写入被阻塞时禁用。
- “仓库详情…”新增可撤销的仓库信任选项：默认“未确认（默认限制）”，可明确选择信任或受限。
  选项按 Git common-dir 与 worktree 身份保存，绝不按路径推断，也不修改 `safe.directory`、全局
  或系统 Git 配置；应用自有的外部扩展在未确认或受限时保持关闭。本地偏好存储不可用时会回退到
  安全的未确认状态，不会让仓库详情永久停留在加载中。

- 工作区新增自动刷新：监听当前 worktree 和实际 Git 管理目录，编辑器或其他工具修改文件后会防抖合并并轻量重读 Git status 与当前 Diff；HEAD、refs 或仓库操作元数据变化才重载历史。刷新读取期间继续监听并按事件代际补读，持续事件采用最大等待和完成后冷却抑制刷新风暴；应用 Git 写操作期间事件会延后合并，窗口恢复前台时完整校准状态、引用和历史，手动刷新入口继续保留。
- 自动刷新在 Git 确认工作区状态未变化时不再发布重复会话状态；历史提交图拓扑在 Diff、选择和操作状态更新期间复用，减少无效重建与滚动重绘。
- 历史页的后备提交图现在按当前不可变历史快照缓存，调整列宽或切换详情时不会重复执行整段 Graph 计算；推送配置读取远端地址失败时会结束加载并保留可重试状态，不再永久显示进度。
- 安全加固：Clone 拒绝 Git remote-helper 与未知协议；远端分支删除拒绝 option-shaped 远端名；Git 错误额外脱敏 SCP 凭据、OAuth/刷新令牌、AWS 签名、URL fragment 和 Cookie/API Key 头。
- macOS 冲突写回恢复“完整临时文件 + fsync + 原子 rename”，发布前通过已打开文件的 device/inode 拒绝已检测到的并发替换，任何发布前故障均保留原文件；文件系统不提供按 inode 条件 rename，最终复核与 rename 间仍有极窄的非协作替换窗口。其他平台在等价安全句柄实现完成前拒绝内部冲突写回。Changes 删除逐级固定目录描述符并拒绝链接父级，目录无法安全递归时失败关闭。补丁在固定输出目录内写完后通过排他硬链接发布，不覆盖并发目标。
- Git 进程树跟踪会立即读取首帧，并使用 macOS 内核微秒启动时间或 Linux `/proc` start tick 校验 PID；后续快照不重叠，避免高频 `ps` 队列。AskPass helper 与会话使用同一可配置超时，关闭异常不再中断 Socket、broker 和临时目录清理。

- Clone 现在拒绝带凭据的 URI userinfo、query/fragment 或 SCP 密码形态地址，防止凭据进入 Git 参数和持久化远端配置；AskPass 的 60 秒限制改为每个提示阶段的空闲超时，支持同一操作安全完成多次提示。
- 所有公开 Git 读写流程纳入工作区关闭屏障；关闭后不再启动派生刷新或 Push 核验，取消会清理忽略温和终止的后代进程。Pull 与移除远端的异步预检也增加互斥、关闭和仓库代际复检。
- 首页恢复保留暂时离线仓库；跨窗口登记只在清单成功写盘后确认，持久化失败会显示错误，关闭 flush 不再伪装成功。
- Changes 删除会拒绝任一级父目录符号链接；macOS 冲突结果通过固定父目录句柄和原子替换写回；多文件补丁失败不再删除已公开的目标，避免竞态中删除并发替换文件。
- 引用、历史及工作区的普通写入入口现在统一按加载、后台任务和 Git 暂停状态禁用，冲突恢复操作按当前状态保留；冲突工具会按合并、变基、遴选或回滚显示准确的中性版本来源。
- 主 Diff 与冲突对比支持长行横向查看，分隔条支持方向键和 VoiceOver 增减调整。首页改为按完整父路径分组并对同名目录消歧，仓库条目支持键盘聚焦及 Enter/Space 激活；大字体高度不再在 1.6 倍封顶。
- merge、rebase、cherry-pick 与 revert 暂停状态现在统一阻止普通仓库写操作，斜杠分支叶节点不再绕过双击门禁；引用和提交提供 Enter 激活及 Shift+F10/Menu 键上下文菜单，文件菜单也可由键盘打开，分隔条聚焦时显示可见强调色。
- 冲突版本按钮及标题适配 900px 窗口、200% 文字缩放和长标签，省略内容可通过 Tooltip 查看。首页普通添加、选择、排序或拖入后的保存失败会提示更改仅保留在当前窗口且尚未落盘，拖入流程不再同时显示误导性的成功提示。
- macOS 原生“应用补丁”和“停止追踪”菜单现在消费 Flutter mutation capability，并在动作入口再次复核；后台任务或暂停 Git 操作期间保持禁用。未交付的 Preferences 菜单现直接标注“（待实现）”。

- Git 子进程现在隔离 IDE/终端继承的外部 AskPass；只有用户主动的远端操作会注入应用捆绑 helper，同一操作支持依次请求用户名和密码。取消会清理已启动的辅助进程并在无响应时升级终止，关闭工作区也会覆盖由该 Engine 启动的读取、暂存、提交和分支操作。
- 所有 Git 错误摘要和技术详情统一脱敏；仓库清单改为临时文件原子替换，读取损坏或 I/O 失败不再按空清单回写并会显示恢复提示，关闭 Engine 前会等待仓库清单与主题偏好写入完成。
- Fetch/Push 异步预检增加重入与仓库代际校验；推送后的 upstream 通过单条 Git 命令设置，避免只写入 remote 或 merge 一半配置。
- 补丁导出以原子硬链接发布已完成的临时文件，不再在“不存在”检查与重命名之间覆盖并发创建的同名文件；批量发布失败时保留已公开的目标并报告部分结果，避免在无法原子校验身份的情况下误删并发替换文件。冲突编辑结果通过同目录临时文件和固定父目录句柄原子替换，避免跟随竞态符号链接写出工作区。

- 修复仓库加载、Fetch/Pull/Push/贮藏及历史写操作期间刷新仍可触发的问题；变基与遴选/回滚的继续、中止按钮现在只在匹配的暂停状态且会话就绪时启用，历史区块回滚也不会在后台任务期间显示为可执行。
- 工作区文件选择被刷新清空或切换时，本地多选高亮会同步到会话模型，不再让 Diff、右键菜单目标与列表颜色互相矛盾。
- 内置冲突解决器改用最长公共子序列对齐左右文本，插入或删除不再让后续所有行错位；超大输入使用有界的按位置降级，避免二次复杂度内存占用。
- 紧凑工具栏、历史、文件及 Diff 行会随系统文字缩放增加高度，减少大字体下的裁切与溢出，同时保留桌面信息密度。
- 文档明确当前 macOS 窗口最小宽度为 900px，正常缩放最低进入两栏；低于 760px 的单栏仅是 Flutter 嵌入布局。实施规划同时将尚未交付的 Finder/终端入口恢复为“待实现”。

- 修复 Fetch、Pull、Push 或贮藏任务运行时工作区被加载骨架屏完全替换、无法切换引用的问题；已有仓库会保留导航、历史和详情，并以顶部进度提示当前任务。
- 首次读取仓库的加载页已从居中转圈卡片替换为响应式工作台骨架屏：宽屏预告引用导航、提交历史和详情三栏，中等与窄窗口自动收缩为两栏或单栏。加载说明、仓库路径和可用的取消克隆入口保持可见；已有数据时的局部刷新仍保留当前内容。
- 优化工作区刷新：暂存和取消暂存期间保留当前文件列表、历史与工作区入口，仅禁用冲突写操作，完成后只重读 Git 工作区状态并原子更新分组；处理中复选框保持原选中颜色且不可重复点击，“文件状态”标题显示小型进度和“正在更新”，不再用容易误解的灰色勾选框表达忙碌。从 `Uncommitted changes` 或“文件状态”手动刷新时也会保留入口和仍有效的文件选择，修复列表闪空及先跳到最新提交再切回的问题。刷新后已失效的文件选择和 Diff 会清除；重置最后一个改动会直接选中最新提交，不会停留在已消失的未提交行。
- macOS 仓库浏览器与仓库工作区现在会分别记住用户最后调整的窗口尺寸，下次启动按窗口类型恢复；恢复结果会限制在当前显示器可见区域内并重新居中，避免显示器变化后窗口落到屏幕外。多个工作区共享工作区尺寸偏好，不保存屏幕坐标；关闭其他旧工作区不会再覆盖最近调整的尺寸。
- 区块操作现在按来源明确区分：未暂存的普通已跟踪文本区块同时提供“暂存区块”和需确认的“放弃区块”，已暂存区块只提供“取消暂存区块”，历史提交中的文本新增、修改和删除区块提供“回滚区块”，反向应用到当前工作区且不改写历史。二进制、截断、冲突、重命名、复制以及同时改变已有文件模式（含 executable bit）的 Diff 不显示区块操作；上下文变化时 Git 会拒绝补丁并要求刷新。
- 修复工作区区块操作成功后跳到最新历史提交的问题；现在会恢复原“文件状态”或未提交改动入口，并在同一路径仍有改动时继续显示对应 Diff；已提交区块回滚后则继续选中原提交和文件。文件修改日志同时改为按字段边界解析合法控制字符，并在关闭窗口或快速切换提交时取消过期 Git 查询；非 UTF-8 路径会明确标注“（待实现）”且不再发起有损路径查询。
- 历史提交文件右键菜单中的“查看选中的修改日志…”现已交付：它会以所选路径打开独立的只读提交列表，覆盖已加载本地分支、跨单文件重命名继续追踪，并在选择提交后用该提交中的实际路径显示真实 Git 改动摘要和 Unified Diff；该查看流程不会修改仓库或主工作区选择。
- 修复首页关闭期间从工作区打开、克隆或初始化仓库后，下一次显示首页可能缺少该仓库记录的问题；窗口协调器现会保留未确认登记并在首页重新就绪后同步。
- 内部状态边界已整理：主题偏好、首页仓库清单和单仓库 Git 会话分别由 Riverpod 管理；主题跨窗口同步和仓库清单恢复的用户行为保持不变，首页恢复不再读取工作区历史或 Diff。
- 工作区移除了重复显示仓库名的 Flutter 标签条；主题设置已移至唯一的 Git 操作栏末端，并在无仓库、加载或错误状态下保留在右上角；多仓库切换仍由独立窗口及 macOS 合并窗口的原生标签完成。
- 桌面界面现改用项目内 Flutter Material 主题，不再依赖 `yeknom_ui_kit`。深色模式采用石墨色
  分层表面、蓝色强调色、低圆角控件和紧凑系统字体；浅色模式保持相同的信息密度。主题菜单
  仅保留系统、浅色和深色模式；已有偏好中的颜色预设会安全忽略并在下次保存时清理。
- 打开含历史的仓库时，提交详情和提交改动区域现会默认显示最新提交；若该提交有可预览文件，会自动显示首个文件的差异。空仓库及无文件改动的提交仍显示对应空状态。
- 提交历史的“日期”表头与每条相对日期现均左对齐，列宽调整后仍保持一致。
- 统一未交付操作的可见状态：菜单、按钮和子菜单等用户可触发入口现在直接在标签中显示“（待实现）”，不会只以禁用态或点击后的提示表达；正式交付时会与占位提示一并移除该标注。
- 工作区文件右键菜单及 macOS“动作”菜单的“停止追踪”现对普通已追踪改动和已暂存但未提交的新增文件开放；确认后从 Git 索引移除所选路径但保留本地文件。已有提交的文件会刷新为待提交删除，已暂存新增文件则恢复为未追踪；对话框会说明提交前置条件以及未写入 `.gitignore` 时可能再次被添加的限制。
- 停止追踪后的文件列表遵循 Git 原始状态：已有提交的文件会同时显示为已暂存的删除和同路径未暂存的未跟踪文件，不再创建额外的“已停止追踪”分组。
- macOS 原生“动作”菜单的“停止追踪”现已移除“待实现”占位：仅在当前前台工作区选中适用的已追踪或已暂存新增文件时启用，调用与文件右键菜单相同的确认、Git 状态二次校验和索引移除流程，不会操作后台仓库。
- macOS“动作”菜单的“停止追踪”现也接受历史提交详情中选中的文件路径；执行前会验证它仍在当前工作区索引中且本地文件存在，避免历史选择误作用于已删除或已变更的路径。
- 修复“停止追踪”目标与界面高亮不一致的问题：历史提交文件优先作为动作目标，确认框会列出实际路径；同一文件同时存在暂存和未暂存修改时，确认后仍会仅移除索引项并保留本地最新内容。
- 已暂存和未暂存的已跟踪修改或删除文件均可从右键菜单执行“重置…”：经确认后将选中路径的索引和工作区一起恢复到 HEAD，并明确提示会丢弃其暂存及未暂存内容；重置与写入前校验期间保留现有列表和入口并原子刷新状态，修复 `Uncommitted changes` 先跳到下方最新提交再切回的问题。未提交的新增、重命名、复制及冲突文件继续禁用该入口。
- 重置文件会在确认后重新验证目标在所选暂存区或工作区来源中仍有受支持的改动；若外部操作已改变来源或状态，则拒绝覆盖新的工作区内容并要求刷新后重试。
- 历史提交的文件列表新增 Sourcetree 风格右键菜单结构；所有尚未交付的项目都会直接标注“（待实现）”，“重置到提交…（待实现）”暂保持禁用，其余入口均为无副作用的待实现提示。
- 已存在合并工作区标签组时，从仓库管理页新打开的仓库会在 Git 验证成功后自动加入该组，并成为当前显示的标签。
- 仓库管理页的仓库条目现在需要双击才会打开或激活对应工作区窗口；单击不会再意外打开仓库。
- 仓库顶部 Git 操作栏现在完整显示可用操作，不再横向滚动；所有操作改为图标在上、标签在下的紧凑按钮，便于在同一行快速识别和使用。
- macOS 合并工作区窗口后，标题栏下方现在只显示一行 29pt 高的矩形标签：所有仓库按数量等分整行宽度，使用居中文字、直角选中态和 1pt 分隔线；过长名称显示省略号并保留完整悬停提示。应用不再同时创建系统胶囊标签条，切换时仍保留每个真实窗口及其独立 Flutter Engine 生命周期。
- 修复矩形标签按钮只按文字固有高度贴在标签条底部、导致标题栏与标签之间看似存在空隙的问题；按钮现在铺满 29pt 标签条并直接衔接标题栏。
- macOS 矩形工作区标签右侧新增关闭按钮；关闭任意标签只清理对应仓库窗口及其 Flutter Engine，关闭当前标签后自动切换到相邻工作区。
- 修复点击矩形工作区标签切换仓库时出现窗口缩放动画的问题；合并窗口现在关闭系统显隐动画，并原位同步标签标题与选中态，不再重复重建标签和调整 Flutter 内容区。空工作区随后绑定仓库时，标签文字、悬停提示和关闭按钮辅助说明也会立即更新。
- macOS 合并工作区标签现在支持拖动排序；拖动期间显示插入位置，松手后同步更新标签切换与关闭顺序，并保存为下次启动的合并标签恢复顺序。
- macOS 现在会在下次启动时自动恢复上次退出前仍打开的仓库工作区；若上次已选择“合并所有窗口”，恢复后的工作区仍会收拢为同一矩形标签组。手动关闭的窗口不会恢复，已移动、删除、不可读或不再能由 Git 验证的路径会自动清除。恢复状态仅保存本地路径和合并状态，不保存 Git 凭据、工作区内容或运行中的操作。
- 修复启动恢复合并标签组后，多个工作区残留的延迟置前任务互相抢占焦点、导致标签持续来回切换的问题；合并与标签切换现在会取消旧任务并只激活目标窗口一次。
- 修复恢复合并标签组时过早隐藏尚未完成初始化的工作区，导致重启后只剩一个可用标签的问题；现在会等待本批次全部仓库验证完成，再一次性建立矩形标签组。
- 恢复合并标签组只处理上次保存且明确属于该组的窗口，不会把启动期间新开或快照中独立的工作区意外加入；等待 Git 验证超过 30 秒只结束本批次等待并保留窗口，迟到的目标组成员仍可重新加入。
- 修复 `flutter run -d macos` 的运行时 Dock 视图在图标资源已有透明安全边距后再次缩进 11% 的问题；Debug 启动的蓝色图标底板现在与相邻应用保持相近的视觉尺寸。
- 调整应用与 Dock 图标中央 Git 标记的比例，使主节点、主干和侧分支在 Dock 小尺寸下与参考图标保持相近的视觉占比；连接处继续使用连续无缝的白色几何体。
- 更新 macOS 应用与 Dock 图标：采用原创亮蓝色圆角底板与白色树形提交标记，主提交、短主干和侧分支在小尺寸下保持清晰，
  并使用真实透明外圈控制 Dock 光学尺寸；不包含 Sourcetree 商标或专有素材。
- 扩充并中文化 macOS 原生“窗口”菜单：最小化、缩放、仓库浏览器、合并窗口和系统窗口列表保持可用；窗口平铺、显示器、窗口组、标签页和远端托管仓库入口标为“待实现”，在首页或工作区点击只显示原生提示，不会改变窗口状态。

- 扩充 macOS 原生“动作”菜单，按 Sourcetree 的菜单层级保留打开、外部工具、暂存/重置、冲突恢复、审查与文件操作入口；创建与应用补丁保持可用，其他项明确显示“待实现”并只提示，不会执行 Git 操作。

- 修复交互式变基向下拖动提交时的排序偏移；`reword` 在内置提交信息编辑器完成前不再显示，避免无提示保留原提交消息。
- 遴选或回滚因冲突暂停后，工具栏会持续显示对应的继续与中止入口；仓库详情的总提交数、日期与作者表统一按全部引用统计，避免分叉仓库中数据不一致。

- macOS 原生菜单栏新增“仓库”菜单。“仓库详情…”以可调整大小的窗口展示当前仓库的真实 Git 统计、作者提交占比、LFS 提示和本地磁盘占用；空仓库安全显示。其余仓库入口保留并标注“待实现”，不会执行 Git 操作；流程入口只保留 Git Flow，不展示不在支持范围内的 hg flow。
- 修复补丁相关弹框在窗口小于初始尺寸时越界或拖动边缘/角落可能异常的问题；补丁导出不再受主历史搜索过滤影响，空列表提示可关闭。补丁检查或应用失败不再把整个工作区错误化。

- 本地分支右键菜单现在与 Sourcetree 的交互保持一致：普通未提交改动不再禁用重命名和删除；重命名弹窗默认全选旧名称，删除弹窗显示目标分支并提供“强制删除”和“删除远程分支”选项。默认安全删除仍由 Git 拒绝未合并分支，强制及远端删除必须明确勾选，冲突或仓库操作进行中仍不可执行。
- 提交 Graph 改为 Sourcetree 式连续活动车道：未变化的路径保持垂直，仅在分叉插入或路径结束时让右侧活动车道以 2px 短斜线同步补位，不再无条件逐行重排，也不会保留贯穿长历史的空洞和长横线；颜色顺序调整为蓝、橙、红、绿、紫、青等参照层级。
- 提交 Graph 现在最多绘制 8 条物理车道；第九条及更右侧的逻辑路径会折叠进第八条溢出车道，复杂仓库的提交节点不再被裁切隐藏，也不会越界覆盖提交描述，待活动车道收缩后会恢复独立显示。
- 提交历史现在支持分页加载：首次显示 100 条，并固定本次读取的本地分支与 HEAD 对象 ID；滚动到列表末尾会基于同一引用快照读取更早的提交，外部 Git 客户端在分页间移动引用不会造成重复或漏页。当前筛选范围没有匹配项时仍可继续加载；读取失败不会丢失已加载历史，并可在末尾重试。
- 修复在选择首屏外的分支或标签后继续加载历史会打乱提交时间顺序和 Graph 拓扑的问题；分页现在只追加规范的 Git 历史，不受临时引用预览影响。
- 仓库管理页右侧新增当前分支和未提交文件数状态徽标；信息直接来自 Git 状态，游离 HEAD 与尚未首次提交的仓库会明确标注。工作区完成 Git 状态变化后会同步刷新对应条目。
- 仓库管理页现在会使用仓库根目录中可读取的 `icon.png` 作为圆形仓库图标；图片缺失、不可读或无效时继续显示默认 Git 图标。
- macOS“窗口”菜单新增“合并所有窗口”。打开两个或更多仓库工作区后，可将它们收拢为标题栏下方的单行矩形标签；标签显示仓库名，首页不参与合并，关闭当前标签只释放该仓库自己的 Git 与 Flutter 资源。
- 仓库管理页现在支持从 Finder 拖入一个或多个目录添加仓库：松开前显示接收提示，应用会识别并保存实际 Git 根目录，跳过重复、不可读取和非仓库目录。仓库仍按父目录分组，可在同组内拖动手柄调整持久化显示顺序；筛选时排序暂不可用，避免误移动未显示的条目。
- 修复仓库管理页“筛选仓库”输入框的文字和搜索图标未垂直居中的问题。
- 修复从 Dock 重新激活应用时总是跳回仓库管理页的问题；现在恢复最后位于前台的首页或仓库工作区，已关闭窗口则按工作区最近使用顺序回退。
- 修复提交历史和详情中标签沿用分支图标的问题；标签现在使用独立 tag 图标和橙色样式。
- 修复创建非法格式标签时误报“读取仓库时发生未知错误”的问题；现在会明确提示 Git 标签名称规则并保留技术错误详情。
- 历史提交右键菜单新增推送、变基（含交互式 todo 编辑）、soft/mixed/hard 重置、提交回滚、补丁导出和遴选。交互式 todo 支持拖动排序及 pick、edit、squash、fixup、drop；遴选、回滚和 edit/变基冲突均可继续或中止。变基、回滚和遴选会在工作区不干净或 Git 操作进行中时拒绝执行；hard 重置必须额外确认其丢弃已跟踪未提交改动的影响。合并提交的回滚和遴选会要求选择主线父提交，补丁导出采用原子替换避免写入失败破坏已有补丁文件。
- macOS 菜单栏新增“动作”→“创建补丁…”与“应用补丁…”。创建补丁窗口复用仓库历史页的提交表格、Graph、引用标签、文件列表、Diff 和提交详情，可多选历史提交、按从旧到新的顺序合并导出，或在所选目录中生成独立文件；现有目标文件不会被覆盖。应用补丁可试运行、选择基础路径，并明确区分 Git 默认 `-p1` 与显式 strip 0–3。试运行成功后不再让工作区停留在加载状态。菜单只路由当前前台仓库窗口，不会误操作后台最近使用仓库；两个窗口支持拖拽四边或四角调整大小，内容与圆角表面同步移动并保持在可见边界内。
- 修复附注标签留空说明时无法安全创建的问题；标签创建失败会显示 Git 的实际原因，若本地创建成功但远端推送失败，会保留本地标签并明确说明部分成功结果。
- 修复历史“合并…”忽略被选提交的问题；现在会确认并合并该提交。非提交对象标签不再被错误地作为提交详情加载；远端标签删除成功但本地删除失败时会明确显示部分完成状态。
- 左侧“工作区”新增“历史”入口。“文件状态”仍提供完整的工作区文件与提交入口；在“历史”中点击 `Uncommitted changes` 则保留提交图和历史分栏，仅选中该虚拟行并在下方显示工作区改动，不再跳转到“文件状态”。
- 新增历史提交的 Tag 工作流：右键提交选择“标签…”后可创建轻量或带说明的附注标签，默认指向该提交，也可选择已加载的其他提交；可选只推送该标签到一个已配置远端。左侧“标签”现在显示 Git 读取到的本地标签并可定位目标提交；删除页支持删除本地标签，或在明确确认后同时删除指定远端同名标签。所有写操作结束后重新读取 Git 引用，远端推送失败不会掩盖已成功创建的本地标签。
- 左侧远端导航现在按已配置远端分组，展开后显示 Git 返回的 `HEAD` 符号引用和远端分支；右键远端名称可从该远端获取，并打开预选该远端的拉取、推送配置。“移除远端”会明确说明影响并确认，只移除本地 Git 配置和跟踪引用，绝不删除远端仓库或远端分支。
- 选中左侧“文件状态”后，引用导航右侧现在完整显示工作区文件、Diff 与提交信息入口，并隐藏常规历史和提交详情分栏；底部入口继续使用既有提交面板和 Git 写入流程。
- 新增完整的贮藏工作流：工具栏“贮藏”和左侧“已贮藏”入口（固定显示在远端之后）以紧凑创建弹框保存当前改动，可填写说明并保留暂存区；入口支持重复打开，且在没有可保存的已跟踪改动、存在冲突或 Git 操作进行中时明确禁用。左侧“已贮藏”会固定展开真实 Git 贮藏列表，每条记录显示分支和说明；点击会隐藏常规历史与详情分栏，并在引用导航右侧完整预览其中的文件和 Diff，右键菜单可列出、恢复并保留、恢复并弹出，以及明确确认后删除。默认不包含未跟踪文件。恢复仅在干净工作区执行，使用 `--index` 还原暂存区，并在冲突时保留贮藏和刷新冲突状态；未跟踪的嵌套 Git 仓库需在其自身仓库中单独处理。
- 抓取操作改为配置面板：默认抓取全部远端，可选清理失效跟踪分支及抓取所有标签；真实 Git 操作仍支持取消并在结束后刷新引用状态。
- 推送操作升级为多分支配置面板：可选择远端、勾选分支、手动输入或选择目标远程分支、设置跟踪关系及推送所有标签；推送始终不使用 force，并会在结束后刷新 Git 状态。
- 新增带动画的分支管理面板：支持从当前 HEAD 或指定历史提交创建本地分支、选择是否立即检出；删除页可多选本地/远端分支、显示类型列，并在明确确认后安全删除、强制删除未合并本地分支或请求删除远端分支。
- 修复复杂游离 HEAD 历史使用旧 Graph 算法导致节点、连线和共同祖先汇合不完整的问题；当前 HEAD 谱系现在稳定占用主蓝色车道，历史搜索也继续复用完整历史计算出的 Graph 颜色与拓扑。
- 修复嵌套合并历史中过早压缩车道、遗漏分支节点和连接线的问题；未变化的并行分支保持垂直，路径集合变化时仅同步移动受影响位置右侧的车道，节点、连线、提交标签和左侧图标统一使用实际车道颜色。
- 修复 detached HEAD 下无法切回本地分支的问题：普通未提交或未跟踪改动现在会随安全的 `git switch` 保留；存在未解决冲突时仍会禁用切换，Git 拒绝覆盖风险时保留原状态。
- 历史提交列表移除行间分割线，并将每行高度从 20px 微调至 24px，让提交图、引用和提交说明更易于连续扫读。
- 恢复历史列表的图表、描述、提交、作者、日期表头；表头与提交行高度独立，仍保持 24px 行高和无行间分割线。
- 修复游离 HEAD 位于分支共同基点时的 Graph 车道分配：最左工作区车道现在连续贯穿到 HEAD 基点，`main` 和 `codex/conflict-demo` 仅从各自提交开始使用右侧独立车道并回连基点，不再出现断线或提前绘制的侧分支。
- 蓝色主分支与红色侧分支现在保持各自车道直到橙色共同父节点所在行，再于父节点处汇入，不再在各自末端提交行提前向左转向。
- 提交图逐车道核对上一行的真实连接，蓝色和红色分支首节点上方不再绘制悬空的多余竖线，同时保留通往共同父节点的连续线段。
- 主分支、其他本地分支和 HEAD/远端标签现在分别复用蓝、红、橙 Graph 色；主分支领先 upstream 时在提交行显示“超前 N 个版本”。
- 历史引用标签现在会在游离 HEAD 时继续把可推送的主本地分支（如 `main`）显示为蓝色，并用红色区分其他本地分支、橙色区分远端与 HEAD；单个长分支名会优先完整显示，`codex/conflict-demo` 不再被固定 100px 宽度截断。
- 修复移除历史范围工具条后列表被错误锁定为“当前分支”的回归；无工具条模式现在始终展示 Git 已加载的全部分支提交与完整拓扑。
- 历史视图改为 Sourcetree 风格的紧凑提交列表：移除常驻显示工具条，保留列表表头，提交图与背景随浅色/深色主题切换；列宽拖拽仍可在历史内容中使用。
- 提交引用标签现在按当前本地分支、其他本地分支、远端分支和游离 HEAD 使用不同的图标与边框，便于快速识别引用类型。
- 左侧“分支”导航中的斜杠分隔分支现在会按可展开目录显示，例如 `codex/conflict-demo` 会显示为 `codex` 下的 `conflict-demo`；选择、切换与右键操作保持不变。
- 推送工具栏现在显示当前分支领先 upstream 的提交数；有远端推送目标时保持可点击，没有领先提交时执行无改动检查；游离 HEAD 时可使用已配置远端的本地分支完成推送。
- 修复游离 HEAD 推送目标在界面和执行层选择不一致、异常核验比较错误 HEAD，以及无工作区改动时预留灰色车道悬空的问题；附着 HEAD、多个同源侧分支、窄窗口长标签和提交详情引用颜色均补齐边界处理。
- 新增 Changes 面板的文件列表宽度调整，以及已暂存/未暂存文件区域高度调整。
- 在窗口空间不足时自动按最小边界收缩列和面板，并补充对应的 Widget 交互测试。
- 未跟踪目录现在展开显示其中的文件；Changes 支持 Command 多选及批量暂存/取消暂存。
- 文件右键菜单中的“移除”现在与 Sourcetree 的公开行为一致，在暂存和未暂存列表中均可确认删除所选工作区文件；确认框会列出路径并警告未提交内容无法找回。操作不会直接修改索引或历史，已暂存内容继续保留；执行前会刷新状态并拒绝来源已变化的过期选择，拒绝后保持 `Uncommitted changes` 选中。批量删除会区分成功、已不存在和失败路径；非 UTF-8 路径直接显示禁用的“移除（待实现）”。
