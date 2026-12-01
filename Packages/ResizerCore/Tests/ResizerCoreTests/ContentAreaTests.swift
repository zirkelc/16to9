import CoreGraphics
import Testing

@testable import ResizerCore

@Suite("ContentInsets")
struct ContentInsetsTests {
  // A browser window with a tab strip on the left and toolbars at the top, as Chrome with vertical tabs.
  let window = CGRect(x: 100, y: 100, width: 1720, height: 1410)
  let content = CGRect(x: 340, y: 181, width: 1480, height: 1329)
  let visible = CGRect(x: 0, y: 30, width: 3440, height: 1410)

  @Test("are the space between the window and its content on each side")
  func measuresInsets() {
    // Act
    let insets = ContentInsets(window: window, content: content)

    // Assert
    #expect(insets == ContentInsets(top: 81, left: 240, bottom: 0, right: 0))
  }

  @Test("are not valid when the content is outside the window")
  func contentOutsideWindow() {
    // Act
    let insets = ContentInsets(window: window, content: content.offsetBy(dx: 300, dy: 0))

    // Assert
    #expect(insets.isValid == false)
  }

  @Test("give the window frame for a content frame")
  func windowFrameForContent() {
    // Arrange
    let insets = ContentInsets(top: 81, left: 240, bottom: 0, right: 0)

    // Act
    let frame = insets.windowFrame(forContent: CGRect(x: 340, y: 181, width: 960, height: 540))

    // Assert
    #expect(frame == CGRect(x: 100, y: 100, width: 1200, height: 621))
  }

  @Test("make the content of a window an exact size")
  func contentSize() {
    // Arrange
    let insets = ContentInsets(window: window, content: content)
    let context = FitContext(window: window, visible: visible, unitsPerPoint: 2).content(insets)

    // Act
    let frame = FitCalculator.frame(for: .size(width: 1920, height: 1080), in: context).map(insets.windowFrame(forContent:))

    // Assert
    #expect(frame == CGRect(x: 100, y: 100, width: 1200, height: 621))
  }

  @Test("fit a ratio with the smallest change of the content, not of the window")
  func contentRatio() {
    // Arrange
    let insets = ContentInsets(window: window, content: content)
    let context = FitContext(window: window, visible: visible, unitsPerPoint: 1).content(insets)

    // Act
    let frame = FitCalculator.frame(for: .ratio(AspectRatio(16, 9)), in: context)

    // Assert
    #expect(frame == CGRect(x: 340, y: 181, width: 1480, height: 833))
  }

  @Test("do not fit content that fits the screen while its window does not")
  func windowTooLarge() {
    // Arrange
    let insets = ContentInsets(window: window, content: content)
    let context = FitContext(window: window, visible: visible, unitsPerPoint: 1).content(insets)

    // Act
    let candidates = FitCalculator.candidates(for: .size(width: 1400, height: 1380), in: context)

    // Assert
    #expect(candidates.isEmpty)
  }

  @Test("correct the window by the difference between the measured and the requested content")
  func correction() {
    // Arrange
    let actualWindow = CGRect(x: 100, y: 100, width: 1200, height: 621)
    let measured = CGRect(x: 340, y: 182, width: 960, height: 539)

    // Act
    let frame = ContentInsets(window: actualWindow, content: measured)
      .windowFrame(forContent: CGRect(origin: measured.origin, size: CGSize(width: 960, height: 540)))

    // Assert
    #expect(frame == CGRect(x: 100, y: 100, width: 1200, height: 622))
  }
}

@Suite("ContentAreaFinder")
struct ContentAreaFinderTests {
  @Test("finds the web area of a page, as in Safari and Firefox")
  func webArea() {
    // Arrange
    let window = Node("AXWindow", 0, 0, 1324, 867) {
      Node("AXSplitGroup", 0, 0, 1324, 867) {
        Node("AXGroup", 0, 0, 1324, 867) {
          Node("AXScrollArea", 0, 132, 1324, 735) { Node("AXWebArea", 0, 132, 1324, 735) }
        }
        Node("AXGroup", 0, 52, 1324, 80)
      }
      Node("AXToolbar", 0, 0, 1324, 52)
    }

    // Act
    let area = ContentAreaFinder.webArea(in: window)

    // Assert
    #expect(area?.frame == CGRect(x: 0, y: 132, width: 1324, height: 735))
  }

  @Test("picks the largest web area, for example the page and not the developer tools")
  func largestWebArea() {
    // Arrange
    let window = Node("AXWindow", 0, 0, 1600, 1000) {
      Node("AXWebArea", 0, 80, 1100, 920)
      Node("AXWebArea", 1100, 80, 500, 920)
    }

    // Act
    let area = ContentAreaFinder.webArea(in: window)

    // Assert
    #expect(area?.frame == CGRect(x: 0, y: 80, width: 1100, height: 920))
  }

  @Test("finds no web area in a window that shows only its buttons, as Firefox before its page tree is on")
  func noWebArea() {
    // Arrange
    let window = Node("AXWindow", 0, 0, 1026, 894) {
      Node("AXButton", 11, 14, 16, 16)
      Node("AXButton", 34, 14, 16, 16)
    }

    // Act
    let webArea = ContentAreaFinder.webArea(in: window)
    let largest = ContentAreaFinder.largestArea(in: window)

    // Assert
    #expect(webArea == nil)
    #expect(largest == nil)
  }

  @Test("goes down to the largest area below the toolbars, as in Chrome")
  func largestArea() {
    // Arrange
    let window = Node("AXWindow", 0, 0, 1720, 1410) {
      Node("AXGroup", 0, 0, 1720, 1410) {
        Node("AXGroup", 240, 0, 1480, 80) { Node("AXToolbar", 240, 0, 1480, 46) }
        Node("AXGroup", 240, 80, 1480, 1330) {
          Node("AXGroup", 240, 81, 1480, 1329) { Node("AXGroup", 240, 81, 1480, 0) }
          Node("AXGroup", 240, 80, 1480, 1)
        }
        Node("AXTabGroup", 0, 0, 240, 1410)
      }
    }

    // Act
    let area = ContentAreaFinder.largestArea(in: window)

    // Assert
    #expect(area?.frame == CGRect(x: 240, y: 81, width: 1480, height: 1329))
  }
}

// A fake element of the Accessibility tree.
private struct Node: ContentNode, Equatable {
  let role: String?
  let frame: CGRect?
  let children: [Node]

  init(_ role: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, @NodeBuilder children: () -> [Node] = { [] }) {
    self.role = role
    self.frame = CGRect(x: x, y: y, width: width, height: height)
    self.children = children()
  }
}

@resultBuilder
private enum NodeBuilder {
  static func buildBlock(_ nodes: Node...) -> [Node] { nodes }
}
