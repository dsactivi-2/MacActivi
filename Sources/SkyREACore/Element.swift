import ApplicationServices
import Foundation

/// Accessibility element with value semantics, usable as a dictionary key.
struct Element: Hashable {
    let ref: AXUIElement

    static func == (left: Element, right: Element) -> Bool { CFEqual(left.ref, right.ref) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(ref)) }

    static func app(_ pid: pid_t) -> Element {
        Element(ref: AXUIElementCreateApplication(pid))
    }

    func value(_ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(ref, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    /// Reads several attributes in one round trip.
    func values(_ attributes: [String]) -> [String: CFTypeRef] {
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(ref, attributes as CFArray, [], &result) == .success,
            let list = result as? [CFTypeRef], list.count == attributes.count
        else { return [:] }
        var output: [String: CFTypeRef] = [:]
        for (name, value) in zip(attributes, list) {
            if CFGetTypeID(value) == CFNullGetTypeID() { continue }
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { continue }
            output[name] = value
        }
        return output
    }

    func string(_ attribute: String) -> String? { value(attribute) as? String }
    func bool(_ attribute: String) -> Bool { (value(attribute) as? Bool) ?? false }

    func element(_ attribute: String) -> Element? {
        guard let value = value(attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return Element(ref: value as! AXUIElement)
    }

    func elements(_ attribute: String) -> [Element] {
        Self.list(value(attribute))
    }

    static func list(_ value: CFTypeRef?) -> [Element] {
        guard let array = value as? [CFTypeRef] else { return [] }
        return array.compactMap {
            CFGetTypeID($0) == AXUIElementGetTypeID() ? Element(ref: $0 as! AXUIElement) : nil
        }
    }

    var role: String { string(kAXRoleAttribute) ?? "" }
    var isSecure: Bool { string(kAXSubroleAttribute) == kAXSecureTextFieldSubrole as String }

    var frame: CGRect? {
        let values = values([kAXPositionAttribute, kAXSizeAttribute])
        return Self.frame(position: values[kAXPositionAttribute], size: values[kAXSizeAttribute])
    }

    static func frame(position: CFTypeRef?, size: CFTypeRef?) -> CGRect? {
        guard let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
            CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
            AXValueGetValue(size as! AXValue, .cgSize, &extent)
        else { return nil }
        return CGRect(origin: origin, size: extent)
    }

    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(ref, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(ref, action as CFString)
    }

    @discardableResult
    func set(_ attribute: String, _ value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(ref, attribute as CFString, value)
    }

    func isSettable(_ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(ref, attribute as CFString, &settable) == .success && settable.boolValue
    }

    /// Nearest element with this role, starting at the element itself.
    func ancestor(role: String) -> Element? {
        var current: Element? = self
        for _ in 0..<40 {
            guard let element = current else { return nil }
            if element.role == role { return element }
            current = element.element(kAXParentAttribute)
        }
        return nil
    }
}
