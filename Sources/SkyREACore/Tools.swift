import Foundation

public struct ToolCall: Sendable, Hashable {
    public let id: String
    public let name: String
    /// `nil` when the model sent arguments that are not a JSON object.
    public let arguments: JSON?

    public init(id: String, name: String, arguments: JSON?) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }
}

public struct ToolOutput: Sendable {
    public var text: String
    public var jpeg: Data?
    public var isError: Bool
    /// What the user should know about a failure. `text` is meant for the model.
    public var notice: String?

    public init(text: String, jpeg: Data? = nil, isError: Bool = false, notice: String? = nil) {
        self.text = text
        self.jpeg = jpeg
        self.isError = isError
        self.notice = notice
    }

    public static func failure(_ message: String, notice: String? = nil) -> ToolOutput {
        ToolOutput(text: message, isError: true, notice: notice)
    }
}

public struct ToolSpec: Sendable {
    public let name: String
    public let description: String
    public let schema: JSON

    init(_ name: String, _ description: String, _ properties: [String: JSON], required: [String] = []) {
        self.name = name
        self.description = description
        schema = [
            "type": "object",
            "properties": .object(properties),
            "required": .array(required.map(JSON.string)),
            "additionalProperties": false,
        ]
    }

    private static func text(_ description: String) -> JSON {
        ["type": "string", "description": .string(description)]
    }

    private static func number(_ description: String) -> JSON {
        ["type": "number", "description": .string(description)]
    }

    private static func choice(_ description: String, _ values: [String]) -> JSON {
        ["type": "string", "description": .string(description), "enum": .array(values.map(JSON.string))]
    }

    /// Some models hit much better when they are asked for a position between 0 and 1000 instead of pixels.
    public static let grid = specs(
        horizontal: "horizontal position in the screenshot, from 0 at the left edge to 1000 at the right edge",
        vertical: "vertical position in the screenshot, from 0 at the top edge to 1000 at the bottom edge"
    )
    public static let all = specs(
        horizontal: "horizontal pixel in the screenshot", vertical: "vertical pixel in the screenshot"
    )

    private static let app = text("App name, bundle identifier or path of the .app")
    private static let element = number("Element number from the latest state of this app")

    private static func specs(horizontal: String, vertical: String) -> [ToolSpec] { [
        ToolSpec("list_apps", "List running apps and installed apps that can be opened.", [:]),
        ToolSpec(
            "read_app",
            "Open the app if needed and return its current window: numbered interface elements and a screenshot. "
                + "Call this before the first action in an app.",
            ["app": app], required: ["app"]
        ),
        ToolSpec(
            "click",
            "Click an element by number, or a point in the latest screenshot of the app. Prefer element numbers. "
                + "Clicking a menu lists its entries, which can then be clicked.",
            [
                "app": app, "element": element,
                "x": number("Point, \(horizontal)"),
                "y": number("Point, \(vertical)"),
                "button": choice("Mouse button, default left", ["left", "right"]),
                "count": number("Number of clicks, default 1"),
            ],
            required: ["app"]
        ),
        ToolSpec(
            "drag", "Drag with the left mouse button between two points in the latest screenshot.",
            [
                "app": app,
                "from_x": number("Start, \(horizontal)"), "from_y": number("Start, \(vertical)"),
                "to_x": number("End, \(horizontal)"), "to_y": number("End, \(vertical)"),
            ],
            required: ["app", "from_x", "from_y", "to_x", "to_y"]
        ),
        ToolSpec(
            "scroll", "Scroll inside an element, or inside the window when no element is given.",
            [
                "app": app, "element": element,
                "direction": choice("Direction", ["up", "down", "left", "right"]),
                "pages": number("Visible pages to scroll, default 1"),
            ],
            required: ["app", "direction"]
        ),
        ToolSpec(
            "type_text", "Type text into the focused field of the app. Click the field first.",
            ["app": app, "text": text("Text to type. A line break presses Return.")],
            required: ["app", "text"]
        ),
        ToolSpec(
            "press_key", "Press a key or shortcut, for example Return, Escape, cmd+s or shift+Tab.",
            ["app": app, "key": text("Key or shortcut")], required: ["app", "key"]
        ),
        ToolSpec(
            "set_value", "Replace the whole value of a text field, slider or similar element.",
            ["app": app, "element": element, "value": text("New value")],
            required: ["app", "element", "value"]
        ),
        ToolSpec(
            "select_text", "Select text inside a text element.",
            [
                "app": app, "element": element, "text": text("Exact text to select"),
                "before": text("Text directly before it, if it occurs more than once"),
                "after": text("Text directly after it, if it occurs more than once"),
            ],
            required: ["app", "element", "text"]
        ),
        ToolSpec(
            "run_action", "Run one of the extra actions listed for an element, such as ShowMenu.",
            ["app": app, "element": element, "action": text("Action name as listed")],
            required: ["app", "element", "action"]
        ),
        ToolSpec(
            "wait", "Wait for something to load, then return the state of the app.",
            ["app": app, "seconds": number("Seconds, 1 to 30")], required: ["app", "seconds"]
        ),
    ] }
}
