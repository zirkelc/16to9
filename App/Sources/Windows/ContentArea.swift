import AppKit
import ApplicationServices
import ResizerCore

// An element of the Accessibility tree, for the search of the content area.
struct AXNode: ContentNode {
  let element: AXUIElement
  let timeout: Float

  init(_ element: AXUIElement, timeout: Float) {
    AXUIElementSetMessagingTimeout(element, timeout)
    self.element = element
    self.timeout = timeout
  }

  var role: String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success else { return nil }
    return value as? String
  }

  var frame: CGRect? { AXWindow.frame(of: element) }

  var children: [AXNode] {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
      let children = value as? [AXUIElement]
    else { return [] }
    return children.map { AXNode($0, timeout: timeout) }
  }
}

/**
 The content area of a window: the part that a content preset sizes, for example the page of a browser.
 It comes from the Accessibility tree, or from insets that the user saved with the guide.
 */
struct ContentArea {
  enum Source {
    // An element of the window. Its frame is read again after each change of the window.
    case element(AXUIElement)
    // Insets that the user saved for the app.
    case saved
  }

  let insets: ContentInsets
  let source: Source

  // The content frame of the window after a change.
  func measure(window: CGRect) -> CGRect {
    if case .element(let element) = source, let frame = AXWindow.frame(of: element), frame.width > 0, frame.height > 0 {
      return frame
    }
    return insets.contentFrame(forWindow: window)
  }

  /**
   Finds the content area of a window. Insets that the user saved for the app come first. Then a web area,
   then, in a browser, the largest area below the toolbars.
   */
  static func find(in window: AXWindow, frame: CGRect, app: NSRunningApplication, saved: ContentInsets?) -> ContentArea? {
    if let saved { return ContentArea(insets: saved, source: .saved) }
    let root = AXNode(window.element, timeout: window.timeout)
    if let node = ContentAreaFinder.webArea(in: root), let area = area(node, in: frame) { return area }
    guard isBrowser(app) else { return nil }
    if let node = ContentAreaFinder.largestArea(in: root), let area = area(node, in: frame) { return area }
    return nil
  }

  /**
   Like the fast search, but it also turns on the page tree of the app for a short time when the window does not
   show it. Firefox builds the tree of its page only for assistive apps.
   */
  @MainActor
  static func findWithPageTree(in window: AXWindow, frame: CGRect, app: NSRunningApplication, saved: ContentInsets?) async -> ContentArea? {
    if let area = find(in: window, frame: frame, app: app, saved: saved) { return area }
    guard isBrowser(app) else { return nil }
    let appElement = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(appElement, window.timeout)
    let attribute = "AXEnhancedUserInterface" as CFString
    var before: CFTypeRef?
    let wasOn = AXUIElementCopyAttributeValue(appElement, attribute, &before) == .success && (before as? Bool) == true
    if wasOn { return nil }
    // The app answers with an error, but builds the tree anyway.
    AXUIElementSetAttributeValue(appElement, attribute, kCFBooleanTrue)
    defer { AXUIElementSetAttributeValue(appElement, attribute, kCFBooleanFalse) }
    let root = AXNode(window.element, timeout: window.timeout)
    for _ in 0..<15 {
      try? await Task.sleep(for: .milliseconds(100))
      if let node = ContentAreaFinder.webArea(in: root), let area = area(node, in: frame) {
        Log.resize.notice("Found the content area after the page tree was turned on")
        return area
      }
    }
    return nil
  }

  private static func area(_ node: AXNode, in window: CGRect) -> ContentArea? {
    guard let frame = node.frame else { return nil }
    let insets = ContentInsets(window: window, content: frame)
    guard insets.isValid else { return nil }
    return ContentArea(insets: insets, source: .element(node.element))
  }

  // True for apps that open web pages, which are the apps with a known layout of the content area.
  static func isBrowser(_ app: NSRunningApplication) -> Bool {
    guard let bundleURL = app.bundleURL, let url = URL(string: "https://example.com") else { return false }
    return NSWorkspace.shared.urlsForApplications(toOpen: url).contains { $0.standardizedFileURL == bundleURL.standardizedFileURL }
  }
}
