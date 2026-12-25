import Carbon.HIToolbox
import Foundation
import SkyREACore

struct Preferences: Codable, Equatable {
    struct Choice: Codable, Equatable {
        var model = ""
        var baseURL = ""
        var sendsScreenshots = true
    }

    enum Shortcut: String, Codable, CaseIterable, Identifiable {
        case optionSpace, controlSpace, controlOptionSpace, commandShiftSpace

        var id: String { rawValue }

        var title: String {
            switch self {
            case .optionSpace: "⌥ Leertaste"
            case .controlSpace: "⌃ Leertaste"
            case .controlOptionSpace: "⌃⌥ Leertaste"
            case .commandShiftSpace: "⇧⌘ Leertaste"
            }
        }

        var modifiers: Int {
            switch self {
            case .optionSpace: optionKey
            case .controlSpace: controlKey
            case .controlOptionSpace: controlKey | optionKey
            case .commandShiftSpace: cmdKey | shiftKey
            }
        }
    }

    var provider = Provider.local
    var choices: [String: Choice] = [:]
    var shortcut = Shortcut.optionSpace
    var language = "de-DE"
    var readsAloud = true
    var allowsTerminals = false
    var allowsMCP = false

    subscript(provider: Provider) -> Choice {
        get { choices[provider.rawValue] ?? Choice() }
        set { choices[provider.rawValue] = newValue }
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
