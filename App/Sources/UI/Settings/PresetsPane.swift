import KeyboardShortcuts
import ResizerCore
import SwiftUI

struct PresetsPane: View {
  let model: AppModel
  let shortcuts: ShortcutCenter
  @State private var section = PresetsPane.initialSection
  @State private var selection: Set<String> = []
  @State private var editing: Preset?
  @State private var isAdding = false
  // The window that the editor offers as the source of a size and an app.
  @State private var source: PresetWindowSource?
  // True when a new preset starts with the size of the source window.
  @State private var startsFromSource = false
  // The measured widths of the cells, by column and by row. A column is as wide as its widest cell.
  @State private var cellWidths: [MeasuredColumn: [String: CGFloat]] = [:]

  private var settings: AppSettings { model.settings }

  private static var initialSection: String {
    #if DEBUG
      if let section = ProcessInfo.processInfo.environment["APP_DEBUG_SECTION"] { return section }
    #endif
    return "favorites"
  }

  // The parts of a row. The columns between the name and the star get the width of their widest cell.
  private enum Column {
    static let star: CGFloat = 18
    // The same gap between all columns.
    static let spacing: CGFloat = 20
    static let inset: CGFloat = 12
  }

  private enum MeasuredColumn: Hashable { case size, ratio, shortcut }
  private static let headerKey = "header"

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      pills
      heading
      card
      bottomBar
    }
    .padding(.horizontal, SettingsView.contentInset)
    .padding(.bottom, 14)
    .onChange(of: section) { selection = [] }
    .onAppear {
      addFromPendingWindow()
      #if DEBUG
        // Opens the sheet for a new preset at once, for screenshots.
        if ProcessInfo.processInfo.environment["APP_DEBUG_EDITOR"] != nil { add() }
      #endif
    }
    .onChange(of: model.pendingPresetSource) { addFromPendingWindow() }
    .sheet(isPresented: $isAdding) {
      PresetEditor(
        preset: nil, unit: settings.units.symbol, accent: settings.guideColor.color, source: source, startsFromSource: startsFromSource
      ) { name, target, app, scope in
        let preset = settings.presets.addCustom(name: name, target: target, app: app, scope: scope)
        shortcuts.syncPresets()
        section = PresetGroup.custom.rawValue
        selection = [preset.id]
      }
    }
    .sheet(item: $editing) { preset in
      PresetEditor(preset: preset, unit: settings.units.symbol, accent: settings.guideColor.color, source: source, startsFromSource: false) {
        name, target, app, scope in
        var updated = preset
        updated.name = name
        updated.target = target
        updated.app = app
        updated.scope = scope
        settings.presets.updateCustom(updated)
      }
    }
  }

  // Opens the editor for a new preset. It offers the size and the app of the window that the user worked in last.
  private func add() {
    source = model.currentPresetSource()
    startsFromSource = false
    isAdding = true
  }

  private func edit(_ preset: Preset) {
    source = model.currentPresetSource()
    editing = preset
  }

  // Opens the editor for a new preset with the size of the window that the popover sent.
  private func addFromPendingWindow() {
    guard let pending = model.pendingPresetSource else { return }
    model.pendingPresetSource = nil
    source = pending
    startsFromSource = true
    isAdding = true
  }

  // The groups as a row of pills, so that the window has only one sidebar.
  private var pills: some View {
    ScrollView(.horizontal, showsIndicators: false) { pillRow }
      .scrollBounceBehavior(.basedOnSize)
  }

  private var pillRow: some View {
    HStack(spacing: 4) {
      pill(id: "favorites", title: String(localized: "Favorites"), symbol: "star.fill")
      ForEach(PresetGroup.allCases, id: \.self) { group in
        pill(id: group.rawValue, title: group.displayTitle, symbol: nil)
      }
    }
  }

  private func pill(id: String, title: String, symbol: String?) -> some View {
    let isSelected = section == id
    return HStack(spacing: 5) {
      if let symbol { Image(systemName: symbol).font(.system(size: 9.5)) }
      Text(title)
    }
    .font(.system(size: 11.5))
    .padding(.horizontal, 10)
    .frame(height: 24)
    .foregroundStyle(isSelected ? .white : .primary)
    .background(Capsule().fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07)))
    .contentShape(Capsule())
    .onLongPressGesture(minimumDuration: 0, perform: {}, onPressingChanged: { isDown in
      if isDown { section = id }
    })
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { section = id }
  }

  private var group: PresetGroup? { PresetGroup(rawValue: section) }

  private var presets: [Preset] {
    group.map { settings.presets.presets(in: $0) } ?? settings.presets.favorites
  }

  // One line about the selected group, above the card. The selected pill shows the name of the group.
  private var heading: some View {
    Text(description)
      .font(.system(size: 11.5))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 2)
  }

  private var description: LocalizedStringKey {
    switch group {
    case nil: "The presets at the top of the menu. Drag a row to change the order."
    case .ratios: "Change only the shape of the window, with the smallest change in size."
    case .screens: "Common screen and video sizes."
    case .social: "Sizes for posts, covers and images on social networks."
    case .appStore: "Screenshot sizes for the Mac App Store."
    case .custom: "Your own sizes and ratios. Double-click a preset to edit it."
    }
  }

  // One rounded card with a header row and the presets, without empty rows.
  private var card: some View {
    Group {
      if presets.isEmpty {
        emptyState
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        // The card ends below the last row, so that it shows no empty rows.
        list
      }
    }
    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    .hairlineBorder(RoundedRectangle(cornerRadius: 10, style: .continuous), Color.primary.opacity(0.08))
    .frame(maxHeight: .infinity, alignment: .top)
  }

  @ViewBuilder
  private var emptyState: some View {
    if group == .custom {
      ContentUnavailableView {
        Label("No custom presets", systemImage: "plus.rectangle.on.rectangle")
      } description: {
        Text("Add a size or ratio that you use often, for example `1400x600` for a blog header.")
      } actions: {
        Button("Add Preset") { add() }
      }
    } else {
      ContentUnavailableView("No favorites", systemImage: "star", description: Text("Click the star of a preset to add it here."))
    }
  }

  /**
   The header and the rows, laid out by this view and not by a system list. A system list gives
   selectable rows other margins than the header, so the columns would not line up.
   */
  private var list: some View {
    let rows = presets
    return VStack(spacing: 0) {
      headerRow
      ScrollView {
        VStack(spacing: 0) {
          ForEach(rows) { preset in
            interactiveRow(preset)
          }
        }
      }
      .scrollBounceBehavior(.basedOnSize)
      // The card is only as tall as its rows. It scrolls only when the rows do not fit.
      .frame(maxHeight: CGFloat(rows.count) * Self.rowHeight)
    }
    // Forgets the widths of rows that are no longer in the list, so that a column can get narrower again.
    .onChange(of: rows.map(\.id)) { _, ids in
      let keys = Set(ids + [Self.headerKey])
      cellWidths = cellWidths.mapValues { $0.filter { keys.contains($0.key) } }
    }
  }

  /**
   A cell of a measured column. The cell reports the width of its content, and the column gets
   the width of its widest cell. So all columns have the same gap, also for long German titles and
   for long shortcuts.
   */
  private func cell<Content: View>(_ column: MeasuredColumn, _ key: String, @ViewBuilder content: () -> Content) -> some View {
    content()
      .fixedSize()
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
        cellWidths[column, default: [:]][key] = width
      }
      .frame(width: cellWidths[column]?.values.max(), alignment: .leading)
  }

  @ViewBuilder
  private func interactiveRow(_ preset: Preset) -> some View {
    let base = row(preset)
      .background {
        if selection.contains(preset.id) {
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Color.accentColor.opacity(0.25))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
        }
      }
      .overlay(alignment: .top) { Divider().opacity(0.6) }
      .contentShape(Rectangle())
    if group == nil {
      // Favorites can be dragged to a new place.
      base
        .draggable(preset.id)
        .dropDestination(for: String.self) { ids, _ in
          guard let id = ids.first else { return false }
          withAnimation(.easeOut(duration: 0.15)) { settings.presets.moveFavorite(id, to: preset.id) }
          return true
        }
    } else if preset.isCustom {
      // Custom presets can be selected, edited and deleted.
      base
        .onTapGesture(count: 2) { edit(preset) }
        .onTapGesture { selection = [preset.id] }
        .contextMenu {
          Button("Edit…") { edit(preset) }
          Button("Delete", role: .destructive) { remove([preset.id]) }
        }
    } else {
      base
    }
  }

  private static let rowHeight: CGFloat = 32
  private static let headerHeight: CGFloat = 28

  private var headerRow: some View {
    HStack(spacing: Column.spacing) {
      Text("Preset").frame(maxWidth: .infinity, alignment: .leading)
      cell(.size, Self.headerKey) { Text("Size") }
      cell(.ratio, Self.headerKey) { Text("Ratio") }
      cell(.shortcut, Self.headerKey) { Text("Shortcut") }
      Image(systemName: "star")
        .frame(width: Column.star)
        .help("Favorites")
        .accessibilityLabel("Favorites")
    }
    .font(.system(size: 11.5))
    .foregroundStyle(.secondary)
    .lineLimit(1)
    .padding(.horizontal, Column.inset)
    .frame(height: Self.headerHeight)
  }

  // All values start at the left edge of their column, below the column title.
  private func row(_ preset: Preset) -> some View {
    let target = preset.target
    return HStack(spacing: Column.spacing) {
      HStack(spacing: 9) {
        RatioGlyph(ratio: target.ratioValue, scope: preset.scope)
          .frame(width: 20)
        Text(preset.displayName)
          .lineLimit(1)
          .truncationMode(.tail)
        if let app = preset.app { AppBadge(app: app) }
        if preset.scope == .content { ContentBadge() }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Group {
        cell(.size, preset.id) { Text(verbatim: Self.sizeLabel(target)) }
        cell(.ratio, preset.id) { Text(verbatim: target.ratioLabel) }
      }
      .font(.system(size: 12).monospacedDigit())
      .foregroundStyle(.secondary)
      cell(.shortcut, preset.id) {
        ShortcutField(name: .preset(preset.id), keySize: 18, showsButtons: false)
      }
      starButton(preset)
        .frame(width: Column.star)
    }
    .font(.system(size: 13))
    .padding(.horizontal, Column.inset)
    .frame(height: Self.rowHeight)
    .contentShape(Rectangle())
    .tag(preset.id)
  }

  // A ratio preset has no fixed size, so its size cell is empty.
  private static func sizeLabel(_ target: PresetTarget) -> String {
    if case .size = target { return target.label }
    return ""
  }

  private func starButton(_ preset: Preset) -> some View {
    let isFavorite = settings.presets.isFavorite(preset.id)
    return Button {
      settings.presets.setFavorite(preset.id, !isFavorite)
    } label: {
      Image(systemName: isFavorite ? "star.fill" : "star")
        .font(.system(size: 13))
        .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
        .frame(width: Column.star, height: Column.star)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(isFavorite ? "Remove from favorites" : "Add to favorites")
    .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
  }

  private var bottomBar: some View {
    let selectedCustom = selection.filter { settings.presets.preset(id: $0)?.isCustom == true }
    let isCustom = section == PresetGroup.custom.rawValue
    let hasCustom = !settings.presets.presets(in: .custom).isEmpty
    return HStack(spacing: 8) {
      Button {
        add()
      } label: {
        Label("Add Preset", systemImage: "plus")
      }
      .buttonStyle(.borderedProminent)
      if isCustom && hasCustom {
        Button(role: .destructive) {
          remove(selectedCustom)
        } label: {
          Label("Delete", systemImage: "trash")
        }
        .disabled(selectedCustom.isEmpty)
        .help("Delete the selected custom preset")
      }
      Spacer()
      Button("Restore Defaults") { settings.presets.restoreDefaults() }
    }
  }

  private func remove(_ ids: Set<String>) {
    for id in ids { settings.presets.removeCustom(id) }
    selection = []
    shortcuts.syncPresets()
  }
}

// Adds or changes a custom preset. The value is a size (width and height) or a ratio.
struct PresetEditor: View {
  enum Kind { case size, ratio }

  let preset: Preset?
  // The unit of sizes, for example "px".
  let unit: String
  // The color of the selected area in the drawing of the window.
  let accent: Color
  // The window that the user worked in last. The editor offers its sizes and its app.
  let source: PresetWindowSource?
  let save: (String, PresetTarget, PresetApp?, SizeScope) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var kind: Kind
  @State private var first: String
  @State private var second: String
  @State private var app: PresetApp?
  @State private var scope: SizeScope

  init(
    preset: Preset?, unit: String, accent: Color, source: PresetWindowSource?, startsFromSource: Bool,
    save: @escaping (String, PresetTarget, PresetApp?, SizeScope) -> Void
  ) {
    self.preset = preset
    self.unit = unit
    self.accent = accent
    self.source = source
    self.save = save
    var kind = Kind.size
    var first = ""
    var second = ""
    var scope = preset?.scope ?? .window
    if preset == nil, let source {
      // A new preset starts with the area that the user picked on the window, or with the whole window.
      scope = startsFromSource && source.separateContent != nil ? source.scope : .window
      let size = Self.size(of: source, scope: scope) ?? (source.width, source.height)
      first = String(size.width)
      second = String(size.height)
    }
    switch preset?.target {
    case .size(let width, let height):
      first = String(width)
      second = String(height)
    case .ratio(let ratio):
      kind = .ratio
      // The full values, not the rounded label, so that a save without a change keeps the ratio.
      first = Self.text(ratio.width)
      second = Self.text(ratio.height)
    case nil:
      break
    }
    var app = preset?.app
    #if DEBUG
      switch ProcessInfo.processInfo.environment["APP_DEBUG_EDITOR"] {
      case "content": scope = .content
      case "ratio": kind = .ratio
      case "app": app = source?.app
      default: break
      }
    #endif
    _name = State(initialValue: preset?.name ?? "")
    _kind = State(initialValue: kind)
    _first = State(initialValue: first)
    _second = State(initialValue: second)
    _app = State(initialValue: app)
    _scope = State(initialValue: scope)
  }

  // The size of an area of the source window, or nil when the app cannot find the content area.
  private static func size(of source: PresetWindowSource, scope: SizeScope) -> (width: Int, height: Int)? {
    switch scope {
    case .window: (source.width, source.height)
    case .content: source.separateContent
    }
  }

  private var sourceSize: (width: Int, height: Int)? { source.flatMap { Self.size(of: $0, scope: scope) } }

  // The fields hold a size of the selected area of the source window.
  private var showsSourceSize: Bool {
    guard kind == .size, let size = sourceSize else { return false }
    return first == String(size.width) && second == String(size.height)
  }

  // The name of the content area: the page in a browser, the content in other apps.
  private var contentTitle: LocalizedStringKey { source?.isBrowser == true ? "Page" : "Content" }

  // Why the content cannot be selected, or nil when it can.
  private var missingNote: Text? {
    guard let source else { return nil }
    if source.contentFillsWindow {
      return source.isBrowser ? Text("The page fills the whole window") : Text("The content fills the whole window")
    }
    guard source.content == nil, let name = source.app?.name else { return nil }
    return Text("No content area in \(name)")
  }

  // The apps that the picker offers: the app of the preset and the app of the source window.
  private var apps: [PresetApp] {
    var apps: [PresetApp] = []
    for app in [preset?.app, source?.app].compactMap({ $0 }) where !apps.contains(where: { $0.bundleID == app.bundleID }) {
      apps.append(app)
    }
    return apps
  }

  private static func text(_ value: Double) -> String {
    value == value.rounded() ? String(format: "%.0f", value) : String(value)
  }

  private var target: PresetTarget? {
    switch kind {
    case .size: SizeInput.size(width: first, height: second)
    case .ratio: SizeInput.ratio(width: first, height: second)
    }
  }

  // The name that a preset gets when the user types none, for example "Page 1280 × 720".
  private var defaultName: String {
    guard let target else { return "" }
    guard scope == .content else { return target.label }
    return source?.isBrowser == true ? String(localized: "Page \(target.label)") : String(localized: "Content \(target.label)")
  }

  private var isComplete: Bool {
    !first.trimmingCharacters(in: .whitespaces).isEmpty && !second.trimmingCharacters(in: .whitespaces).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(preset == nil ? "New preset" : "Edit preset").font(.headline)
      AreaDiagram(
        scope: $scope, windowSize: source.map { "\($0.width) × \($0.height) \(unit)" },
        contentSize: source?.separateContent.map { "\($0.width) × \($0.height) \(unit)" }, contentTitle: contentTitle,
        missingNote: missingNote, app: app, accent: accent
      )
      .onChange(of: scope) { old, _ in
        // A size from the source window changes with the area. A typed size stays.
        guard kind == .size, let source, let oldSize = Self.size(of: source, scope: old),
          first == String(oldSize.width), second == String(oldSize.height), let newSize = sourceSize
        else { return }
        first = String(newSize.width)
        second = String(newSize.height)
      }
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 12) {
        GridRow {
          Text("Type").gridColumnAlignment(.trailing)
          Picker("Type", selection: $kind) {
            Text("Exact size").tag(Kind.size)
            Text("Ratio only").tag(Kind.ratio)
          }
          .labelsHidden()
          .pickerStyle(.segmented)
          .fixedSize()
          .onChange(of: kind) { old, new in convert(from: old, to: new) }
        }
        GridRow {
          // Both labels take space, so that the label column keeps its width when the type changes.
          ZStack(alignment: .trailing) {
            Text("Size").opacity(kind == .size ? 1 : 0)
            Text("Ratio").opacity(kind == .ratio ? 1 : 0)
          }
          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
              numberField("Width", text: $first, prompt: kind == .size ? "1400" : "21")
              Text(verbatim: kind == .size ? "×" : ":")
                .foregroundStyle(.secondary)
                .frame(width: 10)
              numberField("Height", text: $second, prompt: kind == .size ? "600" : "9")
              // The unit keeps its space for a ratio too, so that nothing moves.
              Text(verbatim: unit)
                .foregroundStyle(.secondary)
                .opacity(kind == .size ? 1 : 0)
              resetButton
            }
            hint
              .font(.caption)
              .lineLimit(1)
          }
        }
        GridRow {
          Text("Name")
          TextField("Name", text: $name, prompt: Text(verbatim: defaultName))
            .labelsHidden()
        }
        if !apps.isEmpty {
          GridRow {
            Text("Show for")
            AppScopePicker(apps: apps, selection: $app)
          }
        }
      }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button(preset == nil ? "Add" : "Save") {
          guard let target else { return }
          let trimmed = name.trimmingCharacters(in: .whitespaces)
          save(trimmed.isEmpty ? defaultName : trimmed, target, app, scope)
          dismiss()
        }
        .keyboardShortcut(.defaultAction)
        .disabled(target == nil)
      }
    }
    .padding(20)
    .frame(width: 400)
  }

  /**
   Keeps the shape when the type changes: a size gives its ratio, for example 1920 × 1080 gives 16:9, and a
   ratio gives the size of the selected area of the source window.
   */
  private func convert(from old: Kind, to new: Kind) {
    switch (old, new) {
    case (.size, .ratio):
      guard let width = Int(first), let height = Int(second), width > 0, height > 0 else {
        first = ""
        second = ""
        return
      }
      let parts = AspectRatio.describe(width: width, height: height).split(separator: ":").map(String.init)
      first = parts.first ?? ""
      second = parts.last ?? ""
    case (.ratio, .size):
      let size = sourceSize
      first = size.map { String($0.width) } ?? ""
      second = size.map { String($0.height) } ?? ""
    default:
      break
    }
  }

  // Puts the size of the selected area back into the fields after the user typed another size.
  @ViewBuilder
  private var resetButton: some View {
    let size = sourceSize
    Button {
      guard let size else { return }
      first = String(size.width)
      second = String(size.height)
    } label: {
      Image(systemName: "arrow.counterclockwise")
    }
    .buttonStyle(.borderless)
    .help(size.map { Text("Use the size of the selected area: \(String($0.width)) × \(String($0.height)) \(unit)") } ?? Text(verbatim: ""))
    .opacity(kind == .size && size != nil && !showsSourceSize ? 1 : 0)
    .disabled(kind != .size || size == nil || showsSourceSize)
  }

  // A line under the fields: the ratio of a size, the meaning of a ratio, or what is wrong.
  @ViewBuilder
  private var hint: some View {
    if let target {
      switch target {
      case .size: Text("Ratio \(target.ratioLabel)").foregroundStyle(.secondary)
      case .ratio: Text("Any size with this ratio that fits on the screen").foregroundStyle(.secondary)
      }
    } else if isComplete {
      Text(kind == .size ? "Use whole numbers from 50 to 20000." : "Use a ratio between 1:10 and 10:1.")
        .foregroundStyle(.red)
    } else {
      Text(kind == .size ? "Type the width and the height." : "Type the two numbers of the ratio.")
        .foregroundStyle(.secondary)
    }
  }

  private func numberField(_ label: LocalizedStringKey, text: Binding<String>, prompt: String) -> some View {
    TextField(label, text: text, prompt: Text(verbatim: prompt))
      .labelsHidden()
      .multilineTextAlignment(.center)
      .monospacedDigit()
      .frame(width: 64)
  }
}

