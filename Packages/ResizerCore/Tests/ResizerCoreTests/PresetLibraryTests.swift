import Foundation
import Testing

@testable import ResizerCore

@Suite("PresetLibrary")
struct PresetLibraryTests {
  @Test("built-in presets have unique IDs")
  func uniqueIDs() {
    // Arrange
    let ids = PresetCatalog.builtIn.map(\.id)

    // Act
    let unique = Set(ids)

    // Assert
    #expect(unique.count == ids.count)
  }

  @Test("default favorites exist in the catalog")
  func defaultFavoritesExist() {
    // Arrange
    let library = PresetLibrary()

    // Act
    let favorites = library.favorites

    // Assert
    #expect(favorites.map(\.id) == PresetCatalog.defaultFavorites)
  }

  @Test("a favorite moves to the place of another favorite", arguments: [
    ("a", "c", ["b", "c", "a", "d"]),
    ("d", "b", ["a", "d", "b", "c"]),
    ("b", "b", ["a", "b", "c", "d"]),
    ("x", "b", ["a", "b", "c", "d"]),
  ])
  func movesFavorite(id: String, target: String, expected: [String]) {
    // Arrange
    var library = PresetLibrary(preferences: PresetPreferences(favorites: ["a", "b", "c", "d"]))

    // Act
    library.moveFavorite(id, to: target)

    // Assert
    #expect(library.preferences.favorites == expected)
  }

  @Test("favorites keep the order in which they were added")
  func favoriteOrder() {
    // Arrange
    var library = PresetLibrary(preferences: PresetPreferences(favorites: []))

    // Act
    library.setFavorite("ratio.4x3", true)
    library.setFavorite("social.og", true)
    library.setFavorite("ratio.4x3", false)
    library.setFavorite("ratio.1x1", true)

    // Assert
    #expect(library.favorites.map(\.id) == ["social.og", "ratio.1x1"])
  }

  @Test("removing a custom preset also removes it from favorites")
  func removesCustom() {
    // Arrange
    var library = PresetLibrary()
    let preset = library.addCustom(name: "Blog header", target: .size(width: 1400, height: 600))
    library.setFavorite(preset.id, true)

    // Act
    library.removeCustom(preset.id)

    // Assert
    #expect(library.preset(id: preset.id) == nil)
    #expect(library.isFavorite(preset.id) == false)
  }

  @Test("built-in presets cannot be removed")
  func keepsBuiltIn() {
    // Arrange
    var library = PresetLibrary()

    // Act
    library.removeCustom("ratio.16x9")

    // Assert
    #expect(library.preset(id: "ratio.16x9") != nil)
  }

  @Test("restore defaults resets the favorites and keeps custom presets")
  func restoresDefaults() {
    // Arrange
    var library = PresetLibrary(preferences: PresetPreferences(favorites: []))
    let custom = library.addCustom(name: "Mine", target: .ratio(AspectRatio(5, 4)))

    // Act
    library.restoreDefaults()

    // Assert
    #expect(library.favorites.map(\.id) == PresetCatalog.defaultFavorites)
    #expect(library.preset(id: custom.id) == custom)
  }

  @Test("search finds presets by name and size")
  func searches() {
    // Arrange
    let library = PresetLibrary()

    // Act
    let byName = library.search("linkedin cover")
    let bySize = library.search("1200 × 630")

    // Assert
    #expect(byName.map(\.id) == ["social.linkedin.cover"])
    #expect(bySize.map(\.id) == ["social.og"])
  }

  @Test("search also matches the extra text, for example a translated name")
  func searchesExtraText() {
    // Arrange
    let library = PresetLibrary()
    let translated = ["social.og": "Open-Graph-Bild"]

    // Act
    let result = library.search("graph-bild") { translated[$0.id] ?? "" }

    // Assert
    #expect(result.map(\.id) == ["social.og"])
  }

