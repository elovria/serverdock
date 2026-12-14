import Foundation

/// Entry point. When OpenSSH starts ServerDock as its askpass helper, answer
/// and exit before any UI is created; otherwise run the app.
@main
enum ServerDockMain {
    @MainActor
    static func main() async {
        if let status = SSHAskpass.runIfRequested() {
            exit(status)
        }
        var arguments = Array(CommandLine.arguments.dropFirst())
        if let index = arguments.firstIndex(of: "--cli") {
            arguments.remove(at: index)
            exit(await ServerDockCLI.run(arguments: arguments))
        }
        if CommandLine.arguments.contains("--debug-self-update") {
            SoftwareUpdater.runDebugSelfUpdate()
        }
        ServerDockApp.main()
    }
}
