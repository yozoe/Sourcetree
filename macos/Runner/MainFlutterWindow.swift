import Cocoa
import FlutterMacOS

enum GitDesktopWindowRole {
  case repositoryLibrary
  case workspace
}

enum GitDesktopWindowPlacement: Equatable {
  case fill
  case center
  case leading
  case trailing
}

/// 中文：按当前显示器可见区域计算填充、居中或左右贴靠的窗口位置。
///
/// English: Computes a fill, centered, or side-aligned window frame within the
/// current display's visible area.
func gitDesktopWindowFrame(
  currentFrame: NSRect,
  visibleFrame: NSRect,
  minimumSize: NSSize,
  placement: GitDesktopWindowPlacement
) -> NSRect {
  guard visibleFrame.width > 0, visibleFrame.height > 0 else {
    return currentFrame
  }
  if placement == .fill {
    return visibleFrame
  }

  let constrainedWidth = min(
    visibleFrame.width,
    max(minimumSize.width, currentFrame.width)
  )
  let constrainedHeight = min(
    visibleFrame.height,
    max(minimumSize.height, currentFrame.height)
  )
  let size: NSSize
  switch placement {
  case .leading, .trailing:
    size = NSSize(
      width: min(
        visibleFrame.width,
        max(minimumSize.width, floor(visibleFrame.width / 2))
      ),
      height: visibleFrame.height
    )
  case .center:
    size = NSSize(width: constrainedWidth, height: constrainedHeight)
  case .fill:
    return visibleFrame
  }

  let originX: CGFloat
  switch placement {
  case .leading:
    originX = visibleFrame.minX
  case .trailing:
    originX = visibleFrame.maxX - size.width
  case .center:
    originX = visibleFrame.midX - (size.width / 2)
  case .fill:
    originX = visibleFrame.minX
  }
  let originY = placement == .center
    ? visibleFrame.midY - (size.height / 2)
    : visibleFrame.minY
  return NSRect(origin: NSPoint(x: originX, y: originY), size: size)
}

/// 中文：判断窗口菜单占位动作是否能安全显示在当前应用窗口中。
///
/// English: Returns whether a pending Window-menu action can be presented in
/// the current application window.
func gitDesktopCanPerformWindowMenuAction(_ keyWindow: NSWindow?) -> Bool {
  guard let keyWindow = keyWindow as? MainFlutterWindow else {
    return false
  }
  return keyWindow.attachedSheet == nil
}

/// 中文：判断当前应用窗口是否可接受非全屏的几何布局操作。
///
/// English: Returns whether the current app window can accept a non-fullscreen
/// geometry placement command.
func gitDesktopCanPerformWindowPlacement(_ keyWindow: NSWindow?) -> Bool {
  guard gitDesktopCanPerformWindowMenuAction(keyWindow),
        let keyWindow else {
    return false
  }
  return keyWindow.styleMask.contains(.resizable) &&
    !keyWindow.styleMask.contains(.fullScreen)
}

private let gitDesktopWorkspaceTabbingIdentifier =
  "com.yeknom.git_desktop.workspace"
let gitDesktopWorkspaceTabStripHeight: CGFloat = 29
/// 中文：返回标签拖动松手位置对应的最终索引，索引按移除源标签后计算。
///
/// English: Returns the final tab index for a drop location, calculated after
/// removing the source tab from the ordered collection.
func gitDesktopWorkspaceTabDropIndex(
  locationX: CGFloat,
  stripWidth: CGFloat,
  tabCount: Int,
  sourceIndex: Int
) -> Int? {
  guard stripWidth > 0,
        tabCount > 1,
        sourceIndex >= 0,
        sourceIndex < tabCount else {
    return nil
  }
  let segmentWidth = stripWidth / CGFloat(tabCount)
  let boundedX = min(max(0, locationX), stripWidth)
  let insertionIndex = min(
    tabCount,
    max(0, Int(floor((boundedX / segmentWidth) + 0.5)))
  )
  let destinationIndex = insertionIndex > sourceIndex
    ? insertionIndex - 1
    : insertionIndex
  return min(tabCount - 1, max(0, destinationIndex))
}

/// 中文：把一个有序集合中的元素移动到最终索引，无效索引保持原顺序。
///
/// English: Moves one element in an ordered collection to its final index,
/// preserving the original order when either index is invalid.
func gitDesktopMovingItem<Element>(
  in elements: [Element],
  from sourceIndex: Int,
  to destinationIndex: Int
) -> [Element] {
  guard elements.indices.contains(sourceIndex),
        elements.indices.contains(destinationIndex),
        sourceIndex != destinationIndex else {
    return elements
  }
  var result = elements
  let element = result.remove(at: sourceIndex)
  result.insert(element, at: destinationIndex)
  return result
}

/// 中文：返回循环标签组中相对当前标签的目标索引。
///
/// English: Returns a wrapped destination index relative to the current tab
/// in a merged workspace group.
func gitDesktopAdjacentTabIndex(
  currentIndex: Int,
  tabCount: Int,
  offset: Int
) -> Int? {
  guard tabCount > 1,
        currentIndex >= 0,
        currentIndex < tabCount,
        offset != 0 else {
    return nil
  }
  return ((currentIndex + offset) % tabCount + tabCount) % tabCount
}

/// 中文：拖出时按落点放置窗口，菜单拆窗时使用错位位置，两者均限制在可见区域内。
///
/// Places a detached window at its drop point or cascades a menu detachment.
func gitDesktopDetachedWindowFrame(
  currentFrame: NSRect,
  visibleFrame: NSRect,
  dropPoint: NSPoint? = nil,
  offset: CGFloat = 24
) -> NSRect {
  guard visibleFrame.width > 0, visibleFrame.height > 0 else {
    return currentFrame
  }
  let width = min(currentFrame.width, visibleFrame.width)
  let height = min(currentFrame.height, visibleFrame.height)
  let x = dropPoint.map { $0.x - width / 2 } ?? (currentFrame.minX + offset)
  let y = dropPoint.map { $0.y - height + 12 } ?? (currentFrame.minY - offset)
  let maximumX = max(visibleFrame.minX, visibleFrame.maxX - width)
  let maximumY = max(visibleFrame.minY, visibleFrame.maxY - height)
  return NSRect(
    x: min(max(x, visibleFrame.minX), maximumX),
    y: min(max(y, visibleFrame.minY), maximumY),
    width: width,
    height: height
  )
}