  @Test("preferences survive a JSON round trip")
  func codable() throws {
    // Arrange
    var library = PresetLibrary()
    library.addCustom(name: "Wide", target: .ratio(AspectRatio(1.91, 1)))
    library.setFavorite("ratio.2x1", true)

    // Act
    let data = try JSONEncoder().encode(library.preferences)
    let decoded = try JSONDecoder().decode(PresetPreferences.self, from: data)

    // Assert
    #expect(decoded == library.preferences)
  }

  @Test("a preset for an app shows only while this app is in front")
  func availableForApp() {
    // Arrange
    var library = PresetLibrary()
    let general = library.addCustom(name: "Blog header", target: .size(width: 1400, height: 600))
    let chrome = library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.chrome)
    let safari = library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.safari)

    // Act
    let ids = library.available(forApp: Self.chrome.bundleID).all.map(\.id)

    // Assert
    #expect(ids.contains(general.id))
    #expect(ids.contains(chrome.id))
    #expect(!ids.contains(safari.id))
  }

  @Test("presets for an app do not show when no app is in front")
  func availableForNoApp() {
    // Arrange
    var library = PresetLibrary()
    let chrome = library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.chrome)

    // Act
    let ids = library.available(forApp: nil).all.map(\.id)

    // Assert
    #expect(!ids.contains(chrome.id))
  }

  @Test("a favorite for another app does not show in the favorites")
  func favoriteForOtherApp() {
    // Arrange
    var library = PresetLibrary(preferences: PresetPreferences(favorites: ["ratio.16x9"]))
    let chrome = library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.chrome)
    library.setFavorite(chrome.id, true)

    // Act
    let favorites = library.available(forApp: Self.safari.bundleID).favorites.map(\.id)

    // Assert
    #expect(favorites == ["ratio.16x9"])
  }

  @Test("the app presets are only the presets for this app")
  func appPresets() {
    // Arrange
    var library = PresetLibrary()
    library.addCustom(name: "Blog header", target: .size(width: 1400, height: 600))
    let chrome = library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.chrome)
    library.addCustom(name: "Viewport", target: .size(width: 1280, height: 800), app: Self.safari)

    // Act
    let presets = library.appPresets(for: Self.chrome.bundleID)

    // Assert
    #expect(presets == [chrome])
  }

  @Test("stored presets without an app are for all apps")
  func decodesWithoutApp() throws {
    // Arrange
    let json = #"{"favorites":[],"custom":[{"id":"custom.1","name":"Wide","group":"custom","target":{"size":{"width":1400,"height":600}}}]}"#

    // Act
    let decoded = try JSONDecoder().decode(PresetPreferences.self, from: Data(json.utf8))

    // Assert
    #expect(decoded.custom.first?.app == nil)
  }

  @Test("a stored preset without a scope sizes the window")
  func decodesWithoutScope() throws {
    // Arrange
    let json = #"{"favorites":[],"custom":[{"id":"custom.1","name":"Wide","group":"custom","target":{"size":{"width":1400,"height":600}}}]}"#

    // Act
    let decoded = try JSONDecoder().decode(PresetPreferences.self, from: Data(json.utf8))

    // Assert
    #expect(decoded.custom.first?.scope == .window)
  }

  @Test("a preset for the content keeps its scope")
  func keepsContentScope() throws {
    // Arrange
    var library = PresetLibrary()
    library.addCustom(name: "Page", target: .size(width: 1280, height: 800), scope: .content)

    // Act
    let data = try JSONEncoder().encode(library.preferences)
    let decoded = try JSONDecoder().decode(PresetPreferences.self, from: data)

    // Assert
    #expect(decoded.custom.first?.scope == .content)
  }

  private static let chrome = PresetApp(bundleID: "com.google.Chrome", name: "Google Chrome")
  private static let safari = PresetApp(bundleID: "com.apple.Safari", name: "Safari")
}