/**
 A small window with its toolbar and its content area, each with its size. A click on the toolbar selects the
 whole window, a click on the content selects the content. Without a content area, the content cannot be selected.
 */
private struct AreaDiagram: View {
  @Binding var scope: SizeScope
  // The sizes as text, or nil when no window is known.
  let windowSize: String?
  let contentSize: String?
  let contentTitle: LocalizedStringKey
  // Why the content cannot be selected: no content area, or one with the size of the window.
  let missingNote: Text?
  // The app that the preset is for. Its icon and its name show in the toolbar of the drawing.
  let app: PresetApp?
  let accent: Color
  @State private var hovered: SizeScope?

  private var canSelectContent: Bool { missingNote == nil }

  var body: some View {
    let windowSelected = scope == .window
    let contentSelected = scope == .content
    VStack(spacing: 0) {
      Button { scope = .window } label: {
        HStack(spacing: 4) {
          ForEach(0..<3, id: \.self) { _ in
            Circle().fill(Color.primary.opacity(0.22)).frame(width: 7, height: 7)
          }
          if let app {
            appTitle(app)
              .padding(.leading, 8)
            Spacer(minLength: 8)
            AreaTitle(symbol: "macwindow", title: "Window", size: windowSize, isSelected: windowSelected, accent: accent)
          } else {
            Spacer(minLength: 8)
            AreaTitle(symbol: "macwindow", title: "Window", size: windowSize, isSelected: windowSelected, accent: accent)
            Spacer(minLength: 8)
            // The same width as the dots, so that the title is in the middle.
            Color.clear.frame(width: 29, height: 1)
          }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { hover(.window, $0) }
      .help("The whole window, with its toolbars and tabs")
      .accessibilityAddTraits(windowSelected ? .isSelected : [])

      Button { scope = .content } label: {
        ZStack {
          RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(contentSelected ? accent.opacity(0.28) : Color.primary.opacity(hovered == .content ? 0.1 : 0.05))
          RoundedRectangle(cornerRadius: 5, style: .continuous)
            .strokeBorder(contentSelected ? accent : Color.primary.opacity(0.12), lineWidth: contentSelected ? 2 : 1)
          if let missingNote {
            missingNote
              .font(.system(size: 11.5))
              .foregroundStyle(.secondary)
          } else {
            AreaTitle(symbol: "rectangle.inset.filled", title: contentTitle, size: contentSize, isSelected: contentSelected, accent: accent)
          }
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!canSelectContent)
      .onHover { hover(.content, $0) }
      .help(canSelectContent ? Text("Only the content, without toolbars and tabs") : Text(verbatim: ""))
      .accessibilityAddTraits(contentSelected ? .isSelected : [])
      .padding([.horizontal, .bottom], 6)
    }
    .frame(height: 120)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(windowSelected ? accent.opacity(0.16) : Color.primary.opacity(hovered == .window ? 0.09 : 0.05))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(windowSelected ? accent : Color.primary.opacity(0.18), lineWidth: windowSelected ? 2 : 1)
    )
    .animation(.easeOut(duration: 0.12), value: scope)
    .animation(.easeOut(duration: 0.12), value: hovered)
    .animation(.easeOut(duration: 0.12), value: app?.bundleID)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Size of")
  }

  private func appTitle(_ app: PresetApp) -> some View {
    HStack(spacing: 5) {
      if let icon = app.icon {
        Image(nsImage: icon).resizable().frame(width: 15, height: 15)
      }
      Text(verbatim: app.name)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
    }
    .layoutPriority(-1)
    .transition(.opacity)
  }

  private func hover(_ area: SizeScope, _ inside: Bool) {
    if inside {
      hovered = area
    } else if hovered == area {
      hovered = nil
    }
  }
}

// The name and the size of an area in the drawing of the window, for example "Page 1480 × 1273 px".
private struct AreaTitle: View {
  let symbol: String
  let title: LocalizedStringKey
  let size: String?
  let isSelected: Bool
  let accent: Color

  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
        .font(.system(size: 10.5, weight: .semibold))
      Text(title)
        .font(.system(size: 12, weight: .semibold))
      if let size {
        Text(verbatim: size)
          .font(.system(size: 12, weight: .medium, design: .monospaced))
      }
    }
    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
    .lineLimit(1)
    // The size always shows in full. A long app name next to it gets shorter.
    .fixedSize()
  }
}

