import Foundation

public struct ParsedWebLink: Equatable, Hashable, Sendable {
    public let label: String?
    public let urlString: String
    public let raw: String
    public let isCustomScheme: Bool

    public init(label: String? = nil, urlString: String, raw: String, isCustomScheme: Bool = false) {
        self.label = label
        self.urlString = urlString
        self.raw = raw
        self.isCustomScheme = isCustomScheme
    }
}

public struct ParsedFilePath: Equatable, Hashable, Sendable {
    public let path: String
    public let alias: String?
    public let lineNumber: Int?
    public let columnNumber: Int?
    public let isDirectory: Bool
    public let raw: String
    public let fromBackticks: Bool

    public init(
        path: String,
        alias: String? = nil,
        lineNumber: Int? = nil,
        columnNumber: Int? = nil,
        isDirectory: Bool = false,
        raw: String,
        fromBackticks: Bool = false
    ) {
        self.path = path
        self.alias = alias
        self.lineNumber = lineNumber
        self.columnNumber = columnNumber
        self.isDirectory = isDirectory
        self.raw = raw
        self.fromBackticks = fromBackticks
    }

    public var lineSuffix: String? {
        guard let lineNumber else { return nil }
        if let columnNumber {
            return ":\(lineNumber):\(columnNumber)"
        }
        return ":\(lineNumber)"
    }

    /// Clean path string suitable for clipboard copy (strips surrounding backticks or Markdown link syntax).
    public var copyableText: String {
        path + (lineSuffix ?? "")
    }
}

public struct ParsedFileName: Equatable, Hashable, Sendable {
    public let name: String
    public let lineNumber: Int?
    public let columnNumber: Int?
    public let raw: String
    public let fromBackticks: Bool

    public init(
        name: String,
        lineNumber: Int? = nil,
        columnNumber: Int? = nil,
        raw: String,
        fromBackticks: Bool = false
    ) {
        self.name = name
        self.lineNumber = lineNumber
        self.columnNumber = columnNumber
        self.raw = raw
        self.fromBackticks = fromBackticks
    }

    public var lineSuffix: String? {
        guard let lineNumber else { return nil }
        if let columnNumber {
            return ":\(lineNumber):\(columnNumber)"
        }
        return ":\(lineNumber)"
    }

    public var displayText: String {
        name + (lineSuffix ?? "")
    }
}

public enum InlineRichSegment: Equatable, Sendable {
    case plain(String)
    case wikiLink(WikiLink)
    case webLink(ParsedWebLink)
    case filePath(ParsedFilePath)
    case fileName(ParsedFileName)
    case inlineCode(String)
}

public enum InlineActionEntity: Equatable, Hashable, Sendable {
    case wikiLink(WikiLink)
    case webLink(ParsedWebLink)
    case filePath(ParsedFilePath)
    case fileName(ParsedFileName)
}

public struct FormattedWebLink: Equatable, Sendable {
    public let displayText: String

    public init(displayText: String) {
        self.displayText = displayText
    }
}

public struct FormattedPathParts: Equatable, Sendable {
    public let directoryPrefix: String
    public let fileName: String
    public let lineSuffix: String?

    public init(directoryPrefix: String, fileName: String, lineSuffix: String? = nil) {
        self.directoryPrefix = directoryPrefix
        self.fileName = fileName
        self.lineSuffix = lineSuffix
    }

    public var fullCompactText: String {
        directoryPrefix + fileName + (lineSuffix ?? "")
    }
}
