import AppKit
import Observation
import ResizerCore

// One entry in the popover: a preset, or a size that the user typed.
struct MenuEntry: Identifiable, Equatable {
  let id: String
  let name: String
  let target: PresetTarget
  let preset: Preset?

  // A typed size is for the window.
  var scope: SizeScope { preset?.scope ?? .window }
}

// What the popover shows on the right side of an entry.
struct EntryPreview {
  let text: String
  let isEnabled: Bool
  // Why the entry cannot be used, for the help of a disabled entry, or nil.
  var note: String? = nil
}

// The front window as the source of a new preset: its app and its size in the selected units.
struct PresetWindowSource: Equatable {
  let app: PresetApp?
  let icon: NSImage?
  let width: Int
  let height: Int
  // The size of the content area, when the app can find it.
  var content: (width: Int, height: Int)?

  static func == (lhs: PresetWindowSource, rhs: PresetWindowSource) -> Bool {
    lhs.app == rhs.app && lhs.icon == rhs.icon && lhs.width == rhs.width && lhs.height == rhs.height
      && lhs.content?.width == rhs.content?.width && lhs.content?.height == rhs.content?.height
  }
}

// The result of one resize: the app of the window and its new size as text, for example "1200 × 675 px".
struct ResizeSummary {
  let app: NSRunningApplication
  let appName: String
  let size: String
}

/**
 Connects the parts of the app: settings, window control, guide, toasts and windows.
 The views call the actions in this class.
 */
@Observable
final class AppModel {
  let settings: AppSettings
  let permission = AccessibilityPermission()
  let updater = Updater()
  @ObservationIgnored let permissionCard: PermissionCardController
  @ObservationIgnored let tracker = FrontAppTracker()
  let resizer = ResizeService()
  @ObservationIgnored let toast = ToastController()
  @ObservationIgnored let guide: GuideController
  @ObservationIgnored let sizePreview = SizePreviewController()

  private(set) var frontWindow: WindowSnapshot? {
    didSet { frontContentCache = nil }
  }
  private(set) var frontApp: NSRunningApplication?
  // The content area of the front window, read the first time that the popover needs it.
  @ObservationIgnored private var frontContentCache: ContentArea??

  @ObservationIgnored var openSettings: (SettingsTab) -> Void = { _ in }
  @ObservationIgnored var openOnboarding: () -> Void = {}
  // Opens the full welcome tour.
  @ObservationIgnored var openTour: () -> Void = {}
  @ObservationIgnored var closePopover: () -> Void = {}
  // Called after each resize, with the app and the new size.
  @ObservationIgnored var onResize: (ResizeSummary) -> Void = { _ in }
  // The frame of the menu bar icon on the screen, in AppKit coordinates.
  @ObservationIgnored var statusItemFrame: () -> NSRect? = { nil }
  // A window from which the Presets pane makes a new preset when it shows next.
  var pendingPresetSource: PresetWindowSource?

  init(settings: AppSettings = AppSettings()) {
    self.settings = settings
    permissionCard = PermissionCardController(permission: permission)
    guide = GuideController(settings: settings, tracker: tracker, permission: permission)
    guide.onSnap = { [weak self] in self?.snapToGuide() }
    guide.onSaveContentArea = { [weak self] in self?.saveContentAreaFromGuide() }
    guide.onRequestPermission = { [weak self] in self?.openOnboarding() }
    toast.onUndo = { [weak self] in self?.undo() }
  }

  // Opens the Accessibility list in System Settings with a card, from which the user drags the app into the list.
  func requestPermission() {
    permissionCard.show()
  }

  // Reads the front window again. The popover calls this each time it opens.
  func refreshFrontWindow() {
    permission.refresh()
    frontApp = tracker.targetApp
    guard permission.isGranted, let frontApp else {
      frontWindow = nil
      return
    }
    frontWindow = WindowSnapshot.capture(app: frontApp)
  }

  func unitsPerPoint(for window: WindowSnapshot?) -> Double {
    (window?.screen ?? ScreenInfo.main)?.unitsPerPoint(settings.units) ?? 1
  }

  // The size of the front window in the selected units, for example "3024 × 1890 px".
  func describe(_ size: CGSize, on window: WindowSnapshot?) -> String {
    let upp = unitsPerPoint(for: window)
    return "\(Int((size.width * upp).rounded())) × \(Int((size.height * upp).rounded())) \(settings.units.symbol)"
  }

  // The content area of the front window, or nil when the app cannot find it.
  var frontContent: ContentArea? {
    if let cached = frontContentCache { return cached }
    guard let window = frontWindow else { return nil }
    let area = ContentArea.find(
      in: window.window, frame: window.frame, app: window.app, saved: settings.savedContentInsets(for: window.app.bundleIdentifier))
    frontContentCache = .some(area)
    return area
  }

