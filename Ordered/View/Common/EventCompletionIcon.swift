import SwiftUI
import CoreData
import Lottie

/// Snapshot the preference for each playback so changing settings never retimes an active animation.
enum CompletionAnimationStyle: String, CaseIterable, Identifiable {
    case partyPopper
    case catStamp = "plainCatStamp"
    case snowmanStamp

    static let preferenceKey = "CompletionAnimationStyle"
    static func selected(in defaults: UserDefaults = .standard) -> Self {
        resolved(defaults.string(forKey: preferenceKey))
    }

    static func resolved(_ raw: String?) -> Self {
        raw == "catStamp" ? .catStamp : (Self(rawValue: raw ?? "") ?? .partyPopper)
    }
    static func migrateRetiredSelection(in defaults: UserDefaults = .standard) {
        if defaults.string(forKey: preferenceKey) == "catStamp" {
            defaults.set(Self.catStamp.rawValue, forKey: preferenceKey)
        }
    }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .partyPopper: return "🎉 Party popper"
        case .catStamp: return "Cat Stamp"
        case .snowmanStamp: return "Snowman Stamp"
        }
    }
    var assetName: String {
        switch self {
        case .partyPopper: return "party-popper"
        case .catStamp: return "cat-stamp"
        case .snowmanStamp: return "snowman-stamp"
        }
    }
    var previewTiltDegrees: Double {
        switch self {
        case .partyPopper: return 0
        case .catStamp: return -14
        case .snowmanStamp: return -20
        }
    }
    func randomTiltDegrees() -> Double {
        guard self != .partyPopper else { return 0 }
        let minimum = self == .catStamp ? 6.0 : 2.0
        return Double.random(in: minimum...abs(previewTiltDegrees)) * (Bool.random() ? 1 : -1)
    }
    var duration: TimeInterval { self == .partyPopper ? 1.5 : 1.2 }
    var impactDelay: TimeInterval { self == .partyPopper ? 0.5 : 22.0 / 60.0 }
}

/// Hold layout before persistence changes; start playback only after a successful save.
@MainActor
final class EventCompletionCelebrations: ObservableObject {
    struct Playback: Equatable {
        let id = UUID()
        let startedAt = Date()
        let style: CompletionAnimationStyle
        let inkHex: String
        let tiltDegrees: Double
        init(hasPremium: Bool) {
            let selectedStyle = CompletionAnimationStyle.selected()
            inkHex = CompletionStampColor.selectedHex(hasPremium: hasPremium)
            style = selectedStyle
            tiltDegrees = selectedStyle.randomTiltDegrees()
        }
    }

    static let shared = EventCompletionCelebrations()
    @Published var hasPremium = false
    @Published private(set) var active: [NSManagedObjectID: Playback] = [:]

    @Published private(set) var activeDrafts: [UUID: Playback] = [:]

    @Published private var preparing: [NSManagedObjectID: UUID] = [:]

    /// Core Data can notify views during save, before playback has been registered.
    /// Reserve the layout first so a completed category never briefly jumps to a pill.
    func prepareCompletion(eventID: NSManagedObjectID) -> UUID? {
        guard !UIAccessibility.isReduceMotionEnabled else { return nil }
        let token = UUID()
        preparing[eventID] = token
        return token
    }

    func endPreparation(eventID: NSManagedObjectID, token: UUID?) {
        guard let token, preparing[eventID] == token else { return }
        preparing[eventID] = nil
    }

    func holdsCategoryOpen(eventID: NSManagedObjectID) -> Bool {
        preparing[eventID] != nil || active[eventID] != nil
    }

    func celebrate(eventID: NSManagedObjectID, completionID: NSManagedObjectID) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let playback = Playback(hasPremium: hasPremium)
        let ids = Set([eventID, completionID])
        var next = active
        for id in ids { next[id] = playback }
        active = next
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(playback.style.impactDelay))
            if self?.active[eventID]?.id == playback.id,
               UIApplication.shared.applicationState == .active {
                HapticFeedback.medium()
            }
            // Home cards briefly show their emoji again; plan cards remove themselves
            // from the playback completion callback, without waiting for this cleanup.
            try? await Task.sleep(for: .seconds(playback.style.duration + 0.3 - playback.style.impactDelay))
            guard let self else { return }
            var remaining = self.active
            for id in ids where remaining[id]?.id == playback.id {
                remaining[id] = nil
            }
            self.active = remaining
        }
    }

    /// Onboarding uses draft identities because its events have not been persisted yet.
    func celebrate(draftID: UUID) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let playback = Playback(hasPremium: hasPremium)
        activeDrafts[draftID] = playback
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(playback.style.impactDelay))
            if self?.activeDrafts[draftID]?.id == playback.id,
               UIApplication.shared.applicationState == .active {
                HapticFeedback.medium()
            }
            try? await Task.sleep(for: .seconds(playback.style.duration + 0.3 - playback.style.impactDelay))
            guard self?.activeDrafts[draftID]?.id == playback.id else { return }
            self?.activeDrafts[draftID] = nil
        }
    }

    func cancel(draftID: UUID) {
        activeDrafts[draftID] = nil
    }

}

