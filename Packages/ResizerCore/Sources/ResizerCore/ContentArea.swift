import CoreGraphics
import Foundation

// What the size of a preset is for: the whole window, or only its content, for example the page of a browser.
public enum SizeScope: String, Codable, CaseIterable, Sendable {
  case window
  case content
}

/**
 The space between a window and its content area on each side, in points. Toolbars, tab strips and sidebars
 of a browser are in this space.
 */
public struct ContentInsets: Codable, Equatable, Sendable {
  public var top: CGFloat
  public var left: CGFloat
  public var bottom: CGFloat
  public var right: CGFloat

  public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
    self.top = top
    self.left = left
    self.bottom = bottom
    self.right = right
  }

  public init(window: CGRect, content: CGRect) {
    self.init(
      top: content.minY - window.minY, left: content.minX - window.minX,
      bottom: window.maxY - content.maxY, right: window.maxX - content.maxX)
  }

  // False when the content is not fully in the window.
  public var isValid: Bool { top >= 0 && left >= 0 && bottom >= 0 && right >= 0 }

  public func contentFrame(forWindow window: CGRect) -> CGRect {
    CGRect(
      x: window.minX + left, y: window.minY + top,
      width: max(0, window.width - left - right), height: max(0, window.height - top - bottom))
  }

  public func windowFrame(forContent content: CGRect) -> CGRect {
    CGRect(x: content.minX - left, y: content.minY - top, width: content.width + left + right, height: content.height + top + bottom)
  }
}

// Insets that the user saved with the guide for an app, whose content area cannot be found in its window.
public struct SavedContentArea: Codable, Equatable, Sendable {
  public var app: PresetApp
  public var insets: ContentInsets

  public init(app: PresetApp, insets: ContentInsets) {
    self.app = app
    self.insets = insets
  }
}

extension FitContext {
  /**
   The context for the content area of the window. The fit calculation then gives content frames: the window
   frame for each of them comes from the insets. The visible area is smaller by the insets, so that the whole
   window fits on the screen.
   */
  public func content(_ insets: ContentInsets) -> FitContext {
    var context = self
    context.window = insets.contentFrame(forWindow: window)
    context.visible = insets.contentFrame(forWindow: visible)
    return context
  }
}

// An element of the Accessibility tree of a window.
public protocol ContentNode {
  var role: String? { get }
  var frame: CGRect? { get }
  var children: [Self] { get }
}

/**
 Finds the content area of a window in its Accessibility tree. Web views show their page as a web area. Some
 browsers (Chrome) show only the container of the page, which is the largest area below the toolbars.
 */
public enum ContentAreaFinder {
  public static let webAreaRole = "AXWebArea"

  /**
   The largest web area in the window. The search stops after a number of elements: some apps (Mail) answer
   slowly and have large trees, while browsers and web apps show their page near the top of the tree.
   */
  public static func webArea<NODE: ContentNode>(in window: NODE, limit: Int = 150) -> NODE? {
    var queue = [window]
    var index = 0
    var best: (node: NODE, area: CGFloat)?
    while index < queue.count, index < limit {
      let node = queue[index]
      index += 1
      if node.role == webAreaRole {
        if let frame = node.frame, frame.width > 0, frame.height > 0, frame.width * frame.height > best?.area ?? 0 {
          best = (node, frame.width * frame.height)
        }
        // The elements of the page are not part of the window around it.
        continue
      }
      queue.append(contentsOf: node.children)
    }
    return best?.node
  }

  /**
   Goes down from the window to its largest child, again and again, while that child covers a large part of the
   window. In a browser, this is the container of the page.
   */
  public static func largestArea<NODE: ContentNode>(in window: NODE, minimumShare: CGFloat = 0.25, maxDepth: Int = 30) -> NODE? {
    guard let windowFrame = window.frame, windowFrame.width > 0, windowFrame.height > 0 else { return nil }
    let minimumArea = windowFrame.width * windowFrame.height * minimumShare
    var current = window
    var found: NODE?
    for _ in 0..<maxDepth {
      let largest = current.children
        .compactMap { child -> (NODE, CGFloat)? in
          guard let frame = child.frame, frame.width > 0, frame.height > 0 else { return nil }
          return (child, frame.width * frame.height)
        }
        .max { $0.1 < $1.1 }
      guard let (child, area) = largest, area >= minimumArea else { break }
      current = child
      found = child
    }
    return found
  }
}
