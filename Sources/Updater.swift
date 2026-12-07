import AppKit

/// "Check for Updates...". PieTimer is built from a git clone, so updating means `git pull` and
/// `./build.sh install` in that clone. build.sh records the clone's folder and the built commit in Info.plist.
/// Nothing runs without a click: one to check, one more to update.
@MainActor
enum Updater {
    private static var sourceDir: String? { Bundle.main.object(forInfoDictionaryKey: "PieTimerSourceDir") as? String }
    private static var builtCommit: String? { Bundle.main.object(forInfoDictionaryKey: "PieTimerCommit") as? String }
    private static let log = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/PieTimer-update.log")

    static func check() {
        guard let dir = sourceDir, let commit = builtCommit,
              !commit.isEmpty, commit.allSatisfy(\.isHexDigit),  // it goes into a git command
              FileManager.default.fileExists(atPath: dir + "/build.sh") else {
            alert("Can't check for updates",
                  "PieTimer doesn't know where its source folder is (it was moved, or built without git). "
                  + "Update it by hand: git pull, then ./build.sh install.")
            return
        }
        DispatchQueue.global().async {
            let result = shell("git fetch --quiet && git log --format=%s \(commit)..@{upstream}", in: dir)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { offerUpdate(result, dir: dir) }
            }
        }
    }

    private static func offerUpdate(_ result: (status: Int32, output: String), dir: String) {
        guard result.status == 0 else {
            alert("Couldn't check for updates", lastLines(result.output))
            return
        }
        let changes = result.output.split(separator: "\n")
        guard !changes.isEmpty else {
            alert("PieTimer is up to date", "")
            return
        }
        var list = changes.prefix(5).map { "- \($0)" }.joined(separator: "\n")
        if changes.count > 5 { list += "\n- and \(changes.count - 5) more" }
        NSApp.activate()
        let a = NSAlert()
        a.messageText = "Update available"
        a.informativeText = "\(list)\n\nPieTimer will rebuild and restart in about a minute. A running timer stops."
        a.addButton(withTitle: "Update")
        a.addButton(withTitle: "Later")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        update(dir: dir)
    }

    /// build.sh install quits this app and opens the new one; on failure we are still here to say so.
    private static func update(dir: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "{ git pull --ff-only && ./build.sh install; } > \"$LOG\" 2>&1"]
        p.currentDirectoryURL = URL(fileURLWithPath: dir)
        p.environment = environment(["LOG": log.path])
        p.terminationHandler = { p in
            guard p.terminationStatus != 0 else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                    alert("Update failed", lastLines(text) + "\n\nFull log: \(log.path)")
                }
            }
        }
        do { try p.run() } catch { alert("Update failed", error.localizedDescription) }
    }

    private static func alert(_ title: String, _ text: String) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    private static func lastLines(_ text: String) -> String {
        text.split(separator: "\n").suffix(6).joined(separator: "\n")
    }
}

/// Runs a shell command in `dir`; never asks for a password (that would hang with no terminal).
nonisolated private func shell(_ command: String, in dir: String) -> (status: Int32, output: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", command]
    p.currentDirectoryURL = URL(fileURLWithPath: dir)
    p.environment = environment([:])
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
}

nonisolated private func environment(_ extra: [String: String]) -> [String: String] {
    var env = ProcessInfo.processInfo.environment
    env["GIT_TERMINAL_PROMPT"] = "0"
    return env.merging(extra) { $1 }
}
