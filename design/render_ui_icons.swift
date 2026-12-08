// Builds the interface icon font and its Dart constants from stroke drawings.
// 从线条绘制数据生成界面图标字体，以及与之对应的 Dart 常量。
//
// Usage / 用法（在仓库根目录运行，需要 macOS 13 或更高版本）:
//   swift design/render_ui_icons.swift [preview.png]
// Writes fonts/GitDesktopIcons.ttf and lib/src/presentation/design_icons.dart.
// The optional argument also renders a contact sheet for visual review.
//
// Every icon is an original drawing on a 24-unit grid with a 1.6-unit stroke
// and round caps. Code points follow list order: append new icons at the end.
// 图标均为原创绘制：24 单位网格、1.6 线宽、圆角端点。码位由列表顺序决定，新图标只在末尾追加。

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let strokeWidth: CGFloat = 1.6
let unitsPerEm = 2400
let firstCodePoint = 0xE001

/// One drawing primitive in the 24-unit, top-left-origin grid.
/// 24 单位、左上角为原点的网格中的一个绘制图元。
enum Mark {
  /// SVG-like path with absolute M, L, H, V, C, Q and Z commands.
  case path(String)
  case circle(CGFloat, CGFloat, CGFloat)
  case rect(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
  /// Filled disc.
  case dot(CGFloat, CGFloat, CGFloat)
  /// Clockwise arc: center, radius, start and end degrees (0 = right, 90 = down).
  case arc(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
}

struct Icon {
  let name: String
  let zh: String
  let en: String
  let marks: [Mark]
  init(_ name: String, _ zh: String, _ en: String, _ marks: [Mark]) {
    self.name = name
    self.zh = zh
    self.en = en
    self.marks = marks
  }
}

let ring = Mark.circle(12, 12, 8.7)
let fileOutline = Mark.path(
  "M13.5 3.5H7Q5 3.5 5 5.5V18.5Q5 20.5 7 20.5H17Q19 20.5 19 18.5V9ZM13.5 3.5V7Q13.5 9 15.5 9H19")
let folderOutline = Mark.path(
  "M3.3 6.8Q3.3 5 5.1 5H8.6Q9.4 5 9.9 5.6L11.5 7.5H18.9Q20.7 7.5 20.7 9.3V17.2Q20.7 19 18.9 19H5.1Q3.3 19 3.3 17.2Z")
let cloudOutline = Mark.path(
  "M7 18.8C4.6 18.8 2.9 17.1 2.9 14.9C2.9 12.8 4.4 11.2 6.4 11C6.9 7.8 9.2 5.4 12.2 5.4C15.1 5.4 17.4 7.5 17.8 10.4C19.8 10.7 21.1 12.4 21.1 14.5C21.1 17 19.4 18.8 17 18.8Z")
let boxLid = Mark.rect(3.3, 4.2, 17.4, 4.6, 1.2)
let boxBody = Mark.path("M5 8.8V17.8Q5 19.8 7 19.8H17Q19 19.8 19 17.8V8.8")

let icons: [Icon] = [
  // Git concepts / Git 概念
  Icon("commit", "提交：线上的一个节点。", "Commit: one node on a line.",
    [.circle(12, 12, 4.8), .path("M2.4 12H7.2M16.8 12H21.6")]),
  Icon("branch", "分支：从主线分出，与应用图标同构。", "Branch: leaves the main line, as in the app icon.",
    [.circle(7, 5.5, 2.5), .circle(7, 18.5, 2.5), .circle(17, 7.5, 2.5),
     .path("M7 8V16M17 10C17 14.8 7 11.2 7 16")]),
  Icon("merge", "合并：两条线汇入一个节点。", "Merge: two lines join into one node.",
    [.circle(5.8, 5.5, 2.5), .circle(18.2, 5.5, 2.5), .circle(12, 18.5, 2.5),
     .path("M5.8 8C5.8 12.8 12 10.8 12 16M18.2 8C18.2 12.8 12 10.8 12 16")]),
  Icon("rebase", "变基：提交移到另一条线的顶端。", "Rebase: commits move onto the tip of another line.",
    [.circle(6.5, 18.5, 2.5), .circle(6.5, 5.5, 2.5), .path("M6.5 8V16"),
     .circle(17.5, 18.5, 2.5), .path("M17.5 16V7.5Q17.5 5.5 15.5 5.5H12M14.6 2.9L12 5.5L14.6 8.1")]),
  Icon("cherryPick", "遴选：取出单个提交放到当前线上。", "Cherry-pick: copies a single commit onto the current line.",
    [.circle(17.5, 6, 2.7), .path("M6 3.2V20.8M17.5 8.7V12.5Q17.5 15.5 14.5 15.5H9.5M12.5 12.5L9.5 15.5L12.5 18.5")]),
  Icon("revert", "回滚或撤销。", "Revert or undo.",
    [.path("M8.2 4.5L4 8.7L8.2 12.9M4 8.7H14.8C18 8.7 20.2 10.9 20.2 13.9C20.2 16.9 18 19.1 14.8 19.1H8.5")]),
  Icon("pull", "拉取：向下落到本地基线。", "Pull: an arrow landing on the local baseline.",
    [.path("M12 3.5V16M6.8 10.8L12 16L17.2 10.8M5 20.3H19")]),
  Icon("push", "推送：向上抵达远端基线。", "Push: an arrow reaching the remote line.",
    [.path("M12 20.5V8M6.8 13.2L12 8L17.2 13.2M5 3.7H19")]),
  Icon("fetch", "获取：从远端云下载引用，不改动工作区。", "Fetch: downloads refs from the remote without touching the worktree.",
    [.path("M7 14.9C4.6 14.9 2.9 13.4 2.9 11.3C2.9 9.3 4.4 7.9 6.4 7.7C6.9 4.9 9.2 2.9 12.2 2.9C15.1 2.9 17.4 4.7 17.8 7.2C19.8 7.5 21.1 9 21.1 11C21.1 13.3 19.4 14.9 17 14.9M12 10V21M8.4 17.4L12 21L15.6 17.4")]),
  Icon("refresh", "刷新本地状态；全套中唯一的环形箭头。", "Refresh local state; the only circular arrow in the set.",
    [.arc(12, 12, 8, 35, 325), .path("M19.4 3.6V8.2H14.8")]),
  Icon("stash", "贮藏。", "Stash.", [boxLid, boxBody, .path("M9.8 12.8H14.2")]),
  Icon("stashApply", "恢复贮藏并保留。", "Apply a stash and keep it.",
    [boxLid, boxBody, .path("M8.8 14.2L11.1 16.5L15.2 12")]),
  Icon("stashPop", "恢复贮藏并弹出。", "Pop a stash.",
    [boxLid, boxBody, .path("M12 17V11.6M9.3 14.2L12 11.5L14.7 14.2")]),
  Icon("tag", "标签。", "Tag.",
    [.path("M3.8 5.6Q3.8 3.8 5.6 3.8H11.2Q12.2 3.8 12.9 4.5L19.6 11.2Q21 12.6 19.6 14L14 19.6Q12.6 21 11.2 19.6L4.5 12.9Q3.8 12.2 3.8 11.2Z"),
     .dot(8.3, 8.3, 1.3)]),
  Icon("remote", "远端。", "Remote.", [cloudOutline]),
  Icon("remoteAdd", "添加远端。", "Add a remote.", [cloudOutline, .path("M12 9.8V15.8M9 12.8H15")]),
  Icon("checkout", "切换分支或检出。", "Switch branches or check out.",
    [.path("M4 8H19.5M16 4.5L19.5 8L16 11.5M20 16H4.5M8 12.5L4.5 16L8 19.5")]),
  Icon("head", "当前检出的 HEAD。", "The checked-out HEAD.", [ring, .dot(12, 12, 4)]),
  Icon("detachedHead", "游离 HEAD：脱离分支线的节点。", "Detached HEAD: a node lifted off the branch line.",
    [.circle(12, 8, 4), .path("M2.8 18.5H8M16 18.5H21.2"), .dot(12, 18.5, 1.1)]),
  Icon("repository", "仓库：容器中的分支。", "Repository: a branch inside a container.",
    [.rect(3.3, 3.3, 17.4, 17.4, 3.6), .dot(9, 8, 1.7), .dot(9, 16, 1.7), .dot(15.2, 9.4, 1.7),
     .path("M9 8V16M15.2 9.4C15.2 13.2 9 11.4 9 15")]),
  Icon("workspace", "工作区与未提交的改动。", "Worktree and uncommitted changes.",
    [.path("M3.5 6H17M3.5 11H11.5M3.5 16H8.5M11.5 19.8L12.2 16.6L18 10.8Q19.2 9.7 20.4 10.8Q21.6 12 20.4 13.3L14.6 19.1Z")]),
  Icon("diff", "文件差异。", "File diff.",
    [.rect(4.6, 3.3, 14.8, 17.4, 2.2), .path("M12 6.8V12.2M9.3 9.5H14.7M9.3 16.3H14.7")]),
  Icon("history", "提交历史或时间。", "Commit history or time.", [ring, .path("M12 7V12L15.4 14")]),
  Icon("conflict", "冲突：两侧相向。", "Conflict: two sides meeting.",
    [.path("M2.8 12H8.8M6 8.8L9.2 12L6 15.2M21.2 12H15.2M18 8.8L14.8 12L18 15.2M12 4V20")]),

  // Files and folders / 文件与文件夹
  Icon("file", "文件。", "File.", [fileOutline, .path("M8.5 13H15.5M8.5 16.5H13")]),
  Icon("binary", "二进制文件。", "Binary file.",
    [fileOutline, .rect(8.3, 12.3, 2.8, 4.7, 1.2), .path("M14 12.8L15.2 12.2V17")]),
  Icon("folder", "文件夹。", "Folder.", [folderOutline]),
  Icon("folderOpen", "打开的文件夹或打开仓库。", "Open folder, or open a repository.",
    [.path("M3.3 17.5V6.8Q3.3 5 5.1 5H8.6Q9.4 5 9.9 5.6L11.3 7.3H16.7Q18.5 7.3 18.5 9.1V10.6M3.5 18L6 12Q6.6 10.6 8.1 10.6H20Q21.8 10.6 21.2 12.3L19.2 17.6Q18.7 19 17.2 19H4.4Q3.1 19 3.5 18Z")]),
  Icon("folderClone", "克隆到本地文件夹。", "Clone into a local folder.",
    [folderOutline, .path("M12 10V16M9.4 13.4L12 16L14.6 13.4")]),
  Icon("folderAdd", "新建仓库文件夹。", "Create a repository folder.",
    [folderOutline, .path("M12 10.4V16.2M9.1 13.3H14.9")]),

  // Status / 状态
  Icon("success", "成功或干净。", "Success or clean.", [ring, .path("M8 12.3L10.9 15.2L16.1 9.4")]),
  Icon("cancel", "取消。", "Cancel.", [ring, .path("M9 9L15 15M15 9L9 15")]),
  Icon("error", "错误。", "Error.", [ring, .path("M12 7.4V12.8"), .dot(12, 16.2, 1.1)]),
  Icon("warning", "警告。", "Warning.",
    [.path("M10.4 4.6Q12 2 13.6 4.6L21 17.2Q22.4 19.8 19.4 19.8H4.6Q1.6 19.8 3 17.2Z"),
     .path("M12 9V13.2"), .dot(12, 16.4, 1.1)]),
  Icon("info", "信息或详情。", "Information or details.", [ring, .path("M12 11.4V16.6"), .dot(12, 7.8, 1.1)]),
  Icon("help", "结果不确定。", "Uncertain result.",
    [ring, .path("M9.4 9.6C9.4 8 10.5 7 12 7C13.5 7 14.6 8 14.6 9.4C14.6 11.4 12 11.3 12 13.3"), .dot(12, 16.6, 1.1)]),
  Icon("running", "正在运行。", "Running.", [ring, .dot(8, 12, 1.2), .dot(12, 12, 1.2), .dot(16, 12, 1.2)]),
  Icon("play", "继续。", "Continue.",
    [.path("M7 5.8Q7 3.6 8.9 4.7L18.9 10.7Q20.9 12 18.9 13.3L8.9 19.3Q7 20.4 7 18.2Z")]),
  Icon("stop", "中止。", "Abort.", [ring, .rect(9, 9, 6, 6, 0.8)]),
  Icon("shield", "仓库信任。", "Repository trust.",
    [.path("M12 3L19 5.6V11.4C19 16 16.2 19.2 12 21C7.8 19.2 5 16 5 11.4V5.6ZM8.8 12L11.2 14.4L15.4 9.8")]),

  // Controls / 控件
  Icon("add", "添加。", "Add.", [.path("M12 4.8V19.2M4.8 12H19.2")]),
  Icon("remove", "减少。", "Subtract.", [.path("M4.8 12H19.2")]),
  Icon("removeCircle", "移除，不删除数据本身。", "Remove without deleting the data itself.", [ring, .path("M8.2 12H15.8")]),
  Icon("delete", "删除。", "Delete.",
    [.path("M4 6.5H20M9 6.5V5Q9 3.5 10.5 3.5H13.5Q15 3.5 15 5V6.5M5.8 6.5L6.6 18.6Q6.7 20.5 8.6 20.5H15.4Q17.3 20.5 17.4 18.6L18.2 6.5M10 10.8V16.2M14 10.8V16.2")]),
  Icon("rename", "重命名。", "Rename.",
    [.path("M4 20L5 15.6L15.6 5Q17.3 3.3 19 5Q20.7 6.7 19 8.4L8.4 19ZM13.4 7.2L16.8 10.6")]),
  Icon("close", "关闭。", "Close.", [.path("M6 6L18 18M18 6L6 18")]),
  Icon("check", "确认或已选。", "Confirm or selected.", [.path("M4.8 12.6L9.6 17.4L19.2 7")]),
  Icon("search", "搜索。", "Search.", [.circle(10.7, 10.7, 6.9), .path("M15.8 15.8L20.5 20.5")]),
  Icon("searchEmpty", "没有搜索结果。", "No search results.",
    [.circle(10.7, 10.7, 6.9), .path("M15.8 15.8L20.5 20.5M8.5 8.5L12.9 12.9M12.9 8.5L8.5 12.9")]),
  Icon("chevronDown", "已展开或下拉。", "Expanded, or opens a dropdown.", [.path("M6.5 9.5L12 15L17.5 9.5")]),
  Icon("chevronRight", "已折叠或进入。", "Collapsed, or leads onward.", [.path("M9.5 6.5L15 12L9.5 17.5")]),
  Icon("chevronUpDown", "选择器。", "Picker.", [.path("M7.5 9.3L12 4.8L16.5 9.3M7.5 14.7L12 19.2L16.5 14.7")]),
  Icon("arrowLeft", "返回。", "Back.", [.path("M20 12H4.5M10.5 6L4.5 12L10.5 18")]),
  Icon("arrowDown", "采用到下方结果。", "Use in the result below.", [.path("M12 4V19.5M6 13.5L12 19.5L18 13.5")]),
  Icon("dragRow", "拖动排序。", "Drag to reorder.",
    [.dot(9, 6, 1.4), .dot(15, 6, 1.4), .dot(9, 12, 1.4), .dot(15, 12, 1.4), .dot(9, 18, 1.4), .dot(15, 18, 1.4)]),
  Icon("dragPane", "拖动调整窗格。", "Drag to resize a pane.", [.path("M4.5 9.5H19.5M4.5 14.5H19.5")]),
  Icon("radioOn", "单选：已选。", "Radio: selected.", [ring, .dot(12, 12, 4.4)]),
  Icon("radioOff", "单选：未选。", "Radio: not selected.", [ring]),
  Icon("checkboxOn", "复选：已选。", "Checkbox: checked.",
    [.rect(3.8, 3.8, 16.4, 16.4, 3), .path("M7.8 12.3L10.8 15.3L16.2 9.2")]),
  Icon("checkboxOff", "复选：未选。", "Checkbox: not checked.", [.rect(3.8, 3.8, 16.4, 16.4, 3)]),
  Icon("person", "作者。", "Author.",
    [.circle(12, 8, 4), .path("M4.5 20C4.9 16.4 8 14.8 12 14.8C16 14.8 19.1 16.4 19.5 20")]),
  Icon("log", "操作日志。", "Operation log.",
    [.rect(3.5, 4.3, 17, 15.4, 2.4), .path("M7.2 9L9.8 11.6L7.2 14.2M12.4 14.8H16.8")]),
  Icon("review", "审查选定项目。", "Review the selection.",
    [.path("M6 4.2H18Q20.5 4.2 20.5 6.7V14.3Q20.5 16.8 18 16.8H12L7.5 20.6V16.8H6Q3.5 16.8 3.5 14.3V6.7Q3.5 4.2 6 4.2ZM8.4 10.6L10.9 13.1L15.7 8")]),
  Icon("select", "提示选择一项。", "Prompts for a selection.",
    [.path("M5 4.6L19.6 10.2L13.3 13.3L10.2 19.6ZM13.3 13.3L19 19")]),
  Icon("code", "代码。", "Code.", [.path("M8 6.5L2.8 12L8 17.5M16 6.5L21.2 12L16 17.5M13.6 4.8L10.4 19.2")]),
  Icon("themeSystem", "跟随系统主题。", "Follow the system theme.",
    [.rect(3, 4.2, 18, 12.4, 2.2), .path("M12 16.6V20.2M8 20.2H16")]),
  Icon("themeLight", "浅色主题。", "Light theme.",
    [.circle(12, 12, 4), .path("M12 2.8V4.8M12 19.2V21.2M2.8 12H4.8M19.2 12H21.2M5.5 5.5L6.9 6.9M17.1 17.1L18.5 18.5M18.5 5.5L17.1 6.9M6.9 17.1L5.5 18.5")]),
  Icon("themeDark", "深色主题。", "Dark theme.",
    [.path("M20.2 14.2C19 14.8 17.8 15 16.5 15C12.4 15 9.2 11.8 9.2 7.7C9.2 6.3 9.5 5 10.1 3.8C6.2 4.6 3.4 8 3.4 12.1C3.4 16.8 7.2 20.6 11.9 20.6C15.9 20.6 19.3 17.9 20.2 14.2Z")]),
]

/// Parses the absolute path subset used above.
/// 解析上文使用的绝对坐标路径子集。
func parse(_ source: String, into path: CGMutablePath) {
  let scanner = Scanner(string: source)
  scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,")
  var command: Character = "M"
  func number() -> CGFloat {
    guard let value = scanner.scanDouble() else { fatalError("bad path: \(source)") }
    return CGFloat(value)
  }
  func point() -> CGPoint { let x = number(); return CGPoint(x: x, y: number()) }
  while !scanner.isAtEnd {
    if let letters = scanner.scanCharacters(from: .uppercaseLetters) {
      // "ZM" arrives as one run because a close takes no operands.
      for letter in letters {
        command = letter
        if letter == "Z" { path.closeSubpath() }
      }
      if command == "Z" { continue }
    }
    switch command {
    case "M": path.move(to: point())
    case "L": path.addLine(to: point())
    case "H": path.addLine(to: CGPoint(x: number(), y: path.currentPoint.y))
    case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: number()))
    case "C":
      let a = point(), b = point()
      path.addCurve(to: point(), control1: a, control2: b)
    case "Q":
      let a = point()
      path.addQuadCurve(to: point(), control: a)
    default: fatalError("unsupported command \(command) in \(source)")
    }
  }
}

