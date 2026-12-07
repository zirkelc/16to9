import KeyboardShortcuts
import ResizerCore
import SwiftUI

/**
 A small rectangle with the ratio of a preset. A preset for the content of a window has a toolbar band at the top
 and a filled content area below it, as in the drawings of the content on the screen.
 */
struct RatioGlyph: View {
  let ratio: Double
  var box = CGSize(width: 18, height: 13)
  var lineWidth: CGFloat = 1.5
  var scope: SizeScope = .window

  var body: some View {
    let size = fittedSize
    RoundedRectangle(cornerRadius: 2, style: .continuous)
      .strokeBorder(lineWidth: lineWidth)
      .overlay(alignment: .bottom) {
        if scope == .content {
          // The content below the toolbar band. The band is a quarter of the height, at least 3 points.
          Rectangle()
            .fill(.primary.opacity(0.55))
            .frame(height: max(size.height - max(size.height * 0.25, 3) - lineWidth, 1))
            .padding(.horizontal, lineWidth)
            .padding(.bottom, lineWidth)
        }
      }
      .overlay(alignment: .top) {
        if scope == .content {
          Rectangle()
            .frame(height: lineWidth)
            .padding(.top, max(size.height * 0.25, 3))
        }
      }
      .frame(width: size.width, height: size.height)
      .frame(width: box.width, height: box.height)
      .accessibilityHidden(true)
  }

  private var fittedSize: CGSize {
    var width = box.width
    var height = width / ratio
    if height > box.height {
      height = box.height
      width = height * ratio
    }
    return CGSize(width: max(width, 4), height: max(height, 4))
  }
}

struct EntryRow: View {
  let entry: MenuEntry
  let preview: EntryPreview
  let isHighlighted: Bool
  // Whether the preset is a favorite, or nil when the entry cannot be a favorite.
  let isFavorite: Bool?
  // Gets true when the pointer enters the entry and false when it leaves.
  let onHover: (Bool) -> Void
  let toggleFavorite: () -> Void
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        RatioGlyph(ratio: entry.target.ratioValue, scope: entry.scope)
          .frame(width: 20)
        Text(entry.name)
          .lineLimit(1)
          .truncationMode(.tail)
        Spacer(minLength: 8)
        Text(preview.text)
          .font(.system(size: 11.5, design: .monospaced))
          .foregroundStyle(isHighlighted ? .white.opacity(0.9) : .secondary)
          .lineLimit(1)
        if preview.note != nil { NoteIcon(size: 11) }
        if !shortcut.isEmpty {
          Text(shortcut)
            .font(.system(size: 11))
            .foregroundStyle(isHighlighted ? .white.opacity(0.85) : .secondary.opacity(0.7))
        }
        if showsFavorite { Color.clear.frame(width: FavoriteButton.size) }
      }
      .padding(.horizontal, 10)
      .frame(height: 28)
      .foregroundStyle(isHighlighted ? .white : .primary)
      .background(isHighlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!preview.isEnabled)
    .opacity(preview.isEnabled ? 1 : 0.4)
    .help(preview.note ?? entry.scopeHelp)
    .accessibilityLabel(Text(entry.name))
    .accessibilityValue(Text(preview.text.replacingOccurrences(of: "→ ", with: "")))
    .accessibilityHint(Text(preview.note ?? ""))
    .overlay(alignment: .trailing) {
      if showsFavorite, let isFavorite {
        FavoriteButton(isFavorite: isFavorite, isHighlighted: isHighlighted, action: toggleFavorite)
          .padding(.trailing, 8)
      }
    }
    .onHover(perform: onHover)
  }

  // The star shows on the highlighted entry, so that the list stays calm.
  private var showsFavorite: Bool { isHighlighted && isFavorite != nil }

  private var shortcut: String {
    guard let id = entry.preset?.id else { return "" }
    return KeyboardShortcuts.getShortcut(for: .preset(id))?.description ?? ""
  }
}

