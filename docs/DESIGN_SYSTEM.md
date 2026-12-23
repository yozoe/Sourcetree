# Git Desktop 设计规范

Git Desktop 是信息密度很高的三栏 macOS Git 客户端。界面本身保持安静的中性色，颜色留给 Git
状态（分支、状态字母、提交图车道、Diff）。全局只有一个青色强调色，标记可操作的内容和当前位置。
应用图标的霓虹色（青、紫、粉）在界面中只以提交图车道的形式出现，不作装饰。

代码中的唯一来源是 `lib/src/presentation/design_tokens.dart`：

| 类型 | Dart 入口 | 用法 |
| --- | --- | --- |
| 颜色 | `GitDesktopColors` | 注册为 `ThemeExtension`，组件用 `GitDesktopColors.of(context)` 读取；`light` / `dark` 两套 |
| 间距 | `GitDesktopSpace` | `s2` `s4` `s6` `s8` `s12` `s16` `s24` `s32`（4px 网格） |
| 圆角 | `GitDesktopRadius` | `xs` 3、`sm` 5、`md` 8、`lg` 12、`full` 999 |
| 尺寸 | `GitDesktopSize` | 行高、默认侧栏宽度（`sidebarWidth`）、控件高度、紧凑弹出菜单的行高与宽度范围（`menuItem` 32、`menuMinWidth` 160、`menuMaxWidth` 420）、图标尺寸、车道间距与节点大小 |
| 图标 | `GitDesktopIcons` | 自绘线性图标字体，配合 `Icon` 使用；由 `design_tokens.dart` 一并导出 |

`buildGitDesktopTheme`（`lib/src/app/git_desktop_theme.dart`）把这些 token 映射到 Material
`ColorScheme`、文字主题和按钮、输入框、菜单、弹窗、提示等组件主题。

## 原则

- **Git 是唯一事实来源。** 徽标、计数和颜色都反映 Git 返回的结果，不显示仓库尚未确认的乐观状态。
- **紧凑但可读。** 正文 13px，行高 24–26px，4px 间距网格；文字随系统缩放，行高同步增长。
- **只有一个强调色。** `accent` 只用于主操作、焦点、选中和当前分支，其余为中性色或 Git 语义色。
- **先解释再破坏。** 危险操作打开确认弹窗，写明受影响的具体引用和哈希，以及哪些内容不受影响。
- **状态不只靠颜色。** 文件状态用 Git 字母（A M D R U ?），ahead/behind 用箭头和数字，车道配合位置区分。

## 文案

- 界面文案使用简体中文；分支名、`origin/main`、哈希、`HEAD`、`reflog` 等 Git 标识保持原样。
- 按钮和菜单项以动词开头并写明对象：“合并到 main”“删除分支…”“提交 3 个文件”。结尾的“…”表示会打开弹窗。
- 错误说明发生了什么以及如何恢复，例如“拉取失败：本地有未提交的修改会被合并覆盖。请先提交或贮藏后再拉取。”
- 禁用项在不明显时说明原因：“推送到…（无远端）”。尚未交付的功能入口在可见标签末尾写“（待实现）”。
- 界面中不使用 emoji。

## 颜色

- 表面由后到前：`bgApp`（窗口）→ `bgSidebar` / `bgToolbar`（侧栏、工具栏）→ `bgPanel`（历史、文件、Diff）→ `bgRaised`（菜单、弹窗、提示）。窗格之间用 1px `border` 分隔，不用阴影。
- 文字：`text` 用于内容，`textMuted` 用于作者、日期、父目录、分区标签等元信息，`textSubtle` 只用于占位符、行号和禁用标签。
- 交互：悬停 `bgHover`；有焦点窗格中的选中行 `bgSelected`，失去焦点后 `bgSelectedMuted`。
- 强调色：填充用 `accent` 配 `textOnAccent`；链接和面板上的强调文字用 `accentText`；信息提示底色和本地分支徽标用 `accentSoft`；键盘焦点环用 `accentRing`。
- 反馈：`success`、`warning`、`danger`，各自带 `*Soft` 作为提示条底色。
- Git 状态：`gitAdded`、`gitModified`、`gitDeleted`、`gitRenamed`、`gitConflict`、`gitUntracked`，只用于状态字母、增删计数和 Diff 符号。增删计数在面板底色、聚焦选中和失焦选中底色上均须达到 4.5:1。
- Diff：整行用 `diffAddBg` / `diffDelBg`，行内变更词用 `diffAddWord` / `diffDelWord`，Hunk 标题用 `diffHunkBg`。
- 提交图：当前分支的车道色不分给旁支。图栏宽度放不下全部车道时，折叠栏用中性色“···”和空心节点表示，栏内不画连线。
- 引用：本地分支徽标沿用所在车道色，远端分支用 `refRemoteBg` / `refRemoteFg`，标签用 `refTagBg` / `refTagFg`，游离 HEAD 用 `warning`。
- 提交图：`lane1` 固定给当前分支的 HEAD 谱系，其余车道色按路径出现的顺序分配，优先避开正在使用的颜色，用完后循环。
- 提交图连线宽 2px，节点为 `GitDesktopSize.nodeSize`（9px）实心圆点，转折处圆角；合并与汇入连线跨过其他车道时，在被跨过的线上留出背景色间隙。完整的布局与绘制规则见 [COMMIT_GRAPH.md](COMMIT_GRAPH.md)。
- `brandCyan`、`brandViolet`、`brandPink`、`brandInk` 复现应用图标，只用于关于窗口、引导和宣传，不表示界面状态。
- 每个文字 token 与其用途说明中的表面对比度不低于 4.5:1（浅色、深色均是）；车道线、复选框边框和焦点环不低于 3:1。