/// 中文：计算拖出标签后跟手窗口的位置：水平保持按下时的抓取点，指针落在标题栏内，
/// 窗口顶部不越过菜单栏。横向与下方不限制，和系统拖动窗口一致。
///
/// English: Places the window that follows a torn-off tab. The horizontal grab
/// point is kept, the pointer rests in the title bar and the top edge stays
/// below the menu bar. Other edges are free, like a native window drag.
func gitDesktopTabDragWindowFrame(
  size: NSSize, pointer: NSPoint, grabX: CGFloat, visibleFrame: NSRect?
) -> NSRect {
  let top = min(pointer.y + 12, visibleFrame?.maxY ?? .greatestFiniteMagnitude)
  return NSRect(
    x: pointer.x - min(max(0, grabX), size.width), y: top - size.height,
    width: size.width, height: size.height
  )
}

/// 中文：返回拖动事件的屏幕坐标。事件所属窗口可能正随指针移动，因此优先使用事件
/// 自带的全局坐标，避免按新窗口位置换算旧坐标而抖动。
///
/// English: Returns a drag event's screen point. Its window may be moving with
/// the pointer, so the event's own global location is preferred over converting
/// a stale window point through the new frame.
func gitDesktopScreenPoint(of event: NSEvent) -> NSPoint {
  guard let window = event.window else { return event.locationInWindow }
  if let location = event.cgEvent?.location, let primary = NSScreen.screens.first {
    return NSPoint(x: location.x, y: primary.frame.maxY - location.y)
  }
  return window.convertPoint(toScreen: event.locationInWindow)
}

/// 中文：把窗口按源屏幕中的相对中心位置移动到目标屏幕，并限制在目标可见区域。
///
/// English: Moves a window to a target display using its relative center on
/// the source display, constraining the complete frame to the target's visible
/// area.
func gitDesktopWindowFrame(
  moving currentFrame: NSRect,
  from sourceVisibleFrame: NSRect,
  to targetVisibleFrame: NSRect
) -> NSRect {
  guard sourceVisibleFrame.width > 0,
        sourceVisibleFrame.height > 0,
        targetVisibleFrame.width > 0,
        targetVisibleFrame.height > 0 else {
    return currentFrame
  }
  let width = min(currentFrame.width, targetVisibleFrame.width)
  let height = min(currentFrame.height, targetVisibleFrame.height)
  let relativeCenterX = min(
    1,
    max(0, (currentFrame.midX - sourceVisibleFrame.minX) /
      sourceVisibleFrame.width)
  )
  let relativeCenterY = min(
    1,
    max(0, (currentFrame.midY - sourceVisibleFrame.minY) /
      sourceVisibleFrame.height)
  )
  let proposedX = targetVisibleFrame.minX +
    (targetVisibleFrame.width * relativeCenterX) - (width / 2)
  let proposedY = targetVisibleFrame.minY +
    (targetVisibleFrame.height * relativeCenterY) - (height / 2)
  return NSRect(
    x: min(
      max(proposedX, targetVisibleFrame.minX),
      targetVisibleFrame.maxX - width
    ),
    y: min(
      max(proposedY, targetVisibleFrame.minY),
      targetVisibleFrame.maxY - height
    ),
    width: width,
    height: height
  )
}

/// 中文：保存至多一个延迟窗口动作，并保证取消后的旧动作不会执行。
///
/// English: Owns at most one delayed window action and prevents a cancelled
/// stale action from executing.
final class GitDesktopDelayedWindowActivation {
  private var pendingWorkItem: DispatchWorkItem?
  private var pendingToken: UUID?

  /// 中文：替换并安排下一次延迟窗口动作。
  ///
  /// English: Replaces and schedules the next delayed window action.
  func schedule(
    after delay: TimeInterval = 0.2,
    action: @escaping () -> Void
  ) {
    cancel()
    let token = UUID()
    pendingToken = token
    let workItem = DispatchWorkItem { [weak self] in
      guard let self, self.pendingToken == token else {
        return
      }
      self.pendingWorkItem = nil
      self.pendingToken = nil
      action()
    }
    pendingWorkItem = workItem
    DispatchQueue.main.asyncAfter(
      deadline: .now() + delay,
      execute: workItem
    )
  }

  /// 中文：取消尚未执行的窗口动作，并使已经排队的回调失效。
  ///
  /// English: Cancels the pending window action and invalidates its queued
  /// callback.
  func cancel() {
    pendingWorkItem?.cancel()
    pendingWorkItem = nil
    pendingToken = nil
  }
}

/// 中文：绘制工作区标签内的独立关闭按钮，并把关闭动作交给对应窗口。
///
/// English: Draws the close control inside a workspace tab and delegates the
/// close action to the represented window.
final class GitDesktopWorkspaceTabCloseButton: NSButton {
  private let actionHandler: () -> Void

  init(tabTitle: String, action: @escaping () -> Void) {
    actionHandler = action
    super.init(frame: .zero)
    title = ""
    image = NSImage(
      systemSymbolName: "xmark",
      accessibilityDescription: nil
    )?.withSymbolConfiguration(
      NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
    )
    imagePosition = .imageOnly
    imageScaling = .scaleProportionallyDown
    contentTintColor = .secondaryLabelColor
    isBordered = false
    focusRingType = .none
    setButtonType(.momentaryPushIn)
    toolTip = "关闭 \(tabTitle)"
    target = self
    self.action = #selector(closeTab)
    setAccessibilityLabel("关闭 \(tabTitle)")
  }

  required init?(coder: NSCoder) {
    nil
  }

  @objc private func closeTab() {
    actionHandler()
  }

  /// 中文：仓库标题变化时同步关闭按钮的提示与辅助功能名称。
  ///
  /// English: Synchronizes the close button's tooltip and accessibility label
  /// after the repository title changes.
  func updateTabTitle(_ tabTitle: String) {
    toolTip = "关闭 \(tabTitle)"
    setAccessibilityLabel("关闭 \(tabTitle)")
  }
}

/// 中文：绘制工作区标签条中的单个等宽矩形标签，并把点击交还给窗口协调器。
///
/// English: Draws one equal-width rectangular workspace tab while the window
/// coordinator preserves each workspace's independent lifecycle.
final class GitDesktopWorkspaceTabButton: NSButton {
  private(set) var isSelectedTab: Bool
  let drawsLeadingDivider: Bool
  private(set) var closeButton: GitDesktopWorkspaceTabCloseButton!
  private var isPointerInside = false
  private let dragAction: ((NSEvent, NSPoint) -> Void)?

