import Foundation
import Testing
@testable import BWMonitorCore

@Suite("BWMonitor CLI")
struct BWMonitorCLITests {
    @Test func parsesDataCommands() throws {
        #expect(try BWMonitorCLIParser.parse(["servers"]) == .servers)
        #expect(try BWMonitorCLIParser.parse(["list"]) == .servers)
        #expect(try BWMonitorCLIParser.parse(["status"]) == .status(selector: nil))
        #expect(try BWMonitorCLIParser.parse(["status", "Seoul VPS"]) == .status(selector: "Seoul VPS"))
        #expect(try BWMonitorCLIParser.parse(["traffic", "server-id"]) == .traffic(selector: "server-id"))
    }

    @Test func parsesRemoteCommandsWithoutFlatteningArguments() throws {
        #expect(
            try BWMonitorCLIParser.parse(["exec", "Seoul VPS", "--", "uname", "-a"])
                == .execute(selector: "Seoul VPS", command: ["uname", "-a"])
        )
        #expect(try BWMonitorCLIParser.parse(["shell", "Seoul VPS"]) == .shell(selector: "Seoul VPS"))
        #expect(try BWMonitorCLIParser.parse(["ssh", "Seoul VPS"]) == .shell(selector: "Seoul VPS"))
    }

    @Test func fileCommandsPreserveSpacesAndRequireDestinations() throws {
        #expect(try BWMonitorCLIParser.parse(["files", "VPS", "--path", "/a folder"]) == .files(selector: "VPS", path: "/a folder"))
        #expect(try BWMonitorCLIParser.parse(["upload", "VPS", "/local file.txt", "--to", "/remote folder"]) == .upload(selector: "VPS", local: "/local file.txt", directory: "/remote folder"))
        #expect(try BWMonitorCLIParser.parse(["download", "VPS", "/remote file.txt", "--to", "/local file.txt"]) == .download(selector: "VPS", remote: "/remote file.txt", local: "/local file.txt"))
        #expect(throws: BWMonitorCLIParseError.self) { try BWMonitorCLIParser.parse(["upload", "VPS", "file"]) }
    }

    @Test func rejectsIncompleteOrAmbiguousSyntax() {
        #expect(throws: BWMonitorCLIParseError.missingServer) {
            try BWMonitorCLIParser.parse(["exec"])
        }
        #expect(throws: BWMonitorCLIParseError.missingRemoteCommand) {
            try BWMonitorCLIParser.parse(["exec", "server", "--"])
        }
        #expect(throws: BWMonitorCLIParseError.unexpectedArguments("extra")) {
            try BWMonitorCLIParser.parse(["servers", "extra"])
        }
        #expect(throws: BWMonitorCLIParseError.unknownCommand("unknown")) {
            try BWMonitorCLIParser.parse(["unknown"])
        }
    }

    @Test func commandHelpAndAliasesAreLocal() throws {
        #expect(try BWMonitorCLIParser.parse(["status", "--help"]) == .commandHelp("status"))
        #expect(try BWMonitorCLIParser.parse(["ls", "-h"]) == .commandHelp("files"))
        #expect(try BWMonitorCLIParser.parse(["help", "ssh"]) == .commandHelp("shell"))
        #expect(try BWMonitorCLIParser.parse(["help", "--json"]) == .jsonHelp)
        #expect(try BWMonitorCLIParser.parse(["exec", "node", "--", "tool", "--help", "--", "--stdin"])
                == .execute(selector: "node", command: ["tool", "--help", "--", "--stdin"]))
        #expect(try BWMonitorCLIParser.parse(["exec", "node", "--stdin"]) == .executeStdin(selector: "node"))
    }

    @Test func missingSelectorsAndDelimitersAreUsageErrors() {
        for argv in [["exec", "--", "uname"], ["exec", "--stdin"], ["exec", " ", "--", "true"],
                     ["status", ""], ["files", "--path", "/"], ["shell", "--"]] {
            #expect(throws: BWMonitorCLIParseError.missingServer) { try BWMonitorCLIParser.parse(argv) }
        }
        for argv in [["exec", "a", "uname"], ["exec", "a", "--", ""], ["exec", "a", "--stdin", "--", "echo"],
                     ["upload", "a", "source", "--to", "relative"], ["download", "a", "file", "--to", "output"]] {
            #expect(throws: BWMonitorCLIParseError.self) { try BWMonitorCLIParser.parse(argv) }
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