/// Keeps layout and accessibility stable while replacing only the event's emoji.
struct EventCompletionIcon: View {
    let icon: String
    let eventID: NSManagedObjectID?
    let fontSize: CGFloat
    var draftID: UUID? = nil
    var hidesEmojiAfterCompletion = false
    var onPlaybackFinished: (() -> Void)? = nil
    var previewStyle: CompletionAnimationStyle? = nil
    @ObservedObject private var celebrations = EventCompletionCelebrations.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finishedPlaybackID: UUID?
    @AppStorage(CompletionStampColor.preferenceKey) private var stampInk = CompletionStampColor.defaultHex

    private var playback: EventCompletionCelebrations.Playback? {
        let candidate = eventID.flatMap { celebrations.active[$0] }
            ?? draftID.flatMap { celebrations.activeDrafts[$0] }
        guard !reduceMotion,
              let playback = candidate,
              playback.id != finishedPlaybackID,
              (hidesEmojiAfterCompletion || Date().timeIntervalSince(playback.startedAt) < playback.style.duration) else { return nil }
        return playback
    }

    var body: some View {
        Group {
            if let previewStyle, previewStyle != .partyPopper {
                let previewInk = CompletionStampColor.availableHex(stampInk, hasPremium: celebrations.hasPremium)
                CompletionStampStill(style: previewStyle, inkHex: previewInk)
                    .rotationEffect(.degrees(previewStyle.previewTiltDegrees))
                    .scaleEffect(previewStyle == .snowmanStamp ? 0.75 : 1)
                    .shadow(color: .black.opacity(previewStyle == .snowmanStamp ? 0.18 : 0), radius: 1, y: 1)
                    .id("\(previewStyle.rawValue)-\(previewInk)")
                    .frame(width: fontSize * 2.3, height: fontSize * 2.3)
            } else {
                Text(icon)
                    .font(.system(size: fontSize))
            }
        }
            .opacity(playback == nil && !hidesEmojiAfterCompletion ? 1 : 0)
            .overlay {
                if let playback {
                    CompletionLottieView(playback: playback) {
                        finishedPlaybackID = playback.id
                        onPlaybackFinished?()
                    }
                    .rotationEffect(.degrees(playback.tiltDegrees))
                    .scaleEffect(playback.style == .snowmanStamp ? 0.75 : 1)
                    .shadow(color: .black.opacity(playback.style == .snowmanStamp ? 0.18 : 0), radius: 1, y: 1)
                    // Both compositions allow overflow during their approach or burst.
                    .frame(width: fontSize * 2.3, height: fontSize * 2.3)
                    .offset(x: playback.style == .partyPopper ? fontSize * 0.2 : 0,
                            y: playback.style == .partyPopper ? -fontSize * 0.09 : 0)
                    .id(playback.id)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(previewStyle?.title ?? icon)
            .transaction { $0.animation = nil }
    }
}

/// The settled stamp stays visible between settings previews.
private struct CompletionStampStill: UIViewRepresentable {
    let style: CompletionAnimationStyle
    let inkHex: String
    func makeUIView(context: Context) -> LottieAnimationView {
        let view = LottieAnimationView(
            animation: LottieAnimation.named(style.assetName),
            configuration: LottieConfiguration(renderingEngine: .mainThread)
        )
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = false
        CompletionStampColor.apply(to: view, style: style, hex: inkHex)
        view.currentProgress = 1
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ uiView: LottieAnimationView, context: Context) {}
}

private struct CompletionLottieView: UIViewRepresentable {
    let playback: EventCompletionCelebrations.Playback
    let onFinished: () -> Void
    private static let animations: [CompletionAnimationStyle: LottieAnimation] =
        Dictionary(uniqueKeysWithValues: CompletionAnimationStyle.allCases.compactMap { style in
            LottieAnimation.named(style.assetName).map { (style, $0) }
        })

    func makeUIView(context: Context) -> LottieAnimationView {
        let animation = Self.animations[playback.style]
        let view = LottieAnimationView(
            animation: animation,
            configuration: LottieConfiguration(renderingEngine: .mainThread)
        )
        view.contentMode = .scaleAspectFit
        view.backgroundBehavior = .stop
        view.isUserInteractionEnabled = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        CompletionStampColor.apply(to: view, style: playback.style, hex: playback.inkHex)
        guard animation != nil else {
            DispatchQueue.main.async(execute: onFinished)
            return view
        }
        let progress = min(1, max(0, Date().timeIntervalSince(playback.startedAt) / playback.style.duration))
        view.play(fromProgress: progress, toProgress: 1, loopMode: .playOnce) { finished in
            guard finished else { return }
            DispatchQueue.main.async(execute: onFinished)
        }
        return view
    }

    func updateUIView(_ uiView: LottieAnimationView, context: Context) {}

    static func dismantleUIView(_ uiView: LottieAnimationView, coordinator: ()) {
        uiView.stop()
    }
}

/// One saved ink for both stamp styles, snapshotted at the start of each celebration.
enum CompletionStampColor {
    static let preferenceKey = "CompletionStampColor.v1"
    static let defaultHex = "FF4D53"
    static let customKey = "CompletionStampCustomColor.v1"
    static let presets = [defaultHex, "84D8FF", "C696FA", "FFACFF", "FFAB2F"]
    static let names = ["Red", "Blue", "Purple", "Pink", "Orange"]
    private static let legacyPresets = ["FF4D53", "C696FA", "FFACFF", "84D8FF", "FFAB2F"]
    static let previousPresets = ["FF8D8F", "C8B1F0", "F9D0FF", "BADEFB", "FFBC69"]
    static func migratePalette(in defaults: UserDefaults = .standard) {
        migrateLegacyPresets(in: defaults)
        guard defaults.string(forKey: customKey) == nil else { return }
        let selected = defaults.string(forKey: preferenceKey) ?? defaultHex
        let legacy = (defaults.string(forKey: "CompletionStampPalette.v2") ?? "").split(separator: ",").map(String.init)
        let custom = ([selected] + legacy).map(normalized).first { !presets.contains($0) }
        defaults.set(custom ?? "34C759", forKey: customKey)
    }

    private static func migrateLegacyPresets(in defaults: UserDefaults) {
        guard defaults.string(forKey: "CompletionStampPalette.v2") == nil else { return }
        let saved = (defaults.string(forKey: "CompletionStampPalette.v1") ?? "").split(separator: ",").map(String.init)
        let previous = saved.count == 5 ? saved.map(normalized) : previousPresets
        let updated = previous.enumerated().map { index, hex in hex == previousPresets[index] ? legacyPresets[index] : hex }
        defaults.set(updated.joined(separator: ","), forKey: "CompletionStampPalette.v2")
        if let selected = defaults.string(forKey: preferenceKey), let index = previousPresets.firstIndex(of: selected.uppercased()), previous[index] == previousPresets[index] {
            defaults.set(legacyPresets[index], forKey: preferenceKey)
        }
    }
    static func availableHex(_ value: String, hasPremium: Bool) -> String {
        let hex = normalized(value)
        return hasPremium || presets.prefix(2).contains(hex) ? hex : defaultHex
    }

    static func selectedHex(hasPremium: Bool, in defaults: UserDefaults = .standard) -> String {
        availableHex(defaults.string(forKey: preferenceKey) ?? defaultHex, hasPremium: hasPremium)
    }

    static func normalized(_ value: String) -> String {
        let hex = value.uppercased()
        return hex.count == 6 && hex.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) } ? hex : defaultHex
    }
    static func apply(to view: LottieAnimationView, style: CompletionAnimationStyle, hex: String) {
        let color = normalized(hex)
        if style == .catStamp {
            view.imageProvider = CompletionCatImageProvider(color: UIColor(Color(hex: color)))
        } else if style == .snowmanStamp {
            let value = UInt32(color, radix: 16)!
            let channels = [Double((value >> 16) & 255) / 255, Double((value >> 8) & 255) / 255, Double(value & 255) / 255]
            let maximum = channels.max()!, minimum = channels.min()!
            let saturation = maximum > 0 ? (maximum - minimum) / maximum : 0
            let boost = saturation > 0 ? min(1, saturation * 1.35) / saturation : 1
            let brightness = maximum > 0 ? min(1, maximum * 1.1) / maximum : 1
            let vibrant = channels.map { min(1, max(0, (maximum - (maximum - $0) * boost) * brightness)) }
            let accent = LottieColor(r: vibrant[0], g: vibrant[1], b: vibrant[2], a: 1)
            for part in ["top-hat", "carrot-nose"] {
                view.setValueProvider(ColorValueProvider(accent), keypath: AnimationKeypath(keypath: "Snowman stamp.\(part).Ink.Color"))
            }
        }
    }
}