  init(
    title: String,
    isSelected: Bool,
    drawsLeadingDivider: Bool,
    closeAction: @escaping () -> Void,
    dragAction: ((NSEvent, NSPoint) -> Void)? = nil,
    action: @escaping () -> Void
  ) {
    isSelectedTab = isSelected
    self.drawsLeadingDivider = drawsLeadingDivider
    self.actionHandler = action
    self.dragAction = dragAction
    super.init(frame: .zero)
    self.title = title
    toolTip = title
    isBordered = false
    bezelStyle = .regularSquare
    focusRingType = .none
    setButtonType(.momentaryChange)
    target = self
    self.action = #selector(activateTab)
    setAccessibilityLabel(title)
    setAccessibilityRole(.radioButton)
    setAccessibilityValue(isSelected)

    let closeButton = GitDesktopWorkspaceTabCloseButton(
      tabTitle: title,
      action: closeAction
    )
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(closeButton)
    NSLayoutConstraint.activate([
      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
      closeButton.widthAnchor.constraint(equalToConstant: 18),
      closeButton.heightAnchor.constraint(equalToConstant: 18),
    ])
    self.closeButton = closeButton
  }

  required init?(coder: NSCoder) {
    nil
  }

  private let actionHandler: () -> Void

  @objc private func activateTab() {
    actionHandler()
  }

  /// 中文：区分普通点击和越过阈值的拖动，避免轻微抖动误触排序。
  ///
  /// English: Distinguishes a normal click from a threshold-crossing drag so
  /// small pointer movement does not accidentally reorder tabs.
  override func mouseDown(with event: NSEvent) {
    guard let dragAction, let window else {
      super.mouseDown(with: event)
      return
    }
    let initialLocation = convert(event.locationInWindow, from: nil)
    while let nextEvent = window.nextEvent(
      matching: [.leftMouseUp, .leftMouseDragged]
    ) {
      let location = convert(nextEvent.locationInWindow, from: nil)
      switch nextEvent.type {
      case .leftMouseDragged:
        let distance = hypot(
          location.x - initialLocation.x,
          location.y - initialLocation.y
        )
        if distance >= 4 {
          dragAction(nextEvent, initialLocation)
          return
        }
      case .leftMouseUp:
        if bounds.contains(location) {
          performClick(nil)
        }
        return
      default:
        return
      }
    }
  }

  /// 中文：原位更新标签选中态，避免切换仓库时重建视图层级。
  ///
  /// English: Updates selection in place so repository switches do not
  /// rebuild the tab view hierarchy.
  func updateSelection(_ isSelected: Bool) {
    guard isSelectedTab != isSelected else {
      return
    }
    isSelectedTab = isSelected
    setAccessibilityValue(isSelected)
    needsDisplay = true
  }

  /// 中文：原位同步仓库标题及其提示，不重建标签和 Flutter 内容布局。
  ///
  /// English: Synchronizes the repository title and hints in place without
  /// rebuilding the tab or Flutter content layout.
  func updateTitle(_ title: String) {
    guard self.title != title else {
      return
    }
    self.title = title
    toolTip = title
    setAccessibilityLabel(title)
    closeButton.updateTabTitle(title)
    needsDisplay = true
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: bounds,
        options: [.activeInKeyWindow, .mouseEnteredAndExited],
        owner: self,
        userInfo: nil
      )
    )
  }

  override func mouseEntered(with event: NSEvent) {
    isPointerInside = true
    needsDisplay = true
  }

  override func mouseExited(with event: NSEvent) {
    isPointerInside = false
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let backgroundColor: NSColor
    if isDark {
      backgroundColor = isSelectedTab
        ? NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.20, alpha: 1)
        : isPointerInside
          ? NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.17, alpha: 1)
          : NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.12, alpha: 1)
    } else {
      backgroundColor = isSelectedTab
        ? NSColor(calibratedWhite: 0.88, alpha: 1)
        : isPointerInside
          ? NSColor(calibratedWhite: 0.93, alpha: 1)
          : NSColor(calibratedWhite: 0.96, alpha: 1)
    }
    backgroundColor.setFill()
    bounds.fill()

    if drawsLeadingDivider {
      let dividerColor = isDark
        ? NSColor(calibratedWhite: 0.03, alpha: 1)
        : NSColor(calibratedWhite: 0.72, alpha: 1)
      dividerColor.setFill()
      NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
    }

    let paragraphStyle = NSMutableParagraphStyle()
    paragraphStyle.alignment = .center
    paragraphStyle.lineBreakMode = .byTruncatingTail
    let font = NSFont.systemFont(
      ofSize: 11,
      weight: isSelectedTab ? .semibold : .regular
    )
    let foregroundColor: NSColor
    if isDark {
      foregroundColor = isSelectedTab
        ? NSColor(calibratedWhite: 0.94, alpha: 1)
        : NSColor(calibratedWhite: 0.58, alpha: 1)
    } else {
      foregroundColor = isSelectedTab
        ? NSColor(calibratedWhite: 0.12, alpha: 1)
        : NSColor(calibratedWhite: 0.38, alpha: 1)
    }
    let textHeight = ceil(font.ascender - font.descender)
    let textRect = NSRect(
      x: 28,
      y: floor((bounds.height - textHeight) / 2),
      width: max(0, bounds.width - 56),
      height: textHeight
    )
    title.draw(
      with: textRect,
      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
      attributes: [
        .font: font,
        .foregroundColor: foregroundColor,
        .paragraphStyle: paragraphStyle,
      ]
    )
  }
}

/// A mouse-transparent preview above the dragged window, aligned with the destination strip.
/// 中文：预览浮在被拖窗口上方，与目标标签栏对齐；仅绘制动画，不接管输入或仓库状态。
final class GitDesktopWindowMergePreview: NSPanel {
  private(set) weak var destination: MainFlutterWindow?
  let existingTitles: [String]
  let incomingTitles: [String]
  let activeIncomingIndex: Int
  private var existingTabs: [NSView] = []
  private var incomingTabs: [NSView] = []
  private(set) var insertionIndex: Int?
  private var animationRevision = 0

