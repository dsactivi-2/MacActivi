import Foundation
import SkyREACore

struct Preferences: Codable, Equatable {
    struct Choice: Codable, Equatable {
        var model = ""
        var baseURL = ""
        var sendsScreenshots = true
    }

    var provider = Provider.local
    var choices: [String: Choice] = [:]
    var shortcut = Shortcut.standard
    /// Turns the spoken conversation on and off.
    var conversationShortcut: Shortcut?
    var stopShortcut = Shortcut.standardStop
    var language = "de-DE"
    var readsAloud = true
    var allowsTerminals = false
    var allowsMCP = false
    /// Test results by provider, server and model.
    var calibrations: [String: Calibration] = [:]

    init() {}

    init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        // Entries that an older version did not save keep their default, the others survive.
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? saved.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        provider = read(.provider, provider)
        choices = read(.choices, choices)
        shortcut = read(.shortcut, shortcut)
        conversationShortcut = try? saved.decodeIfPresent(Shortcut.self, forKey: .conversationShortcut)
        stopShortcut = read(.stopShortcut, stopShortcut)
        language = read(.language, language)
        readsAloud = read(.readsAloud, readsAloud)
        allowsTerminals = read(.allowsTerminals, allowsTerminals)
        allowsMCP = read(.allowsMCP, allowsMCP)
        calibrations = read(.calibrations, calibrations)
    }

    subscript(provider: Provider) -> Choice {
        get { choices[provider.rawValue] ?? Choice() }
        set { choices[provider.rawValue] = newValue }
    }

    private var calibrationKey: String {
        let choice = self[provider]
        return [provider.rawValue, choice.baseURL, choice.model].joined(separator: " ")
    }

    /// Test result of the chosen model. `nil` also when images are on now but were not tested.
    var calibration: Calibration? {
        get {
            let saved = calibrations[calibrationKey]
            return self[provider].sendsScreenshots && saved?.readsImages == nil ? nil : saved
        }
        set { calibrations[calibrationKey] = newValue }
    }

    subscript(action: ShortcutAction) -> Shortcut? {
        get {
            switch action {
            case .window: shortcut
            case .conversation: conversationShortcut
            case .stop: stopShortcut
            }
        }
        set {
            switch action {
            case .window: shortcut = newValue ?? .standard
            case .conversation: conversationShortcut = newValue
            // There is always a way to stop.
            case .stop: stopShortcut = newValue ?? .standardStop
            }
        }
    }

    private static let key = "preferences"

    static func load() -> Preferences {
        guard let data = UserDefaults.standard.data(forKey: key),
            let saved = try? JSONDecoder().decode(Preferences.self, from: data)
        else { return Preferences() }
        return saved
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

extension Calibration {
    /// Nothing the user has to know before using the model.
    var isComplete: Bool { callsTools && readsImages != false && (readsImages == nil || scale != nil) }

    var summary: String {
        if !callsTools { return "ruft keine Funktionen auf und kann deshalb keine Apps bedienen." }
        guard let readsImages else { return "bedient Apps. Bilder sind ausgeschaltet." }
        if !readsImages { return "kann keine Bilder lesen. Es arbeitet nur mit erkannten Elementen, ohne Screenshots." }
        guard let scale else {
            return "liest Bilder, trifft darin aber nicht genau genug. Es klickt deshalb nur auf erkannte Elemente."
        }
        let unit = switch scale {
        case .pixels: "Pixel"
        case .grid(let end): "Raster 0 bis \(end.formatted(.number.precision(.fractionLength(0)).grouping(.never)))"
        case .shrunk: "verkleinertes Bild"
        }
        return "ist kalibriert und trifft \(hits) von \(Self.pictures) Stellen im Bild (\(unit))."
    }
}
