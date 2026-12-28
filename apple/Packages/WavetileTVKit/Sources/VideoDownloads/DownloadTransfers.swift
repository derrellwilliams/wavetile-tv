import Foundation
import JellyfinKit
import os

/// Runs the transfers in a background `URLSession`, so a film keeps downloading while the app is
/// suspended and finishes even if the system ends the app (`DownloadManager` in the music app).
/// It only moves bytes; what to download next is `DownloadsStore`'s call, through `Event`s.
public final class DownloadTransfers: NSObject, Sendable {
    public enum Event: Sendable {
        case progress(id: String, bytes: Int64, total: Int64)
        /// The file is in the folder under its name.
        case finished(id: String, bytes: Int64)
        /// `resumeData` picks up where it stopped; `retry` is false when trying again won't help.
        case failed(id: String, note: String, resumeData: Data?, retry: Bool)
        /// A transfer ended on another host: everything stopped to protect the sign-in.
        case redirected(id: String)
        /// The server said the sign-in is no longer good.
        case unauthorized(id: String)
    }

    public let folder: URL
    private let identifier: String
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let log = Logger(subsystem: "com.derrellwilliams.wavetiletv", category: "downloads")

    private struct State {
        var session: URLSession?
        var handler: (@Sendable (Event) -> Void)?
        var limits: [String: Int64] = [:]
        var lastReport: [String: Int64] = [:]
    }

    /// Stable across launches and unique per account, so a relaunch reconnects to its transfers.
    public static func sessionIdentifier(scope: String) -> String {
        "com.derrellwilliams.wavetiletv.downloads.\(DownloadFolder.hashed(scope))"
    }

    public init(scope: String, folder: URL) {
        identifier = Self.sessionIdentifier(scope: scope)
        self.folder = folder
        super.init()
    }

    /// Starts listening, and reconnects to transfers from an earlier launch. Events come on a
    /// background queue.
    public func connect(_ handler: @escaping @Sendable (Event) -> Void) {
        state.withLock { $0.handler = handler }
        _ = session
    }

    private var session: URLSession {
        state.withLock { state in
            if let session = state.session { return session }
            let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
            configuration.sessionSendsLaunchEvents = true
            configuration.isDiscretionary = false
            // A conversion is made as it's sent; give the server time between pieces.
            configuration.timeoutIntervalForRequest = 120
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            state.session = session
            return session
        }
    }

    public func start(_ request: URLRequest, id: String, fileName: String, limit: Int64, cellular: Bool) {
        var request = request
        request.allowsCellularAccess = cellular
        request.allowsExpensiveNetworkAccess = cellular
        let task = session.downloadTask(with: request)
        begin(task, id: id, fileName: fileName, limit: limit)
    }

    /// Picks up a dropped transfer. Resume data carries the original request, header included.
    public func resume(_ data: Data, id: String, fileName: String, limit: Int64) {
        begin(session.downloadTask(withResumeData: data), id: id, fileName: fileName, limit: limit)
    }

    private func begin(_ task: URLSessionDownloadTask, id: String, fileName: String, limit: Int64) {
        task.taskDescription = "\(id)/\(fileName)"
        state.withLock {
            $0.limits[id] = limit
            $0.lastReport[id] = nil
        }
        task.resume()
    }

    /// The items with a transfer running or waiting in the system.
    public func runningIDs() async -> Set<String> {
        Set(await session.allTasks.filter { $0.state == .running || $0.state == .suspended }.compactMap { Self.parse($0.taskDescription)?.id })
    }

    public func cancel(id: String) async {
        for task in await session.allTasks where Self.parse(task.taskDescription)?.id == id { task.cancel() }
    }

    public func cancelAll() async {
        for task in await session.allTasks { task.cancel() }
    }

    /// Sign-out: nothing more runs or reconnects.
    public func invalidate() {
        state.withLock { $0.handler = nil }
        session.invalidateAndCancel()
    }

    private func send(_ event: Event) {
        state.withLock { $0.handler }?(event)
    }

    /// "id/name" back to its parts, both checked: they reach the file system.
    static func parse(_ description: String?) -> (id: String, fileName: String)? {
        guard let parts = description?.split(separator: "/"), parts.count == 2 else { return nil }
        let id = String(parts[0]), name = String(parts[1])
        guard id.wholeMatch(of: /[A-Za-z0-9_-]{1,128}/) != nil, DownloadRules.isSafeFileName(name) else { return nil }
        return (id, name)
    }

    /// Rejects an empty body and text, JSON, XML or HTML (a proxy's login page or an error), which
    /// would show as downloaded and not play.
    public static func looksLikeVideo(_ response: URLResponse?, bytes: Int64) -> Bool {
        guard bytes > 0 else { return false }
        let type = response?.mimeType?.lowercased() ?? ""
        return !(type.hasPrefix("text/") || type.contains("json") || type.contains("xml") || type.contains("html"))
    }