  init(target: MainFlutterWindow, existing: [String], incoming: [String], active: Int) {
    destination = target
    existingTitles = existing
    incomingTitles = incoming
    activeIncomingIndex = active
    super.init(contentRect: Self.stripFrame(for: target), styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    animationBehavior = .none
    ignoresMouseEvents = true
    hidesOnDeactivate = true
    isExcludedFromWindowsMenu = true
    hasShadow = false
    level = NSWindow.Level(rawValue: target.level.rawValue + 1)
    appearance = target.effectiveAppearance
    backgroundColor = .windowBackgroundColor
    setAccessibilityElement(false)
    for (i, title) in (existing + incoming).enumerated() {
      let isIncoming = i >= existing.count
      let tab = GitDesktopWorkspaceTabButton(
        title: title, isSelected: isIncoming && i - existing.count == active,
        drawsLeadingDivider: true, closeAction: {}, action: {}
      )
      tab.closeButton.isHidden = true
      tab.wantsLayer = true
      tab.layer?.masksToBounds = true
      if isIncoming {
        tab.layer?.borderWidth = 1
        tab.layer?.borderColor = NSColor.controlAccentColor.cgColor
        incomingTabs.append(tab)
      } else {
        existingTabs.append(tab)
      }
      contentView?.addSubview(tab)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(destinationClosed), name: NSWindow.willCloseNotification, object: target
    )
  }

  @objc private func destinationClosed() {
    destination = nil
    orderOut(nil)
  }

  private static func stripFrame(for target: NSWindow) -> NSRect {
    let content = target.contentRect(forFrameRect: target.frame)
    return NSRect(x: content.minX, y: content.maxY - gitDesktopWorkspaceTabStripHeight,
                  width: content.width, height: gitDesktopWorkspaceTabStripHeight)
  }

  func showInsertion(at index: Int) {
    guard let destination else { return }
    let newFrame = Self.stripFrame(for: destination)
    let resized = frame.size != newFrame.size
    if frame != newFrame { setFrame(newFrame, display: false) }
    if !isVisible {
      layOutTabs(at: index, expanded: false, animated: false)
      orderFront(nil)
    } else if insertionIndex == index && !resized {
      return
    }
    insertionIndex = index
    layOutTabs(at: index, expanded: true, animated: true)
  }

  func retract() {
    guard let index = insertionIndex else { return }
    insertionIndex = nil
    layOutTabs(at: index, expanded: false, animated: true)
  }

  private func layOutTabs(at index: Int, expanded: Bool, animated: Bool) {
    animationRevision += 1
    let revision = animationRevision
    let incomingCount = expanded ? incomingTabs.count : 0
    let width = frame.width / CGFloat(existingTabs.count + incomingCount)
    let animate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    NSAnimationContext.runAnimationGroup { context in
      context.duration = animate ? 0.16 : 0
      context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      for (i, tab) in existingTabs.enumerated() {
        let slot = i < index ? i : i + incomingCount
        let view = animate ? tab.animator() : tab
        view.frame = NSRect(x: CGFloat(slot) * width, y: 0, width: width, height: frame.height)
      }
      for (i, tab) in incomingTabs.enumerated() {
        let slot = expanded ? index + i : index
        let view = animate ? tab.animator() : tab
        view.frame = NSRect(x: CGFloat(slot) * width, y: 0, width: expanded ? width : 0, height: frame.height)
        view.alphaValue = expanded ? 1 : 0
      }
    } completionHandler: { [weak self] in
      guard animated, !expanded, let self, self.animationRevision == revision else { return }
      self.orderOut(nil)
    }
  }
}

/// 中文：描述一个矩形标签的可见状态与选择动作，不持有原生窗口生命周期。
///
/// English: Describes one rectangular tab's visible state and selection action
/// without owning an NSWindow lifecycle.
/// Describes one visible workspace tab and its selection, close and reorder
/// callbacks.
///
/// 中文：描述一个可见工作区标签及其选中、关闭和排序回调；回调只引用当前存活的
/// 窗口，避免旧标签条保留已关闭窗口。
struct GitDesktopWorkspaceTabDefinition {
  let title: String
  let isSelected: Bool
  let closeAction: () -> Void
  let detachAction: ((NSPoint) -> Void)?
  /// Tears the tab off into a window that follows the pointer until release.
  /// Receives the screen point and the grab offset from the window's left edge;
  /// returns false when live tearing is unavailable.
  ///
  /// 中文：把标签拆成跟随指针的窗口并跟踪到松手；参数为屏幕坐标和距窗口左边缘的
  /// 抓取偏移，无法实时拆窗时返回 false。
  let tearOffAction: ((NSPoint, CGFloat) -> Bool)?
  let moveAction: ((Int) -> Void)?
  let action: () -> Void

  /// Creates an immutable tab definition for one workspace window snapshot.
  ///
  /// 中文：为一个工作区窗口快照创建不可变标签定义；未提供排序回调时该标签不
  /// 接受拖动排序。
  init(
    title: String,
    isSelected: Bool,
    closeAction: @escaping () -> Void,
    moveAction: ((Int) -> Void)? = nil,
    detachAction: ((NSPoint) -> Void)? = nil,
    tearOffAction: ((NSPoint, CGFloat) -> Bool)? = nil,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.isSelected = isSelected
    self.closeAction = closeAction
    self.detachAction = detachAction
    self.tearOffAction = tearOffAction
    self.moveAction = moveAction
    self.action = action
  }
}

/// Draws the non-interactive insertion marker for an in-strip tab drag.
///
/// 中文：绘制标签条内部拖动时的非交互插入标记，不参与命中测试或改变标签选择。
private final class GitDesktopWorkspaceTabDropIndicatorView: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.controlAccentColor.setFill()
    bounds.fill()
  }
}

/// 中文：按窗口组顺序等分整行宽度，组成与 Sourcetree 一致的矩形标签条。
///
/// English: Divides the full row equally in merged-window order to match
/// Sourcetree's compact rectangular workspace strip.
final class GitDesktopWorkspaceTabStripView: NSView {
  private(set) var tabButtons: [GitDesktopWorkspaceTabButton] = []
  private var windowIdentifiers: [ObjectIdentifier]?
  private let stackView = NSStackView()
  private let dropIndicatorView = GitDesktopWorkspaceTabDropIndicatorView()

  convenience init(
    windows: [MainFlutterWindow],
    selectedWindow: MainFlutterWindow,
    selectionHandler: @escaping (MainFlutterWindow) -> Void = { window in
      window.makeKeyAndOrderFront(nil)
    },
    reorderHandler: @escaping (MainFlutterWindow, Int) -> Void = { _, _ in },
    detachHandler: @escaping (MainFlutterWindow, NSPoint) -> Void = { _, _ in },
    tearOffHandler: @escaping (MainFlutterWindow, NSPoint, CGFloat) -> Bool = { _, _, _ in false }
  ) {
    let tabs = windows.map { window in
      GitDesktopWorkspaceTabDefinition(
        title: window.title,
        isSelected: window === selectedWindow,
        closeAction: { [weak window] in
          window?.performClose(nil)
        },
        moveAction: { [weak window] destinationIndex in
          guard let window else {
            return
          }
          reorderHandler(window, destinationIndex)
        },
        detachAction: { [weak window] point in
          if let window { detachHandler(window, point) }
        },
        tearOffAction: { [weak window] point, grabX in
          window.map { tearOffHandler($0, point, grabX) } ?? false
        }
      ) { [weak window] in
        guard let window else {
          return
        }
        selectionHandler(window)
      }
    }
    self.init(tabs: tabs)
    windowIdentifiers = windows.map(ObjectIdentifier.init)
  }

