import Foundation

/// Detail levels accepted on the command line (mirrors PhotogrammetrySession.Request.Detail).
public enum DetailLevel: String, CaseIterable, Sendable {
    case preview, reduced, medium, full, raw
}

public enum Ordering: String, Sendable { case unordered, sequential }
public enum Sensitivity: String, Sendable { case normal, high }

public struct ReconOptions: Equatable, Sendable {
    public var input: String
    public var detail: DetailLevel = .full
    public var outputDirectory: String?
    public var ordering: Ordering = .unordered
    public var sensitivity: Sensitivity = .normal
}

public enum ParseError: Error, Equatable, CustomStringConvertible {
    case helpRequested
    case missingInput
    case missingValue(String)
    case invalidValue(flag: String, value: String)
    case unknownOption(String)
    case extraArgument(String)

    public var description: String {
        switch self {
        case .helpRequested: return ""
        case .missingInput: return "missing <images-folder-or-zip>"
        case .missingValue(let f): return "option \(f) requires a value"
        case .invalidValue(let f, let v): return "invalid value '\(v)' for \(f)"
        case .unknownOption(let o): return "unknown option \(o)"
        case .extraArgument(let a): return "unexpected argument '\(a)'"
        }
    }
}

public let usageText = """
USAGE: snug-recon <images-folder-or-zip> [options]

OPTIONS:
  --detail <level>        full | raw | medium | reduced | preview (default: full)
  --out <dir>             Output directory (default: ./snug-recon-out)
  --ordering <mode>       unordered | sequential (default: unordered)
  --sensitivity <mode>    normal | high (default: normal)
  -h, --help              Show this help

OUTPUT:
  <out>/model_<detail>.usdz      PhotogrammetrySession result (metres)
  <out>/model_<detail>_mm.stl    Millimetre mesh (OBJ if STL export is unavailable)
"""

public func parseArguments(_ args: [String]) throws -> ReconOptions {
    var input: String?
    var opts = ReconOptions(input: "")
    var i = 0
    func value(_ flag: String) throws -> String {
        i += 1
        guard i < args.count else { throw ParseError.missingValue(flag) }
        return args[i]
    }
    while i < args.count {
        let a = args[i]
        switch a {
        case "-h", "--help":
            throw ParseError.helpRequested
        case "--detail":
            let v = try value(a)
            guard let d = DetailLevel(rawValue: v) else { throw ParseError.invalidValue(flag: a, value: v) }
            opts.detail = d
        case "--out":
            opts.outputDirectory = try value(a)
        case "--ordering":
            let v = try value(a)
            guard let o = Ordering(rawValue: v) else { throw ParseError.invalidValue(flag: a, value: v) }
            opts.ordering = o
        case "--sensitivity":
            let v = try value(a)
            guard let s = Sensitivity(rawValue: v) else { throw ParseError.invalidValue(flag: a, value: v) }
            opts.sensitivity = s
        default:
            if a.hasPrefix("-") && a.count > 1 { throw ParseError.unknownOption(a) }
            if input != nil { throw ParseError.extraArgument(a) }
            input = a
        }
        i += 1
    }
    guard let input else { throw ParseError.missingInput }
    opts.input = input
    return opts
}