    /// The first update, then one every 4 MB: each one redraws the screen. (No subtraction from a
    /// sentinel: `written - Int64.min` overflows, and Swift stops the app on overflow.)
    static func isWorthReporting(written: Int64, last: Int64?) -> Bool {
        guard let last else { return true }
        return written < last || written - last >= 4_000_000
    }

    /// Words for a failed response (`failureNote` in `src/downloads/store.ts`).
    public static func note(status: Int) -> String {
        switch status {
        case 401, 403: "Your server doesn’t let this user download. Turn on Allow media downloads for them in Jellyfin."
        case 404: "Your server doesn’t have this file any more."
        case 500..<600: "Your server had a problem making the file. Try again later."
        default: "The download stopped (\(status)). Try again."
        }
    }
}

extension DownloadTransfers: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let (id, _) = Self.parse(downloadTask.taskDescription) else { return }
        let (limit, report) = state.withLock { state -> (Int64, Bool) in
            let limit = state.limits[id] ?? .max
            guard Self.isWorthReporting(written: totalBytesWritten, last: state.lastReport[id]) else { return (limit, false) }
            state.lastReport[id] = totalBytesWritten
            return (limit, true)
        }
        if max(totalBytesWritten, totalBytesExpectedToWrite) > limit {
            downloadTask.cancel()
            send(.failed(id: id, note: "This is much bigger than expected, so it was stopped.", resumeData: nil, retry: false))
            return
        }
        if report { send(.progress(id: id, bytes: totalBytesWritten, total: max(0, totalBytesExpectedToWrite))) }
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let (id, name) = Self.parse(downloadTask.taskDescription) else { return }
        if redirectedOffOrigin(downloadTask) {
            send(.redirected(id: id))
            return
        }
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            send(http.statusCode == 401 ? .unauthorized(id: id) : .failed(id: id, note: Self.note(status: http.statusCode), resumeData: nil, retry: false))
            return
        }
        let received = (try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        guard Self.looksLikeVideo(downloadTask.response, bytes: received) else {
            send(.failed(id: id, note: "Your server didn’t send a video.", resumeData: nil, retry: false))
            return
        }
        // The temporary file goes when this returns, so it moves now.
        let destination = folder.appending(path: name)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            try (destination as NSURL).setResourceValue(FileProtectionType.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
            send(.finished(id: id, bytes: received))
        } catch {
            send(.failed(id: id, note: "Couldn’t save the file. Check there’s room on this iPhone.", resumeData: nil, retry: false))
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let (id, _) = Self.parse(task.taskDescription) else { return }
        if (error as? URLError)?.code == .cancelled, (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] == nil { return }
        if redirectedOffOrigin(task) {
            send(.redirected(id: id))
            return
        }
        log.error("Download stopped: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
        let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let note = (error as? URLError)?.code == .notConnectedToInternet ? "Waiting for a connection." : "The download stopped. It will try again."
        send(.failed(id: id, note: note, resumeData: resumeData, retry: true))
    }

    // Security: a background session follows redirects on its own without asking (so
    // `RedirectGuard` can't run), and the request carries the token. This check runs after: a
    // transfer that ended on another origin stops the queue, so at most one request leaks.
    private func redirectedOffOrigin(_ task: URLSessionTask) -> Bool {
        RedirectGuard.leftOrigin(requested: task.originalRequest?.url, ended: task.currentRequest?.url ?? task.response?.url)
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = BackgroundSessionEvents.finished(identifier)
        DispatchQueue.main.async { completion?() }
    }
}

/// Holds the handler iOS gives the app delegate when it relaunches the app to deliver transfer
/// events. The matching `DownloadTransfers` calls it once they're delivered.
public enum BackgroundSessionEvents {
    private struct Events {
        var handlers: [String: @Sendable () -> Void] = [:]
        /// Sessions whose events finished before the delegate stored a handler.
        var finishedEarly: Set<String> = []
    }

    private static let events = OSAllocatedUnfairLock(initialState: Events())

    public static func store(_ identifier: String, completion: @escaping @Sendable () -> Void) {
        let alreadyFinished = events.withLock { events in
            if events.finishedEarly.remove(identifier) != nil { return true }
            events.handlers[identifier] = completion
            return false
        }
        if alreadyFinished { DispatchQueue.main.async { completion() } }
    }

    static func finished(_ identifier: String) -> (@Sendable () -> Void)? {
        events.withLock { events in
            if let handler = events.handlers.removeValue(forKey: identifier) { return handler }
            events.finishedEarly.insert(identifier)
            return nil
        }
    }
}