  init(tabs: [GitDesktopWorkspaceTabDefinition]) {
    super.init(
      frame: NSRect(
        x: 0,
        y: 0,
        width: 1,
        height: gitDesktopWorkspaceTabStripHeight
      )
    )
    wantsLayer = true

    stackView.orientation = .horizontal
    stackView.alignment = .height
    stackView.distribution = .fillEqually
    stackView.spacing = 0
    stackView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stackView)
    NSLayoutConstraint.activate([
      stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      stackView.topAnchor.constraint(equalTo: topAnchor),
      stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
      heightAnchor.constraint(equalToConstant: gitDesktopWorkspaceTabStripHeight),
    ])

    dropIndicatorView.isHidden = true
    addSubview(dropIndicatorView)

    for (index, tab) in tabs.enumerated() {
      let dragAction: ((NSEvent, NSPoint) -> Void)? = tab.moveAction == nil
        ? nil
        : { [weak self] event, grab in
          self?.trackTabDrag(tab, at: index, event: event, grab: grab)
        }
      let button = GitDesktopWorkspaceTabButton(
        title: tab.title,
        isSelected: tab.isSelected,
        drawsLeadingDivider: index > 0,
        closeAction: tab.closeAction,
        dragAction: dragAction
      ) {
        tab.action()
      }
      button.translatesAutoresizingMaskIntoConstraints = false
      tabButtons.append(button)
      stackView.addArrangedSubview(button)
      button.heightAnchor.constraint(equalTo: stackView.heightAnchor).isActive =
        true
    }
  }

  /// 中文：判断现有标签条是否仍对应相同顺序的工作区窗口。
  ///
  /// English: Returns whether this strip still represents the same ordered
  /// workspace windows.
  func represents(windows: [MainFlutterWindow]) -> Bool {
    windowIdentifiers == windows.map(ObjectIdentifier.init)
  }

  /// 中文：原位同步全部仓库标题与目标窗口选中态，不触发布局或内容缩放。
  ///
  /// English: Synchronizes repository titles and the target selection state
  /// in place without triggering layout or content scaling.
  func updateContent(
    windows: [MainFlutterWindow],
    selectedWindow: MainFlutterWindow
  ) {
    guard let windowIdentifiers,
          let selectedIndex = windowIdentifiers.firstIndex(
            of: ObjectIdentifier(selectedWindow)
          ),
          windows.count == tabButtons.count else {
      return
    }
    for (index, pair) in zip(tabButtons, windows).enumerated() {
      let (button, window) = pair
      button.updateTitle(window.title)
      button.updateSelection(index == selectedIndex)
    }
  }

  required init?(coder: NSCoder) {
    nil
  }

  /// Tracks the tab inside the strip for reordering. Once it leaves, the real
  /// window takes over and follows the pointer; a floating tab image and a
  /// detach on release remain the fallback when that is unavailable.
  ///
  /// 中文：在标签栏内跟踪排序；离开标签栏后交给真实窗口跟随指针。无法实时拆窗时
  /// （例如全屏）退回标签浮影并在松手时拆窗。Esc 或源窗口失效时取消。
  private func trackTabDrag(
    _ tab: GitDesktopWorkspaceTabDefinition, at index: Int, event: NSEvent, grab: NSPoint
  ) {
    guard let source = window else { return }
    let button = tabButtons[index]
    let grabX = button.convert(grab, to: nil).x
    let preview = NSPanel(
      contentRect: button.bounds, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: true
    )
    preview.ignoresMouseEvents = true
    preview.isExcludedFromWindowsMenu = true
    preview.level = .popUpMenu
    preview.alphaValue = 0.8
    if let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) {
      button.cacheDisplay(in: button.bounds, to: bitmap)
      let image = NSImage(size: button.bounds.size)
      image.addRepresentation(bitmap)
      preview.contentView = NSImageView(image: image)
    }
    defer {
      preview.orderOut(nil)
      dropIndicatorView.isHidden = true
    }

    let stripTop = source.convertPoint(
      toScreen: convert(NSPoint(x: 0, y: bounds.maxY), to: nil)
    ).y
    var wasActive = NSApp.isActive
    var pending: NSEvent? = event
    while true {
      let next = pending ?? source.nextEvent(
        matching: [.leftMouseDragged, .leftMouseUp, .keyDown],
        until: Date(timeIntervalSinceNow: 0.2), inMode: .eventTracking, dequeue: true
      )
      pending = nil
      guard window === source, source.isVisible, !isHiddenOrHasHiddenAncestor,
            source.attachedSheet == nil, !wasActive || NSApp.isActive else { return }
      wasActive = NSApp.isActive
      guard let current = next else { continue }
      if current.type == .keyDown {
        if current.keyCode == 53 { return }
      } else {
        let screenPoint = current.window?.convertPoint(toScreen: current.locationInWindow)
          ?? current.locationInWindow
        let point = convert(source.convertPoint(fromScreen: screenPoint), from: nil)
        // The title bar above the strip still belongs to this group.
        let leftStrip = !bounds.insetBy(dx: -8, dy: -8).contains(point)
          && !(source.frame.contains(screenPoint) && screenPoint.y > stripTop)
        if current.type == .leftMouseUp {
          if bounds.contains(point) {
            if let destination = destinationIndex(at: point.x, from: index),
               destination != index {
              tab.moveAction?(destination)
            }
          } else if leftStrip {
            tab.detachAction?(screenPoint)
          }
          return
        }

        if leftStrip, let tearOff = tab.tearOffAction {
          preview.orderOut(nil)
          dropIndicatorView.isHidden = true
          if tearOff(screenPoint, grabX) { return }
        }
        preview.setFrameOrigin(NSPoint(x: screenPoint.x - grab.x, y: screenPoint.y - grab.y))
        if !preview.isVisible { preview.orderFront(nil) }
        if bounds.contains(point), let destination = destinationIndex(at: point.x, from: index) {
          showDropIndicator(from: index, to: destination)
        } else {
          dropIndicatorView.isHidden = true
        }
      }
    }
  }

  private func destinationIndex(at x: CGFloat, from sourceIndex: Int) -> Int? {
    gitDesktopWorkspaceTabDropIndex(
      locationX: x, stripWidth: bounds.width, tabCount: tabButtons.count,
      sourceIndex: sourceIndex
    )
  }

  private func showDropIndicator(from sourceIndex: Int, to destinationIndex: Int) {
    let segmentWidth = bounds.width / CGFloat(tabButtons.count)
    if destinationIndex == sourceIndex {
      dropIndicatorView.isHidden = true
    } else {
      let indicatorX = destinationIndex > sourceIndex
        ? CGFloat(destinationIndex + 1) * segmentWidth
        : CGFloat(destinationIndex) * segmentWidth
      dropIndicatorView.frame = NSRect(
        x: min(max(0, indicatorX - 1), max(0, bounds.width - 2)),
        y: 0,
        width: 2,
        height: bounds.height
      )
      dropIndicatorView.isHidden = false
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let borderColor = isDark
      ? NSColor(calibratedWhite: 0.03, alpha: 1)
      : NSColor(calibratedWhite: 0.70, alpha: 1)
    borderColor.setFill()
    NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
  }
}

