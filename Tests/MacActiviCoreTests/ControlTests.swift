import CoreGraphics
import Foundation
import Testing
@testable import MacActiviCore

@Suite struct ControlTests {
    @Test(arguments: [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.bitwarden.desktop",
        "com.apple.SecurityAgent", "com.apple.Terminal", "com.googlecode.iterm2", "org.tabby",
        Policy.ownBundleID, "local.skyrea.app",
    ])
    func blocksSensitiveApps(id: String) {
        #expect(Policy().block(bundleID: id) != nil)
    }

    @Test func allowsEverythingElse() {
        #expect(Policy().block(bundleID: "com.apple.Notes") == nil)
        #expect(Policy(allowTerminals: true).block(bundleID: "com.apple.Terminal") == nil)
        #expect(Policy(allowTerminals: true).block(bundleID: "com.apple.Passwords") != nil)
    }

    private func lines(_ texts: [Int: String]) -> [TreeLine] {
        texts.sorted { $0.key < $1.key }.map { TreeLine(id: $0.key, parent: nil, depth: 0, text: $0.value) }
    }

    @Test func treeDifference() {
        let old = lines(Dictionary(uniqueKeysWithValues: (1...30).map { ($0, "Row \($0)") }))
        var changed = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0.text) })
        changed[4] = nil
        changed[5] = nil
        changed[7] = "Row seven"
        changed[31] = "Button \"Neu\""
        #expect(Tree.difference(from: old, to: lines(changed)) == "~ 7 Row seven\n+ 31 Button \"Neu\"\n- gone: 4-5")
        #expect(Tree.difference(from: old, to: old) == "No visible change.")
        #expect(Tree.difference(from: [], to: old) == nil)
        #expect(Tree.difference(from: old, to: lines(Dictionary(uniqueKeysWithValues: (50...80).map { ($0, "x") }))) == nil)
    }

    @Test(arguments: [(3024, 1964), (5120, 2880), (800, 600), (600, 4000), (1568, 1568)])
    func screenshotsFitEveryModel(width: Int, height: Int) {
        let size = ImageSize.fit(width: width, height: height)
        #expect(max(size.width, size.height) <= 1568)
        #expect(((size.width + 27) / 28) * ((size.height + 27) / 28) <= 1568)
        #expect(abs(Double(size.width) / Double(size.height) - Double(width) / Double(height)) < 0.02)
    }

    @Test func screenshotPointsMapBackToTheScreen() {
        let shot = Shot(frame: CGRect(x: 100, y: 50, width: 800, height: 600), width: 1600, height: 1200)
        #expect(shot.screenPoint(x: 800, y: 600) == CGPoint(x: 500, y: 350))
        #expect(shot.screenPoint(x: 1601, y: 0) == nil)
    }

    @Test func shortcuts() {
        let layout: [Character: KeyPress] = [
            "s": KeyPress(code: 1, flags: []), "S": KeyPress(code: 1, flags: .maskShift),
            "+": KeyPress(code: 30, flags: []), "@": KeyPress(code: 37, flags: .maskAlternate),
        ]
        #expect(Keys.parse("cmd+s", layout: layout) == KeyPress(code: 1, flags: .maskCommand))
        #expect(Keys.parse("Cmd+Shift+S", layout: layout) == KeyPress(code: 1, flags: [.maskCommand, .maskShift]))
        #expect(Keys.parse("cmd++", layout: layout) == KeyPress(code: 30, flags: .maskCommand))
        #expect(Keys.parse("@", layout: layout) == KeyPress(code: 37, flags: .maskAlternate))
        #expect(Keys.parse("Return", layout: [:])?.code == 36)
        #expect(Keys.parse("Page_Down", layout: [:])?.code == 121)
        #expect(Keys.parse("hyper+s", layout: layout) == nil)
        #expect(Keys.parse("", layout: layout) == nil)
    }

    @Test func currentKeyboardLayoutIsReadable() async {
        let layout = await Keys.currentLayout()
        #expect(layout["a"] != nil && layout["1"] != nil)
    }

    @Test func textSelectionNeedsOneMatch() throws {
        let text = "Ä eins, zwei, eins"
        #expect(try Computer.range(of: "zwei", before: "", after: "", in: text) == NSRange(location: 8, length: 4))
        #expect(try Computer.range(of: "eins", before: "zwei, ", after: "", in: text) == NSRange(location: 14, length: 4))
        #expect(throws: ToolError.self) { try Computer.range(of: "eins", before: "", after: "", in: text) }
        #expect(throws: ToolError.self) { try Computer.range(of: "drei", before: "", after: "", in: text) }
    }
}
