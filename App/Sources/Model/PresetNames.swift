import AppKit
import ResizerCore

extension PresetGroup {
  var displayTitle: String {
    switch self {
    case .ratios: String(localized: "Ratios")
    case .screens: String(localized: "Screens")
    case .social: String(localized: "Social")
    case .appStore: String(localized: "App Store")
    case .custom: String(localized: "Custom")
    }
  }
}

extension Preset {
  // Built-in names are translated in the "Presets" table. Custom presets keep the name that the user typed.
  var displayName: String {
    guard group != .custom else { return name }
    return Bundle.main.localizedString(forKey: name, value: name, table: "Presets")
  }
}

extension PresetApp {
  // The icon of the installed app, or nil when no app has the bundle ID.
  var icon: NSImage? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    return NSWorkspace.shared.icon(forFile: url.path)
  }
}