/// A compact keyboard-focusable row in the merged-workspace overview.
///
/// 中文：合并工作区总览中的紧凑、可键盘聚焦行，点击只切换目标
/// 窗口，不转移 Flutter Engine 或仓库会话所有权。
final class GitDesktopWorkspaceTabOverviewButton: NSButton {
  private let actionHandler: () -> Void
  private(set) var isSelectedTab: Bool

  init(title: String, isSelected: Bool, action: @escaping () -> Void) {
    actionHandler = action
    isSelectedTab = isSelected
    super.init(frame: .zero)
    self.title = title
    toolTip = title
    font = NSFont.systemFont(
      ofSize: NSFont.systemFontSize,
      weight: isSelected ? .semibold : .regular
    )
    alignment = .left
    image = NSImage(
      systemSymbolName: isSelected ? "circle.fill" : "circle",
      accessibilityDescription: nil
    )?.withSymbolConfiguration(
      NSImage.SymbolConfiguration(pointSize: 7, weight: .semibold)
    )
    imagePosition = .imageLeading
    imageHugsTitle = true
    contentTintColor = isSelected ? .controlAccentColor : .tertiaryLabelColor
    bezelStyle = .regularSquare
    setButtonType(.momentaryPushIn)
    target = self
    self.action = #selector(activateTab)
    setAccessibilityLabel(title)
    setAccessibilityRole(.radioButton)
    setAccessibilityValue(isSelected)
  }

  required init?(coder: NSCoder) {
    nil
  }

  @objc private func activateTab() {
    actionHandler()
  }
}

/// Lists every tab in one merged workspace group without embedding or moving
/// any Flutter content.
///
/// 中文：列出一个合并工作区组的全部标签，不嵌入或移动任何
/// Flutter 内容。
final class GitDesktopWorkspaceTabOverviewView: NSView {
  private(set) var tabButtons: [GitDesktopWorkspaceTabOverviewButton] = []

  init(tabs: [GitDesktopWorkspaceTabDefinition]) {
    super.init(frame: NSRect(x: 0, y: 0, width: 480, height: 360))

    let titleLabel = NSTextField(labelWithString: "所有标签页")
    titleLabel.font = NSFont.systemFont(ofSize: 17, weight: .semibold)
    titleLabel.textColor = .labelColor

    let subtitleLabel = NSTextField(
      labelWithString: "选择一个仓库工作区，每个标签仍保留独立的 Git 会话。"
    )
    subtitleLabel.font = NSFont.systemFont(ofSize: 11)
    subtitleLabel.textColor = .secondaryLabelColor
    subtitleLabel.lineBreakMode = .byWordWrapping
    subtitleLabel.maximumNumberOfLines = 2

    let listStack = NSStackView()
    listStack.orientation = .vertical
    listStack.alignment = .leading
    listStack.distribution = .fill
    listStack.spacing = 6
    listStack.translatesAutoresizingMaskIntoConstraints = false

    for tab in tabs {
      let button = GitDesktopWorkspaceTabOverviewButton(
        title: tab.title,
        isSelected: tab.isSelected,
        action: tab.action
      )
      button.translatesAutoresizingMaskIntoConstraints = false
      tabButtons.append(button)
      listStack.addArrangedSubview(button)
      NSLayoutConstraint.activate([
        button.leadingAnchor.constraint(equalTo: listStack.leadingAnchor),
        button.trailingAnchor.constraint(equalTo: listStack.trailingAnchor),
        button.heightAnchor.constraint(equalToConstant: 42),
      ])
    }

    let scrollView = NSScrollView()
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = listStack

    let contentStack = NSStackView(views: [titleLabel, subtitleLabel, scrollView])
    contentStack.orientation = .vertical
    contentStack.alignment = .leading
    contentStack.spacing = 8
    contentStack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
    contentStack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(contentStack)

    NSLayoutConstraint.activate([
      listStack.leadingAnchor.constraint(
        equalTo: scrollView.contentView.leadingAnchor
      ),
      listStack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
      contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
      contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
      contentStack.topAnchor.constraint(equalTo: topAnchor),
      contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
      titleLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -36),
      subtitleLabel.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -36),
      scrollView.widthAnchor.constraint(equalTo: contentStack.widthAnchor, constant: -36),
      scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
      listStack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("所有标签页")
  }

  required init?(coder: NSCoder) {
    nil
  }
}

/// 中文：返回 Dock 图标在运行时 tile 中的绘制区域。图标资源自身已包含
/// 光学安全边距，因此这里不再添加第二层缩进。
///
/// English: Returns the runtime drawing frame for the Dock icon. The asset
/// already contains its optical safe area, so no second inset is applied.
func gitDesktopDockIconFrame(for bounds: NSRect) -> NSRect {
  bounds
}

/// Returns canonical, readable directory paths from dropped Finder URLs.
func gitDesktopDroppedDirectoryPaths(_ urls: [URL]) -> [String] {
  var paths: [String] = []
  var seen: Set<String> = []
  for url in urls {
    let resolvedURL = url.resolvingSymlinksInPath().standardizedFileURL
    guard (try? resolvedURL.resourceValues(forKeys: [.isDirectoryKey]))?
      .isDirectory == true else {
      continue
    }
    let path = resolvedURL.path
    if seen.insert(path).inserted {
      paths.append(path)
    }
  }
  return paths
}

private final class DockIconView: NSView {
  private let imageView: NSImageView

  init(icon: NSImage, size: NSSize) {
    imageView = NSImageView()
    super.init(frame: NSRect(origin: .zero, size: size))

    imageView.image = icon
    imageView.imageAlignment = .alignCenter
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.imageFrameStyle = .none
    addSubview(imageView)
    updateImageFrame()
  }

  required init?(coder: NSCoder) {
    nil
  }

  override var isOpaque: Bool {
    false
  }

  override func layout() {
    super.layout()
    updateImageFrame()
  }

