import AppKit

/// How a model names a point in an image.
public enum PointScale: Codable, Sendable, Hashable {
    case pixels
    /// Both sides run from 0 to this number, whatever the size of the image.
    case grid(Double)
    /// Pixels of a smaller copy, because the provider shrinks images whose longer side exceeds this length.
    case shrunk(Double)

    func pixel(_ point: CGPoint, width: Int, height: Int) -> CGPoint {
        switch self {
        case .pixels:
            return point
        case .grid(let end):
            return CGPoint(x: point.x / end * Double(width), y: point.y / end * Double(height))
        case .shrunk(let edge):
            let factor = max(1, Double(max(width, height)) / edge)
            return CGPoint(x: point.x * factor, y: point.y * factor)
        }
    }
}

/// What a model can do, found out with a pretend app and drawn pictures. The real screen is never sent.
public struct Calibration: Codable, Sendable, Equatable {
    public let callsTools: Bool
    /// `nil` when images were not tested.
    public let readsImages: Bool?
    /// `nil` when the model misses in every scale.
    public let scale: PointScale?
    /// The model hits only when the tools ask for a grid instead of pixels.
    public let asksForGrid: Bool
    /// Pictures in which the model hit the target, out of `pictures`.
    public let hits: Int
    public let date: Date

    public static let pictures = targets.count
    public var tools: [ToolSpec] { asksForGrid ? ToolSpec.grid : ToolSpec.all }

    init(callsTools: Bool, readsImages: Bool? = nil, scale: PointScale? = nil, asksForGrid: Bool = false, hits: Int = 0) {
        self.callsTools = callsTools
        self.readsImages = readsImages
        self.scale = scale
        self.asksForGrid = asksForGrid
        self.hits = hits
        date = Date()
    }

    /// Starts a new conversation for each attempt. `onPicture` gets the number of answered pictures.
    public static func run(
        images: Bool, onPicture: @Sendable (Int) async -> Void = { _ in },
        conversation: @Sendable ([ToolSpec]) -> any Conversation
    ) async throws -> Calibration {
        try await run(images: images, code: "\(Int.random(in: 1000...9999))", onPicture: onPicture, conversation: conversation)
    }

    /// `code` is the number in the first picture. A model that types it can read images.
    static func run(
        images: Bool, code: String, onPicture: @Sendable (Int) async -> Void = { _ in },
        conversation: @Sendable ([ToolSpec]) -> any Conversation
    ) async throws -> Calibration {
        let first = try await attempt(conversation(ToolSpec.all), images, code, asksForGrid: false, onPicture)
        guard first.readsImages == true, first.scale == nil else { return first }
        let second = try await attempt(conversation(ToolSpec.grid), images, code, asksForGrid: true, onPicture)
        return second.scale == nil ? first : second
    }

    private static func attempt(
        _ conversation: any Conversation, _ images: Bool, _ code: String, asksForGrid: Bool,
        _ onPicture: @Sendable (Int) async -> Void
    ) async throws -> Calibration {
        var hasRead = false, hasTyped = false, wasReminded = false, callsTools = false
        var answers: [CGPoint] = []

        func state() -> ToolOutput {
            let title = "Calibration, window \"Calibration\"\n", window = "1 Window \"Calibration\""
            guard images else { return ToolOutput(text: title + window + "\n2 Button \"Start\"") }
            let target = targets[answers.count]
            return ToolOutput(
                text: title + "Screenshot: \(target.width) x \(target.height) pixels\n" + window,
                jpeg: target.draw(code: answers.isEmpty ? code : nil)
            )
        }

        await onPicture(0)
        await conversation.addUser(images ? taskWithImages : taskWithoutImages)
        for _ in 0..<(pictures + 6) {
            try Task.checkCancellation()
            let reply: ModelReply
            do {
                reply = try await conversation.next()
            } catch let error as ModelError where images && hasRead && answers.isEmpty && error.isAboutTheRequest {
                // The request without a picture has just worked.
                return Calibration(callsTools: true, readsImages: false)
            }
            if reply.calls.isEmpty {
                if wasReminded { break }
                wasReminded = true
                await conversation.addUser("The test is not finished. Go on with the tools.")
                continue
            }

            var results: [(call: ToolCall, output: ToolOutput)] = []
            var hasClicked = false
            for call in reply.calls {
                switch call.name {
                case "read_app" where !hasClicked:
                    hasRead = true
                    callsTools = callsTools || images
                    results.append((call, state()))
                case "type_text" where images && hasRead:
                    hasTyped = hasTyped || call.arguments?["text"]?.string?.contains(code) == true
                    results.append((call, ToolOutput(text: "Typed.")))
                case "click" where !images && hasRead && call.arguments?["element"]?.int == 2:
                    return Calibration(callsTools: true)
                case "click" where images && hasRead && !hasClicked:
                    guard let x = call.arguments?["x"]?.double, let y = call.arguments?["y"]?.double else {
                        results.append((call, .failure("Give both x and y.")))
                        continue
                    }
                    hasClicked = true
                    answers.append(CGPoint(x: x, y: y))
                    await onPicture(answers.count)
                    results.append((call, answers.count == pictures ? ToolOutput(text: "The test is finished.") : state()))
                default:
                    results.append((call, .failure("Not possible right now. Follow the steps of the test.")))
                }
            }
            if answers.count == pictures { break }
            await conversation.addResults(results)
        }
        guard images else { return Calibration(callsTools: false) }
        let found = scale(of: answers)
        return Calibration(
            callsTools: callsTools, readsImages: hasTyped || found != nil, scale: found?.scale,
            asksForGrid: asksForGrid, hits: found?.hits ?? 0
        )
    }

