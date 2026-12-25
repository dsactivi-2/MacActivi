import ApplicationServices
import Foundation

/// Walks the accessibility tree of one app and turns it into numbered lines.
struct TreeReader {
    /// Keeps the number of an element stable across reads.
    var numbers: [Element: Int] = [:]
    private(set) var elements: [Int: Element] = [:]
    private var nextNumber = 1
    /// Menus whose entries are listed. They stay closed on screen.
    var openMenus: Set<Element> = []

    private static let maxLines = 900
    private static let maxDepth = 60
    private static let deadline: TimeInterval = 5

    private static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXSelectedAttribute,
        kAXPlaceholderValueAttribute, kAXHelpAttribute, kAXExpandedAttribute,
    ]
    private static let containers: Set<String> = [
        "AXGroup", "AXUnknown", "AXSplitGroup", "AXLayoutArea", "AXLayoutItem", "AXGenericElement", "AXCell",
        "AXSection", "AXList", "AXMenu",
    ]
    private static let skipped: Set<String> = ["AXScrollBar", "AXSplitter", "AXGrowArea", "AXRuler", "AXMatte"]
    /// Actions that a click covers or that add nothing.
    private static let plainActions: Set<String> = [
        "AXPress", "AXScrollToVisible", "AXShowDefaultUI", "AXShowAlternateUI", "AXRaise", "AXCancel",
    ]

    private struct Walk {
        var lines: [TreeLine] = []
        var focused: Element?
        var clip: CGRect?
        var isFront = false
        let end = Date().addingTimeInterval(TreeReader.deadline)
        var cut = false
        var used: Set<Int> = []
    }

    mutating func read(app: Element, window: Element?) -> (lines: [TreeLine], cut: Bool) {
        var walk = Walk()
        walk.focused = app.element(kAXFocusedUIElementAttribute)
        walk.isFront = app.bool(kAXFrontmostAttribute)
        if let window {
            walk.clip = window.frame
            visit(window, depth: 0, parent: nil, parentLabel: nil, walk: &walk)
        }
        walk.clip = nil
        if let bar = app.element(kAXMenuBarAttribute) {
            // The first entry is the Apple menu with restart and shut down. It stays out.
            for item in bar.elements(kAXChildrenAttribute).dropFirst() {
                let title = item.string(kAXTitleAttribute) ?? ""
                let number = number(for: item)
                walk.lines.append(TreeLine(id: number, parent: nil, depth: 0, text: "Menu \"\(title)\""))
                walk.used.insert(number)
                if openMenus.contains(item) || item.bool(kAXSelectedAttribute) {
                    for menu in item.elements(kAXChildrenAttribute) {
                        visit(menu, depth: 1, parent: number, parentLabel: nil, walk: &walk)
                    }
                }
            }
        }
        // Forget elements that are gone, so that stale numbers fail instead of hitting something else.
        elements = elements.filter { walk.used.contains($0.key) }
        numbers = numbers.filter { walk.used.contains($0.value) }
        return (walk.lines, walk.cut)
    }

    private mutating func number(for element: Element) -> Int {
        if let number = numbers[element] {
            elements[number] = element
            return number
        }
        let number = nextNumber
        nextNumber += 1
        numbers[element] = number
        elements[number] = element
        return number
    }

    private mutating func visit(
        _ element: Element, depth: Int, parent: Int?, parentLabel: String?, walk: inout Walk
    ) {
        guard walk.lines.count < Self.maxLines, depth < Self.maxDepth, Date() < walk.end else {
            walk.cut = true
            return
        }
        let values = element.values(Self.attributes)
        let role = values[kAXRoleAttribute] as? String ?? "AXUnknown"
        if Self.skipped.contains(role) { return }
        var children = Element.list(values[kAXChildrenAttribute])

        let frame = Element.frame(position: values[kAXPositionAttribute], size: values[kAXSizeAttribute])
        if let clip = walk.clip, let frame, frame.width > 0, frame.height > 0, !frame.intersects(clip) { return }

        let isFocused = element == walk.focused
        let secure = values[kAXSubroleAttribute] as? String == kAXSecureTextFieldSubrole as String
        var label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute, kAXHelpAttribute]
            .lazy.compactMap { values[$0] as? String }.first { !$0.isEmpty }
        var content = secure ? nil : Self.describe(values[kAXValueAttribute])
        if role == "AXStaticText", content != nil {
            label = content
            content = nil
        }
        if role == "AXStaticText", label == nil || label == parentLabel { return }
        // Window buttons and icon buttons often have no name of their own.
        if role == "AXButton", label == nil { label = element.string(kAXRoleDescriptionAttribute) }

        var childDepth = depth
        var childParent = parent
        if !(Self.containers.contains(role) && label == nil && !isFocused) {
            let number = number(for: element)
            var text = role.hasPrefix("AX") ? String(role.dropFirst(2)) : role
            if let label { text += " \"\(Self.shorten(label, 300))\"" }
            if secure { text += " password" }
            if let content, content != label { text += " value=\"\(Self.shorten(content, 1500))\"" }
            let isMenuItem = role == "AXMenuItem"
            // Apps in the background report most of their menu entries as disabled.
            if values[kAXEnabledAttribute] as? Bool == false, walk.isFront || !isMenuItem { text += " disabled" }
            if values[kAXSelectedAttribute] as? Bool == true { text += " selected" }
            if !isMenuItem, let expanded = values[kAXExpandedAttribute] as? Bool { text += expanded ? " expanded" : " collapsed" }
            if isFocused { text += " focused" }
            if isMenuItem {
                if label == nil { return }
                if values[kAXSelectedAttribute] as? Bool != true, !openMenus.contains(element), !children.isEmpty {
                    text += " (click to list its entries)"
                    children = []
                }
            }
            if role != "AXStaticText", !isMenuItem {
                let extra = element.actions.filter { !Self.plainActions.contains($0) && $0.hasPrefix("AX") }
                if !extra.isEmpty { text += " actions=" + extra.map { String($0.dropFirst(2)) }.joined(separator: ",") }
            }
            walk.lines.append(TreeLine(id: number, parent: parent, depth: depth, text: text))
            walk.used.insert(number)
            childDepth += 1
            childParent = number
        }

        if children.count > 50 {
            // Long tables report thousands of rows. Only the visible ones matter.
            for attribute in [kAXVisibleRowsAttribute, kAXVisibleChildrenAttribute] {
                let visible = element.elements(attribute)
                if !visible.isEmpty {
                    children = visible
                    break
                }
            }
        }
        for child in children {
            visit(child, depth: childDepth, parent: childParent, parentLabel: label ?? parentLabel, walk: &walk)
        }
    }

    private static func describe(_ value: CFTypeRef?) -> String? {
        if let text = value as? String { return text.isEmpty ? nil : text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    static func shorten(_ text: String, _ limit: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\"", with: "'")
        return flat.count > limit ? flat.prefix(limit) + "… (\(flat.count) characters)" : flat
    }
}
