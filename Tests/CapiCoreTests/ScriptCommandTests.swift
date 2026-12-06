import CapiCore
import Foundation
import XCTest

final class ScriptCommandTests: XCTestCase {
    private var tempDirectories: [URL] = []

    override func tearDownWithError() throws {
        let fm = FileManager.default
        for dir in tempDirectories {
            try? fm.removeItem(at: dir)
        }
        tempDirectories.removeAll()
        try super.tearDownWithError()
    }

    private func makeTempDirectory(name: String = UUID().uuidString) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("capi-scripts-tests-\(name)", isDirectory: true)
            .standardizedFileURL
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        tempDirectories.append(url)
        return url
    }

    // MARK: - Metadata Parsing

    func testParseRaycastShellScriptWithAllFieldsAndShebang() throws {
        let fileURL = URL(fileURLWithPath: "/tmp/./scripts/../scripts/deploy-app.sh")
        let content = """
        #!/usr/bin/env bash
        # Required parameters:
        # @raycast.schemaVersion 1
        # @raycast.title Deploy Production
        # @raycast.mode fullOutput

        # Optional parameters:
        # @raycast.icon 🚀
        # @raycast.packageName DevOps Tools
        # @raycast.description Deploys the current branch to production
        # @raycast.currentDirectoryPath ~/Projects/capi
        # @raycast.needsConfirmation true
        # @raycast.argument1 { "type": "text", "placeholder": "Environment" }
        # @raycast.argument2 { "type": "text", "placeholder": "Tag", "optional": true }
        # @raycast.argument3 { "type": "password", "placeholder": "Token", "optional": false }

        echo "Deploying $1 $2"
        """

        let item = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: fileURL, content: content))
        XCTAssertEqual(item.id, fileURL.standardizedFileURL.path)
        XCTAssertEqual(item.fileURL, fileURL.standardizedFileURL)
        XCTAssertEqual(item.title, "Deploy Production")
        XCTAssertEqual(item.mode, .fullOutput)
        XCTAssertEqual(item.packageName, "DevOps Tools")
        XCTAssertEqual(item.icon, "🚀")
        XCTAssertEqual(item.description, "Deploys the current branch to production")
        XCTAssertEqual(item.currentDirectoryPath, "~/Projects/capi")
        XCTAssertTrue(item.needsConfirmation)
        XCTAssertEqual(item.interpreterCommand, ["/usr/bin/env", "bash"])
        XCTAssertEqual(
            item.arguments,
            [
                ScriptArgumentSpec(index: 1, type: "text", placeholder: "Environment", optional: false),
                ScriptArgumentSpec(index: 2, type: "text", placeholder: "Tag", optional: true),
                ScriptArgumentSpec(index: 3, type: "password", placeholder: "Token", optional: false)
            ]
        )
    }

    func testParseCapiPythonScriptAndDefaultInterpreter() throws {
        let fileURL = URL(fileURLWithPath: "/tmp/scripts/summarize.py")
        let content = """
        # @capi.schemaVersion 1
        # @capi.title Summarize Clipboard
        # @capi.packageName AI Utilities
        # @capi.description Summarizes text from stdin or argument
        # @capi.needsConfirmation false
        # @capi.argument1 { "type": "text", "placeholder": "Topic", "optional": true }

        import sys
        print("hello")
        """

        let item = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: fileURL, content: content))
        XCTAssertEqual(item.title, "Summarize Clipboard")
        XCTAssertEqual(item.mode, .compact)
        XCTAssertEqual(item.packageName, "AI Utilities")
        XCTAssertEqual(item.description, "Summarizes text from stdin or argument")
        XCTAssertFalse(item.needsConfirmation)
        XCTAssertEqual(item.interpreterCommand, ["/usr/bin/env", "python3"])
        XCTAssertEqual(
            item.arguments,
            [ScriptArgumentSpec(index: 1, type: "text", placeholder: "Topic", optional: true)]
        )
    }

    func testParseSwiftAppleScriptAndJavaScriptHeaders() throws {
        let swiftURL = URL(fileURLWithPath: "/tmp/scripts/uuid.swift")
        let swiftContent = """
        // @raycast.schemaVersion 1
        // @raycast.title Generate UUID
        // @raycast.mode silent
        // @capi.title Generate Swift UUID
        import Foundation
        print(UUID().uuidString)
        """
        let swiftItem = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: swiftURL, content: swiftContent))
        XCTAssertEqual(swiftItem.title, "Generate Swift UUID")
        XCTAssertEqual(swiftItem.mode, .silent)
        XCTAssertEqual(swiftItem.interpreterCommand, ["/usr/bin/swift"])

        let appleScriptURL = URL(fileURLWithPath: "/tmp/scripts/toggle-dark.applescript")
        let appleScriptContent = """
        -- @raycast.schemaVersion 1
        -- @raycast.title Toggle Dark Mode
        -- @raycast.mode inline
        -- @raycast.icon 🌙
        tell application "System Events"
            return "ok"
        end tell
        """
        let appleItem = try XCTUnwrap(
            ScriptMetadataParser.parse(fileURL: appleScriptURL, content: appleScriptContent)
        )
        XCTAssertEqual(appleItem.title, "Toggle Dark Mode")
        XCTAssertEqual(appleItem.mode, .inline)
        XCTAssertEqual(appleItem.icon, "🌙")
        XCTAssertEqual(appleItem.interpreterCommand, ["/usr/bin/osascript"])

        let jsURL = URL(fileURLWithPath: "/tmp/scripts/format-json.js")
        let jsContent = """
        // @capi.title Format JSON
        // @capi.mode fullOutput
        console.log("{}");
        """
        let jsItem = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: jsURL, content: jsContent))
        XCTAssertEqual(jsItem.title, "Format JSON")
        XCTAssertEqual(jsItem.mode, .fullOutput)
        XCTAssertEqual(jsItem.interpreterCommand, ["/usr/bin/env", "node"])

        let zshURL = URL(fileURLWithPath: "/tmp/scripts/quick.sh")
        let zshContent = "# @raycast.title Quick Shell\necho ok\n"
        let zshItem = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: zshURL, content: zshContent))
        XCTAssertEqual(zshItem.interpreterCommand, ["/bin/zsh"])
    }

    func testParserRejectsMissingTitleAndUnsupportedExtension() {
        let missingTitleURL = URL(fileURLWithPath: "/tmp/scripts/no-title.sh")
        let missingTitleContent = """
        #!/bin/zsh
        # @raycast.schemaVersion 1
        # @raycast.mode compact
        echo "hi"
        """
        XCTAssertNil(ScriptMetadataParser.parse(fileURL: missingTitleURL, content: missingTitleContent))

        let emptyTitleContent = """
        #!/bin/zsh
        # @raycast.title    
        echo "hi"
        """
        XCTAssertNil(ScriptMetadataParser.parse(fileURL: missingTitleURL, content: emptyTitleContent))

        let unsupportedURL = URL(fileURLWithPath: "/tmp/scripts/readme.txt")
        let unsupportedContent = "# @raycast.title Should Not Parse\n"
        XCTAssertNil(ScriptMetadataParser.parse(fileURL: unsupportedURL, content: unsupportedContent))
    }

    func testParserStopsAtExecutableBody() throws {
        let fileURL = URL(fileURLWithPath: "/tmp/scripts/generator.sh")
        let content = """
        #!/bin/zsh
        # @capi.title Outer Script
        cat <<'EOF'
        # @capi.title Inner Generated Script
        EOF
        """
        let item = try XCTUnwrap(ScriptMetadataParser.parse(fileURL: fileURL, content: content))
        XCTAssertEqual(item.title, "Outer Script")
    }

    // MARK: - Store & SaveGeneratedScript

    func testStoreReloadMatchingAndExtraDirectories() throws {
        let primaryDir = try makeTempDirectory(name: "primary-\(UUID().uuidString)")
        let extraDir = try makeTempDirectory(name: "extra-\(UUID().uuidString)")
        let nestedDir = extraDir.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)

        let script1 = """
        #!/bin/zsh
        # @raycast.title Clean Derived Data
        # @raycast.packageName Xcode
        # @raycast.description Removes Xcode build cache
        echo "done"
        """
        let script2 = """
        #!/usr/bin/env python3
        # @capi.title 清理缓存
        # @capi.packageName System
        print("cleaned")
        """
        try script1.write(
            to: primaryDir.appendingPathComponent("clean-dd.sh"),
            atomically: true,
            encoding: .utf8
        )
        try script2.write(
            to: nestedDir.appendingPathComponent("cleanup.py"),
            atomically: true,
            encoding: .utf8
        )
        // Non-script file should be ignored
        try "not a script".write(
            to: primaryDir.appendingPathComponent("notes.txt"),
            atomically: true,
            encoding: .utf8
        )

        let store = ScriptCommandStore(scriptsDirectory: primaryDir, extraDirectories: [extraDir])
        XCTAssertEqual(store.commands.count, 2)

        let reloaded = store.reload()
        XCTAssertEqual(reloaded.count, 2)
        XCTAssertEqual(store.matching(query: "").count, 2)

        let xcodeMatches = store.matching(query: "Xcode")
        XCTAssertEqual(xcodeMatches.first?.title, "Clean Derived Data")

        let pinyinMatches = store.matching(query: "qlhc")
        XCTAssertEqual(pinyinMatches.first?.title, "清理缓存")
    }

    func testSaveGeneratedScriptCreatesDirectorySetsPermissionsSanitizesPathAndReloads() throws {
        let baseDir = try makeTempDirectory(name: "save-\(UUID().uuidString)")
        let scriptsDir = baseDir.appendingPathComponent("nested/.capi/scripts", isDirectory: true)

        let store = ScriptCommandStore(scriptsDirectory: scriptsDir)
        XCTAssertTrue(store.commands.isEmpty)

        let scriptContent = """
        #!/bin/zsh
        # @capi.title Greet User
        # @capi.mode compact
        # @capi.argument1 { "type": "text", "placeholder": "Name" }
        echo "Hello, $1!"
        """

        let saved = try store.saveGeneratedScript(
            fileName: "../../outside/dir/greet user.sh",
            content: scriptContent
        )

        // File must stay strictly inside scriptsDirectory with sanitized name.
        XCTAssertEqual(saved.fileURL.deletingLastPathComponent().standardizedFileURL, scriptsDir.standardizedFileURL)
        XCTAssertEqual(saved.fileURL.lastPathComponent, "greet-user.sh")
        XCTAssertEqual(saved.title, "Greet User")
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.fileURL.path))

        // Verify POSIX permissions == 0o755.
        let attributes = try FileManager.default.attributesOfItem(atPath: saved.fileURL.path)
        let posixPermissions = try XCTUnwrap(attributes[.posixPermissions] as? NSNumber)
        XCTAssertEqual(posixPermissions.intValue & 0o777, 0o755)

        // Verify store reloaded automatically.
        XCTAssertEqual(store.commands.count, 1)
        XCTAssertEqual(store.commands.first, saved)

        // Reject traversal-only or empty filenames.
        XCTAssertThrowsError(try store.saveGeneratedScript(fileName: "../..", content: scriptContent))
        XCTAssertThrowsError(try store.saveGeneratedScript(fileName: "   ", content: scriptContent))
        XCTAssertThrowsError(try store.saveGeneratedScript(fileName: "bad.txt", content: scriptContent))
        XCTAssertThrowsError(try store.saveGeneratedScript(fileName: "no-header.sh", content: "echo hi\n"))
    }

    // MARK: - Runner Execution

    func testRunShellScriptWithArgumentsAndLastLineSummary() async throws {
        let dir = try makeTempDirectory(name: "run-sh-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: dir)
        let script = """
        #!/bin/zsh
        # @raycast.schemaVersion 1
        # @raycast.title Echo Args
        # @raycast.mode compact
        # @raycast.argument1 { "type": "text", "placeholder": "First" }
        # @raycast.argument2 { "type": "text", "placeholder": "Second" }
        echo "Starting task"
        echo "  Result: $1 - $2  "
        echo "   "
        echo ""
        """
        let command = try store.saveGeneratedScript(fileName: "echo-args.sh", content: script)

        let result = await ScriptCommandRunner.run(command, arguments: ["Alpha", "Beta"], timeoutSeconds: 10)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertFalse(result.timedOut)
        XCTAssertFalse(result.cancelled)
        XCTAssertEqual(result.stderr, "")
        XCTAssertTrue(result.stdout.contains("Starting task"))
        XCTAssertEqual(result.lastLineSummary, "Result: Alpha - Beta")
        XCTAssertGreaterThanOrEqual(result.durationMs, 0)
    }

    func testRunPythonScriptWithArgumentsStderrAndNonZeroExit() async throws {
        let dir = try makeTempDirectory(name: "run-py-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: dir)
        let script = """
        #!/usr/bin/env python3
        # @capi.title Python Multiply
        # @capi.mode fullOutput
        # @capi.argument1 { "type": "text", "placeholder": "Number" }
        import sys
        value = int(sys.argv[1])
        print(f"computed={value * 6}")
        print("diagnostic warning", file=sys.stderr)
        sys.exit(2)
        """
        let command = try store.saveGeneratedScript(fileName: "multiply.py", content: script)

        let result = await ScriptCommandRunner.run(command, arguments: ["7"], timeoutSeconds: 10)
        XCTAssertEqual(result.exitCode, 2)
        XCTAssertFalse(result.timedOut)
        XCTAssertFalse(result.cancelled)
        XCTAssertEqual(result.lastLineSummary, "computed=42")
        XCTAssertTrue(result.stderr.contains("diagnostic warning"))
    }

    func testRunLargeOutputDoesNotDeadlockPipes() async throws {
        let dir = try makeTempDirectory(name: "run-large-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: dir)
        let script = """
        #!/usr/bin/env python3
        # @capi.title Large Pipe Output
        # @capi.mode fullOutput
        import sys
        chunk = "x" * 1024 + "\\n"
        sys.stdout.write(chunk * 150)
        sys.stderr.write(chunk * 150)
        sys.stdout.write("FINAL_SUMMARY_LINE\\n")
        """
        let command = try store.saveGeneratedScript(fileName: "large-output.py", content: script)

        let result = await ScriptCommandRunner.run(command, timeoutSeconds: 15)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertFalse(result.timedOut)
        XCTAssertFalse(result.cancelled)
        XCTAssertGreaterThan(result.stdout.utf8.count, 150 * 1024)
        XCTAssertGreaterThan(result.stderr.utf8.count, 150 * 1024)
        XCTAssertEqual(result.lastLineSummary, "FINAL_SUMMARY_LINE")
    }

    func testRunScriptTimeoutTerminatesPromptly() async throws {
        let dir = try makeTempDirectory(name: "run-timeout-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: dir)
        let script = """
        #!/bin/zsh
        # @capi.title Slow Script
        # @capi.mode compact
        echo "started"
        sleep 10
        echo "should not reach"
        """
        let command = try store.saveGeneratedScript(fileName: "slow.sh", content: script)

        let start = Date()
        let result = await ScriptCommandRunner.run(command, timeoutSeconds: 0.3)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertTrue(result.timedOut)
        XCTAssertFalse(result.cancelled)
        XCTAssertNotEqual(result.exitCode, 0)
        XCTAssertLessThan(elapsed, 3.0, "Timeout termination should not hang waiting for child sleep process")
    }

    func testRunScriptRespectsTaskCancellation() async throws {
        let dir = try makeTempDirectory(name: "run-cancel-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: dir)
        let script = """
        #!/bin/zsh
        # @capi.title Cancellable Script
        # @capi.mode silent
        sleep 10
        """
        let command = try store.saveGeneratedScript(fileName: "cancellable.sh", content: script)

        let task = Task {
            await ScriptCommandRunner.run(command, timeoutSeconds: 10)
        }

        try await Task.sleep(nanoseconds: 150_000_000)
        let cancelStart = Date()
        task.cancel()

        let result = await task.value
        let cancelElapsed = Date().timeIntervalSince(cancelStart)

        XCTAssertTrue(result.cancelled)
        XCTAssertFalse(result.timedOut)
        XCTAssertLessThan(cancelElapsed, 3.0)
    }

    func testRunScriptHonorsCurrentDirectoryPath() async throws {
        let scriptsDir = try makeTempDirectory(name: "run-cwd-scripts-\(UUID().uuidString)")
        let workDir = try makeTempDirectory(name: "run-cwd-target-\(UUID().uuidString)")
        let store = ScriptCommandStore(scriptsDirectory: scriptsDir)
        let script = """
        #!/bin/zsh
        # @capi.title Print Working Directory
        # @capi.mode compact
        # @capi.currentDirectoryPath \(workDir.path)
        pwd
        """
        let command = try store.saveGeneratedScript(fileName: "pwd-check.sh", content: script)

        let result = await ScriptCommandRunner.run(command, timeoutSeconds: 10)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(
            URL(fileURLWithPath: result.lastLineSummary).resolvingSymlinksInPath().path,
            workDir.resolvingSymlinksInPath().path
        )
    }
}
