// A stand-in for an app, built from the shared MCP file and DietCore, to test the processes: what stays after SIGKILL,
// a closed input, signals, and several writers at once. It never touches Diet's own folders or settings: every path
// comes in the request. Built and run by scripts/test-mcp-process.sh.
import Foundation

@MainActor
func app() -> MCPApp {
    let compress = MCPTool(name: "slow_compress", title: "Slow compress", description: "Waits, then compresses one PNG into a folder.",
                           hints: .init(readOnly: false, destructive: false, idempotent: false, openWorld: false),
                           arguments: [MCPArgument("file", "The PNG.", .string(minLength: 2, maxLength: 1024, prefix: "/"), isRequired: true),
                                       MCPArgument("folder", "Where the copy goes.", .string(minLength: 2, maxLength: 1024, prefix: "/"), isRequired: true),
                                       MCPArgument("wait", "Milliseconds before it begins.", .integer(minimum: 0, maximum: 10_000))]) { arguments, call in
        try? await Task.sleep(for: .milliseconds(arguments["wait"]?.int ?? 0))
        guard !call.isStopped, let file = arguments["file"]?.string, let folder = arguments["folder"]?.string else {
            return .message("Stopped before it began.", isError: true)
        }
        let result = await Job.run(URL(filePath: file), output: Output(folder: URL(filePath: folder)))
        return .message("\(result)", isError: false)
    }
    let add = MCPTool(name: "add_entries", title: "Add entries", description: "Adds entries to a list, one after another.",
                      hints: .init(readOnly: false, destructive: false, idempotent: false, openWorld: false),
                      arguments: [MCPArgument("folder", "The list's folder.", .string(minLength: 2, maxLength: 1024, prefix: "/"), isRequired: true),
                                  MCPArgument("count", "How many.", .integer(minimum: 1, maximum: 200), isRequired: true),
                                  MCPArgument("name", "Their name.", .string(minLength: 1, maxLength: 20), isRequired: true)]) { arguments, _ in
        let history = History(folder: URL(filePath: arguments["folder"]?.string ?? "/nonexistent"))
        let count = arguments["count"]?.int ?? 0, name = arguments["name"]?.string ?? ""
        var added = 0
        for number in 0..<count where history.add(History.Entry(when: Date(), name: "\(name)-\(number)", result: .alreadySmall)) { added += 1 }
        return MCPResult(["added": .int(added)])
    }
    return MCPApp(name: "test", title: "Test", version: "1", instructions: "", tools: [compress, add], isAllowed: { true },
                  whereToAllow: "", replacedBy: { nil })
}

switch MCPMode.asked(CommandLine.arguments) {
case .yes: MCPMode.run { app() }
case .wrongly, .no:
    FileHandle.standardError.write(Data("Usage: mcp-process --mcp\n".utf8))
    exit(64)
}
