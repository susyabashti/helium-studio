import AVFoundation
import HeliumSong

/// Fetches a sound file from the web, for an agent that has found one.
public final class Download: NSObject, URLSessionDownloadDelegate {
    /// In bytes. Ten minutes in the best quality fit into this.
    static let largest: Int64 = 250_000_000
    /// How much of a web page is searched for links. That is far more than most have.
    private static let longestPage = 3_000_000

    private let link: URL
    private var answer: CheckedContinuation<(file: URL, name: String), any Error>?
    private var problem: AudioFile.Problem?
    /// A zip file with a pack in it is meant, and no single sound.
    private let isPack: Bool

    private init(_ link: URL, isPack: Bool) { (self.link, self.isPack) = (link, isPack) }

    /// The file is in a folder for things that nobody needs for long, and the name is what the server calls it.
    public static func fetch(_ link: URL, isPack: Bool = false) async throws -> (file: URL, name: String) {
        // No cookies and no passwords: a file that everybody may have needs neither.
        try await fetch(link, isPack: isPack, with: .ephemeral)
    }

    static func fetch(_ link: URL, isPack: Bool = false, with settings: URLSessionConfiguration) async throws -> (file: URL, name: String) {
        guard Audio.isPublic(link) else { throw AudioFile.Problem("Helium only fetches files from https links on the web, and \(link.absoluteString) is not one.") }
        let queue = OperationQueue()
        (settings.timeoutIntervalForRequest, settings.timeoutIntervalForResource) = (30, 300)
        settings.httpAdditionalHeaders = ["Accept": isPack ? "*/*" : "audio/*, */*;q=0.5"]
        queue.maxConcurrentOperationCount = 1
        let download = Download(link, isPack: isPack), session = URLSession(configuration: settings, delegate: download, delegateQueue: queue), task = session.downloadTask(with: link)
        defer { session.finishTasksAndInvalidate() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    download.answer = continuation
                    task.resume()
                }
            }
        } onCancel: { task.cancel() }
    }

    // MARK: - All of these are called one after another

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let isAllowed = request.url.map(Audio.isPublic) == true
        if !isAllowed { problem = AudioFile.Problem("\(link.absoluteString) leads to a place that Helium doesn’t fetch files from.") }
        completionHandler(isAllowed ? request : nil)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytes: Int64, totalBytesWritten sum: Int64, totalBytesExpectedToWrite all: Int64) {
        guard max(sum, all) > Self.largest else { return }
        problem = AudioFile.Problem("The file at \(link.absoluteString) is larger than \(Self.largest / 1_000_000) MB.")
        downloadTask.cancel()
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo place: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard problem == nil, let answer else { return }
        guard status == 200 else { return problem = AudioFile.Problem("The server answered \(status) for \(link.absoluteString).") }
        let start = (try? FileHandle(forReadingFrom: place).read(upToCount: 512)) ?? Data()
        guard isPack ? start.starts(with: [0x50, 0x4B, 0x03, 0x04]) : Audio.kind(of: start) != nil else {
            guard !isPack else { return problem = AudioFile.Problem("\(link.absoluteString) is not a zip file. Look for the link to the file itself.") }
            let kind = downloadTask.response?.mimeType ?? "", isPage = String(decoding: start, as: UTF8.self).lowercased().contains("<html") || kind == "text/html"
            let text = isPage || kind.hasPrefix("text/") || kind.hasSuffix("json") || kind.hasSuffix("xml") ? (try? FileHandle(forReadingFrom: place).read(upToCount: Self.longestPage)) ?? Data() : Data()
            let links = Audio.links(in: String(decoding: text, as: UTF8.self), at: downloadTask.response?.url ?? link).map(\.absoluteString)
            let what = isPage ? "a web page and not a sound file." : "not a sound file that Helium can read."
            let help = links.isEmpty ? isPage ? "Look for the link to the file itself." : "\(AudioFile.kinds) work." : "It has links to these: \(links.prefix(12).joined(separator: " "))\(links.count > 12 ? " and \(links.count - 12) more" : "")"
            return problem = AudioFile.Problem("\(link.absoluteString) is \(what) \(help)")
        }
        // The system deletes the file as soon as this returns.
        let mine = FileManager.default.temporaryDirectory.appending(path: "Helium-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: place, to: mine)
            // Some servers put its folder in front of the name. Then the link has the better one.
            let last = link.lastPathComponent, name = downloadTask.response?.suggestedFilename.flatMap { $0.hasPrefix("Unknown") || $0.hasSuffix("_\(last)") ? nil : $0 } ?? last
            self.answer = nil
            answer.resume(returning: (mine, (name as NSString).deletingPathExtension.removingPercentEncoding ?? name))
        } catch {
            problem = AudioFile.Problem("The file could not be kept: \(error.localizedDescription)")
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        answer?.resume(throwing: problem ?? error ?? URLError(.badServerResponse))
        answer = nil
    }
}

/// Its properties are only touched on the queue of its session.
extension Download: @unchecked Sendable {}
