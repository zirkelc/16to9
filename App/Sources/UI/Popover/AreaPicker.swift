import AppKit
import Observation
import ResizerCore
import SwiftUI

/**
 Shows the whole window and its content area over the front window, each with its size, so that the user sees
 which size is which. A click on an area picks its size for a new preset. A click outside the window, the
 Cancel button or Escape closes the overlay without a pick.
 */
@Observable
final class AreaPickerController {
  struct Areas {
    // All frames are in Accessibility coordinates.
    let window: CGRect
    let content: CGRect?
    let screen: CGRect
    let windowLabel: String
    let contentLabel: String?
    let appName: String
    // The app finds a content area, but it has the size of the whole window.
    var contentFillsWindow = false
  }

  private(set) var areas: Areas?
  // The area under the pointer.
  var hovered: SizeScope?
  // An area that shows as highlighted whatever the pointer does, for screenshots.
  var pinnedHover: SizeScope?
  var highlighted: SizeScope? { pinnedHover ?? hovered }
  var color = Color.orange

  @ObservationIgnored private let panel = FloatingPanel(clickThrough: false)
  @ObservationIgnored private var onPick: (SizeScope) -> Void = { _ in }
  @ObservationIgnored private var monitors: [Any] = []

  init() {
    panel.setRootView(AreaPickerView(picker: self))
  }

  var isShown: Bool { areas != nil }

  func show(_ areas: Areas, on screen: ScreenInfo, color: Color, hiddenFromCapture: Bool, onPick: @escaping (SizeScope) -> Void) {
    self.areas = areas
    self.color = color
    self.onPick = onPick
    hovered = nil
    panel.setHiddenFromCapture(hiddenFromCapture)
    panel.setFrame(screen.screen.frame, display: true)
    panel.orderFrontRegardless()
    startEscapeMonitors()
  }

  func pick(_ scope: SizeScope) {
    let onPick = onPick
    hide()
    onPick(scope)
  }

  func hide() {
    guard areas != nil else { return }
    areas = nil
    hovered = nil
    panel.orderOut(nil)
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
  }

  // Escape closes the overlay, both while another app is active and while this app is active.
  private func startEscapeMonitors() {
    guard monitors.isEmpty else { return }
    let escape: UInt16 = 53
    if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
      if event.keyCode == escape { self?.hide() }
    }) {
      monitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
      guard event.keyCode == escape else { return event }
      self?.hide()
      return nil
    }) {
      monitors.append(local)
    }
  }
}

private struct AreaPickerView: View {
  let picker: AreaPickerController

