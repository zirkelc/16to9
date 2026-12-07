import AppKit
import ResizerCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
  private var model: AppModel!
  private var statusItem: StatusItemController!
  private var shortcuts: ShortcutCenter!
  private lazy var settingsWindow = SettingsWindowController(model: model, shortcuts: shortcuts)
  private lazy var onboardingWindow = OnboardingWindowController(model: model)

  func applicationDidFinishLaunching(_ notification: Notification) {
    let info = Bundle.main.infoDictionary
    Log.app.notice(
      "Launch \(Log.subsystem, privacy: .public) \(info?["CFBundleShortVersionString"] as? String ?? "?", privacy: .public) (\(info?["CFBundleVersion"] as? String ?? "?", privacy: .public)), macOS \(ProcessInfo.processInfo.operatingSystemVersionString, privacy: .public)")
    model = AppModel()
    shortcuts = ShortcutCenter(model: model)
    statusItem = StatusItemController(model: model)

    model.openSettings = { [weak self] tab in self?.settingsWindow.show(tab) }
    model.openOnboarding = { [weak self] in self?.onboardingWindow.show(.permission) }
    model.openTour = { [weak self] in self?.onboardingWindow.show(.welcome) }
    model.permissionCard.onGranted = { [weak self] in self?.onboardingWindow.showAgainIfOpen() }
    shortcuts.start()

    #if DEBUG
      if let screen = ProcessInfo.processInfo.environment["APP_DEBUG_SHOW"] {
        showDebugScreen(screen)
        return
      }
    #endif

    let version = info?["CFBundleVersion"] as? String ?? ""
    let showsTour = TourPolicy.showsAtLaunch(
      isPermissionGranted: model.permission.isGranted, lastTourVersion: model.settings.lastTourVersion, currentVersion: version)
    if showsTour {
      model.settings.lastTourVersion = version
      onboardingWindow.show(.welcome)
    }
  }

  #if DEBUG
    // Opens one part of the app at launch, for screenshots and manual checks.
    private func showDebugScreen(_ screen: String) {
      switch screen {
      case "popover":
        // The status item gets its window a short time after launch.
        Task {
          try? await Task.sleep(for: .seconds(1))
          statusItem.togglePopover()
        }
      case "popover-timing":
        // Builds the popover view off the screen a few times and logs the time of each step.
        Task {
          try? await Task.sleep(for: .seconds(1))
          for _ in 0..<4 {
            var start = Date()
            model.refreshFrontWindow()
            let read = Int(Date().timeIntervalSince(start) * 1000)
            start = Date()
            let controller = NSHostingController(rootView: PopoverView(model: model))
            controller.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: controller)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let build = Int(Date().timeIntervalSince(start) * 1000)
            FileHandle.standardError.write("read \(read) ms, build \(build) ms, size \(controller.preferredContentSize)\n".data(using: .utf8)!)
            try? await Task.sleep(for: .milliseconds(300))
          }
          NSApp.terminate(nil)
        }
      case "guide": model.showGuide(.size(width: 1920, height: 1080), title: "Full HD", presetID: nil)
      case "guide-snap":
        model.showGuide(.size(width: 1920, height: 1080), title: "Full HD", presetID: nil)
        Task {
          try? await Task.sleep(for: .seconds(1.5))
          model.snapToGuide()
          try? await Task.sleep(for: .seconds(1))
          let frame = model.tracker.targetApp.flatMap { AXWindow.focused(pid: $0.processIdentifier)?.frame }
          FileHandle.standardError.write("guide \(model.guide.frame) window \(String(describing: frame)) match \(String(describing: model.guide.match))\n".data(using: .utf8)!)
        }
      case "onboarding": onboardingWindow.show(.welcome)
      case let command where command.hasPrefix("pick:"):
        // Shows the area picker on the window of an app, by its bundle ID, without activating the app.
        let bundleID = String(command.dropFirst(5))
        Task {
          try? await Task.sleep(for: .seconds(1))
          guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
            let window = WindowSnapshot.capture(app: app)
          else { return }
          model.areaPicker.pinnedHover = ProcessInfo.processInfo.environment["APP_DEBUG_HOVER"].flatMap(SizeScope.init(rawValue:))
          model.savePreset(from: window)
        }
      case let command where command.hasPrefix("content-check:"):
        // Logs the menu state and the guide frames of a content preset for the window of an app, without UI.
        let bundleID = String(command.dropFirst(14))
        Task {
          if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            let result = await model.debugContentCheck(app: app)
            FileHandle.standardError.write("\(bundleID): \(result)\n".data(using: .utf8)!)
          }
          NSApp.terminate(nil)
        }
      case let command where command.hasPrefix("shot:"):
        // "shot:<preview|guide>:<window|content>:<bundle ID>" shows the preview or the guide over the window of an app.
        let parts = command.split(separator: ":").map(String.init)
        guard parts.count == 4, let scope = SizeScope(rawValue: parts[2]) else { return }
        Task {
          try? await Task.sleep(for: .seconds(1))
          guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: parts[3]).first else { return }
          let result = await model.debugShow(parts[1], scope: scope, app: app)
          FileHandle.standardError.write("\(result)\n".data(using: .utf8)!)
        }
      case let command where command.hasPrefix("editor-shot:"):
        // Renders the preset editor off the screen into PNG files in a folder, for screenshots without a window.
        renderEditorShots(to: URL(fileURLWithPath: String(command.dropFirst(12))))
        NSApp.terminate(nil)
      case "save-preset":
        model.refreshFrontWindow()
        model.savePresetFromFrontWindow()
      case "onboarding-resized":
        // The tour after a resize of a Finder window in the "Try it" step.
        onboardingWindow.show(.tryIt)
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
          model.onResize(ResizeSummary(app: finder, appName: finder.localizedName ?? "Finder", size: "1920 × 1080 px"))
        }
      case let command where command.hasPrefix("onboarding-"):
        // One step of the tour, for example "onboarding-tryIt".
        let name = String(command.dropFirst(11))
        if let step = OnboardingFlow.Step.allCases.first(where: { "\($0)" == name }) { onboardingWindow.show(step) }
      case "permission-card": model.permissionCard.show(preview: true)
      case "settings-cycle":
        // Switches through all settings tabs and logs the window frame and the time of each switch.
        settingsWindow.show(.general)
        Task {
          for tab in SettingsTab.allCases + SettingsTab.allCases {
            try? await Task.sleep(for: .milliseconds(400))
            let start = Date()
            settingsWindow.show(tab)
            settingsWindow.window?.displayIfNeeded()
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            FileHandle.standardError.write("\(tab) \(settingsWindow.window?.frame ?? .zero) \(ms) ms\n".data(using: .utf8)!)
          }
        }
      case let command where command.hasPrefix("preview:"):
        guard let target = SizeInput.parse(String(command.dropFirst(8))) else { return }
        Task {
          try? await Task.sleep(for: .seconds(1))
          model.refreshFrontWindow()
          model.showPreview(for: MenuEntry(id: "debug", name: target.label, target: target, preset: nil))
        }
      case let command where command.hasPrefix("resize:") || command.hasPrefix("content:"):
        let scope: SizeScope = command.hasPrefix("content:") ? .content : .window
        guard let target = SizeInput.parse(String(command.drop { $0 != ":" }.dropFirst())) else { return }
        Task {
          try? await Task.sleep(for: .seconds(1))
          model.resize(to: target, scope: scope)
          try? await Task.sleep(for: .seconds(3))
          let frame = model.tracker.targetApp.flatMap { AXWindow.focused(pid: $0.processIdentifier)?.frame }
          FileHandle.standardError.write("frame after resize: \(String(describing: frame))\n".data(using: .utf8)!)
        }
      default:
        // A settings pane, by its name. The prefix "settings-" is for names that other screens use, such as "guide".
        let name = screen.hasPrefix("settings-") ? String(screen.dropFirst(9)) : screen
        if let tab = SettingsTab.allCases.first(where: { "\($0)" == name }) { settingsWindow.show(tab) }
      }
    }

    private func renderEditorShots(to folder: URL) {
      let chrome = PresetApp(bundleID: "com.google.Chrome", name: "Google Chrome")
      let textEdit = PresetApp(bundleID: "com.apple.TextEdit", name: "TextEdit")
      let terminal = PresetApp(bundleID: "com.apple.Terminal", name: "Terminal")
      let browser = PresetWindowSource(
        app: chrome, icon: chrome.icon, width: 1480, height: 1386, content: (1480, 1273), scope: .content, isBrowser: true)
      let shots: [(String, PresetWindowSource?, Bool)] = [
        ("editor-page", browser, true),
        ("editor-window", { var source = browser; source.scope = .window; return source }(), true),
        ("editor-textedit", PresetWindowSource(app: textEdit, icon: textEdit.icon, width: 800, height: 674, content: nil), true),
        ("editor-settings", nil, false),
        // A content area with the size of the window, as in apps without a toolbar.
        ("editor-fills", PresetWindowSource(app: terminal, icon: terminal.icon, width: 3440, height: 1410, content: (3440, 1410)), true),
      ]
      // The menu glyphs of window and content presets, for three ratios.
      let glyphs = HStack(spacing: 22) {
        ForEach([16.0 / 9, 1, 9.0 / 16], id: \.self) { ratio in
          VStack(spacing: 8) {
            RatioGlyph(ratio: ratio, scope: .window)
            RatioGlyph(ratio: ratio, scope: .content)
          }
        }
      }
      .padding(14)
      .foregroundStyle(.white)
      .background(Color(nsColor: .windowBackgroundColor))
      write(NSHostingView(rootView: glyphs), scale: 6, to: folder.appendingPathComponent("glyphs.png"))
      for (name, source, startsFromSource) in shots {
        let editor = PresetEditor(
          preset: nil, unit: "px", accent: model.settings.guideColor.color, source: source, startsFromSource: startsFromSource
        ) { _, _, _, _ in }
        // Two pixels per point, as on a Retina screen.
        write(NSHostingView(rootView: editor.background(Color(nsColor: .windowBackgroundColor))), scale: 2,
          to: folder.appendingPathComponent("\(name).png"))
      }
    }

    // Renders a view in dark mode into a PNG file, with a number of pixels per point.
    private func write(_ view: NSView, scale: CGFloat, to url: URL) {
      view.appearance = NSAppearance(named: .darkAqua)
      view.frame = CGRect(origin: .zero, size: view.fittingSize)
      let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.appearance = NSAppearance(named: .darkAqua)
      window.contentView = view
      view.layoutSubtreeIfNeeded()
      guard
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale),
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0)
      else { return }
      rep.size = view.bounds.size
      view.cacheDisplay(in: view.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
  #endif

  // Opening the app again (for example from Finder) shows the settings.
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    settingsWindow.show(.general)
    return true
  }
}