/// Expands an icon's strokes into one non-overlapping outline in grid units.
/// 将图标线条展开为网格单位下互不重叠的单一轮廓。
func outline(_ icon: Icon) -> CGPath {
  let strokes = CGMutablePath()
  let fills = CGMutablePath()
  for mark in icon.marks {
    switch mark {
    case .path(let source): parse(source, into: strokes)
    case .circle(let x, let y, let r):
      strokes.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    case .rect(let x, let y, let w, let h, let r):
      strokes.addRoundedRect(
        in: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r)
    case .dot(let x, let y, let r):
      fills.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    case .arc(let x, let y, let r, let start, let end):
      let from = start * .pi / 180
      strokes.move(to: CGPoint(x: x + r * cos(from), y: y + r * sin(from)))
      strokes.addArc(
        center: CGPoint(x: x, y: y), radius: r, startAngle: from, endAngle: end * .pi / 180,
        clockwise: false)
    }
  }
  let stroked = strokes.copy(
    strokingWithWidth: strokeWidth, lineCap: .round, lineJoin: .round, miterLimit: 4)
  return stroked.normalized(using: .winding).union(fills, using: .winding)
}

// MARK: - TrueType writer / TrueType 写出

struct Bytes {
  var data = Data()
  mutating func u8(_ v: Int) { data.append(UInt8(truncatingIfNeeded: v)) }
  mutating func u16(_ v: Int) { u8(v >> 8); u8(v) }
  mutating func u32(_ v: Int) { u16(v >> 16); u16(v) }
  mutating func pad(to alignment: Int) { while data.count % alignment != 0 { u8(0) } }
}