  /**
   The fit context for an entry in the front window. For a content preset, it is the context of the content area,
   when the app can find it.
   */
  private func fitContext(for scope: SizeScope, window: WindowSnapshot) -> FitContext {
    let context = FitContext(
      window: window.frame, visible: window.screen.visibleFrame, unitsPerPoint: unitsPerPoint(for: window),
      mode: settings.fitMode, anchor: settings.anchor
    )
    guard scope == .content, let content = frontContent else { return context }
    return context.content(content.insets)
  }

  // The text on the right of an entry: the result for a ratio, or the size and whether it fits.
  func preview(for entry: MenuEntry) -> EntryPreview {
    let target = entry.target
    guard let window = frontWindow else {
      return EntryPreview(text: target.label, isEnabled: true)
    }
    let upp = unitsPerPoint(for: window)
    let context = fitContext(for: entry.scope, window: window)
    switch target {
    case .ratio:
      guard let size = FitCalculator.candidates(for: target, in: context).first else {
        return EntryPreview(text: target.label, isEnabled: true)
      }
      return EntryPreview(text: "→ \(Int((size.width * upp).rounded())) × \(Int((size.height * upp).rounded()))", isEnabled: true)
    case .size(let width, let height):
      let size = FitCalculator.sizeInPoints(width: width, height: height, unitsPerPoint: upp)
      let overflow = FitCalculator.overflow(of: size, in: context.visible)
      // A guide can be larger than the visible area, only a resize cannot.
      if !overflow.fits && settings.action == .resize {
        return EntryPreview(text: target.label, isEnabled: false, note: tooLargeNote(overflow, window: window))
      }
      return EntryPreview(text: target.label, isEnabled: true)
    }
  }

  // Says on which side a size does not fit on the screen of the window, and how much space the screen has.
  private func tooLargeNote(_ overflow: SizeOverflow, window: WindowSnapshot) -> String {
    let reason =
      overflow.isTooWide && overflow.isTooTall
      ? String(localized: "Too wide and too tall for this screen")
      : overflow.isTooWide ? String(localized: "Too wide for this screen") : String(localized: "Too tall for this screen")
    let free = describe(window.screen.visibleFrame.size, on: window)
    return "\(reason)\n" + String(localized: "Free space: \(free)")
  }

  /**
   The entries for presets. A favorite also shows in its group, so the favorite entries get a prefix
   that keeps each entry ID unique in the popover.
   */
  func entries(for presets: [Preset], idPrefix: String = "") -> [MenuEntry] {
    presets.map { MenuEntry(id: idPrefix + $0.id, name: $0.displayName, target: $0.target, preset: $0) }
  }

  var favoriteEntries: [MenuEntry] { entries(for: presets.favorites, idPrefix: "favorite.") }

  // The presets that show for an app: the presets for all apps and the presets only for this app.
  func presets(for app: NSRunningApplication?) -> PresetLibrary {
    settings.presets.available(forApp: app?.bundleIdentifier)
  }

  // The presets that the popover shows for the front app.
  var presets: PresetLibrary { presets(for: frontApp) }

  // The presets only for the front app. The popover shows them in their own section at the top.
  var appPresets: [Preset] { settings.presets.appPresets(for: frontApp?.bundleIdentifier) }

  // The front window as the source of a new preset, or nil when the app cannot read the window.
  func presetSource(from window: WindowSnapshot?) -> PresetWindowSource? {
    guard let window else { return nil }
    let upp = unitsPerPoint(for: window)
    let app = window.app.bundleIdentifier.map { PresetApp(bundleID: $0, name: window.appName) }
    let content = ContentArea.find(
      in: window.window, frame: window.frame, app: window.app, saved: settings.savedContentInsets(for: window.app.bundleIdentifier)
    ).map { $0.measure(window: window.frame) }
    return PresetWindowSource(
      app: app, icon: window.app.icon,
      width: Int((window.frame.width * upp).rounded()), height: Int((window.frame.height * upp).rounded()),
      content: content.map { (Int(($0.width * upp).rounded()), Int(($0.height * upp).rounded())) })
  }

  // Reads the window of the app that the user worked in last, for a new preset.
  func currentPresetSource() -> PresetWindowSource? {
    permission.refresh()
    guard permission.isGranted, let app = tracker.targetApp else { return nil }
    return presetSource(from: WindowSnapshot.capture(app: app))
  }

  // Opens a new preset in the Presets pane with the size of the front window.
  func savePresetFromFrontWindow() {
    hidePreview()
    closePopover()
    pendingPresetSource = presetSource(from: frontWindow)
    openSettings(.presets)
  }