## 字体

- 只用系统字体：界面用 SF Pro / 苹方，哈希、Diff 和提交信息用 SF Mono；不打包自定义字体。
- 层级（字号/行高）：display 22/28（空状态、首页标题）；title 15/20（弹窗标题）；heading 13/18 粗体（窗格和列标题）；body 13/18（默认）；small 12/16（元信息，配 `textMuted`）；button 12/16 中等字重；label 11/14 粗体（侧栏分区、徽标）；caption 11/14（状态栏、提示、辅助说明）；mono 12/18（Diff）；mono-small 11/16（短哈希、计数）。
- 字重只用 400、600，按钮标签用 500；不使用斜体。

## 间距、尺寸与形状

- 4px 网格：同级控件间距 `s8`，窗格内边距 `s12`，弹窗内边距 `s24`。
- 行高：历史列表 `rowHistory`（24），文件与侧栏 `rowList`（26）。控件：默认 `controlMd`（28），窗格内紧凑按钮 `controlSm`（22），工具栏按钮 `toolbarButton`（48）。
- 圆角按用途：`xs` 徽标与词级高亮，`sm` 按钮、输入框与选中行，`md` 菜单、提示条与提示框，`lg` 弹窗，`full` 计数、进度条与节点。
- 层级：窗格和行保持扁平，只有菜单、提示框和弹窗带阴影。

## 图标

- 线性图标，24 单位网格，1.6 线宽，圆角端点；默认 `textMuted`，悬停转 `text`，进行中转 `accent`。
- 尺寸：`iconSm`（14）用于行和徽标，`iconMd`（16）用于按钮和菜单，`iconLg`（18）用于工具栏。
- 唯一来源是 `GitDesktopIcons`（`lib/src/presentation/design_icons.dart`），字形打包在 `fonts/GitDesktopIcons.ttf`。界面代码不直接使用 Material `Icons`。
- 字体和 Dart 常量都由 `design/render_ui_icons.swift` 生成，不手动修改。新增图标时在脚本列表末尾追加，再运行 `swift design/render_ui_icons.swift [preview.png]`；可选参数会输出预览图。
- 每个 Git 概念固定一个图标：`commit` 线上节点、`branch` 主线分出、`merge` 两线汇入、`rebase` 移到另一条线顶端、`cherryPick` 取出单个提交、`stash` 收纳盒、`tag` 标签、`remote` 云。
- 同步类操作靠轮廓区分：`pull` 箭头落到底线，`push` 箭头抵达顶线，`fetch` 云加下箭头，`refresh` 是全套唯一的环形箭头。`history` 用时钟，不带箭头。
- 工具栏数字角标放在图标右上侧，不遮挡图标主体。

## 动效

- 悬停与按下：120ms ease-out 颜色过渡。窗格和弹窗：160ms 淡入并上移 4px。
- 右键菜单立即显示和关闭，不使用动画。
- 进度条只在操作运行时动画；系统开启“减少动态效果”时去掉位移，只保留淡入淡出。

## 布局

- 三栏：侧栏（`bgSidebar`，默认 240px）· 历史（`bgPanel`）· 详情与 Diff（`bgPanel`），由可拖动的 1px `border` 分隔；Git 工具栏在上，状态栏在下。
- 每个窗格缩到最小宽度仍可用：路径截断中间、提交标题截断末尾，引用徽标不截断。