  var body: some View {
    if let areas = picker.areas {
      let origin = areas.screen.origin
      let window = areas.window.offsetBy(dx: -origin.x, dy: -origin.y)
      let content = areas.content?.offsetBy(dx: -origin.x, dy: -origin.y)
      ZStack(alignment: .topLeading) {
        // A click outside the window closes the overlay.
        Color.black.opacity(0.28)
          .contentShape(Rectangle())
          .onTapGesture { picker.hide() }

        windowArea(window, content: content, label: areas.windowLabel)
        if let content, let label = areas.contentLabel {
          contentArea(content, label: label)
        }
        hint(areas, window: window, hasContent: content != nil)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .ignoresSafeArea()
    }
  }

  /**
   The whole window. Without a content area, all of the window picks the window. With one, only the space
   around the content does, which is the toolbars and the tabs.
   */
  private func windowArea(_ window: CGRect, content: CGRect?, label: String) -> some View {
    let isHovered = picker.highlighted == .window
    let shape = WindowRing(window: window, content: content)
    // The label goes into the space above the content when it is high enough, else at the top of the window.
    let band = content.map { $0.minY - window.minY } ?? 0
    let labelCenter = CGPoint(x: window.midX, y: band >= 30 ? window.minY + band / 2 : window.minY + 20)
    return ZStack(alignment: .topLeading) {
      shape
        .fill(Color.white.opacity(isHovered ? 0.32 : 0.12), style: FillStyle(eoFill: true))
        .contentShape(shape, eoFill: true)
        .onHover { inside in hover(.window, inside: inside) }
        .onTapGesture { picker.pick(.window) }
      Path(roundedRect: window, cornerRadius: 10)
        .stroke(.black.opacity(0.35), lineWidth: isHovered ? 5 : 3)
        .allowsHitTesting(false)
      Path(roundedRect: window, cornerRadius: 10)
        .stroke(.white, style: StrokeStyle(lineWidth: isHovered ? 3 : 1.5, dash: isHovered ? [] : [6, 4]))
        .allowsHitTesting(false)
      AreaLabel(symbol: "macwindow", title: "Window", size: label, background: .white, isHovered: isHovered)
        .position(labelCenter)
        .allowsHitTesting(false)
    }
  }

  private func contentArea(_ content: CGRect, label: String) -> some View {
    let isHovered = picker.highlighted == .content
    let color = picker.color
    return ZStack {
      Rectangle()
        .fill(color.opacity(isHovered ? 0.34 : 0.16))
        .overlay(Rectangle().strokeBorder(color, lineWidth: isHovered ? 4 : 2.5))
        .contentShape(Rectangle())
        .onHover { inside in hover(.content, inside: inside) }
        .onTapGesture { picker.pick(.content) }
      AreaLabel(symbol: "rectangle.inset.filled", title: "Content", size: label, background: color, isHovered: isHovered)
        .allowsHitTesting(false)
    }
    .frame(width: content.width, height: content.height)
    .offset(x: content.minX, y: content.minY)
  }

  // The instruction below the window, or above it when the window ends at the bottom of the screen.
  private func hint(_ areas: AreaPickerController.Areas, window: CGRect, hasContent: Bool) -> some View {
    let text: Text =
      if hasContent {
        Text("Click an area to save its size as a preset")
      } else if areas.contentFillsWindow {
        Text("Click the window to save its size as a preset. In \(areas.appName), the content fills the whole window.")
      } else {
        Text("Click the window to save its size as a preset. 16to9 finds no content area in \(areas.appName).")
      }
    let below = window.maxY + 56 < areas.screen.height
    return HStack(spacing: 12) {
      text
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(.white)
      Button("Cancel") { picker.hide() }
        .controlSize(.small)
    }
    .padding(.leading, 14)
    .padding(.trailing, 8)
    .padding(.vertical, 7)
    .background(.black.opacity(0.78), in: Capsule())
    .fixedSize()
    .position(x: window.midX, y: below ? window.maxY + 28 : window.minY - 28)
  }

  private func hover(_ scope: SizeScope, inside: Bool) {
    if inside {
      picker.hovered = scope
    } else if picker.hovered == scope {
      picker.hovered = nil
    }
  }
}

// The window without its content area: the toolbars, the tabs and the edges.
private nonisolated struct WindowRing: Shape {
  let window: CGRect
  let content: CGRect?

  func path(in rect: CGRect) -> Path {
    var path = Path(roundedRect: window, cornerRadius: 10)
    if let content { path.addRect(content) }
    return path
  }
}

// The name and the size of an area, for example "Content 1440 × 789 px".
private struct AreaLabel: View {
  let symbol: String
  let title: LocalizedStringKey
  let size: String
  let background: Color
  let isHovered: Bool

  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .semibold))
      Text(title)
        .font(.system(size: 13, weight: .semibold))
      Text(verbatim: size)
        .font(.system(size: 13, weight: .semibold, design: .monospaced))
    }
    .foregroundStyle(Brand.ink)
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    .shadow(color: .black.opacity(0.3), radius: isHovered ? 6 : 3, y: 1)
    .scaleEffect(isHovered ? 1.08 : 1)
    .animation(.easeOut(duration: 0.1), value: isHovered)
    .fixedSize()
  }
}