  private func updateImageFrame() {
    // 中文：DockIcon PNG 已包含 macOS 光学安全边距，运行时必须占满
    // Dock tile，避免 flutter run 再次缩进而比相邻应用图标更小。
    //
    // English: DockIcon already contains its macOS optical safe area. Fill
    // the Dock tile so flutter run does not apply a second inset and render
    // the application smaller than neighboring icons.
    imageView.frame = gitDesktopDockIconFrame(for: bounds)
  }
}

/// Receives Finder directory drops without taking normal pointer events away
/// from Flutter's child view.
private final class RepositoryDirectoryDropView: NSView {
  var acceptsDirectoryDrops = false
  var directoryDragStateHandler: ((Bool) -> Void)?
  var directoriesDroppedHandler: (([String]) -> Void)?
  private weak var hostedContentView: NSView?
  private var workspaceTabStripView: GitDesktopWorkspaceTabStripView?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    registerForDraggedTypes([.fileURL])
  }

  required init?(coder: NSCoder) {
    nil
  }

  func installHostedContentView(_ contentView: NSView) {
    hostedContentView?.removeFromSuperview()
    hostedContentView = contentView
    addSubview(contentView)
    needsLayout = true
  }

  func setWorkspaceTabStripView(_ tabStripView: GitDesktopWorkspaceTabStripView?) {
    workspaceTabStripView?.removeFromSuperview()
    workspaceTabStripView = tabStripView
    if let tabStripView {
      addSubview(tabStripView)
    }
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let tabStripHeight = workspaceTabStripView == nil
      ? 0
      : gitDesktopWorkspaceTabStripHeight
    hostedContentView?.frame = NSRect(
      x: 0,
      y: 0,
      width: bounds.width,
      height: max(0, bounds.height - tabStripHeight)
    )
    workspaceTabStripView?.frame = NSRect(
      x: 0,
      y: max(0, bounds.height - tabStripHeight),
      width: bounds.width,
      height: tabStripHeight
    )
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    guard acceptsDirectoryDrops,
      !droppedDirectoryPaths(from: sender).isEmpty else {
      return []
    }
    directoryDragStateHandler?(true)
    return .copy
  }

  override func draggingExited(_ sender: NSDraggingInfo?) {
    directoryDragStateHandler?(false)
  }

  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    acceptsDirectoryDrops && !droppedDirectoryPaths(from: sender).isEmpty
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let paths = droppedDirectoryPaths(from: sender)
    directoryDragStateHandler?(false)
    guard !paths.isEmpty else {
      return false
    }
    directoriesDroppedHandler?(paths)
    return true
  }

  private func droppedDirectoryPaths(from sender: NSDraggingInfo) -> [String] {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [
      .urlReadingFileURLsOnly: true,
    ]
    let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self],
      options: options
    ) as? [URL] ?? []
    return gitDesktopDroppedDirectoryPaths(urls)
  }
}

/// Hosts Flutter below a native drop destination so ordinary mouse events keep
/// reaching Flutter while AppKit can resolve Finder drag targets through the
/// view hierarchy.
private final class RepositoryDirectoryDropContainerViewController:
  NSViewController {
  private let flutterViewController: FlutterViewController
  private var dropView: RepositoryDirectoryDropView {
    view as! RepositoryDirectoryDropView
  }

  var acceptsDirectoryDrops: Bool {
    get { dropView.acceptsDirectoryDrops }
    set { dropView.acceptsDirectoryDrops = newValue }
  }
  var directoryDragStateHandler: ((Bool) -> Void)? {
    get { dropView.directoryDragStateHandler }
    set { dropView.directoryDragStateHandler = newValue }
  }
  var directoriesDroppedHandler: (([String]) -> Void)? {
    get { dropView.directoriesDroppedHandler }
    set { dropView.directoriesDroppedHandler = newValue }
  }
  var workspaceTabStripView: GitDesktopWorkspaceTabStripView? {
    get { nil }
    set { dropView.setWorkspaceTabStripView(newValue) }
  }

  init(flutterViewController: FlutterViewController) {
    self.flutterViewController = flutterViewController
    super.init(nibName: nil, bundle: nil)
    addChild(flutterViewController)
  }

  required init?(coder: NSCoder) {
    nil
  }

  override func loadView() {
    let dropView = RepositoryDirectoryDropView(frame: .zero)
    let flutterView = flutterViewController.view
    flutterView.autoresizingMask = []
    dropView.installHostedContentView(flutterView)
    view = dropView
  }
}

class MainFlutterWindow: NSWindow {
  private(set) var role = GitDesktopWindowRole.repositoryLibrary
  private(set) var workspaceTabStripView: GitDesktopWorkspaceTabStripView?
  private var animationBehaviorBeforeWorkspaceMerge: AnimationBehavior?
  private let delayedBringToFrontActivation =
    GitDesktopDelayedWindowActivation()
  private var directoryDropContainer:
    RepositoryDirectoryDropContainerViewController?
  var directoryDragStateHandler: ((Bool) -> Void)? {
    didSet {
      directoryDropContainer?.directoryDragStateHandler =
        directoryDragStateHandler
    }
  }
  var directoriesDroppedHandler: (([String]) -> Void)? {
    didSet {
      directoryDropContainer?.directoriesDroppedHandler =
        directoriesDroppedHandler
    }
  }

  func configure(role: GitDesktopWindowRole) {
    self.role = role
    title = role == .workspace ? "Git Desktop — Workspace" : "Git Desktop"
    tabbingIdentifier = role == .workspace
      ? gitDesktopWorkspaceTabbingIdentifier
      : ""
    // 菜单与标题栏拖放均使用自绘标签组。
    // Both menu and drag merges use the custom workspace strip.
    tabbingMode = .disallowed
    directoryDropContainer?.acceptsDirectoryDrops =
      role == .repositoryLibrary
  }

