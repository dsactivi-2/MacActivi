import Foundation

/// Fixed list of targets the agent never reads or controls.
public struct Policy: Sendable {
    public static let ownBundleID = "io.activi.macactivi"
    /// SkY-REA, as the app was called until version 1.0. It could be used to change the settings of this one.
    private static let formerBundleID = "local.skyrea.app"

    public struct Block: Sendable {
        /// For the model.
        let message: String
        /// For the user.
        let notice: String
    }

    public var allowTerminals: Bool

    public init(allowTerminals: Bool = false) {
        self.allowTerminals = allowTerminals
    }

    private static let secrets = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.1password.", "com.agilebits.",
        "com.bitwarden.", "com.dashlane.", "com.lastpass.", "com.nordsec.nordpass", "me.proton.pass",
        "org.keepassxc.", "in.sinew.enpass", "com.markmcguill.strongbox",
    ]
    private static let system = [
        "com.apple.securityagent", "com.apple.localauthentication", "com.apple.usernotificationcenter",
        "com.apple.loginwindow", "com.apple.coreservices.uiagent",
    ]
    private static let terminals = [
        "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.", "net.kovidgoyal.kitty",
        "com.github.wez.wezterm", "com.mitchellh.ghostty", "org.alacritty", "io.alacritty",
        "co.zeit.hyper", "com.raphaelamorim.rio", "dev.commandline.waveterm", "org.tabby",
    ]

    /// Returns the reason when the app is off limits.
    public func block(bundleID: String?) -> Block? {
        guard let id = bundleID?.lowercased() else { return nil }
        func matches(_ list: [String]) -> Bool { list.contains { id.hasPrefix($0) } }

        if id == Self.ownBundleID || id == Self.formerBundleID {
            return Block(message: "MacActivi does not control itself.", notice: "MacActivi bedient sich nicht selbst.")
        }
        if matches(Self.secrets) {
            return Block(message: "Password managers are blocked.", notice: "Passwort-Manager sind gesperrt.")
        }
        if matches(Self.system) {
            return Block(
                message: "System security dialogs are blocked. The user has to handle them.",
                notice: "Sicherheitsdialoge von macOS sind gesperrt. Bitte selbst bestätigen."
            )
        }
        if !allowTerminals, matches(Self.terminals) {
            return Block(
                message: "Terminal apps are blocked. The user can allow them in the MacActivi settings.",
                notice: "Terminal-Apps sind gesperrt. Du kannst sie in den Einstellungen freigeben."
            )
        }
        return nil
    }
}