  // Runs the shortcut of a preset. A preset for another app does not change the front window.
  func runShortcut(_ preset: Preset) {
    let app = tracker.targetApp
    guard preset.isAvailable(forApp: app?.bundleIdentifier) else {
      Log.shortcuts.notice("Preset \(preset.id, privacy: .public) is not for \(app?.bundleIdentifier ?? "none", privacy: .public)")
      let name = preset.app?.name ?? ""
      showToast(Toast(kind: .failure, title: String(localized: "This preset is only for \(name)"), detail: preset.displayName), screen: nil)
      return
    }
    resize(to: preset.target, scope: preset.scope)
  }

  // An entry for a size or ratio that the user typed, or nil when the text is not valid.
  func typedEntry(_ text: String) -> MenuEntry? {
    guard let target = SizeInput.parse(text) else { return nil }
    return MenuEntry(id: "typed", name: String(localized: "Use \(target.label)"), target: target, preset: nil)
  }

  /**
   Shows on the screen the frame that the selected action gives the front window for an entry: the new frame
   of a resize, or the frame of the guide. It hides the preview when the action cannot change the window.
   */
  func showPreview(for entry: MenuEntry) {
    guard settings.showsSizePreview, let window = frontWindow, !window.isFullScreen else {
      hidePreview()
      return
    }
    let upp = unitsPerPoint(for: window)
    let visible = window.screen.visibleFrame
    let frame: CGRect?
    switch settings.action {
    case .resize:
      // For a content preset, the frame shows the new content area, which is the part that gets the size.
      let context = fitContext(for: entry.scope, window: window)
      frame = window.isResizable ? FitCalculator.frame(for: entry.target, in: context) : nil
    case .guide:
      frame = GuideGeometry.frame(
        for: entry.target, window: window.frame, visible: visible, unitsPerPoint: upp, mode: settings.fitMode)
    }
    guard let frame else {
      hidePreview()
      return
    }
    sizePreview.show(
      frame: frame, window: window.frame, screen: window.screen, unitsPerPoint: upp, label: describe(frame.size, on: window),
      color: settings.guideColor.color, showsRulers: settings.action == .guide,
      hiddenFromCapture: settings.hideGuideInScreenshots)
  }

  func hidePreview() { sizePreview.hide() }

  // Runs the selected action of the popover for an entry.
  func perform(_ entry: MenuEntry) {
    hidePreview()
    closePopover()
    switch settings.action {
    case .resize: resize(to: entry.target, scope: entry.scope)
    case .guide: showGuide(entry.target, title: entry.preset?.displayName ?? entry.target.label, presetID: entry.preset?.id)
    }
  }

  func resize(to target: PresetTarget, scope: SizeScope = .window) {
    permission.refresh()
    guard permission.isGranted else {
      Log.resize.notice("Resize to \(target.label, privacy: .public) needs the Accessibility permission")
      openOnboarding()
      return
    }
    guard let app = tracker.targetApp, let window = WindowSnapshot.capture(app: app) else {
      Log.resize.notice("Resize to \(target.label, privacy: .public): no front window (app \(self.tracker.targetApp?.bundleIdentifier ?? "none", privacy: .public))")
      showToast(Toast(kind: .failure, title: String(localized: "No window to resize"), detail: String(localized: "Click a window first")), screen: nil)
      return
    }
    Log.resize.notice(
      "Resize \(app.bundleIdentifier ?? "?", privacy: .public) to \(target.label, privacy: .public), mode \(self.settings.fitMode.rawValue, privacy: .public), from \(window.frame.logDescription, privacy: .public)")
    Task {
      var content: ContentArea?
      if scope == .content {
        content = await ContentArea.findWithPageTree(
          in: window.window, frame: window.frame, app: app, saved: settings.savedContentInsets(for: app.bundleIdentifier))
        guard let content else {
          Log.resize.notice("No content area in \(app.bundleIdentifier ?? "?", privacy: .public)")
          showToast(
            Toast(kind: .failure, title: String(localized: "No content area found in \(window.appName)"),
              detail: String(localized: "Save it with the guide")), screen: window.screen)
          return
        }
        Log.resize.notice("Content area: insets \(String(describing: content.insets), privacy: .public)")
      }
      let outcome = await resizer.resize(window, to: target, content: content, settings: settings)
      app.activate()
      report(outcome, window: window, label: target.label)
    }
  }

