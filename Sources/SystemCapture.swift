import AppKit

/// Start the macOS region picker in response to the explicit capture command.
/// The caller receives one temporary PNG, or nil if its selection was cancelled.
enum SystemCapture {
    private static let prefix = "region-"
    private static var picking = false
    private static var owned = Set<URL>()
#if CAPTURE_FIXTURES
    static var controlDown = false
    static var simulate: (Process) -> Void = { _ in fatalError("Missing capture fixture") }
#else
    private static var controlDown: Bool { NSEvent.modifierFlags.contains(.control) }
#endif
    private static func error(_ description: String) -> Error {
        NSError(domain: "Studio.RegionCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: description])
    }
    static func region(completion: @escaping (Result<URL?, Error>) -> Void) {
        guard !picking else { completion(.failure(error("Finish the current selection first."))); return }
        picking = true
        // Give the menu time to close. Control is part of the default hotkeys,
        // but while dragging it routes the system picker's output to the clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { waitForRelease(40, completion) }
    }
    private static func waitForRelease(_ remaining: Int, _ completion: @escaping (Result<URL?, Error>) -> Void) {
        if controlDown {
            guard remaining > 0 else {
                picking = false
                completion(.failure(error("Release Control before selecting an area, then try again.")))
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { waitForRelease(remaining - 1, completion) }
            return
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        let file = directory.appendingPathComponent("Selection.png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", "-t", "png", file.path]
#if CAPTURE_FIXTURES
        simulate(process)
#endif
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            owned.insert(file)
            process.terminationHandler = { task in
                let diagnostics = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async {
                    picking = false
                    let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]))
                    if task.terminationStatus == 0, bytes?.isRegularFile == true, (bytes?.fileSize ?? 0) > 0 {
                        completion(.success(file))
                        return
                    }
                    cleanup(file)
                    if diagnostics.isEmpty || diagnostics.localizedCaseInsensitiveContains("cancel") {
                        completion(.success(nil))
                    } else {
                        completion(.failure(error("Capture failed. Check Screen & System Audio Recording in System Settings → Privacy & Security, then try again. " + String(diagnostics.prefix(300)))))
                    }
                }
            }
            try process.run()
        } catch {
            picking = false
            cleanup(file)
            completion(.failure(error))
        }
    }

    static func cleanup(_ url: URL) {
        guard owned.remove(url) != nil else { return }
        try? FileManager.default.removeItem(at: url)
        // rmdir refuses a non-empty directory. Never recursively remove an arbitrary path.
        _ = url.deletingLastPathComponent().path.withCString { Darwin.rmdir($0) }
    }
}
