import Foundation
@main struct CompletionStampSettingsTests {
 static func main() throws {
  let name = "Ordered.StampTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defer { defaults.removePersistentDomain(forName: name) }
  precondition(!CompletionAnimationStyle.allCases.map(\.rawValue).contains("catStamp"))
  precondition(CompletionAnimationStyle.resolved("catStamp") == .catStamp)
  defaults.set("catStamp", forKey: CompletionAnimationStyle.preferenceKey)
  CompletionAnimationStyle.migrateRetiredSelection(in: defaults)
  precondition(defaults.string(forKey: CompletionAnimationStyle.preferenceKey) == "plainCatStamp")
  defaults.set("snowmanStamp", forKey: CompletionAnimationStyle.preferenceKey)
  CompletionAnimationStyle.migrateRetiredSelection(in: defaults)
  precondition(defaults.string(forKey: CompletionAnimationStyle.preferenceKey) == "snowmanStamp")
  for style in CompletionAnimationStyle.allCases {
   defaults.set(style.rawValue, forKey: CompletionAnimationStyle.preferenceKey)
   precondition(CompletionAnimationStyle.selected(in: defaults) == style)
  }
  precondition(CompletionStampColor.presets == ["FF4D53", "84D8FF", "C696FA", "FFACFF", "FFAB2F"])
  for (index, hex) in CompletionStampColor.presets.enumerated() {
   precondition(CompletionStampColor.availableHex(hex, hasPremium: false) == (index < 2 ? hex : "FF4D53"))
   precondition(CompletionStampColor.availableHex(hex, hasPremium: true) == hex)
  }
  precondition(CompletionAnimationStyle.resolved(nil) == .partyPopper)
  defaults.set("FF8D8F,C8B1F0,123456,BADEFB,FFBC69", forKey: "CompletionStampPalette.v1")
  defaults.set("C8B1F0", forKey: CompletionStampColor.preferenceKey)
  CompletionStampColor.migratePalette(in: defaults)
  precondition(defaults.string(forKey: "CompletionStampPalette.v2") == "FF4D53,C696FA,123456,84D8FF,FFAB2F")
  precondition(defaults.string(forKey: CompletionStampColor.preferenceKey) == "C696FA")
  defaults.set("123456,C696FA,FFACFF,84D8FF,FFAB2F", forKey: "CompletionStampPalette.v2")
  CompletionStampColor.migratePalette(in: defaults)
  precondition(defaults.string(forKey: "CompletionStampPalette.v2")!.hasPrefix("123456,"))
  precondition(defaults.string(forKey: CompletionStampColor.customKey) == "123456")
  defaults.set("3468AB", forKey: CompletionStampColor.customKey)
  defaults.set("3468AB", forKey: CompletionStampColor.preferenceKey)
  let reopened = UserDefaults(suiteName: name)!
  CompletionStampColor.migratePalette(in: reopened)
  precondition(CompletionStampColor.selectedHex(hasPremium: false, in: reopened) == "FF4D53")
  precondition(CompletionStampColor.selectedHex(hasPremium: true, in: reopened) == "3468AB")
  reopened.set("84D8FF", forKey: CompletionStampColor.preferenceKey)
  CompletionStampColor.migratePalette(in: reopened)
  precondition(CompletionStampColor.selectedHex(hasPremium: false, in: reopened) == "84D8FF")
  precondition(reopened.string(forKey: CompletionStampColor.customKey) == "3468AB")
  precondition(CompletionAnimationStyle.catStamp.previewTiltDegrees == -14)
  for _ in 0..<100 {
   precondition(CompletionAnimationStyle.partyPopper.randomTiltDegrees() == 0)
   precondition((6.0...14.0).contains(abs(CompletionAnimationStyle.catStamp.randomTiltDegrees())))
   precondition((2.0...20.0).contains(abs(CompletionAnimationStyle.snowmanStamp.randomTiltDegrees())))
  }
  print("PASS: all styles free, red and blue free, Premium colors and saved custom ink, Ordered retires Finish cat, migrates its saved preference to regular cat, preserves other selections and custom colors, and upgrades previous palette defaults")
 }
}
