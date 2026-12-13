// Inspect complete Swift declarations with the active Xcode toolchain, including
// those in inactive platform branches. No consumer links this tool.
import Foundation
import SwiftParser
import SwiftSyntax

private struct Dependency: Encodable, Equatable {
    let module: String
    let attributes: [String]
}

private struct Inspection: Encodable, Equatable {
    var imports: [Dependency] = []
    var unchecked: [String] = []
}

private final class SourceVisitor: SyntaxVisitor {
    private(set) var result = Inspection()

    override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind {
        if let first = node.path.first {
            let ticks = CharacterSet(charactersIn: "`")
            result.imports.append(
                Dependency(
                    module: first.name.text.trimmingCharacters(in: ticks),
                    attributes: node.attributes.tokens(viewMode: .sourceAccurate).map {
                        $0.text.trimmingCharacters(in: ticks)
                    }))
        }
        return .skipChildren
    }

    override func visit(_ node: InheritedTypeSyntax) -> SyntaxVisitorContinueKind {
        guard let type = node.type.as(AttributedTypeSyntax.self),
            type.attributes.contains(where: { attribute in
                attribute.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "unchecked"
            })
        else { return .visitChildren }

        // Keep unrecognized owners or protocol aliases visible for explicit review.
        var parent = node.parent
        var names: [String] = []
        while let current = parent {
            if let declaration = current.asProtocol((any NamedDeclSyntax).self) {
                names.append(declaration.name.text)
            } else if let extended = current.as(ExtensionDeclSyntax.self) {
                names.append(
                    extended.extendedType.tokens(viewMode: .sourceAccurate).map(\.text).joined())
            }
            parent = current.parent
        }
        let owner = names.reversed().joined(separator: ".")
        let conformance = type.baseType.tokens(viewMode: .sourceAccurate).map(\.text).joined()
        result.unchecked.append("\(owner):\(conformance)")
        return .visitChildren
    }
}

private enum InputError: Error {
    case invalidSwift
    case unexpectedSyntax
}

private func inspect(_ source: String) throws -> Inspection {
    let tree = Parser.parse(source: source)
    guard !tree.hasError else { throw InputError.invalidSwift }
    let visitor = SourceVisitor(viewMode: .sourceAccurate)
    visitor.walk(tree)
    return visitor.result
}

// Check the actual host parser before relying on it for the package.
private let control = """
    // import Comment
    @_spi(Probe)
    /* interposed */ import struct First.Value
    #if os(iOS)
    @testable
    import Second
    #endif
    import Third; import Fourth
    // class Ignored: @unchecked Sendable {}
    let text = "@unchecked Sendable"
    struct Outer {
        final class Handoff: @unchecked /* rationale */ Sendable {}
    }
    extension Another: @unchecked Swift.Sendable {}
    """
private let expected = Inspection(
    imports: [
        Dependency(module: "First", attributes: ["@", "_spi", "(", "Probe", ")"]),
        Dependency(module: "Second", attributes: ["@", "testable"]),
        Dependency(module: "Third", attributes: []),
        Dependency(module: "Fourth", attributes: []),
    ],
    unchecked: ["Outer.Handoff:Sendable", "Another:Swift.Sendable"])

do {
    guard try inspect(control) == expected else { throw InputError.unexpectedSyntax }
    let records = try CommandLine.arguments.dropFirst().map { path in
        try inspect(String(contentsOfFile: path, encoding: .utf8))
    }
    FileHandle.standardOutput.write(try JSONEncoder().encode(records))
} catch {
    FileHandle.standardError.write(
        Data("Swift source inspection failed. Check inputs and parser controls.\n".utf8))
    exit(1)
}
