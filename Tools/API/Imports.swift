// Use the active toolchain's Swift parser to inspect complete declarations,
// including imports in inactive platform branches. No consumer links this tool.
import Foundation
import SwiftParser
import SwiftSyntax

private struct Dependency: Encodable, Equatable {
    let module: String
    let attributes: [String]
}

private final class Imports: SyntaxVisitor {
    private(set) var dependencies: [Dependency] = []

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        if let first = node.path.first {
            let ticks = CharacterSet(charactersIn: "`")
            dependencies.append(
                Dependency(
                    module: first.name.text.trimmingCharacters(in: ticks),
                    attributes: node.attributes.tokens(viewMode: .sourceAccurate).map {
                        $0.text.trimmingCharacters(in: ticks)
                    }))
        }
        return .skipChildren
    }
}

private enum InputError: Error {
    case invalidSwift
    case unexpectedImports
}

private func imports(in source: String) throws -> [Dependency] {
    let tree = Parser.parse(source: source)
    guard !tree.hasError else { throw InputError.invalidSwift }
    let visitor = Imports(viewMode: .sourceAccurate)
    visitor.walk(tree)
    return visitor.dependencies
}

// Exercise multiline attributes, conditional imports and comments with the
// actual toolchain before relying on its output for the examples.
private let control = """
    // import Comment
    @_spi(Probe)
    /* an intervening comment */ import struct First.Value
    #if os(iOS)
    @testable
    import Second
    #endif
    import Third; import Fourth
    """
guard
    try imports(in: control) == [
        Dependency(module: "First", attributes: ["@", "_spi", "(", "Probe", ")"]),
        Dependency(module: "Second", attributes: ["@", "testable"]),
        Dependency(module: "Third", attributes: []),
        Dependency(module: "Fourth", attributes: []),
    ]
else { throw InputError.unexpectedImports }

private let records = try CommandLine.arguments.dropFirst().map { path in
    try imports(in: String(contentsOfFile: path, encoding: .utf8))
}
FileHandle.standardOutput.write(try JSONEncoder().encode(records))
