import Cocoa
import FlutterMacOS
import XCTest
@testable import Git_Desktop

class RunnerTests: XCTestCase {
  private final class TestWorkspace {}

  func testRuntimeDockIconDoesNotApplyASecondSafeAreaInset() {
    let bounds = NSRect(x: 0, y: 0, width: 128, height: 128)

    XCTAssertEqual(gitDesktopDockIconFrame(for: bounds), bounds)
  }

  func testStopTrackingMenuRequiresKeyWorkspaceAndValidatedSelection() {
    XCTAssertFalse(
      gitDesktopCanPerformStopTrackingMenuAction(
        hasKeyWorkspace: false,
        hasValidatedTrackedSelection: true
      )
    )
    XCTAssertFalse(
      gitDesktopCanPerformStopTrackingMenuAction(
        hasKeyWorkspace: true,
        hasValidatedTrackedSelection: false
      )
    )
    XCTAssertTrue(
      gitDesktopCanPerformStopTrackingMenuAction(
        hasKeyWorkspace: true,
        hasValidatedTrackedSelection: true
      )
    )
  }

  func testApplyPatchMenuRequiresKeyWorkspaceAndMutationCapability() {
    XCTAssertFalse(
      gitDesktopCanPerformApplyPatchMenuAction(
        hasKeyWorkspace: false,
        hasRepositoryMutationCapability: true
      )
    )
    XCTAssertFalse(
      gitDesktopCanPerformApplyPatchMenuAction(
        hasKeyWorkspace: true,
        hasRepositoryMutationCapability: false
      )
    )
    XCTAssertTrue(
      gitDesktopCanPerformApplyPatchMenuAction(
        hasKeyWorkspace: true,
        hasRepositoryMutationCapability: true
      )
    )
  }

  func testSelectedChangeMenuRequiresKeyWorkspaceAndValidatedSelection() {
    XCTAssertFalse(
      gitDesktopCanPerformSelectedChangeMenuAction(
        hasKeyWorkspace: false,
        hasValidatedSelection: true
      )
    )
    XCTAssertFalse(
      gitDesktopCanPerformSelectedChangeMenuAction(
        hasKeyWorkspace: true,
        hasValidatedSelection: false
      )
    )
    XCTAssertTrue(
      gitDesktopCanPerformSelectedChangeMenuAction(
        hasKeyWorkspace: true,
        hasValidatedSelection: true
      )
    )
  }

  func testRepositoryOperationMenuNamesUseStableProtocolIdentifiers() {
    XCTAssertEqual(GitDesktopRepositoryOperation(rawValue: "merge")?.menuName, "合并")
    XCTAssertEqual(GitDesktopRepositoryOperation(rawValue: "rebase")?.menuName, "变基")
    XCTAssertEqual(
      GitDesktopRepositoryOperation(rawValue: "cherryPick")?.menuName,
      "遴选"
    )
    XCTAssertEqual(GitDesktopRepositoryOperation(rawValue: "revert")?.menuName, "回滚")
    XCTAssertNil(GitDesktopRepositoryOperation(rawValue: "unknown"))
  }