    private static let taskWithImages = """
        This is a test with the app Calibration. Its window shows a red circle.
        1. Call read_app for the app Calibration.
        2. Type the number you see in the screenshot with type_text.
        3. Click the centre of the red circle with x and y. It has no element number.
        After every click the circle is somewhere else and you get a new screenshot. Go on clicking it, one click at \
        a time, until the app says that the test is finished. Do not ask anything.
        """
    private static let taskWithoutImages = """
        This is a test with the app Calibration. Call read_app for the app Calibration, then click the button Start.
        """

    // MARK: - Finding the scale

    /// The scale comes from these pictures. The others check it. One miss in total is fine.
    private static let learned = 4

    static func scale(of answers: [CGPoint]) -> (scale: PointScale, hits: Int)? {
        guard answers.count == pictures else { return nil }
        let pairs = Array(zip(answers, targets))
        func hits(_ scale: PointScale, _ pairs: some Sequence<(CGPoint, Target)>) -> Int {
            pairs.count { answer, target in
                let point = scale.pixel(answer, width: target.width, height: target.height)
                return hypot(point.x - target.x, point.y - target.y) <= target.radius
            }
        }

        var candidates: [PointScale] = [.pixels, .grid(1000), .grid(1), .grid(100)]
        let first = pairs.prefix(learned)
        // Other scales show in the ratio between the answers and the real positions.
        let ends = first.flatMap { answer, target in
            [answer.x / target.x * Double(target.width), answer.y / target.y * Double(target.height)]
        }
        let edges = first.flatMap { answer, target in
            [answer.x / target.x, answer.y / target.y].filter { $0 < 0.97 }
                .map { $0 * Double(max(target.width, target.height)) }
        }
        if let end = median(ends), end > 0 { candidates.append(.grid(end)) }
        if let edge = median(edges), edge > 0 { candidates.append(.shrunk(edge)) }

        var best = (scale: PointScale.pixels, hits: 0)
        for scale in candidates {
            let count = hits(scale, first)
            if count > best.hits { best = (scale, count) }
        }
        best.hits += hits(best.scale, pairs.dropFirst(learned))
        return best.hits >= pictures - 1 ? best : nil
    }

    private static func median(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }

    // MARK: - Pictures

    /// A red circle in a picture as large as a real screenshot.
    struct Target {
        let width: Int, height: Int
        let x: Double, y: Double

        init(_ width: Int, _ height: Int, _ x: Double, _ y: Double) {
            self.width = width
            self.height = height
            self.x = x * Double(width)
            self.y = y * Double(height)
        }

        var radius: Double { Double(max(width, height)) / 28 }

        func draw(code: String?) -> Data? {
            let (w, h) = (Double(width), Double(height))
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                )
            else { return nil }
            func fill(_ red: Double, _ green: Double, _ blue: Double) {
                context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
            }
            // The origin of the context is at the bottom left.
            func box(_ x: Double, _ y: Double, _ side: Double) -> CGRect {
                CGRect(x: x - side, y: h - y - side, width: side * 2, height: side * 2)
            }
            fill(0.96, 0.96, 0.96)
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            fill(0.85, 0.85, 0.87)
            context.fill(CGRect(x: 0, y: h - 36, width: w, height: 36))
            fill(0.15, 0.35, 0.9)
            context.fill(box(w - x, h - y, radius))
            fill(0.1, 0.6, 0.25)
            context.fill(box(w - x, y, radius))
            fill(0.9, 0.1, 0.1)
            context.fillEllipse(in: box(x, y, radius))
            if let code {
                let font = CTFontCreateWithName("Helvetica" as CFString, 56, nil)
                let text = NSAttributedString(string: code, attributes: [.font: font, .foregroundColor: NSColor.black])
                context.textPosition = CGPoint(x: 40, y: h - 120)
                CTLineDraw(CTLineCreateWithAttributedString(text), context)
            }
            return context.makeImage().flatMap(Screenshot.encode)
        }
    }

    /// Different sizes and proportions, otherwise pixels and other scales look the same.
    static let targets = [
        Target(1180, 760, 0.72, 0.31), Target(640, 1000, 0.28, 0.66), Target(1400, 620, 0.55, 0.78),
        Target(820, 520, 0.86, 0.52), Target(500, 700, 0.41, 0.87), Target(1288, 860, 0.17, 0.44),
    ]
}
