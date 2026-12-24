import AppKit
import HeliumAgent

/// The Claude app adds tools from a file that it is asked to open, and has the person confirm it there.
enum ClaudeApp {
    static var location: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") }

    static func add(helper: String) async throws {
        guard let claude = location else { throw CocoaError(.fileNoSuchFile) }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let files = try ClaudeExtension.files(helper: helper, version: version, icon: icon)
        let bundle = try await pack(files, into: FileManager.default.temporaryDirectory.appending(path: "Claude Extension", directoryHint: .isDirectory))
        try await NSWorkspace.shared.open([bundle], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration())
    }

    @concurrent private static func pack(_ files: [String: Data], into folder: URL) async throws -> URL {
        let contents = folder.appending(path: "contents", directoryHint: .isDirectory)
        let bundle = folder.appending(path: "Helium Studio.mcpb")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        for (name, data) in files { try data.write(to: contents.appending(path: name)) }

        let zip = Process()
        zip.executableURL = URL(filePath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--norsrc", "--noextattr", contents.path, bundle.path]
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        return bundle
    }

    private static var icon: Data {
        let side = 512
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:]) ?? Data()
    }
}
