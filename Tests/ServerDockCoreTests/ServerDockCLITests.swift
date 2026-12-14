import Foundation
import Testing
@testable import ServerDockCore

@Suite("ServerDock CLI")
struct ServerDockCLITests {
    @Test func launcherUpgradePreservesUserScripts() {
        func launcher(_ path: String) -> String { "#!/bin/sh\nexec '\(path)' --cli \"$@\"\n" }
        let current = launcher("/Applications/ServerDock.app/Contents/MacOS/ServerDock")
        let previous = launcher("/Applications/ServerDock.app/Contents/MacOS/BWMonitor")
        let original = launcher("/Applications/BWMonitor.app/Contents/MacOS/BWMonitor")
        for script in [current, previous, original, launcher("/My Apps/ServerDock.app/Contents/MacOS/ServerDock")] {
            #expect(ServerDockCLI.isManagedLauncher(script, currentScript: current))
        }
        for script in ["", "# " + previous, current + "echo custom", previous.replacingOccurrences(of: "exec ", with: "echo hi\nexec ")] {
            #expect(!ServerDockCLI.isManagedLauncher(script, currentScript: current))
        }
    }

    @Test func parsesDataCommands() throws {
        #expect(try ServerDockCLIParser.parse(["servers"]) == .servers)
        #expect(try ServerDockCLIParser.parse(["list"]) == .servers)
        #expect(try ServerDockCLIParser.parse(["status"]) == .status(selector: nil))
        #expect(try ServerDockCLIParser.parse(["status", "Seoul VPS"]) == .status(selector: "Seoul VPS"))
        #expect(try ServerDockCLIParser.parse(["traffic", "server-id"]) == .traffic(selector: "server-id"))
    }

    @Test func parsesRemoteCommandsWithoutFlatteningArguments() throws {
        #expect(
            try ServerDockCLIParser.parse(["exec", "Seoul VPS", "--", "uname", "-a"])
                == .execute(selector: "Seoul VPS", command: ["uname", "-a"])
        )
        #expect(try ServerDockCLIParser.parse(["shell", "Seoul VPS"]) == .shell(selector: "Seoul VPS"))
        #expect(try ServerDockCLIParser.parse(["ssh", "Seoul VPS"]) == .shell(selector: "Seoul VPS"))
    }

    @Test func fileCommandsPreserveSpacesAndRequireDestinations() throws {
        #expect(try ServerDockCLIParser.parse(["files", "VPS", "--path", "/a folder"]) == .files(selector: "VPS", path: "/a folder"))
        #expect(try ServerDockCLIParser.parse(["upload", "VPS", "/local file.txt", "--to", "/remote folder"]) == .upload(selector: "VPS", local: "/local file.txt", directory: "/remote folder"))
        #expect(try ServerDockCLIParser.parse(["download", "VPS", "/remote file.txt", "--to", "/local file.txt"]) == .download(selector: "VPS", remote: "/remote file.txt", local: "/local file.txt"))
        #expect(throws: ServerDockCLIParseError.self) { try ServerDockCLIParser.parse(["upload", "VPS", "file"]) }
    }

    @Test func rejectsIncompleteOrAmbiguousSyntax() {
        #expect(throws: ServerDockCLIParseError.missingServer) {
            try ServerDockCLIParser.parse(["exec"])
        }
        #expect(throws: ServerDockCLIParseError.missingRemoteCommand) {
            try ServerDockCLIParser.parse(["exec", "server", "--"])
        }
        #expect(throws: ServerDockCLIParseError.unexpectedArguments("extra")) {
            try ServerDockCLIParser.parse(["servers", "extra"])
        }
        #expect(throws: ServerDockCLIParseError.unknownCommand("unknown")) {
            try ServerDockCLIParser.parse(["unknown"])
        }
    }

    @Test func commandHelpAndAliasesAreLocal() throws {
        #expect(try ServerDockCLIParser.parse(["status", "--help"]) == .commandHelp("status"))
        #expect(try ServerDockCLIParser.parse(["ls", "-h"]) == .commandHelp("files"))
        #expect(try ServerDockCLIParser.parse(["help", "ssh"]) == .commandHelp("shell"))
        #expect(try ServerDockCLIParser.parse(["help", "--json"]) == .jsonHelp)
        #expect(try ServerDockCLIParser.parse(["exec", "node", "--", "tool", "--help", "--", "--stdin"])
                == .execute(selector: "node", command: ["tool", "--help", "--", "--stdin"]))
        #expect(try ServerDockCLIParser.parse(["exec", "node", "--stdin"]) == .executeStdin(selector: "node"))
    }

    @Test func missingSelectorsAndDelimitersAreUsageErrors() {
        for argv in [["exec", "--", "uname"], ["exec", "--stdin"], ["exec", " ", "--", "true"],
                     ["status", ""], ["files", "--path", "/"], ["shell", "--"]] {
            #expect(throws: ServerDockCLIParseError.missingServer) { try ServerDockCLIParser.parse(argv) }
        }
        for argv in [["exec", "a", "uname"], ["exec", "a", "--", ""], ["exec", "a", "--stdin", "--", "echo"],
                     ["upload", "a", "source", "--to", "relative"], ["download", "a", "file", "--to", "output"]] {
            #expect(throws: ServerDockCLIParseError.self) { try ServerDockCLIParser.parse(argv) }
        }
    }

    @Test(arguments: [Int32(0), 7, 127])
    func remoteProcessResultsKeepBothStreams(exitCode: Int32) throws {
        let server = Server(name: "test", host: "example.invalid")
        let output = ProcessOutput(status: exitCode, stdout: "out\n", stderr: "err\n")
        let data = try JSONEncoder().encode(ExecuteResponse(server: server, output: output))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["schemaVersion"] as? Int == 1)
        #expect(json["exitCode"] as? Int == Int(exitCode))
        #expect(json["ok"] as? Bool == (exitCode == 0))
        #expect(json["stdout"] as? String == output.stdout)
        #expect(json["stderr"] as? String == output.stderr)
        if exitCode == 0 {
            #expect(json["error"] == nil)
            #expect(try SSHManager.checkedStdout(output) == output.stdout)
        } else {
            #expect((json["error"] as? [String: String])?["code"] == "remote_command_failed")
            #expect(throws: SSHError.commandFailed("err")) { try SSHManager.checkedStdout(output) }
        }
    }
}