// The icon of the app that a preset is for, or its name when the app is not installed.
struct AppBadge: View {
  let app: PresetApp

  var body: some View {
    Group {
      if let icon = app.icon {
        Image(nsImage: icon).resizable().frame(width: 16, height: 16)
      } else {
        Text(verbatim: app.name).font(.system(size: 11)).foregroundStyle(.secondary)
      }
    }
    .help("Only for \(app.name)")
    .accessibilityLabel("Only for \(app.name)")
  }
}

// A segmented control to show a preset for all apps or only for one app, with the icon and the name of the app.
struct AppScopePicker: View {
  let apps: [PresetApp]
  @Binding var selection: PresetApp?

  var body: some View {
    HStack(spacing: 2) {
      segment(isSelected: selection == nil, help: Text("Show for all apps")) {
        Text("All apps")
      } select: {
        selection = nil
      }
      ForEach(apps, id: \.bundleID) { app in
        segment(isSelected: selection?.bundleID == app.bundleID, help: Text("Show only for \(app.name)")) {
          HStack(spacing: 5) {
            if let icon = app.icon {
              Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
            Text(verbatim: app.name).lineLimit(1)
          }
        } select: {
          selection = app
        }
      }
    }
    .padding(2)
    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    .fixedSize()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Show for")
  }

  private func segment(
    isSelected: Bool, help: Text, @ViewBuilder label: () -> some View, select: @escaping () -> Void
  ) -> some View {
    Button(action: select) {
      label()
        .padding(.horizontal, 9)
        .frame(height: 20)
        .background(
          isSelected ? Color(nsColor: .controlColor) : .clear,
          in: RoundedRectangle(cornerRadius: 5, style: .continuous)
        )
        .shadow(color: .black.opacity(isSelected ? 0.15 : 0), radius: 0.5, y: 0.5)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// Shows that a preset sizes only the content of a window.
struct ContentBadge: View {
  var body: some View {
    Text("Content")
      .font(.system(size: 10, weight: .medium))
      .foregroundStyle(.secondary)
      .padding(.horizontal, 5)
      .padding(.vertical, 1)
      .background(Capsule().fill(Color.primary.opacity(0.08)))
      .help("Sizes the content, for example the page in a browser")
  }
}