  func showGuide(_ target: PresetTarget, title: String, presetID: String?) {
    if let presetID { settings.lastGuidePresetID = presetID }
    permission.refresh()
    let window = tracker.targetApp.flatMap { permission.isGranted ? WindowSnapshot.capture(app: $0) : nil }
    guide.show(target: target, title: title, window: window)
    tracker.targetApp?.activate()
  }

  // Shows or hides the guide with the last guide preset, or the first favorite.
  func toggleGuide() {
    if guide.isVisible {
      guide.hide()
      return
    }
    let library = presets(for: tracker.targetApp)
    let preset = settings.lastGuidePresetID.flatMap(library.preset(id:)) ?? library.favorites.first ?? library.all.first
    guard let preset else { return }
    showGuide(preset.target, title: preset.displayName, presetID: preset.id)
  }

  func snapToGuide() {
    permission.refresh()
    guard permission.isGranted else {
      openOnboarding()
      return
    }
    guard let app = tracker.targetApp, let window = WindowSnapshot.capture(app: app) else {
      Log.guide.notice("Snap: no front window (app \(self.tracker.targetApp?.bundleIdentifier ?? "none", privacy: .public))")
      showToast(Toast(kind: .failure, title: String(localized: "No window to snap"), detail: nil), screen: guide.screen)
      return
    }
    let frame = guide.frame
    Log.guide.notice("Snap \(app.bundleIdentifier ?? "?", privacy: .public) from \(window.frame.logDescription, privacy: .public) to \(frame.logDescription, privacy: .public)")
    Task {
      let outcome = await resizer.setFrame(frame, of: window)
      report(outcome, window: window, label: guide.title)
    }
  }

  /**
   Saves the space between the front window and the guide frame as the content area of the app. Content presets
   then use it for this app, in place of the area that 16to9 finds.
   */
  func saveContentAreaFromGuide() {
    guard let app = tracker.targetApp, let bundleID = app.bundleIdentifier,
      let window = AXWindow.focused(pid: app.processIdentifier)?.frame
    else { return }
    let insets = ContentInsets(window: window, content: guide.frame)
    guard insets.isValid else { return }
    let name = app.localizedName ?? bundleID
    settings.saveContentArea(SavedContentArea(app: PresetApp(bundleID: bundleID, name: name), insets: insets))
    Log.guide.notice("Saved content area of \(bundleID, privacy: .public): \(String(describing: insets), privacy: .public)")
    showToast(
      Toast(kind: .success, title: String(localized: "Content area of \(name) saved"), detail: String(localized: "Content presets use it for this app")),
      screen: guide.screen)
  }

  func undo() {
    Task {
      let done = await resizer.undo()
      Log.resize.notice("Undo: \(done ? "restored the last frame" : "nothing to undo", privacy: .public)")
      if !done { showToast(Toast(kind: .failure, title: String(localized: "Nothing to undo"), detail: nil), screen: nil) }
    }
  }

  private func report(_ outcome: ResizeOutcome, window: WindowSnapshot, label: String) {
    let screen = window.screen
    switch outcome {
    case .resized(let requested, let actual):
      let upp = screen.unitsPerPoint(settings.units)
      let isExact = ResizeService.matches(actual.size, requested.size, unitsPerPoint: upp)
      Log.resize.notice(
        "\(isExact ? "Resized" : "Not exact", privacy: .public): requested \(requested.logDescription, privacy: .public), got \(actual.logDescription, privacy: .public)")
      let size = describe(actual.size, on: window)
      onResize(ResizeSummary(app: window.app, appName: window.appName, size: size))
      if isExact {
        showToast(Toast(kind: .success, title: "\(window.appName): \(label)", detail: size, canUndo: true), screen: screen)
      } else {
        showToast(
          Toast(kind: .warning, title: String(localized: "\(window.appName) did not accept the exact size"), detail: size, canUndo: true),
          screen: screen)
      }
    case .tooLarge:
      Log.resize.notice("Too large for the screen: \(label, privacy: .public)")
      showToast(Toast(kind: .failure, title: String(localized: "Too large for this screen"), detail: label), screen: screen)
    case .notResizable:
      Log.resize.notice("Window of \(window.app.bundleIdentifier ?? "?", privacy: .public) is not resizable")
      showToast(Toast(kind: .failure, title: String(localized: "This window cannot be resized"), detail: window.appName), screen: screen)
    case .fullScreen:
      Log.resize.notice("Window of \(window.app.bundleIdentifier ?? "?", privacy: .public) is in full screen")
      showToast(Toast(kind: .failure, title: String(localized: "This window is in full screen"), detail: window.appName), screen: screen)
    }
  }

  private func showToast(_ toast: Toast, screen: ScreenInfo?) {
    guard settings.showToasts || toast.kind != .success else { return }
    self.toast.show(toast, on: screen)
  }
}
