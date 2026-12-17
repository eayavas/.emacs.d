import Foundation
let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("org/todo.org")
struct TaskRow: Identifiable, Equatable {
    let id: Int
    let title: String
}
func parse(_ source: String) -> [TaskRow] {
    source.components(separatedBy: "\n").enumerated().compactMap { index, line in
        guard let prefix = line.range(of: #"^\*+[ \t]+TODO[ \t]+"#, options: .regularExpression) else { return nil }
        let title = String(line[prefix.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return TaskRow(id: index + 1, title: title)
    }
}