  func testWorkspaceFileMenuTargetsValidateExistenceAndRepositoryBoundary() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "git-desktop-native-file-menu-\(UUID().uuidString)",
      isDirectory: true
    )
    let nested = root.appendingPathComponent("Sources", isDirectory: true)
    let file = nested.appendingPathComponent("main.swift")
    try FileManager.default.createDirectory(
      at: nested,
      withIntermediateDirectories: true
    )
    try Data("test".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: root) }

    let selected = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [file.path],
      hasFileSelection: true
    )
    XCTAssertEqual(selected.existingSelectedURLs(), [file])
    XCTAssertEqual(selected.existingRegularFileURLs(), [file])
    XCTAssertEqual(selected.terminalDirectoryURL(), nested)

    let link = nested.appendingPathComponent("linked.swift")
    try FileManager.default.createSymbolicLink(
      atPath: link.path,
      withDestinationPath: file.path
    )
    let linkedSelection = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [link.path],
      hasFileSelection: true
    )
    XCTAssertTrue(linkedSelection.existingRegularFileURLs().isEmpty)

    let noneSelected = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [],
      hasFileSelection: false
    )
    XCTAssertEqual(noneSelected.existingRepositoryRootURL(), root)
    XCTAssertEqual(noneSelected.terminalDirectoryURL(), root)

    let escaped = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [root.deletingLastPathComponent().path],
      hasFileSelection: true
    )
    XCTAssertTrue(escaped.selectedFilePaths.isEmpty)
    XCTAssertTrue(escaped.existingSelectedURLs().isEmpty)
    XCTAssertNil(escaped.terminalDirectoryURL())
  }

  func testWorkspaceFileMenuTargetsRejectPartialAndStaleSelections() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "git-desktop-native-file-stale-\(UUID().uuidString)",
      isDirectory: true
    )
    let existing = root.appendingPathComponent("exists.txt")
    let missing = root.appendingPathComponent("missing.txt")
    try FileManager.default.createDirectory(
      at: root,
      withIntermediateDirectories: true
    )
    try Data().write(to: existing)
    defer { try? FileManager.default.removeItem(at: root) }

    let targets = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [existing.path, missing.path],
      hasFileSelection: true
    )

    XCTAssertTrue(targets.existingSelectedURLs().isEmpty)
    XCTAssertNil(targets.terminalDirectoryURL())
  }

  func testWorkspaceFileMenuTargetsKeepCompleteMultiSelection() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "git-desktop-native-file-multi-\(UUID().uuidString)",
      isDirectory: true
    )
    let first = root.appendingPathComponent("first.txt")
    let second = root.appendingPathComponent("second.txt")
    try FileManager.default.createDirectory(
      at: root,
      withIntermediateDirectories: true
    )
    try Data().write(to: first)
    try Data().write(to: second)
    defer { try? FileManager.default.removeItem(at: root) }

    let targets = GitDesktopWorkspaceFileMenuTargets(
      repositoryRootPath: root.path,
      selectedFilePaths: [first.path, second.path],
      hasFileSelection: true
    )

    XCTAssertEqual(targets.existingSelectedURLs(), [first, second])
    XCTAssertNil(targets.terminalDirectoryURL())
  }

  func testHistoricalFileStoreUsesPrivatePermissionsAndCleansUp() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(
      "git-desktop-history-store-test-\(UUID().uuidString)",
      isDirectory: true
    )
    try FileManager.default.createDirectory(
      at: base,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: base) }
    let store = GitDesktopHistoricalFileStore(baseDirectory: base)
    let bytes = Data([0, 255, 10, 128])

    let file = try store.createFile(
      suggestedName: "../snapshot.bin",
      data: bytes
    )

    XCTAssertEqual(file.lastPathComponent, "snapshot.bin")
    XCTAssertEqual(try Data(contentsOf: file), bytes)
    let fileAttributes = try FileManager.default.attributesOfItem(
      atPath: file.path
    )
    let directoryAttributes = try FileManager.default.attributesOfItem(
      atPath: file.deletingLastPathComponent().path
    )
    XCTAssertEqual(fileAttributes[.posixPermissions] as? NSNumber, 0o600)
    XCTAssertEqual(directoryAttributes[.posixPermissions] as? NSNumber, 0o700)

    let directory = file.deletingLastPathComponent()
    store.removeAll()
    XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
  }

  func testWorkspaceArgumentsIdentifyTheEngineAndInitialRepository() {
    XCTAssertEqual(
      gitDesktopWorkspaceArguments(
        repositoryPath: "/tmp/example",
        initialAction: "cloneRepository"
      ),
      [
        "--git-desktop-workspace",
        "--git-desktop-repository=/tmp/example",
        "--git-desktop-action=cloneRepository",
      ]
    )
    XCTAssertEqual(
      gitDesktopWorkspaceArguments(
        repositoryPath: "/tmp/example",
        initialAction: nil,
        restoresPreviouslyOpenWorkspace: true
      ),
      [
        "--git-desktop-workspace",
        "--git-desktop-repository=/tmp/example",
        "--git-desktop-restored-workspace",
      ]
    )
    XCTAssertEqual(
      gitDesktopWorkspaceArguments(
        repositoryPath: nil,
        initialAction: nil
      ),
      ["--git-desktop-workspace"]
    )
  }

  func testDroppedDirectoryPathsIgnoreFilesAndRemoveDuplicates() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "git-desktop-drop-test-\(UUID().uuidString)",
      isDirectory: true
    )
    let directory = root.appendingPathComponent("repository", isDirectory: true)
    let file = root.appendingPathComponent("not-a-directory.txt")
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    try Data().write(to: file)
    defer {
      try? FileManager.default.removeItem(at: root)
    }

    XCTAssertEqual(
      gitDesktopDroppedDirectoryPaths([file, directory, directory]),
      [directory.standardizedFileURL.path]
    )
  }

  func testWorkspaceEngineRestoresSavedContentSizeAfterAttachment() throws {
    let suiteName = "git-desktop-window-controller-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let sizeStore = GitDesktopWindowSizeStore(defaults: defaults)
    sizeStore.save(NSSize(width: 1110, height: 710), for: .workspace)
    let coordinator = WindowCoordinator(windowSizeStore: sizeStore)
    let controller = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    defer {
      controller.close()
    }

    let contentSize = try XCTUnwrap(controller.window).contentLayoutRect.size
    XCTAssertEqual(contentSize.width, 1110, accuracy: 1)
    XCTAssertEqual(contentSize.height, 710, accuracy: 1)

    let window = try XCTUnwrap(controller.window)
    window.setContentSize(NSSize(width: 1180, height: 740))
    controller.windowDidEndLiveResize(
      Notification(name: NSWindow.didEndLiveResizeNotification, object: window)
    )
    XCTAssertEqual(
      sizeStore.restoredSize(
        for: .workspace,
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600)
      ),
      NSSize(width: 1180, height: 740)
    )
  }

  func testClosingOlderWorkspaceDoesNotOverwriteMostRecentResize() throws {
    let suiteName = "git-desktop-window-close-size-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let sizeStore = GitDesktopWindowSizeStore(defaults: defaults)
    let coordinator = WindowCoordinator(windowSizeStore: sizeStore)
    let olderController = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    let recentController = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    defer {
      olderController.close()
      recentController.close()
    }

    let olderWindow = try XCTUnwrap(olderController.window)
    olderWindow.setContentSize(NSSize(width: 1000, height: 650))
    let recentWindow = try XCTUnwrap(recentController.window)
    recentWindow.setContentSize(NSSize(width: 1200, height: 760))
    recentController.windowDidEndLiveResize(
      Notification(
        name: NSWindow.didEndLiveResizeNotification,
        object: recentWindow
      )
    )

    olderController.windowWillClose(
      Notification(name: NSWindow.willCloseNotification, object: olderWindow)
    )

    XCTAssertEqual(
      sizeStore.restoredSize(
        for: .workspace,
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600)
      ),
      NSSize(width: 1200, height: 760)
    )
  }

  func testWorkspaceWindowsUseOneNativeTabbingIdentifier() throws {
    let controller = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: WindowCoordinator()
    )
    defer {
      controller.close()
    }

    let window = try XCTUnwrap(controller.window)
    XCTAssertEqual(window.tabbingMode, .disallowed)
    XCTAssertEqual(
      window.tabbingIdentifier,
      "com.yeknom.git_desktop.workspace"
    )
  }

  func testWorkspaceTabStripUsesEqualRectangularSegments() {
    var requestedIndex: Int?
    var closedIndex: Int?
    let strip = GitDesktopWorkspaceTabStripView(tabs: [
      GitDesktopWorkspaceTabDefinition(
        title: "Alpha (Git)",
        isSelected: false,
        closeAction: { closedIndex = 0 },
        action: { requestedIndex = 0 }
      ),
      GitDesktopWorkspaceTabDefinition(
        title: "Beta (Git)",
        isSelected: true,
        closeAction: { closedIndex = 1 },
        action: { requestedIndex = 1 }
      ),
      GitDesktopWorkspaceTabDefinition(
        title: "Gamma (Git)",
        isSelected: false,
        closeAction: { closedIndex = 2 },
        action: { requestedIndex = 2 }
      ),
    ])
    strip.frame = NSRect(
      x: 0,
      y: 0,
      width: 900,
      height: gitDesktopWorkspaceTabStripHeight
    )
    strip.layoutSubtreeIfNeeded()

    XCTAssertEqual(strip.frame.height, 29)
    XCTAssertEqual(strip.tabButtons.map(\.title), [
      "Alpha (Git)",
      "Beta (Git)",
      "Gamma (Git)",
    ])
    XCTAssertEqual(strip.tabButtons.map(\.isSelectedTab), [false, true, false])
    strip.tabButtons[0].updateSelection(true)
    strip.tabButtons[1].updateSelection(false)
    XCTAssertEqual(strip.tabButtons.map(\.isSelectedTab), [true, false, false])
    XCTAssertEqual(strip.tabButtons[0].frame.width, 300, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[1].frame.width, 300, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[2].frame.width, 300, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[0].frame.minY, 0, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[1].frame.minY, 0, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[2].frame.minY, 0, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[0].frame.height, 29, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[1].frame.height, 29, accuracy: 0.5)
    XCTAssertEqual(strip.tabButtons[2].frame.height, 29, accuracy: 0.5)
    XCTAssertFalse(strip.tabButtons[0].drawsLeadingDivider)
    XCTAssertTrue(strip.tabButtons[1].drawsLeadingDivider)
    strip.tabButtons[2].performClick(nil)
    XCTAssertEqual(requestedIndex, 2)
    strip.tabButtons[0].closeButton.performClick(nil)
    XCTAssertEqual(closedIndex, 0)
    XCTAssertEqual(requestedIndex, 2)
    XCTAssertEqual(
      strip.tabButtons[0].closeButton.toolTip,
      "关闭 Alpha (Git)"
    )
  }

  func testTabDragDetachesOrReordersAtReleaseAndEscapeCancels() throws {
    var moves = [Int]()
    var drops = [NSPoint]()
    var clicks = 0
    let strip = GitDesktopWorkspaceTabStripView(tabs: ["First", "Second"].map { title in
      GitDesktopWorkspaceTabDefinition(
        title: title, isSelected: title == "Second", closeAction: {},
        moveAction: { moves.append($0) }, detachAction: { drops.append($0) },
        action: { clicks += 1 }
      )
    })
    let host = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 400, height: 29),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    host.isReleasedWhenClosed = false
    host.contentView = strip
    host.makeKeyAndOrderFront(nil)
    defer { host.close() }
    XCTAssertTrue(host.isVisible)
    strip.layoutSubtreeIfNeeded()
    let start = NSPoint(x: 80, y: 14)
    let outside = NSPoint(x: 120, y: -60)
    let inside = NSPoint(x: 390, y: 14)
    func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
      try XCTUnwrap(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0,
        windowNumber: host.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1
      ))
    }
    func drag(_ end: NSEvent) throws {
      NSApp.postEvent(end, atStart: true)
      NSApp.postEvent(try mouse(.leftMouseDragged, outside), atStart: true)
      strip.tabButtons[0].mouseDown(with: try mouse(.leftMouseDown, start))
    }
    try drag(mouse(.leftMouseUp, outside))
    XCTAssertEqual(drops, [host.convertPoint(toScreen: outside)])
    try drag(mouse(.leftMouseUp, inside))
    XCTAssertEqual(moves, [1])
    try drag(mouse(.leftMouseUp, NSPoint(x: 80, y: -2)))
    try drag(XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown, location: outside, modifierFlags: [], timestamp: 0,
      windowNumber: host.windowNumber, context: nil, characters: "\u{1b}",
      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
    )))
    XCTAssertEqual(drops.count, 1)
    XCTAssertEqual(moves, [1])
    XCTAssertEqual(clicks, 0)
  }

  func testWorkspaceTabDropIndexAndMovePreserveExpectedOrder() {
    XCTAssertEqual(
      gitDesktopWorkspaceTabDropIndex(
        locationX: 295,
        stripWidth: 300,
        tabCount: 3,
        sourceIndex: 0
      ),
      2
    )
    XCTAssertEqual(
      gitDesktopWorkspaceTabDropIndex(
        locationX: 5,
        stripWidth: 300,
        tabCount: 3,
        sourceIndex: 2
      ),
      0
    )
    XCTAssertEqual(
      gitDesktopMovingItem(
        in: ["Alpha", "Beta", "Gamma"],
        from: 0,
        to: 2
      ),
      ["Beta", "Gamma", "Alpha"]
    )
    XCTAssertEqual(
      gitDesktopMovingItem(
        in: ["Alpha", "Beta", "Gamma"],
        from: 2,
        to: 0
      ),
      ["Gamma", "Alpha", "Beta"]
    )
  }

  func testAdjacentTabIndexWrapsInBothDirections() {
    XCTAssertEqual(
      gitDesktopAdjacentTabIndex(currentIndex: 0, tabCount: 3, offset: -1),
      2
    )
    XCTAssertEqual(
      gitDesktopAdjacentTabIndex(currentIndex: 2, tabCount: 3, offset: 1),
      0
    )
    XCTAssertEqual(
      gitDesktopAdjacentTabIndex(currentIndex: 1, tabCount: 3, offset: 4),
      2
    )
    XCTAssertNil(
      gitDesktopAdjacentTabIndex(currentIndex: 0, tabCount: 1, offset: 1)
    )
  }

  @MainActor
  func testTitleBarDropMergesOnlyTheTargetAndPreservesItsFrame() async throws {
    let suite = "git-desktop-drag-merge-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GitDesktopWorkspaceRestoreStore(defaults: defaults)
    let coordinator = WindowCoordinator(
      workspaceRestoreStore: store,
      repositoryLibraryPendingStore: GitDesktopRepositoryLibraryPendingStore(defaults: defaults),
      windowSizeStore: GitDesktopWindowSizeStore(defaults: defaults)
    )
    let controllers = try (0..<4).map { _ in
      try WorkspaceFlutterWindowController(repositoryPath: nil, initialAction: nil, coordinator: coordinator)
    }
    defer { controllers.forEach { $0.close() } }
    let windows = try controllers.enumerated().map { index, controller in
      coordinator.registerRepository("/tmp/drop-\(index)", for: controller)
      let window = try XCTUnwrap(controller.window as? MainFlutterWindow)
      window.orderFront(nil)
      return window
    }
    func titlePoint(_ window: NSWindow) -> NSPoint {
      NSPoint(x: window.frame.midX, y: window.frame.maxY - 8)
    }
    let source = windows[0], target = windows[1]
    let frame = target.frame
    source.setFrameOrigin(NSPoint(x: frame.minX + 12, y: frame.minY - 60))
    XCTAssertFalse(coordinator.mergeDroppedWorkspace(source, onto: source, at: titlePoint(source)))
    XCTAssertFalse(coordinator.mergeDroppedWorkspace(source, onto: target, at: NSPoint(x: frame.midX, y: frame.midY)))
    target.orderFront(nil)
    source.orderFront(nil)
    func sendTitleDragEvent(_ type: NSEvent.EventType, at point: NSPoint) throws {
      let event = try XCTUnwrap(NSEvent.mouseEvent(
        with: type, location: source.convertPoint(fromScreen: point), modifierFlags: [],
        timestamp: 0, windowNumber: source.windowNumber, context: nil, eventNumber: 0,
        clickCount: 1, pressure: 1
      ))
      controllers[0].handleMergeDragEvent(event, in: source)
    }
    try sendTitleDragEvent(.leftMouseDown, at: titlePoint(source))
    source.setFrame(frame.offsetBy(dx: 7, dy: 0), display: true)
    target.order(.below, relativeTo: source.windowNumber)
    for _ in 0..<60 where NSWindow.windowNumber(
      at: titlePoint(target), belowWindowWithWindowNumber: source.windowNumber
    ) != target.windowNumber {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    XCTAssertEqual(NSWindow.windowNumber(at: titlePoint(target), belowWindowWithWindowNumber: source.windowNumber),
                   target.windowNumber)
    try sendTitleDragEvent(.leftMouseDragged, at: titlePoint(target))
    XCTAssertEqual(controllers[0].mergePreview?.insertionIndex, 1)
    XCTAssertTrue(store.snapshot.mergedWorkspacePaths.isEmpty)
    try sendTitleDragEvent(.leftMouseDragged, at: NSPoint(x: frame.midX, y: frame.midY))
    XCTAssertNil(controllers[0].mergePreview?.insertionIndex)
    try sendTitleDragEvent(.leftMouseDragged, at: titlePoint(target))
    try sendTitleDragEvent(.leftMouseUp, at: titlePoint(target))
    XCTAssertNil(controllers[0].mergePreview)
    XCTAssertEqual(source.frame, frame)
    XCTAssertTrue(source.isVisible)
    XCTAssertFalse(target.isVisible)
    XCTAssertNil(windows[2].workspaceTabStripView)
    XCTAssertEqual(store.snapshot.mergedWorkspacePaths, ["/tmp/drop-1", "/tmp/drop-0"])
    XCTAssertFalse(coordinator.mergeDroppedWorkspace(windows[2], onto: windows[3], at: titlePoint(windows[3])))
    let stripPoint = NSPoint(x: frame.midX, y: source.contentRect(forFrameRect: frame).maxY - 12)
    controllers[2].showMergeDragHint(target: source, at: stripPoint)
    XCTAssertEqual(controllers[2].mergePreview?.insertionIndex, 1)
    XCTAssertTrue(coordinator.mergeDroppedWorkspace(windows[2], onto: source, at: stripPoint))
    XCTAssertEqual(store.snapshot.mergedWorkspacePaths, ["/tmp/drop-1", "/tmp/drop-2", "/tmp/drop-0"])
    let leftPoint = NSPoint(x: windows[3].frame.minX + 5, y: windows[3].frame.maxY - 8)
    controllers[2].showMergeDragHint(target: windows[3], at: leftPoint)
    XCTAssertEqual(controllers[2].mergePreview?.incomingTitles.count, 3)
    XCTAssertEqual(controllers[2].mergePreview?.insertionIndex, 0)
    controllers[3].close()
    XCTAssertFalse(controllers[2].mergePreview?.isVisible ?? false)
    XCTAssertFalse(coordinator.mergeDroppedWorkspace(windows[2], onto: windows[3], at: titlePoint(windows[3])))
  }

  @MainActor
  func testMergePreviewMakesRoomAndCanRetargetDuringRetraction() async throws {
    let target = MainFlutterWindow(contentRect: NSRect(x: 50, y: 50, width: 600, height: 300),
                                   styleMask: [.titled], backing: .buffered, defer: false)
    target.isReleasedWhenClosed = false
    defer { target.close() }
    let preview = GitDesktopWindowMergePreview(
      target: target, existing: ["A", "B"], incoming: ["C"], active: 0
    )
    defer { preview.orderOut(nil) }
    preview.showInsertion(at: 1)
    preview.retract()
    preview.showInsertion(at: 0)
    let tabs = try XCTUnwrap(preview.contentView?.subviews)
    for _ in 0..<100 where tabs.map({ $0.frame.minX }) != [200, 400, 0] {
      try await Task.sleep(nanoseconds: 30_000_000)
    }
    XCTAssertTrue(preview.isVisible)
    XCTAssertTrue(preview.ignoresMouseEvents)
    XCTAssertEqual(tabs.map { $0.frame.minX }, [200, 400, 0])
    XCTAssertEqual(tabs.map { $0.frame.width }, [200, 200, 200])
    preview.retract()
    for _ in 0..<100 where preview.isVisible {
      try await Task.sleep(nanoseconds: 30_000_000)
    }
    XCTAssertFalse(preview.isVisible)
    XCTAssertEqual(tabs.map { $0.frame.width }, [300, 300, 0])
  }

  func testRapidWorkspaceTabSwitchingKeepsOneCurrentEngine() throws {
    let coordinator = WindowCoordinator()
    let controllers = try (0..<3).map { index in
      try WorkspaceFlutterWindowController(
        repositoryPath: nil,
        initialAction: nil,
        coordinator: coordinator
      )
    }
    defer { controllers.forEach { $0.close() } }
    for (index, controller) in controllers.enumerated() {
      coordinator.registerRepository("/tmp/rapid-tab-\(index)", for: controller)
    }
    let windows = try controllers.map {
      try XCTUnwrap($0.window as? MainFlutterWindow)
    }
    coordinator.mergeAllWorkspaceWindows()

    let orderedTitles = try XCTUnwrap(
      windows[0].workspaceTabStripView?.tabButtons.map(\.title)
    )
    let orderedWindows = try orderedTitles.map { title in
      try XCTUnwrap(windows.first { $0.title == title })
    }
    var currentIndex = try XCTUnwrap(
      windows[0].workspaceTabStripView?.tabButtons.firstIndex(
        where: \.isSelectedTab
      )
    )

    for _ in 0..<12 {
      let current = orderedWindows[currentIndex]
      XCTAssertTrue(
        coordinator.selectAdjacentMergedWorkspace(from: current, offset: 1)
      )
      currentIndex = (currentIndex + 1) % orderedWindows.count
      let next = orderedWindows[currentIndex]
      XCTAssertTrue(next.isVisible)
      XCTAssertEqual(
        next.workspaceTabStripView?.tabButtons.filter(\.isSelectedTab).count,
        1
      )
      XCTAssertEqual(
        next.workspaceTabStripView?.tabButtons.first(
          where: \.isSelectedTab
        )?.title,
        next.title
      )
    }
  }

  func testDetachedWindowFrameStaysInsideVisibleScreen() {
    XCTAssertEqual(
      gitDesktopDetachedWindowFrame(
        currentFrame: NSRect(x: 100, y: 100, width: 600, height: 400),
        visibleFrame: NSRect(x: -1280, y: 25, width: 1280, height: 775),
        dropPoint: NSPoint(x: -720, y: 640)
      ),
      NSRect(x: -1020, y: 252, width: 600, height: 400)
    )
    XCTAssertEqual(
      gitDesktopDetachedWindowFrame(
        currentFrame: NSRect(x: -1180, y: 80, width: 900, height: 650),
        visibleFrame: NSRect(x: -1280, y: 25, width: 1280, height: 775)
      ),
      NSRect(x: -1156, y: 56, width: 900, height: 650)
    )
    XCTAssertEqual(
      gitDesktopDetachedWindowFrame(
        currentFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        visibleFrame: NSRect(x: 0, y: 25, width: 1280, height: 775)
      ),
      NSRect(x: 0, y: 25, width: 1280, height: 775)
    )
  }

  func testMovingWindowBetweenDisplaysPreservesRelativeCenterAndBounds() {
    let moved = gitDesktopWindowFrame(
      moving: NSRect(x: 480, y: 200, width: 960, height: 700),
      from: NSRect(x: 0, y: 25, width: 1920, height: 1055),
      to: NSRect(x: 1920, y: 0, width: 1280, height: 800)
    )

    XCTAssertEqual(moved.width, 960, accuracy: 0.01)
    XCTAssertEqual(moved.height, 700, accuracy: 0.01)
    XCTAssertEqual(moved.midX, 2560, accuracy: 0.01)
    XCTAssertEqual(moved.midY, 398.1, accuracy: 0.1)
    XCTAssertGreaterThanOrEqual(moved.minX, 1920)
    XCTAssertLessThanOrEqual(moved.maxX, 3200)
    XCTAssertGreaterThanOrEqual(moved.minY, 0)
    XCTAssertLessThanOrEqual(moved.maxY, 800)

    XCTAssertEqual(
      gitDesktopWindowFrame(
        moving: NSRect(x: 0, y: 25, width: 1600, height: 1000),
        from: NSRect(x: 0, y: 25, width: 1920, height: 1055),
        to: NSRect(x: -1024, y: 0, width: 1024, height: 700)
      ).size,
      NSSize(width: 1024, height: 700)
    )
  }

  func testMergedWorkspaceTabToggleAndDetachmentKeepEnginesAlive() throws {
    let suiteName = "git-desktop-tab-detach-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let coordinator = WindowCoordinator(
      workspaceRestoreStore: GitDesktopWorkspaceRestoreStore(defaults: defaults),
      repositoryLibraryPendingStore:
        GitDesktopRepositoryLibraryPendingStore(defaults: defaults),
      windowSizeStore: GitDesktopWindowSizeStore(defaults: defaults)
    )
    let controllers = try (0..<3).map { index in
      try WorkspaceFlutterWindowController(
        repositoryPath: nil,
        initialAction: nil,
        coordinator: coordinator
      )
    }
    defer { controllers.forEach { $0.close() } }
    for (index, controller) in controllers.enumerated() {
      coordinator.registerRepository("/tmp/tab-\(index)", for: controller)
    }
    let windows = try controllers.map {
      try XCTUnwrap($0.window as? MainFlutterWindow)
    }

    coordinator.mergeAllWorkspaceWindows()
    XCTAssertTrue(windows.allSatisfy { $0.workspaceTabStripView != nil })

    XCTAssertTrue(coordinator.toggleMergedWorkspaceTabStrip(from: windows[1]))
    XCTAssertTrue(windows.allSatisfy { $0.workspaceTabStripView == nil })
    XCTAssertTrue(coordinator.selectAdjacentMergedWorkspace(from: windows[1], offset: 1))
    XCTAssertTrue(coordinator.toggleMergedWorkspaceTabStrip(from: windows[1]))
    XCTAssertTrue(windows.allSatisfy { $0.workspaceTabStripView != nil })

    let selected = try XCTUnwrap(windows.first(where: { $0.isVisible }))
    XCTAssertFalse(selected === windows[1])
    let groupFrame = selected.frame
    let dropPoint = NSPoint(x: groupFrame.midX, y: groupFrame.midY)
    XCTAssertTrue(coordinator.detachMergedWorkspace(windows[1], at: dropPoint))
    XCTAssertEqual(selected.frame, groupFrame)
    XCTAssertTrue(selected.isVisible)
    XCTAssertEqual(
      selected.workspaceTabStripView?.tabButtons.first(where: \.isSelectedTab)?.title,
      selected.title
    )
    XCTAssertNil(windows[1].workspaceTabStripView)
    XCTAssertNotNil(controllers[1].window)
    XCTAssertEqual(
      windows.filter { $0.workspaceTabStripView != nil }.count,
      2
    )
    let detachedSnapshot = GitDesktopWorkspaceRestoreStore(
      defaults: defaults
    ).snapshot
    XCTAssertEqual(
      Set(detachedSnapshot.paths),
      Set(["/tmp/tab-0", "/tmp/tab-1", "/tmp/tab-2"])
    )
    XCTAssertEqual(
      Set(detachedSnapshot.mergedWorkspacePaths),
      Set(["/tmp/tab-0", "/tmp/tab-2"])
    )
    XCTAssertEqual(
      Array(detachedSnapshot.paths.prefix(2)),
      detachedSnapshot.mergedWorkspacePaths
    )

    let remaining = windows.first { $0 !== windows[1] }!
    XCTAssertTrue(coordinator.detachMergedWorkspace(remaining))
    XCTAssertTrue(windows.allSatisfy { $0.workspaceTabStripView == nil })
    XCTAssertTrue(controllers.allSatisfy { $0.window != nil })
  }

  func testTabDragFrameKeepsGrabPointAndStaysBelowMenuBar() {
    let visible = NSRect(x: 0, y: 25, width: 1280, height: 775)
    let size = NSSize(width: 600, height: 400)
    XCTAssertEqual(
      gitDesktopTabDragWindowFrame(
        size: size, pointer: NSPoint(x: 700, y: 500), grabX: 450, visibleFrame: visible
      ),
      NSRect(x: 250, y: 112, width: 600, height: 400)
    )
    // Only the top edge is limited; a native drag may leave the other edges.
    XCTAssertEqual(
      gitDesktopTabDragWindowFrame(
        size: size, pointer: NSPoint(x: 20, y: 799), grabX: 450, visibleFrame: visible
      ),
      NSRect(x: -430, y: 400, width: 600, height: 400)
    )
  }

  func testTabStripHandsDragToLiveWindowOnceItLeavesTheStrip() throws {
    var tearOffs = [(NSPoint, CGFloat)]()
    var drops = 0
    let strip = GitDesktopWorkspaceTabStripView(tabs: ["First", "Second"].map { title in
      GitDesktopWorkspaceTabDefinition(
        title: title, isSelected: title == "First", closeAction: {}, moveAction: { _ in },
        detachAction: { _ in drops += 1 },
        tearOffAction: { tearOffs.append(($0, $1)); return true }, action: {}
      )
    })
    let host = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 400, height: 29),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    host.isReleasedWhenClosed = false
    host.contentView = strip
    host.makeKeyAndOrderFront(nil)
    defer { host.close() }
    strip.layoutSubtreeIfNeeded()
    func mouse(_ type: NSEvent.EventType, _ point: NSPoint) throws -> NSEvent {
      try XCTUnwrap(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0,
        windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      ))
    }
    // The title bar above the strip must not tear the tab off.
    let titleBar = NSPoint(x: 300, y: 45)
    NSApp.postEvent(try mouse(.leftMouseUp, titleBar), atStart: true)
    NSApp.postEvent(try mouse(.leftMouseDragged, titleBar), atStart: true)
    strip.tabButtons[1].mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: 280, y: 14)))
    XCTAssertTrue(tearOffs.isEmpty)
    XCTAssertEqual(drops, 0)

    let outside = NSPoint(x: 300, y: -60)
    NSApp.postEvent(try mouse(.leftMouseDragged, outside), atStart: true)
    strip.tabButtons[1].mouseDown(with: try mouse(.leftMouseDown, NSPoint(x: 280, y: 14)))
    XCTAssertEqual(tearOffs.count, 1)
    XCTAssertEqual(tearOffs.first?.0, host.convertPoint(toScreen: outside))
    XCTAssertEqual(tearOffs.first?.1 ?? 0, 280, accuracy: 0.5)
    XCTAssertEqual(drops, 0)
  }

  func testTornOffWorkspaceFollowsPointerAndEscapeRestoresTheGroup() throws {
    let suite = "git-desktop-tear-off-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GitDesktopWorkspaceRestoreStore(defaults: defaults)
    let coordinator = WindowCoordinator(
      workspaceRestoreStore: store,
      repositoryLibraryPendingStore: GitDesktopRepositoryLibraryPendingStore(defaults: defaults),
      windowSizeStore: GitDesktopWindowSizeStore(defaults: defaults)
    )
    let controllers = try (0..<3).map { _ in
      try WorkspaceFlutterWindowController(repositoryPath: nil, initialAction: nil, coordinator: coordinator)
    }
    defer { controllers.forEach { $0.close() } }
    for (index, controller) in controllers.enumerated() {
      coordinator.registerRepository("/tmp/tear-\(index)", for: controller)
    }
    let windows = try controllers.map { try XCTUnwrap($0.window as? MainFlutterWindow) }
    coordinator.mergeAllWorkspaceWindows()
    let paths = store.snapshot.mergedWorkspacePaths
    XCTAssertEqual(paths.count, 3)
    let selected = try XCTUnwrap(windows.first { $0.isVisible })
    let background = try XCTUnwrap(windows.first { !$0.isVisible })
    let visible = try XCTUnwrap(selected.screen ?? NSScreen.main).visibleFrame
    let groupFrame = selected.frame
    let start = NSPoint(x: visible.midX, y: visible.midY + 40)
    let end = NSPoint(x: visible.midX - 70, y: visible.midY - 30)

    // Window number 0 makes the event location a screen point.
    func post(_ type: NSEvent.EventType, _ point: NSPoint) throws {
      NSApp.postEvent(try XCTUnwrap(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      )), atStart: false)
    }
    func postEscape() throws {
      NSApp.postEvent(try XCTUnwrap(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
        isARepeat: false, keyCode: 53
      )), atStart: false)
    }

    for window in [background, selected] {
      var origins = [NSPoint]()
      let observer = NotificationCenter.default.addObserver(
        forName: NSWindow.didMoveNotification, object: window, queue: nil
      ) { _ in
        origins.append(window.frame.origin)
        XCTAssertEqual(store.snapshot.mergedWorkspacePaths, paths, "Persist only on release")
      }
      try post(.leftMouseDragged, end)
      try postEscape()
      XCTAssertTrue(coordinator.tearOffMergedWorkspace(window, at: start, grabX: 200))
      NotificationCenter.default.removeObserver(observer)
      XCTAssertTrue(origins.contains(NSPoint(x: end.x - 200, y: end.y + 12 - groupFrame.height)))
      XCTAssertEqual(store.snapshot.mergedWorkspacePaths, paths)
      XCTAssertEqual(windows.filter(\.isVisible), [selected])
      XCTAssertEqual(selected.frame, groupFrame)
      XCTAssertTrue(windows.allSatisfy { $0.workspaceTabStripView != nil })
    }

    try post(.leftMouseDragged, start)
    try post(.leftMouseUp, end)
    XCTAssertTrue(coordinator.tearOffMergedWorkspace(background, at: start, grabX: 200))
    XCTAssertEqual(background.frame.origin, NSPoint(x: end.x - 200, y: end.y + 12 - groupFrame.height))
    XCTAssertEqual(background.frame.size, groupFrame.size)
    XCTAssertNil(background.workspaceTabStripView)
    XCTAssertTrue(selected.isVisible)
    XCTAssertEqual(selected.frame, groupFrame)
    XCTAssertEqual(store.snapshot.mergedWorkspacePaths.count, 2)
    XCTAssertFalse(coordinator.tearOffMergedWorkspace(background, at: start, grabX: 200))
  }

  func testWorkspaceTabOverviewSelectsOneLiveGroupMember() throws {
    let coordinator = WindowCoordinator()
    let controllers = try (0..<3).map { index in
      try WorkspaceFlutterWindowController(
        repositoryPath: nil,
        initialAction: nil,
        coordinator: coordinator
      )
    }
    defer { controllers.forEach { $0.close() } }
    for (index, controller) in controllers.enumerated() {
      coordinator.registerRepository("/tmp/overview-\(index)", for: controller)
    }
    let windows = try controllers.map {
      try XCTUnwrap($0.window as? MainFlutterWindow)
    }

    coordinator.mergeAllWorkspaceWindows()
    let selectedTitle = try XCTUnwrap(
      windows[0].workspaceTabStripView?.tabButtons.first(
        where: \.isSelectedTab
      )?.title
    )
    let selectedWindow = try XCTUnwrap(
      windows.first { $0.title == selectedTitle }
    )
    XCTAssertTrue(coordinator.showMergedWorkspaceOverview(from: selectedWindow))
    let panel = try XCTUnwrap(selectedWindow.childWindows?.first)
    XCTAssertEqual(panel.title, "所有标签页")
    let overview = try XCTUnwrap(
      panel.contentView as? GitDesktopWorkspaceTabOverviewView
    )
    overview.layoutSubtreeIfNeeded()
    XCTAssertEqual(Set(overview.tabButtons.map(\.title)), Set(windows.map(\.title)))
    XCTAssertEqual(overview.tabButtons.filter(\.isSelectedTab).count, 1)
    XCTAssertTrue(overview.tabButtons.allSatisfy { $0.frame.width > 400 })
    XCTAssertTrue(overview.tabButtons.allSatisfy { $0.frame.height == 42 })

    let targetButton = try XCTUnwrap(
      overview.tabButtons.first { $0.title == windows[2].title }
    )
    targetButton.performClick(nil)

    XCTAssertTrue(windows[2].isVisible)
    XCTAssertTrue(selectedWindow.childWindows?.isEmpty ?? true)
    XCTAssertEqual(
      windows[2].workspaceTabStripView?.tabButtons.map(\.isSelectedTab),
      windows[2].workspaceTabStripView?.tabButtons.map { button in
        button.title == windows[2].title
      }
    )
  }

  func testWorkspaceTabOverviewClosesBeforeItsGroupChanges() throws {
    let coordinator = WindowCoordinator()
    let controllers = try (0..<2).map { index in
      try WorkspaceFlutterWindowController(
        repositoryPath: nil,
        initialAction: nil,
        coordinator: coordinator
      )
    }
    defer { controllers.forEach { $0.close() } }
    for (index, controller) in controllers.enumerated() {
      coordinator.registerRepository("/tmp/overview-close-\(index)", for: controller)
    }
    let windows = try controllers.map {
      try XCTUnwrap($0.window as? MainFlutterWindow)
    }

    coordinator.mergeAllWorkspaceWindows()
    let selectedTitle = try XCTUnwrap(
      windows[0].workspaceTabStripView?.tabButtons.first(
        where: \.isSelectedTab
      )?.title
    )
    let selectedWindow = try XCTUnwrap(
      windows.first { $0.title == selectedTitle }
    )
    XCTAssertTrue(coordinator.showMergedWorkspaceOverview(from: selectedWindow))
    XCTAssertFalse(selectedWindow.childWindows?.isEmpty ?? true)

    XCTAssertTrue(coordinator.detachMergedWorkspace(windows[1]))

    XCTAssertTrue(windows[0].childWindows?.isEmpty ?? true)
    XCTAssertTrue(windows[1].childWindows?.isEmpty ?? true)
    XCTAssertFalse(coordinator.showMergedWorkspaceOverview(from: windows[0]))
  }

  func testWorkspaceWindowInstallsCustomStripWithoutReplacingNativeTitle() throws {
    let controller = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: WindowCoordinator()
    )
    let secondController = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: WindowCoordinator()
    )
    let window = try XCTUnwrap(controller.window as? MainFlutterWindow)
    let secondWindow = try XCTUnwrap(
      secondController.window as? MainFlutterWindow
    )
    defer {
      window.removeWorkspaceTabStrip()
      controller.close()
      secondController.close()
    }
    window.title = "Alpha (Git)"
    secondWindow.title = "Beta (Git)"
    window.animationBehavior = .documentWindow

    window.configureWorkspaceTabStrip(
      windows: [window, secondWindow],
      selectedWindow: window
    )

    XCTAssertEqual(window.tab.title, "Alpha (Git)")
    XCTAssertEqual(window.tab.toolTip, "Alpha (Git)")
    XCTAssertNil(window.tab.attributedTitle)
    XCTAssertNil(window.tab.accessoryView)
    XCTAssertNotNil(window.workspaceTabStripView)
    XCTAssertTrue(window.titlebarAccessoryViewControllers.isEmpty)
    XCTAssertEqual(window.animationBehavior, .none)
    XCTAssertEqual(
      window.workspaceTabStripView?.tabButtons.map(\.isSelectedTab),
      [true, false]
    )

    let initialStrip = try XCTUnwrap(window.workspaceTabStripView)
    secondWindow.title = "Beta Renamed (Git)"
    window.configureWorkspaceTabStrip(
      windows: [window, secondWindow],
      selectedWindow: secondWindow
    )
    XCTAssertTrue(window.workspaceTabStripView === initialStrip)
    XCTAssertEqual(
      window.workspaceTabStripView?.tabButtons.map(\.isSelectedTab),
      [false, true]
    )
    XCTAssertEqual(
      window.workspaceTabStripView?.tabButtons.map(\.title),
      ["Alpha (Git)", "Beta Renamed (Git)"]
    )
    XCTAssertEqual(
      window.workspaceTabStripView?.tabButtons[1].toolTip,
      "Beta Renamed (Git)"
    )
    XCTAssertEqual(
      window.workspaceTabStripView?.tabButtons[1].closeButton.toolTip,
      "关闭 Beta Renamed (Git)"
    )

    window.removeWorkspaceTabStrip()
    XCTAssertEqual(window.animationBehavior, .documentWindow)
  }

  func testCancelledDelayedWindowActivationDoesNotRun() {
    let activation = GitDesktopDelayedWindowActivation()
    let activationExpectation = expectation(
      description: "cancelled activation does not run"
    )
    activationExpectation.isInverted = true
    activation.schedule(after: 0.01) {
      activationExpectation.fulfill()
    }
    activation.cancel()

    wait(for: [activationExpectation], timeout: 0.1)
  }

  func testWorkspaceIndexReplacesAndRemovesOnlyTheOwnedHost() {
    let index = GitDesktopWorkspaceIndex<TestWorkspace>()
    let first = TestWorkspace()
    let replacement = TestWorkspace()

    XCTAssertNil(index.register(first, for: "/tmp/example"))
    XCTAssertTrue(index.host(for: "/tmp/example") === first)
    XCTAssertTrue(
      index.register(replacement, for: "/tmp/example") === first
    )

    index.remove(first)
    XCTAssertTrue(index.host(for: "/tmp/example") === replacement)
    index.remove(replacement)
    XCTAssertNil(index.host(for: "/tmp/example"))
  }

  func testWorkspaceMenuSnapshotsStayIsolatedAndExpireWithTheirEngine() throws {
    let coordinator = WindowCoordinator()
    let first = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    let second = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    defer {
      first.close()
      second.close()
    }
    coordinator.registerRepository("/tmp/menu-first", for: first)
    coordinator.registerRepository("/tmp/menu-second", for: second)
    first.applyWorkspaceMenuState([
      "canReviewSelected": true,
      "canPush": true,
      "canCommitSelected": true,
      "canResetRepository": true,
      "canResetSelected": true,
      "canResetToSelectedCommit": true,
      "repositoryRootPath": "/tmp/menu-first",
      "selectedFilePaths": ["/tmp/menu-first/README.md"],
      "hasFileSelection": true,
    ])
    second.applyWorkspaceMenuState([
      "canReviewSelected": false,
      "canPush": false,
      "canCommitSelected": false,
      "canResetRepository": false,
      "canResetSelected": false,
      "canResetToSelectedCommit": false,
      "repositoryRootPath": "/tmp/menu-second",
      "selectedFilePaths": [],
      "hasFileSelection": false,
    ])
    let firstWindow = try XCTUnwrap(first.window)
    let secondWindow = try XCTUnwrap(second.window)

    XCTAssertTrue(
      coordinator.workspaceController(forKeyWindow: firstWindow) === first
    )
    XCTAssertTrue(
      coordinator.workspaceController(forKeyWindow: secondWindow) === second
    )
    XCTAssertTrue(first.canReviewSelectedFromMenu)
    XCTAssertTrue(first.canPushFromMenu)
    XCTAssertTrue(first.canCommitSelectedFromMenu)
    XCTAssertTrue(first.canResetRepositoryFromMenu)
    XCTAssertTrue(first.canResetSelectedFromMenu)
    XCTAssertTrue(first.canResetToSelectedCommitFromMenu)
    XCTAssertFalse(second.canReviewSelectedFromMenu)
    XCTAssertFalse(second.canPushFromMenu)
    XCTAssertFalse(second.canCommitSelectedFromMenu)
    XCTAssertFalse(second.canResetRepositoryFromMenu)
    XCTAssertFalse(second.canResetSelectedFromMenu)
    XCTAssertFalse(second.canResetToSelectedCommitFromMenu)
    XCTAssertEqual(
      first.fileMenuTargets.repositoryRootPath,
      "/tmp/menu-first"
    )
    XCTAssertEqual(
      second.fileMenuTargets.repositoryRootPath,
      "/tmp/menu-second"
    )

    first.windowWillClose(
      Notification(name: NSWindow.willCloseNotification, object: firstWindow)
    )
    first.applyWorkspaceMenuState([
      "canReviewSelected": true,
      "canPush": true,
      "canCommitSelected": true,
      "canResetRepository": true,
      "canResetSelected": true,
      "canResetToSelectedCommit": true,
    ])

    XCTAssertNil(coordinator.workspaceController(forKeyWindow: firstWindow))
    XCTAssertFalse(first.canReviewSelectedFromMenu)
    XCTAssertFalse(first.canPushFromMenu)
    XCTAssertFalse(first.canCommitSelectedFromMenu)
    XCTAssertFalse(first.canResetRepositoryFromMenu)
    XCTAssertFalse(first.canResetSelectedFromMenu)
    XCTAssertFalse(first.canResetToSelectedCommitFromMenu)
    XCTAssertNil(first.fileMenuTargets.repositoryRootPath)
    XCTAssertTrue(
      coordinator.workspaceController(forKeyWindow: secondWindow) === second
    )
  }

  func testWorkspaceMenuSnapshotsRejectOlderGenerations() throws {
    let coordinator = WindowCoordinator()
    let workspace = try WorkspaceFlutterWindowController(
      repositoryPath: nil,
      initialAction: nil,
      coordinator: coordinator
    )
    defer { workspace.close() }

    workspace.applyWorkspaceMenuState([
      "generation": 2,
      "canPush": true,
      "repositoryRootPath": "/tmp/newer",
    ])
    workspace.applyWorkspaceMenuState([
      "generation": 1,
      "canPush": false,
      "repositoryRootPath": "/tmp/older",
    ])

    XCTAssertEqual(workspace.workspaceMenuGeneration, 2)
    XCTAssertTrue(workspace.canPushFromMenu)
    XCTAssertEqual(workspace.fileMenuTargets.repositoryRootPath, "/tmp/newer")
  }

  func testWorkspaceHistoryReturnsThePreviouslyFocusedRemainingWindow() {
    let history = GitDesktopWorkspaceHistory<TestWorkspace>()
    let first = TestWorkspace()
    let second = TestWorkspace()
    let third = TestWorkspace()

    history.markRecent(first)
    history.markRecent(second)
    history.markRecent(third)
    history.markRecent(second)
    XCTAssertTrue(history.mostRecent === second)

    history.remove(second)
    XCTAssertTrue(history.mostRecent === third)
    history.remove(third)
    XCTAssertTrue(history.mostRecent === first)
  }

  func testWindowFocusHistoryRestoresTheLastFrontmostWindow() {
    let history = GitDesktopWindowFocusHistory<TestWorkspace>()
    let library = TestWorkspace()
    let workspace = TestWorkspace()

    history.markFrontmost(library)
    XCTAssertTrue(history.frontmost === library)
    history.markFrontmost(workspace)
    XCTAssertTrue(history.frontmost === workspace)
  }

  func testWorkspaceRestoreStoreKeepsCanonicalUniquePaths() {
    let suiteName = "git-desktop-workspace-restore-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let store = GitDesktopWorkspaceRestoreStore(defaults: defaults)

    store.save(
      paths: ["/tmp/example", "/tmp/example/", "", "/tmp/other"],
      restoresMergedWorkspaces: true
    )

    XCTAssertEqual(store.paths, ["/tmp/example", "/tmp/other"])
    XCTAssertTrue(store.snapshot.restoresMergedWorkspaces)
    XCTAssertEqual(
      store.snapshot.mergedWorkspacePaths,
      ["/tmp/example", "/tmp/other"]
    )

    store.save(
      paths: ["/tmp/example", "/tmp/other", "/tmp/standalone"],
      mergedWorkspacePaths: ["/tmp/other", "/tmp/example"]
    )
    XCTAssertEqual(
      store.snapshot.mergedWorkspacePaths,
      ["/tmp/other", "/tmp/example"]
    )
    XCTAssertTrue(store.snapshot.restoresMergedWorkspaces)

    store.save(paths: ["/tmp/example"], restoresMergedWorkspaces: true)

    XCTAssertFalse(store.snapshot.restoresMergedWorkspaces)
  }

  func testWorkspaceRestoreStoreMigratesLegacyAllMergedSnapshot() {
    let suiteName = "git-desktop-workspace-restore-legacy-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    defaults.set(
      ["/tmp/first", "/tmp/second"],
      forKey: "gitDesktopOpenWorkspacePaths"
    )
    defaults.set(true, forKey: "gitDesktopRestoresMergedWorkspaces")

    let snapshot = GitDesktopWorkspaceRestoreStore(defaults: defaults).snapshot

    XCTAssertEqual(snapshot.paths, ["/tmp/first", "/tmp/second"])
    XCTAssertEqual(
      snapshot.mergedWorkspacePaths,
      ["/tmp/first", "/tmp/second"]
    )
  }

  func testDetachedWorkspaceIsRemovedFromPendingRestoredGroup() {
    XCTAssertEqual(
      gitDesktopMergedWorkspacePaths(
        ["/tmp/alpha", "/tmp/beta", "/tmp/gamma"],
        afterDetaching: "/tmp/beta"
      ),
      ["/tmp/alpha", "/tmp/gamma"]
    )
    XCTAssertEqual(
      gitDesktopMergedWorkspacePaths(
        ["/tmp/alpha", "/tmp/gamma"],
        afterDetaching: nil
      ),
      ["/tmp/alpha", "/tmp/gamma"]
    )
  }

  func testPendingRepositoryLibraryStoreRetainsPathsUntilAcknowledged() {
    let suiteName = "git-desktop-pending-library-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let store = GitDesktopRepositoryLibraryPendingStore(defaults: defaults)

    store.add("/tmp/example")
    store.add("/tmp/example/")
    store.add("/tmp/other")

    XCTAssertEqual(store.paths, ["/tmp/example", "/tmp/other"])

    store.remove("/tmp/example/")

    XCTAssertEqual(store.paths, ["/tmp/other"])
  }

  func testWindowSizeStoreKeepsLibraryAndWorkspacePreferencesSeparate() {
    let suiteName = "git-desktop-window-size-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let store = GitDesktopWindowSizeStore(defaults: defaults)
    store.save(NSSize(width: 1024, height: 700), for: .repositoryLibrary)
    store.save(NSSize(width: 1400, height: 900), for: .workspace)

    XCTAssertEqual(
      store.restoredSize(
        for: .repositoryLibrary,
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600)
      ),
      NSSize(width: 1024, height: 700)
    )
    XCTAssertEqual(
      store.restoredSize(
        for: .workspace,
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600)
      ),
      NSSize(width: 1400, height: 900)
    )
  }

  func testWindowMovePersistenceCoalescesAndCancelsPendingSnapshots() {
    let save = GitDesktopWindowMoveSave()
    var snapshots: [Int] = []
    for position in 1...40 {
      save.schedule { snapshots.append(position) }
    }
    XCTAssertTrue(snapshots.isEmpty)

    save.flush()
    save.flush()
    XCTAssertEqual(snapshots, [40])

    save.schedule { snapshots.append(41) }
    save.cancel()
    save.flush()
    XCTAssertEqual(snapshots, [40])
  }

  func testWindowGeometryIsIndependentAndCanRecoverOnAnotherDisplay() throws {
    let suite = "git-desktop-placement-test-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GitDesktopWindowSizeStore(defaults: defaults)
    let secondary = NSRect(x: -1920, y: 0, width: 1920, height: 1050)
    let preferred = NSRect(x: -1670, y: 160, width: 1000, height: 720)
    let placement = GitDesktopSavedWindowFrame(
      frame: preferred, visibleFrame: secondary, displayID: 23,
      displayUUID: "display-under-test"
    )
    store.saveFrame(placement, for: .repository("/first"))
    store.saveFrame(GitDesktopSavedWindowFrame(
      frame: NSRect(x: -1500, y: 240, width: 950, height: 680),
      visibleFrame: secondary, displayID: 23
    ), for: .mergedWorkspace)

    let reopened = GitDesktopWindowSizeStore(defaults: defaults)
    let restored = try XCTUnwrap(reopened.savedFrame(for: .repository("/first")))
    XCTAssertEqual(restored.displayID, 23)
    XCTAssertEqual(restored.displayUUID, "display-under-test")
    XCTAssertEqual(restored.restoredFrame(on: secondary), preferred)
    XCTAssertNil(reopened.savedFrame(for: .repository("/second")))
    XCTAssertNotEqual(reopened.savedFrame(for: .mergedWorkspace)?.frame, preferred)
    let primary = NSRect(x: 0, y: 40, width: 960, height: 650)
    XCTAssertEqual(restored.restoredFrame(on: primary), primary)
  }

  func testWorkspaceLayoutUpdatesAreMergedAndIsolatedByRepository() throws {
    let suite = "git-desktop-pane-layout-test-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GitDesktopWindowSizeStore(defaults: defaults)

    store.saveWorkspaceLayout(["historyGraph": 96, "createPatch.x": -15], for: "/first")
    store.saveWorkspaceLayout(["historyGraph": 125, "stagedHeight": 160], for: "/first")
    store.saveWorkspaceLayout(["historyGraph": Double.nan], for: "/first")
    store.saveWorkspaceLayout(["historyGraph": 88], for: "/second")

    let reopened = GitDesktopWindowSizeStore(defaults: defaults)
    XCTAssertEqual(reopened.workspaceLayout(for: "/first"), [
      "historyGraph": 125, "createPatch.x": -15, "stagedHeight": 160
    ])
    XCTAssertEqual(reopened.workspaceLayout(for: "/second"), ["historyGraph": 88])
  }

  func testWindowSizeRestoreRejectsInvalidValuesAndStaysVisible() {
    let suiteName = "git-desktop-window-size-invalid-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer {
      defaults.removePersistentDomain(forName: suiteName)
    }
    let store = GitDesktopWindowSizeStore(defaults: defaults)
    defaults.set(
      ["width": -1.0, "height": 720.0],
      forKey: "gitDesktopWorkspaceWindowContentSize"
    )

    XCTAssertEqual(
      store.restoredSize(
        for: .workspace,
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600),
        maximum: NSSize(width: 1440, height: 900)
      ),
      NSSize(width: 1280, height: 800)
    )
    XCTAssertEqual(
      gitDesktopConstrainedWindowContentSize(
        NSSize(width: 400, height: 300),
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600),
        maximum: NSSize(width: 1200, height: 700)
      ),
      NSSize(width: 900, height: 600)
    )
    XCTAssertEqual(
      gitDesktopConstrainedWindowContentSize(
        NSSize(width: 1800, height: 1200),
        default: NSSize(width: 1280, height: 800),
        minimum: NSSize(width: 900, height: 600),
        maximum: NSSize(width: 1200, height: 700)
      ),
      NSSize(width: 1200, height: 700)
    )
  }

  func testNewWorkspaceJoinsAnExistingMergedWindowOrder() {
    let first = NSObject()
    let second = NSObject()
    let newlyOpened = NSObject()
    let stale = NSObject()
    let firstIdentifier = ObjectIdentifier(first)
    let secondIdentifier = ObjectIdentifier(second)
    let newIdentifier = ObjectIdentifier(newlyOpened)

    XCTAssertEqual(
      gitDesktopMergedWorkspaceOrderByAddingWindow(
        existingOrder: [firstIdentifier, ObjectIdentifier(stale), secondIdentifier],
        liveWindowIdentifiers: [firstIdentifier, secondIdentifier, newIdentifier],
        newWindowIdentifier: newIdentifier
      ),
      [firstIdentifier, secondIdentifier, newIdentifier]
    )
    XCTAssertNil(
      gitDesktopMergedWorkspaceOrderByAddingWindow(
        existingOrder: [firstIdentifier],
        liveWindowIdentifiers: [firstIdentifier, newIdentifier],
        newWindowIdentifier: newIdentifier
      )
    )
  }

  func testFinishingRestoreKeepsTheManuallyMergedTabAndItsOrder() throws {
    let suite = "git-desktop-restore-merge-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = GitDesktopWorkspaceRestoreStore(defaults: defaults)
    let coordinator = WindowCoordinator(
      workspaceRestoreStore: store,
      repositoryLibraryPendingStore: GitDesktopRepositoryLibraryPendingStore(defaults: defaults),
      windowSizeStore: GitDesktopWindowSizeStore(defaults: defaults)
    )
    let paths = ["A", "B", "C"].map { "/tmp/\(suite)/\($0)" }
    coordinator.beginWorkspaceRestoration(paths: paths, mergedPaths: Array(paths.prefix(2)))
    let controllers = try paths.indices.map { i in
      try WorkspaceFlutterWindowController(
        repositoryPath: nil, initialAction: nil, restoresPreviouslyOpenWorkspace: true,
        restoresMergedWorkspace: i < 2, coordinator: coordinator
      )
    }
    defer { controllers.forEach { $0.close() } }
    for i in [0, 2] {
      coordinator.registerRepository(paths[i], for: controllers[i])
      controllers[i].window?.orderFront(nil)
    }
    let a = try XCTUnwrap(controllers[0].window as? MainFlutterWindow)
    let c = try XCTUnwrap(controllers[2].window as? MainFlutterWindow)
    let leftSlot = NSPoint(x: a.frame.minX + 8, y: a.frame.maxY - 5)
    XCTAssertTrue(coordinator.mergeDroppedWorkspace(c, onto: a, at: leftSlot))
    coordinator.registerRepository(paths[1], for: controllers[1])
    XCTAssertEqual(store.snapshot.mergedWorkspacePaths, [paths[2], paths[0], paths[1]])
    XCTAssertTrue(c.isVisible)
    XCTAssertFalse(a.isVisible)
  }

  func testRestorationGateWaitsForEveryWorkspaceBeforeMerging() {
    let gate = GitDesktopWorkspaceRestorationGate()
    gate.begin(paths: ["/tmp/first", "/tmp/second"], shouldMerge: true)

    XCTAssertTrue(gate.isWaiting)
    XCTAssertEqual(gate.resolve("/tmp/unknown"), .unrelated)
    XCTAssertEqual(gate.resolve("/tmp/first"), .waiting)
    XCTAssertTrue(gate.isWaiting)
    XCTAssertEqual(
      gate.resolve("/tmp/second"),
      .finished(
        GitDesktopWorkspaceRestorationCompletion(
          resolvedPaths: ["/tmp/first", "/tmp/second"],
          timedOutPathsToKeepOpen: [],
          mergedPathsToRestore: ["/tmp/first", "/tmp/second"]
        )
      )
    )
    XCTAssertFalse(gate.isWaiting)
  }

  func testRestorationGateTimeoutKeepsOnlyResolvedBatchMembers() throws {
    let gate = GitDesktopWorkspaceRestorationGate()
    gate.begin(
      paths: ["/tmp/first", "/tmp/second", "/tmp/third"],
      shouldMerge: true
    )

    XCTAssertEqual(gate.resolve("/tmp/second"), .waiting)
    let completion = try XCTUnwrap(gate.finishPending())

    XCTAssertEqual(completion.resolvedPaths, ["/tmp/second"])
    XCTAssertEqual(
      completion.timedOutPathsToKeepOpen,
      ["/tmp/first", "/tmp/third"]
    )
    XCTAssertFalse(completion.shouldMerge)
    XCTAssertFalse(gate.isWaiting)
    XCTAssertEqual(gate.resolve("/tmp/first"), .unrelated)
  }

  func testRestorationGateDoesNotIncludePathsOutsideItsBatch() throws {
    let gate = GitDesktopWorkspaceRestorationGate()
    gate.begin(paths: ["/tmp/first", "/tmp/second"], shouldMerge: true)

    XCTAssertEqual(gate.resolve("/tmp/new-workspace"), .unrelated)
    XCTAssertEqual(gate.resolve("/tmp/first"), .waiting)
    let resolution = gate.resolve("/tmp/second")
    guard case let .finished(completion) = resolution else {
      XCTFail("Expected the restore batch to finish")
      return
    }

    XCTAssertEqual(completion.resolvedPaths, ["/tmp/first", "/tmp/second"])
    XCTAssertFalse(completion.resolvedPaths.contains("/tmp/new-workspace"))
  }

  func testRestorationGateKeepsOnlyExplicitMergedWorkspaceMembers() {
    let gate = GitDesktopWorkspaceRestorationGate()
    gate.begin(
      paths: ["/tmp/first", "/tmp/standalone", "/tmp/third"],
      mergedPaths: ["/tmp/third", "/tmp/first"]
    )

    XCTAssertEqual(gate.resolve("/tmp/first"), .waiting)
    XCTAssertEqual(gate.resolve("/tmp/standalone"), .waiting)
    XCTAssertEqual(
      gate.resolve("/tmp/third"),
      .finished(
        GitDesktopWorkspaceRestorationCompletion(
          resolvedPaths: ["/tmp/first", "/tmp/standalone", "/tmp/third"],
          timedOutPathsToKeepOpen: [],
          mergedPathsToRestore: ["/tmp/first", "/tmp/third"]
        )
      )
    )
  }

  func testRepositoryWindowShortcutRecognition() throws {
    let toggle = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command, .shift],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "~",
        charactersIgnoringModifiers: "~",
        isARepeat: false,
        keyCode: 50
      )
    )
    let showLibrary = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "n",
        charactersIgnoringModifiers: "n",
        isARepeat: false,
        keyCode: 45
      )
    )

    XCTAssertTrue(gitDesktopIsRepositoryWindowToggle(toggle))
    XCTAssertTrue(gitDesktopIsRepositoryLibraryShortcut(showLibrary))
  }

  func testRepositoryLibraryShortcutRejectsModifiedCommandN() throws {
    let event = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command, .shift],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "N",
        charactersIgnoringModifiers: "n",
        isARepeat: false,
        keyCode: 45
      )
    )

    XCTAssertFalse(gitDesktopIsRepositoryLibraryShortcut(event))
  }

  func testPendingWindowMenuSupportsLibraryAndWorkspaceWindows() {
    let library = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    library.configure(role: .repositoryLibrary)
    let workspace = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    workspace.configure(role: .workspace)

    XCTAssertTrue(gitDesktopCanPerformWindowMenuAction(library))
    XCTAssertTrue(gitDesktopCanPerformWindowMenuAction(workspace))
    XCTAssertFalse(gitDesktopCanPerformWindowMenuAction(nil))
    XCTAssertFalse(gitDesktopCanPerformWindowMenuAction(NSWindow()))
  }

  func testWindowPlacementRequiresResizableNonFullscreenAppWindow() {
    let resizable = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
      styleMask: [.titled, .resizable],
      backing: .buffered,
      defer: false
    )
    let fixed = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let fullscreen = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
      styleMask: [.titled, .resizable, .fullScreen],
      backing: .buffered,
      defer: false
    )

    XCTAssertTrue(gitDesktopCanPerformWindowPlacement(resizable))
    XCTAssertFalse(gitDesktopCanPerformWindowPlacement(fixed))
    XCTAssertFalse(gitDesktopCanPerformWindowPlacement(fullscreen))
    XCTAssertFalse(gitDesktopCanPerformWindowPlacement(nil))
  }

  func testWindowPlacementUsesVisibleScreenBoundsAndMinimumWidth() {
    let visibleFrame = NSRect(x: 120, y: 48, width: 1920, height: 1040)
    let currentFrame = NSRect(x: 500, y: 300, width: 1100, height: 700)
    let minimumSize = NSSize(width: 900, height: 600)

    XCTAssertEqual(
      gitDesktopWindowFrame(
        currentFrame: currentFrame,
        visibleFrame: visibleFrame,
        minimumSize: minimumSize,
        placement: .fill
      ),
      visibleFrame
    )
    XCTAssertEqual(
      gitDesktopWindowFrame(
        currentFrame: currentFrame,
        visibleFrame: visibleFrame,
        minimumSize: minimumSize,
        placement: .center
      ),
      NSRect(x: 530, y: 218, width: 1100, height: 700)
    )
    XCTAssertEqual(
      gitDesktopWindowFrame(
        currentFrame: currentFrame,
        visibleFrame: visibleFrame,
        minimumSize: minimumSize,
        placement: .leading
      ),
      NSRect(x: 120, y: 48, width: 960, height: 1040)
    )
    XCTAssertEqual(
      gitDesktopWindowFrame(
        currentFrame: currentFrame,
        visibleFrame: visibleFrame,
        minimumSize: minimumSize,
        placement: .trailing
      ),
      NSRect(x: 1080, y: 48, width: 960, height: 1040)
    )
  }

  func testWindowPlacementKeepsNarrowDisplaysUsable() {
    let visibleFrame = NSRect(x: -1280, y: 25, width: 1280, height: 775)
    let frame = gitDesktopWindowFrame(
      currentFrame: NSRect(x: -1200, y: 100, width: 1000, height: 650),
      visibleFrame: visibleFrame,
      minimumSize: NSSize(width: 900, height: 600),
      placement: .trailing
    )

    XCTAssertEqual(frame, NSRect(x: -900, y: 25, width: 900, height: 775))
  }
}