private struct CompletionCatImageProvider: AnimationImageProvider {
    let color: UIColor
    func imageForAsset(asset: ImageAsset) -> CGImage? {
        guard let original = BundleImageProvider(bundle: .main, searchPath: nil).imageForAsset(asset: asset) else { return nil }
        let width = original.width, height = original.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        func drawMask(at rect: CGRect, tint: CGColor) {
            context.saveGState()
            context.clip(to: rect, mask: original)
            context.setFillColor(tint)
            context.fill(bounds)
            context.restoreGState()
        }

        // About one point at the cat's resting size in the event grid.
        let radius: CGFloat = 40
        for step in 0..<12 {
            let angle = CGFloat(step) * .pi / 6
            drawMask(at: bounds.offsetBy(dx: radius * cos(angle), dy: radius * sin(angle)), tint: UIColor.black.cgColor)
        }
        drawMask(at: bounds, tint: color.cgColor)
        return context.makeImage()
    }
}

struct CompletionStampColorPicker: View {
    private let swatchSize: CGFloat = 34
    @ObservedObject var viewModel: ContentViewModel
    @AppStorage(CompletionStampColor.preferenceKey) private var ink = CompletionStampColor.defaultHex
    @AppStorage(CompletionStampColor.customKey) private var custom = "34C759"