struct Glyph {
  var contours: [[(x: Int, y: Int, on: Bool)]] = []
  var points: Int { contours.reduce(0) { $0 + $1.count } }
  var xs: [Int] { contours.flatMap { $0.map(\.x) } }
  var ys: [Int] { contours.flatMap { $0.map(\.y) } }
  var bounds: (Int, Int, Int, Int) {
    (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
  }

  /// Encodes a simple glyph without instructions.
  /// 编码不含指令的简单字形。
  func encoded() -> Data {
    if contours.isEmpty { return Data() }
    var out = Bytes()
    let b = bounds
    out.u16(contours.count)
    out.u16(b.0); out.u16(b.1); out.u16(b.2); out.u16(b.3)
    var end = -1
    for contour in contours { end += contour.count; out.u16(end) }
    out.u16(0)
    let all = contours.flatMap { $0 }
    for p in all { out.u8(p.on ? 1 : 0) }
    var last = 0
    for p in all { out.u16(p.x - last); last = p.x }
    last = 0
    for p in all { out.u16(p.y - last); last = p.y }
    out.pad(to: 4)
    return out.data
  }
}

/// Converts an outline to quadratic TrueType contours with y pointing up.
/// 将轮廓转换为 y 轴向上的二次 TrueType 轮廓。
func glyph(from path: CGPath) -> Glyph {
  var result = Glyph()
  var contour: [(x: Int, y: Int, on: Bool)] = []
  var current = CGPoint.zero
  let scale = CGFloat(unitsPerEm) / 24
  func add(_ p: CGPoint, _ on: Bool) {
    let x = Int((p.x * scale).rounded()), y = Int(((24 - p.y) * scale).rounded())
    if on, let l = contour.last, l.on, l.x == x, l.y == y { return }
    contour.append((x, y, on))
  }
  func finish() {
    if contour.count > 1, let f = contour.first, let l = contour.last, l.on, f.x == l.x, f.y == l.y {
      contour.removeLast()
    }
    if contour.count > 2 { result.contours.append(contour) }
    contour = []
  }
  func mid(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
  }
  path.applyWithBlock { pointer in
    let element = pointer.pointee
    let p = element.points
    switch element.type {
    case .moveToPoint: finish(); current = p[0]; add(current, true)
    case .addLineToPoint: current = p[0]; add(current, true)
    case .addQuadCurveToPoint: add(p[0], false); current = p[1]; add(current, true)
    case .addCurveToPoint:
      // Four quadratics per cubic keep the error far below one font unit.
      var a = current, b = p[0], c = p[1]
      let d = p[2]
      for step in 0..<4 {
        let t = 1 / CGFloat(4 - step)
        let ab = mid(a, b, t), bc = mid(b, c, t), cd = mid(c, d, t)
        let abc = mid(ab, bc, t), bcd = mid(bc, cd, t), split = mid(abc, bcd, t)
        add(CGPoint(
          x: (3 * ab.x + 3 * abc.x - a.x - split.x) / 4,
          y: (3 * ab.y + 3 * abc.y - a.y - split.y) / 4), false)
        add(split, true)
        a = split; b = bcd; c = cd
      }
      current = d
    case .closeSubpath: finish()
    @unknown default: break
    }
  }
  finish()
  return result
}

func checksum(_ data: Data) -> Int {
  var sum: UInt32 = 0
  var bytes = [UInt8](data)
  while bytes.count % 4 != 0 { bytes.append(0) }
  for i in stride(from: 0, to: bytes.count, by: 4) {
    sum = sum &+ (UInt32(bytes[i]) << 24 | UInt32(bytes[i + 1]) << 16
      | UInt32(bytes[i + 2]) << 8 | UInt32(bytes[i + 3]))
  }
  return Int(sum)
}

/// Assembles a minimal TrueType font. Output is byte-for-byte reproducible.
/// 组装最小 TrueType 字体；相同输入得到逐字节一致的输出。
func makeFont(_ drawn: [Glyph]) -> Data {
  let em = unitsPerEm
  let glyphs = [Glyph()] + drawn
  let first = firstCodePoint, last = firstCodePoint + drawn.count - 1
  var tables: [String: Data] = [:]

  var glyf = Bytes(), loca = Bytes(), hmtx = Bytes()
  for g in glyphs {
    loca.u32(glyf.data.count)
    glyf.data.append(g.encoded())
    hmtx.u16(em); hmtx.u16(g.bounds.0)
  }
  loca.u32(glyf.data.count)
  tables["glyf"] = glyf.data; tables["loca"] = loca.data; tables["hmtx"] = hmtx.data

  let boxes = drawn.map(\.bounds)
  let box = (
    boxes.map(\.0).min()!, boxes.map(\.1).min()!, boxes.map(\.2).max()!, boxes.map(\.3).max()!)

  var head = Bytes()
  head.u32(0x10000); head.u32(0x10000); head.u32(0); head.u32(0x5F0F_3CF5)
  head.u16(0x000B); head.u16(em)
  head.u32(0); head.u32(0); head.u32(0); head.u32(0)
  head.u16(box.0); head.u16(box.1); head.u16(box.2); head.u16(box.3)
  head.u16(0); head.u16(8); head.u16(2); head.u16(1); head.u16(0)
  tables["head"] = head.data

  // Ascent equals the em and descent is zero, so Flutter centers the 24 grid.
  var hhea = Bytes()
  hhea.u32(0x10000); hhea.u16(em); hhea.u16(0); hhea.u16(0); hhea.u16(em)
  hhea.u16(box.0); hhea.u16(boxes.map { em - $0.2 }.min()!); hhea.u16(box.2)
  hhea.u16(1); for _ in 0..<7 { hhea.u16(0) }
  hhea.u16(glyphs.count)
  tables["hhea"] = hhea.data

  var maxp = Bytes()
  maxp.u32(0x10000); maxp.u16(glyphs.count)
  maxp.u16(glyphs.map(\.points).max()!); maxp.u16(glyphs.map(\.contours.count).max()!)
  maxp.u16(0); maxp.u16(0); maxp.u16(2); for _ in 0..<8 { maxp.u16(0) }
  tables["maxp"] = maxp.data

  var cmap = Bytes()
  cmap.u16(0); cmap.u16(1); cmap.u16(3); cmap.u16(1); cmap.u32(12)
  cmap.u16(4); cmap.u16(32); cmap.u16(0); cmap.u16(4); cmap.u16(4); cmap.u16(1); cmap.u16(0)
  cmap.u16(last); cmap.u16(0xFFFF); cmap.u16(0); cmap.u16(first); cmap.u16(0xFFFF)
  cmap.u16(1 - first); cmap.u16(1); cmap.u16(0); cmap.u16(0)
  tables["cmap"] = cmap.data

  var os2 = Bytes()
  os2.u16(4); os2.u16(em); os2.u16(400); os2.u16(5); os2.u16(0)
  for _ in 0..<11 { os2.u16(0) }
  for _ in 0..<10 { os2.u8(0) }
  os2.u32(0); os2.u32(0x1000_0000); os2.u32(0); os2.u32(0)  // Private Use Area.
  os2.data.append("GDSK".data(using: .ascii)!)
  os2.u16(0x40); os2.u16(first); os2.u16(last)
  os2.u16(em); os2.u16(0); os2.u16(0); os2.u16(em); os2.u16(0)
  os2.u32(1); os2.u32(0); os2.u16(0); os2.u16(0); os2.u16(0); os2.u16(0); os2.u16(0)
  tables["OS/2"] = os2.data

  let names = [
    (1, "GitDesktopIcons"), (2, "Regular"), (3, "GitDesktopIcons-Regular-1"),
    (4, "GitDesktopIcons"), (5, "Version 1.000"), (6, "GitDesktopIcons"),
  ]
  var name = Bytes(), strings = Data()
  name.u16(0); name.u16(names.count); name.u16(6 + 12 * names.count)
  for (id, value) in names {
    let encoded = value.data(using: .utf16BigEndian)!
    name.u16(3); name.u16(1); name.u16(0x409); name.u16(id)
    name.u16(encoded.count); name.u16(strings.count)
    strings.append(encoded)
  }
  name.data.append(strings)
  tables["name"] = name.data

  var post = Bytes()
  post.u32(0x30000); for _ in 0..<7 { post.u32(0) }
  tables["post"] = post.data

  let tags = tables.keys.sorted()
  var file = Bytes()
  let power = Int(log2(Double(tags.count)))
  file.u32(0x10000); file.u16(tags.count); file.u16(16 << power); file.u16(power)
  file.u16(tags.count * 16 - (16 << power))
  var offset = 12 + 16 * tags.count, headOffset = 0
  for tag in tags {
    let table = tables[tag]!
    if tag == "head" { headOffset = offset }
    file.data.append(tag.data(using: .ascii)!)
    file.u32(checksum(table)); file.u32(offset); file.u32(table.count)
    offset += (table.count + 3) / 4 * 4
  }
  for tag in tags { file.data.append(tables[tag]!); file.pad(to: 4) }
  var adjustment = Bytes()
  adjustment.u32((0xB1B0_AFBA - checksum(file.data)) & 0xFFFF_FFFF)
  file.data.replaceSubrange(headOffset + 8..<headOffset + 12, with: adjustment.data)
  return file.data
}

/// Emits the Dart constants that mirror the font's code points.
/// 生成与字体码位一致的 Dart 常量。
func makeDart() -> String {
  var out = """
    // Generated by design/render_ui_icons.swift. Do not edit by hand.
    // 由 design/render_ui_icons.swift 生成，请勿手动修改。

    import 'package:flutter/widgets.dart';

    /// 中文：界面图标集。每个概念固定一个图标：24 单位网格、1.6 线宽、圆角端点，
    /// 字形来自随应用打包的 `GitDesktopIcons` 字体。
    ///
    /// English: The interface icon set, one icon per concept, drawn on a 24-unit
    /// grid with a 1.6-unit round stroke and bundled as the `GitDesktopIcons` font.
    @staticIconProvider
    abstract final class GitDesktopIcons {
      static const String _family = 'GitDesktopIcons';

    """
  for (index, icon) in icons.enumerated() {
    let code = String(firstCodePoint + index, radix: 16)
    out += "\n  /// 中文：\(icon.zh)\n  /// English: \(icon.en)\n"
    let line = "  static const IconData \(icon.name) = IconData(0x\(code), fontFamily: _family);"
    out += line.count <= 80 ? line + "\n"
      : "  static const IconData \(icon.name) = IconData(\n    0x\(code),\n    fontFamily: _family,\n  );\n"
  }
  return out + "}\n"
}

/// Renders the finished font, not the source paths, so font errors are visible.
/// 使用生成后的字体而非源路径渲染预览，以便直接发现字体错误。
func renderPreview(_ font: Data, to path: String) {
  let columns = 10, cell = 120, rows = (icons.count + columns - 1) / columns
  let width = columns * cell, height = rows * cell
  let context = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.setFillColor(CGColor(gray: 1, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  let graphics = CGFont(CGDataProvider(data: font as CFData)!)!
  let label = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
  for (index, icon) in icons.enumerated() {
    let x = CGFloat(index % columns * cell), y = CGFloat(height - (index / columns + 1) * cell)
    context.setFillColor(CGColor(gray: 0.15, alpha: 1))
    context.textPosition = .zero
    // 24pt and 14pt at 2x: the toolbar-like and the smallest row size.
    for (size, dx) in [(CGFloat(48), CGFloat(12)), (28, 76)] {
      let sized = CTFontCreateWithGraphicsFont(graphics, size, nil, nil)
      var id = CGGlyph(index + 1)
      var position = CGPoint(x: x + dx, y: y + 44)
      CTFontDrawGlyphs(sized, &id, &position, 1, context)
    }
    let text = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: icon.name, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): label]))
    context.textPosition = CGPoint(x: x + 12, y: y + 18)
    CTLineDraw(text, context)
  }
  let destination = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(destination, context.makeImage()!, nil)
  guard CGImageDestinationFinalize(destination) else { fatalError("cannot write \(path)") }
}

precondition(Set(icons.map(\.name)).count == icons.count, "duplicate icon name")
let font = makeFont(icons.map { glyph(from: outline($0)) })
try FileManager.default.createDirectory(atPath: "fonts", withIntermediateDirectories: true)
try font.write(to: URL(fileURLWithPath: "fonts/GitDesktopIcons.ttf"))
try makeDart().write(
  toFile: "lib/src/presentation/design_icons.dart", atomically: true, encoding: .utf8)
print("wrote \(icons.count) icons, \(font.count) bytes")
if CommandLine.arguments.count > 1 { renderPreview(font, to: CommandLine.arguments[1]) }
