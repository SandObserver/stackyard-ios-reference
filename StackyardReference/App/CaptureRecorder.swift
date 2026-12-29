import AVFoundation
import ReplayKit
import UIKit

/// Records the app's own screen when the launch environment names a capture
/// (`SY_CAPTURE`, with `SY_CAPTURE_SECONDS` as the longest run). Stops early on
/// the Darwin notification `stopNotification`. Writes Documents/captures/<name>.mp4
/// and <name>.csv: one row per frame and per touch, on the host clock.
enum CaptureRecorder {
    static let stopNotification = "com.sandobserver.stackyardreference.capture.stop"
    private static var running = false
    private static var pendingStop: CheckedContinuation<Void, Never>?

    private static func stopNow() {
        pendingStop?.resume()
        pendingStop = nil
    }

    static func startIfAsked(in scene: UIWindowScene) {
        let environment = ProcessInfo.processInfo.environment
        guard !running, let name = environment["SY_CAPTURE"], !name.isEmpty else { return }
        running = true
        let seconds = Double(environment["SY_CAPTURE_SECONDS"] ?? "") ?? 8
        let folder = URL.documentsDirectory.appending(path: "captures", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = CaptureWriter(video: folder.appending(path: "\(name).mp4"), log: folder.appending(path: "\(name).csv"))
        let touches = TouchLog(writer: writer)
        for window in scene.windows { window.addGestureRecognizer(touches) }

        let recorder = RPScreenRecorder.shared()
        recorder.isMicrophoneEnabled = false
        writer.start(recorder)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { CaptureRecorder.stopNow() } } },
            stopNotification as CFString, nil, .deliverImmediately
        )
        Task {
            await withCheckedContinuation { stop in
                pendingStop = stop
                Task {
                    try? await Task.sleep(for: .seconds(seconds))
                    stopNow()
                }
            }
            touches.view?.removeGestureRecognizer(touches)
            await withCheckedContinuation { finished in
                writer.stop(recorder) { finished.resume() }
            }
            markFinished(in: scene)
        }
    }
}

extension CaptureRecorder {
    /// Shows the test runner that the files are complete. Added after
    /// recording stops, so it never appears in a capture.
    @MainActor fileprivate static func markFinished(in scene: UIWindowScene) {
        let marker = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        marker.alpha = 0.02
        marker.isAccessibilityElement = true
        marker.accessibilityIdentifier = "CaptureFinished"
        marker.accessibilityLabel = "Capture finished"
        scene.keyWindow?.addSubview(marker)
    }
}

/// Logs every touch without taking part in gesture recognition.
private final class TouchLog: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let writer: CaptureWriter

    init(writer: CaptureWriter) {
        self.writer = writer
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    private func log(_ phase: String, _ touches: Set<UITouch>) {
        for touch in touches {
            let point = touch.location(in: nil)
            writer.note("touch-\(phase),\(touch.timestamp),\(point.x),\(point.y)")
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { log("began", touches) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { log("moved", touches) }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        log("ended", touches)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        log("cancelled", touches)
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Writes frames as they arrive. ReplayKit calls `append` on its own queue.
nonisolated final class CaptureWriter: @unchecked Sendable {
    private let video: URL
    private let log: URL
    private let lock = NSLock()
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var lines = ["kind,time,x,y"]
    private var done = false
    private var lastOrientation = -1

    init(video: URL, log: URL) {
        self.video = video
        self.log = log
        try? FileManager.default.removeItem(at: video)
        try? FileManager.default.removeItem(at: log)
    }

    /// ReplayKit calls these handlers off the main thread. They must stay
    /// nonisolated, or the app traps on the first frame.
    func start(_ recorder: RPScreenRecorder) {
        recorder.startCapture { [self] buffer, type, _ in
            if type == .video { append(buffer) }
        } completionHandler: { [self] error in
            if let error { note("error,\(error.localizedDescription)") }
        }
    }

    func stop(_ recorder: RPScreenRecorder, then completion: @escaping @Sendable () -> Void) {
        recorder.stopCapture { [self] _ in finish(then: completion) }
    }

    func note(_ line: String) {
        lock.withLock { lines.append(line) }
    }

    func append(_ buffer: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !done, CMSampleBufferDataIsReady(buffer), let format = CMSampleBufferGetFormatDescription(buffer) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        if writer == nil {
            let size = CMVideoFormatDescriptionGetDimensions(format)
            guard let made = try? AVAssetWriter(outputURL: video, fileType: .mp4) else { return }
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 40_000_000, AVVideoExpectedSourceFrameRateKey: 60],
            ]
            let track = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            track.expectsMediaDataInRealTime = true
            made.add(track)
            made.startWriting()
            made.startSession(atSourceTime: time)
            writer = made
            input = track
            lines.append("start,\(time.seconds),\(size.width),\(size.height)")
        }
        guard let input, input.isReadyForMoreMediaData else {
            lines.append("dropped,\(time.seconds),,")
            return
        }
        let orientation = (CMGetAttachment(buffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber)?.intValue ?? 0
        if orientation != lastOrientation {
            lastOrientation = orientation
            lines.append("orientation,\(time.seconds),\(orientation),")
        }
        if input.append(buffer) { lines.append("frame,\(time.seconds),,") }
    }

    private func finish(then completion: @escaping @Sendable () -> Void) {
        lock.lock()
        done = true
        let writer = writer
        let text = lines.joined(separator: "\n") + "\n"
        lock.unlock()
        input?.markAsFinished()
        let log = log
        guard let writer else {
            try? (text + "end,no-frames,,\n").write(to: log, atomically: true, encoding: .utf8)
            return completion()
        }
        writer.finishWriting {
            try? (text + "end,\(CACurrentMediaTime()),,\n").write(to: log, atomically: true, encoding: .utf8)
            completion()
        }
    }
}
