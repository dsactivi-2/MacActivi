import Foundation

/// One rendered interface element.
struct TreeLine: Equatable, Sendable {
    let id: Int
    let parent: Int?
    let depth: Int
    let text: String
}

enum Tree {
    static func render(_ lines: [TreeLine]) -> String {
        lines.map { String(repeating: "  ", count: min($0.depth, 20)) + "\($0.id) \($0.text)" }
            .joined(separator: "\n")
    }

    /// Lists only what changed. Returns `nil` when the full tree is the better choice.
    static func difference(from old: [TreeLine], to new: [TreeLine]) -> String? {
        guard !old.isEmpty, !new.isEmpty else { return nil }
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(new.map(\.id))

        var output: [String] = []
        for line in new {
            if let previous = before[line.id] {
                if previous.text != line.text { output.append("~ \(line.id) \(line.text)") }
            } else {
                let place = line.parent.map { " (in \($0))" } ?? ""
                output.append("+ \(line.id) \(line.text)\(place)")
            }
        }
        let removed = old.map(\.id).filter { !kept.contains($0) }.sorted()
        if (output.count + removed.count) * 5 > new.count * 2, new.count > 20 { return nil }
        if !removed.isEmpty { output.append("- gone: " + ranges(removed)) }
        return output.isEmpty ? "No visible change." : output.joined(separator: "\n")
    }

    /// 1, 2, 3, 7 becomes "1-3, 7".
    static func ranges(_ sorted: [Int]) -> String {
        var parts: [String] = []
        var index = 0
        while index < sorted.count {
            var end = index
            while end + 1 < sorted.count, sorted[end + 1] == sorted[end] + 1 { end += 1 }
            parts.append(end > index ? "\(sorted[index])-\(sorted[end])" : "\(sorted[index])")
            index = end + 1
        }
        return parts.joined(separator: ", ")
    }
}

enum ImageSize {
    /// Largest size with the same proportions that every supported model accepts without rescaling:
    /// 1568 pixels on the long side and 1568 tiles of 28 x 28 pixels.
    static func fit(width: Int, height: Int, maxEdge: Int = 1568, maxTiles: Int = 1568) -> (width: Int, height: Int) {
        func tiles(_ width: Int, _ height: Int) -> Int { ((width + 27) / 28) * ((height + 27) / 28) }
        guard width > 0, height > 0 else { return (1, 1) }
        if max(width, height) <= maxEdge, tiles(width, height) <= maxTiles { return (width, height) }

        let long = Double(max(width, height))
        let short = Double(min(width, height))
        var edge = min(maxEdge, max(width, height))
        while edge > 1 {
            let other = max(1, Int((Double(edge) * short / long).rounded()))
            if tiles(edge, other) <= maxTiles { return width >= height ? (edge, other) : (other, edge) }
            edge -= 1
        }
        return (1, 1)
    }
}