  /// 中文：为当前合并窗口组安装等分、直角的工作区标签条。
  ///
  /// English: Installs an equal-width rectangular strip for the current merged
  /// window set while preserving each workspace's independent Flutter Engine
  /// and routing valid reorders back to the coordinator.
  func configureWorkspaceTabStrip(
    windows: [MainFlutterWindow],
    selectedWindow: MainFlutterWindow,
    selectionHandler: @escaping (MainFlutterWindow) -> Void = { window in
      window.makeKeyAndOrderFront(nil)
    },
    reorderHandler: @escaping (MainFlutterWindow, Int) -> Void = { _, _ in },
    detachHandler: @escaping (MainFlutterWindow, NSPoint) -> Void = { _, _ in },
    tearOffHandler: @escaping (MainFlutterWindow, NSPoint, CGFloat) -> Bool = { _, _, _ in false }
  ) {
    guard role == .workspace, windows.count > 1 else {
      removeWorkspaceTabStrip()
      return
    }
    tab.title = title
    tab.toolTip = title
    tab.attributedTitle = nil
    tab.accessoryView = nil

    if animationBehaviorBeforeWorkspaceMerge == nil {
      animationBehaviorBeforeWorkspaceMerge = animationBehavior
    }
    animationBehavior = .none

    if let workspaceTabStripView,
       workspaceTabStripView.represents(windows: windows) {
      workspaceTabStripView.updateContent(
        windows: windows,
        selectedWindow: selectedWindow
      )
      return
    }

    let tabStripView = GitDesktopWorkspaceTabStripView(
      windows: windows,
      selectedWindow: selectedWindow,
      selectionHandler: selectionHandler,
      reorderHandler: reorderHandler,
      detachHandler: detachHandler,
      tearOffHandler: tearOffHandler
    )
    workspaceTabStripView = tabStripView
    directoryDropContainer?.workspaceTabStripView = tabStripView
  }

  /// 中文：移除已拆分或只剩单窗口时不再需要的自定义标签条。
  ///
  /// English: Removes the custom strip after a group is split or reduced to a
  /// single window.
  func removeWorkspaceTabStrip() {
    guard workspaceTabStripView != nil else {
      return
    }
    workspaceTabStripView = nil
    directoryDropContainer?.workspaceTabStripView = nil
    if let animationBehaviorBeforeWorkspaceMerge {
      animationBehavior = animationBehaviorBeforeWorkspaceMerge
      self.animationBehaviorBeforeWorkspaceMerge = nil
    }
  }

  /// Installs the Flutter view below an AppKit drag destination container.
  func installFlutterViewController(_ flutterViewController: FlutterViewController) {
    let container = RepositoryDirectoryDropContainerViewController(
      flutterViewController: flutterViewController
    )
    container.acceptsDirectoryDrops = role == .repositoryLibrary
    container.directoryDragStateHandler = directoryDragStateHandler
    container.directoriesDroppedHandler = directoriesDroppedHandler
    directoryDropContainer = container
    container.workspaceTabStripView = workspaceTabStripView
    contentViewController = container
  }

  /// Also forward window-relative title-bar events when AppKit delivers the
  /// drag directly (for example via accessibility), rather than Window Server.
  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown:
      (delegate as? WorkspaceFlutterWindowController)?.handleMergeDragEvent(event, in: self)
    default: break
    }
    super.sendEvent(event)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let appDelegate = NSApp.delegate as? AppDelegate,
       appDelegate.handleShortcut(event) {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func selectNextTab(_ sender: Any?) {
    if let appDelegate = NSApp.delegate as? AppDelegate,
       appDelegate.selectAdjacentMergedWorkspace(from: self, offset: 1) {
      return
    }
    super.selectNextTab(sender)
  }

  override func selectPreviousTab(_ sender: Any?) {
    if let appDelegate = NSApp.delegate as? AppDelegate,
       appDelegate.selectAdjacentMergedWorkspace(from: self, offset: -1) {
      return
    }
    super.selectPreviousTab(sender)
  }

  override func becomeKey() {
    super.becomeKey()
    (NSApp.delegate as? AppDelegate)?.windowDidBecomeKey(self)
  }

  override func awakeFromNib() {
    configure(role: .repositoryLibrary)
    let flutterViewController = FlutterViewController()
    installFlutterViewController(flutterViewController)
    setContentSize(NSSize(width: 1280, height: 800))
    minSize = NSSize(width: 900, height: 600)
    center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    (NSApp.delegate as? AppDelegate)?.attachRepositoryLibrary(
      window: self,
      flutterViewController: flutterViewController
    )

    if let icon = NSImage(named: "DockIcon") {
      icon.isTemplate = false
      NSApp.applicationIconImage = icon
      NSApp.dockTile.contentView = DockIconView(
        icon: icon,
        size: NSApp.dockTile.size
      )
    }
    NSApp.dockTile.display()
  }

  /// 中文：取消尚未执行的二次置前，避免窗口隐藏或切换后重新抢占焦点。
  ///
  /// English: Cancels a pending second activation so a hidden or switched
  /// window cannot reclaim focus later.
  func cancelPendingBringToFront() {
    delayedBringToFrontActivation.cancel()
  }

  /// 中文：仅执行一次窗口激活，用于自绘合并标签之间的确定性切换。
  ///
  /// English: Activates the window once without scheduling a second focus
  /// attempt, making custom merged-tab switches deterministic.
  func bringToFrontImmediately() {
    cancelPendingBringToFront()
    if isMiniaturized {
      deminiaturize(nil)
    }
    collectionBehavior.insert(.moveToActiveSpace)
    NSApp.unhide(nil)
    level = .normal
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
    orderFrontRegardless()
  }

  /// 中文：激活普通独立窗口，并在短暂延迟后再置前一次以处理跨空间唤醒。
  ///
  /// English: Activates a standalone window and retries once after a short
  /// delay to handle wake-up across macOS Spaces.
  func bringToFront() {
    cancelPendingBringToFront()
    if isMiniaturized {
      deminiaturize(nil)
    }
    collectionBehavior.insert(.moveToActiveSpace)
    NSApp.unhide(nil)
    level = .floating
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
    orderFrontRegardless()

    delayedBringToFrontActivation.schedule { [weak self] in
      guard let self else {
        return
      }
      self.level = .normal
      self.makeKeyAndOrderFront(nil)
      self.orderFrontRegardless()
    }
  }
}

func gitDesktopIsRepositoryWindowToggle(_ event: NSEvent) -> Bool {
  guard event.type == .keyDown, !event.isARepeat else { return false }
  let modifiers = event.modifierFlags.intersection(
    .deviceIndependentFlagsMask
  )
  guard modifiers.contains(.command),
        !modifiers.contains(.control),
        !modifiers.contains(.option) else {
    return false
  }
  return event.keyCode == 50
    || event.charactersIgnoringModifiers == "`"
    || event.charactersIgnoringModifiers == "~"
}

func gitDesktopIsRepositoryLibraryShortcut(_ event: NSEvent) -> Bool {
  guard event.type == .keyDown, !event.isARepeat else { return false }
  let modifiers = event.modifierFlags.intersection(
    .deviceIndependentFlagsMask
  )
  guard modifiers.contains(.command),
        !modifiers.contains(.shift),
        !modifiers.contains(.control),
        !modifiers.contains(.option) else {
    return false
  }
  return event.keyCode == 45
    || event.charactersIgnoringModifiers?.lowercased() == "n"
}