    private var selected: String {
        CompletionStampColor.availableHex(ink, hasPremium: viewModel.isSubscriptionActive)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CompletionStampColor.presets.indices, id: \.self) { index in
                swatch(CompletionStampColor.presets[index], name: CompletionStampColor.names[index], index: index)
            }
            if viewModel.isSubscriptionActive {
                customPicker
            } else {
                swatch(custom, name: "Custom", index: CompletionStampColor.presets.count, isCustom: true)
            }
        }
    }

    private var customPicker: some View {
        let active = selected == custom && !CompletionStampColor.presets.contains(custom)
        return ColorPicker("Custom stamp color", selection: Binding(
            get: { Color(hex: custom) },
            set: { color in
                guard viewModel.isSubscriptionActive else { return }
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: nil) else { return }
                let hex = [r, g, b].map {
                    String(format: "%02X", Int((min(1, max(0, $0)) * 255).rounded()))
                }.joined()
                custom = hex
                ink = hex
            }
        ), supportsOpacity: false)
        .labelsHidden()
        .frame(width: swatchSize, height: swatchSize)
        .clipShape(Circle())
        .overlay {
            Circle()
                .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red], center: .center))
                .overlay { Circle().fill(Color(hex: custom)).padding(4) }
                .allowsHitTesting(false)
        }
        .simultaneousGesture(TapGesture().onEnded { ink = custom })
        .frame(maxWidth: .infinity).frame(height: 44)
        .accessibilityIdentifier("completion-stamp-color-\(CompletionStampColor.presets.count)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func swatch(_ hex: String, name: String, index: Int, isCustom: Bool = false) -> some View {
        let locked = isCustom || (!viewModel.isSubscriptionActive && index >= 2)
        let active = !locked && selected == hex
        return Button {
            if locked {
                Task { await viewModel.showPaywallIfNeeded() }
            } else {
                HapticFeedback.soft()
                ink = hex
            }
        } label: {
            Circle().fill(Color(hex: hex)).frame(width: swatchSize, height: swatchSize)
                .overlay {
                    if active { Circle().stroke(Color.cPrimary, lineWidth: 1.5).padding(-2) }
                    if locked || active {
                        Image(systemName: isCustom ? "eyedropper" : (locked ? "lock.fill" : "checkmark"))
                            .font(.subheadline.bold()).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.55), radius: 1)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isCustom {
                        Image(systemName: "lock.fill")
                            .font(.caption2).foregroundStyle(.primary)
                            .padding(3).background(.background, in: Circle())
                            .offset(x: 3, y: 3)
                    }
                }
                .frame(maxWidth: .infinity).frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) stamp color")
        .accessibilityValue(locked ? "Premium, locked" : "#\(hex)")
        .accessibilityIdentifier("completion-stamp-color-\(index)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