struct EntryTile: View {
  let entry: MenuEntry
  let preview: EntryPreview
  let isHighlighted: Bool
  // Whether the preset is a favorite, or nil when the entry cannot be a favorite.
  let isFavorite: Bool?
  // Gets true when the pointer enters the entry and false when it leaves.
  let onHover: (Bool) -> Void
  let toggleFavorite: () -> Void
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 4) {
        RatioGlyph(ratio: entry.target.ratioValue, box: CGSize(width: 34, height: 24), scope: entry.scope)
          .frame(maxHeight: .infinity)
        Text(entry.name)
          .font(.system(size: 11.5, weight: .medium))
          .lineLimit(1)
          .truncationMode(.tail)
        HStack(spacing: 3) {
          Text(PresetTarget.compactLabel(preview.text))
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(isHighlighted ? .white.opacity(0.9) : .secondary)
            .lineLimit(1)
          if preview.note != nil { NoteIcon(size: 10) }
        }
      }
      .padding(.horizontal, 4)
      .padding(.vertical, 8)
      .frame(maxWidth: .infinity)
      .frame(height: PopoverMetrics.tileHeight)
      .foregroundStyle(isHighlighted ? .white : .primary)
      .background(
        isHighlighted ? Color.accentColor : Color.primary.opacity(0.06),
        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!preview.isEnabled)
    .opacity(preview.isEnabled ? 1 : 0.4)
    .help(preview.note ?? entry.scopeHelp)
    .accessibilityLabel(Text(entry.name))
    .accessibilityValue(Text(preview.text.replacingOccurrences(of: "→ ", with: "")))
    .accessibilityHint(Text(preview.note ?? ""))
    .overlay(alignment: .topTrailing) {
      if isHighlighted, let isFavorite {
        FavoriteButton(isFavorite: isFavorite, isHighlighted: isHighlighted, action: toggleFavorite)
          .padding(4)
      }
    }
    .onHover(perform: onHover)
  }
}

// The star that adds the preset of an entry to the favorites, or removes it.
struct FavoriteButton: View {
  static let size: CGFloat = 16

  let isFavorite: Bool
  let isHighlighted: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: isFavorite ? "star.fill" : "star")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(isFavorite ? Color.yellow : isHighlighted ? Color.white : Color.secondary)
        .frame(width: Self.size, height: Self.size)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(isFavorite ? "Remove from favorites" : "Add to favorites")
    .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
  }
}

// The "?" after the size of an entry that has a note. The note shows as the help of the entry.
struct NoteIcon: View {
  let size: CGFloat

  var body: some View {
    Image(systemName: "questionmark.circle")
      .font(.system(size: size))
      .foregroundStyle(.secondary)
      .accessibilityHidden(true)
  }
}

struct SectionHeader: View {
  let title: String
  var isCollapsed: Bool?
  var isHighlighted = false
  // Gets true when the pointer enters the header and false when it leaves.
  var onHover: ((Bool) -> Void)?
  var toggle: (() -> Void)?

  var body: some View {
    Button {
      toggle?()
    } label: {
      HStack(spacing: 4) {
        Text(title)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(isHighlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
        if let isCollapsed {
          Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(isHighlighted ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.tertiary))
            .rotationEffect(.degrees(isCollapsed ? 0 : 90))
        }
        Spacer()
      }
      .padding(.horizontal, 10)
      .frame(height: PopoverMetrics.headerHeight)
      .background(isHighlighted ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(toggle == nil)
    .onHover { inside in onHover?(inside) }
    .accessibilityAddTraits(.isHeader)
    .accessibilityValue(isCollapsed.map { $0 ? Text("Collapsed") : Text("Expanded") } ?? Text(verbatim: ""))
  }
}

enum PopoverMetrics {
  static let width: CGFloat = 340
  static let rowHeight: CGFloat = 28
  static let headerHeight: CGFloat = 24
  static let tileHeight: CGFloat = 80
  static let tileSpacing: CGFloat = 6
  static let maxContentHeight: CGFloat = 430
}

extension MenuEntry {
  // The help of an entry for the content of a window, which looks almost like an entry for the window.
  var scopeHelp: String {
    scope == .content ? String(localized: "Sizes the content, for example the page in a browser") : ""
  }
}
