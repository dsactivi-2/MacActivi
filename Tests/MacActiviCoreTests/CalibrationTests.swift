import AppKit
import Testing
@testable import MacActiviCore

/// Pretends to be a model that sees everything and answers with `point`.
private actor Model: Conversation {
    typealias Point = @Sendable (Calibration.Target) -> CGPoint
    private let tools: [ToolSpec]
    private let point: Point
    private let number: String
    private let imageError: ModelError?
    private var step = 0

    init(_ tools: [ToolSpec], number: String = "", imageError: ModelError? = nil, _ point: @escaping Point) {
        self.tools = tools
        self.number = number
        self.imageError = imageError
        self.point = point
    }

    func addUser(_ text: String) {}
    func addResults(_ results: [(call: ToolCall, output: ToolOutput)]) {}
    func next() throws -> ModelReply {
        defer { step += 1 }
        if step > 0, let imageError { throw imageError }
        return switch step {
        case 0: use("read_app", [:])
        case 1: use("type_text", ["text": .string(number)])
        default: click(point(Calibration.targets[min(step, Calibration.pictures + 1) - 2]))
        }
    }

    private func click(_ point: CGPoint) -> ModelReply { use("click", ["x": .number(point.x), "y": .number(point.y)]) }
    private func use(_ name: String, _ arguments: JSON) -> ModelReply {
        ModelReply(text: "", calls: [ToolCall(id: "\(step)", name: name, arguments: arguments)], history: [])
    }
}

private actor Silent: Conversation {
    func addUser(_ text: String) {}
    func addResults(_ results: [(call: ToolCall, output: ToolOutput)]) {}
    func next() -> ModelReply { ModelReply(text: "Das kann ich nicht.", calls: [], history: []) }
}

@Suite struct CalibrationTests {
    private func calibrate(_ point: @escaping Model.Point) async throws -> Calibration {
        try await Calibration.run(images: true) { Model($0, point) }
    }

    @Test func findsPixels() async throws {
        let result = try await calibrate { CGPoint(x: $0.x + 6, y: $0.y - 6) }
        #expect(result.scale == .pixels)
        #expect(result.hits == 6)
        #expect(result.callsTools && result.readsImages == true && !result.asksForGrid)
    }

    @Test(arguments: [1000.0, 1, 100])
    func findsCommonGrids(end: Double) async throws {
        let result = try await calibrate { CGPoint(x: $0.x / Double($0.width) * end, y: $0.y / Double($0.height) * end) }
        #expect(result.scale == .grid(end))
        #expect(result.hits == 6)
    }

    @Test func findsOtherScales() async throws {
        let grid = try await calibrate { CGPoint(x: $0.x / Double($0.width) * 640, y: $0.y / Double($0.height) * 640) }
        guard case .grid(let end) = grid.scale else { Issue.record("\(grid)"); return }
        #expect(abs(end - 640) < 0.01)

        let shrunk = try await calibrate { target in
            let factor = min(1, 768 / Double(max(target.width, target.height)))
            return CGPoint(x: target.x * factor, y: target.y * factor)
        }
        guard case .shrunk(let edge) = shrunk.scale else { Issue.record("\(shrunk)"); return }
        #expect(abs(edge - 768) < 0.01)
    }

    @Test func oneMissIsFineTwoAreNot() async throws {
        let one = try await calibrate { $0.width == 1400 ? .zero : CGPoint(x: $0.x, y: $0.y) }
        #expect(one.scale == .pixels && one.hits == 5)
        let two = try await calibrate { [1400, 500].contains($0.width) ? .zero : CGPoint(x: $0.x, y: $0.y) }
        #expect(two.scale == nil && two.hits == 0)
    }

    @Test func scaleHasToHoldForThePicturesThatCheckIt() async throws {
        // Right in the first four, then in another scale.
        let result = try await calibrate {
            [500, 1288].contains($0.width) ? CGPoint(x: $0.x / 2, y: $0.y / 2) : CGPoint(x: $0.x, y: $0.y)
        }
        #expect(result.scale == nil)
    }

    @Test func asksForAGridWhenPixelsFail() async throws {
        let result = try await Calibration.run(images: true, code: "4071") { tools in
            let isGrid = tools.contains { $0.schema["properties"]?["x"]?["description"]?.string?.contains("1000") == true }
            return Model(tools, number: "4071") {
                isGrid ? CGPoint(x: $0.x / Double($0.width) * 1000, y: $0.y / Double($0.height) * 1000) : CGPoint(x: 3, y: 3)
            }
        }
        #expect(result.scale == .grid(1000) && result.asksForGrid)
        #expect(result.tools.map(\.name) == ToolSpec.all.map(\.name))
    }

    @Test func modelThatReadsButNeverHits() async throws {
        let result = try await Calibration.run(images: true, code: "4071") { Model($0, number: "Es ist 4071.") { _ in .zero } }
        #expect(result.callsTools && result.readsImages == true && result.scale == nil)
    }

    @Test func modelWithoutImages() async throws {
        let refused = ModelError("no images", status: 400)
        let result = try await Calibration.run(images: true) { Model($0, imageError: refused) { _ in .zero } }
        #expect(result.callsTools && result.readsImages == false && result.scale == nil)
    }

    @Test(arguments: [401, 410, 429, 503])
    func problemsOfTheServerAreNoResult(status: Int) async {
        let error = await #expect(throws: ModelError.self) {
            try await Calibration.run(images: true) { Model($0, imageError: ModelError("x", status: status)) { _ in .zero } }
        }
        #expect(error?.status == status)
    }

    @Test func withoutImagesOneToolIsEnough() async throws {
        let result = try await Calibration.run(images: false) { Model($0) { _ in .zero } }
        #expect(result.callsTools && result.readsImages == nil)
    }

    @Test func modelWithoutTools() async throws {
        let result = try await Calibration.run(images: true) { _ in Silent() }
        #expect(!result.callsTools)
        let text = try await Calibration.run(images: false) { _ in Silent() }
        #expect(!text.callsTools && text.readsImages == nil)
    }

    @Test func picturesShowTheTargetWhereItIsExpected() throws {
        for target in Calibration.targets {
            let image = try #require(target.draw(code: "4071").flatMap(NSBitmapImageRep.init(data:)))
            #expect(image.pixelsWide == target.width && image.pixelsHigh == target.height)
            // Larger ones would be shrunk by the providers.
            #expect(ImageSize.fit(width: target.width, height: target.height) == (target.width, target.height))
            let color = try #require(image.colorAt(x: Int(target.x), y: Int(target.y)))
            #expect(color.redComponent > 0.7 && color.greenComponent < 0.4 && color.blueComponent < 0.4)
        }
    }

    @Test func resultSurvivesSaving() throws {
        let saved = Calibration(callsTools: true, readsImages: true, scale: .grid(1000), asksForGrid: true, hits: 6)
        #expect(try JSONDecoder().decode(Calibration.self, from: JSONEncoder().encode(saved)) == saved)
    }
}
