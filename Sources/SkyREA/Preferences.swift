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
    }

    subscript(provider: Provider) -> Choice {
        get { choices[provider.rawValue] ?? Choice() }
        set { choices[provider.rawValue] = newValue }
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
