import AirCursorCore
import AVFoundation
import Foundation
import os
import Synchronization

enum CameraManagerError: LocalizedError, Sendable {
    case permissionDenied
    case builtInCameraUnavailable
    case configurationFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "Camera access is denied. Enable AirCursor in System Settings > Privacy & Security > Camera."
        case .builtInCameraUnavailable:
            "Built-in FaceTime camera could not be found."
        case .configurationFailed(let detail):
            "Camera setup failed: \(detail)"
        }
    }
}

/// Manages AVCaptureSession for the built-in FaceTime camera without buffering stale frames.
final class CameraManager {
    private static let logger = Logger(subsystem: "com.aircursor.app", category: "CameraManager")

    let session = AVCaptureSession()
    private(set) var isRunning = false

    private let sessionQueue = DispatchQueue(label: "com.aircursor.camera.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "com.aircursor.camera.video", qos: .userInteractive)
    private var isConfigured = false
    private var activeDelegate: SampleBufferDelegate?
    private var observationContinuation: AsyncStream<FrameTrackingResult>.Continuation?
    private var sessionObservers: [NSObjectProtocol] = []

    func start(
        handTracker: HandTrackingEngine,
        minimumConfidence: Float,
        onRuntimeError: @escaping @MainActor (String) -> Void
    ) async throws -> AsyncStream<FrameTrackingResult> {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else { throw CameraManagerError.permissionDenied }
        } else if status != .authorized {
            throw CameraManagerError.permissionDenied
        }

        let (stream, continuation) = AsyncStream<FrameTrackingResult>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        observationContinuation?.finish()
        observationContinuation = continuation

        let delegate = SampleBufferDelegate(
            handTracker: handTracker,
            minimumConfidence: minimumConfidence,
            continuation: continuation
        )
        activeDelegate = delegate

        observeRuntimeErrors(onRuntimeError: onRuntimeError)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [session, videoQueue, alreadyConfigured = self.isConfigured] in
                do {
                    if !alreadyConfigured {
                        try Self.configureSession(session, delegate: delegate, videoQueue: videoQueue)
                    } else if let output = session.outputs.first as? AVCaptureVideoDataOutput {
                        output.setSampleBufferDelegate(delegate, queue: videoQueue)
                    }
                    if !session.isRunning {
                        session.startRunning()
                    }
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }

        isConfigured = true
        isRunning = true
        Self.logger.info("Built-in FaceTime camera session started")
        return stream
    }

    func updateMinimumConfidence(_ confidence: Float) {
        activeDelegate?.updateMinimumConfidence(confidence)
    }

    func stop() {
        observationContinuation?.finish()
        observationContinuation = nil
        activeDelegate = nil
        isRunning = false

        for observer in sessionObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        sessionObservers.removeAll()

        sessionQueue.async { [session] in
            if let output = session.outputs.first as? AVCaptureVideoDataOutput {
                output.setSampleBufferDelegate(nil, queue: nil)
            }
            if session.isRunning {
                session.stopRunning()
            }
        }
        Self.logger.info("Camera session stopped")
    }

    private func observeRuntimeErrors(onRuntimeError: @escaping @MainActor (String) -> Void) {
        for observer in sessionObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        sessionObservers.removeAll()

        let runtimeObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: .main
        ) { notification in
            let error = notification.userInfo?[AVCaptureSessionErrorKey] as? NSError
            let message = error?.localizedDescription ?? "Unknown camera runtime error"
            Task { @MainActor in
                onRuntimeError(message)
            }
        }
        let interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: session,
            queue: .main
        ) { _ in
            Task { @MainActor in
                onRuntimeError("Camera session was interrupted by the system.")
            }
        }
        sessionObservers = [runtimeObserver, interruptionObserver]
    }

    nonisolated private static func configureSession(
        _ session: AVCaptureSession,
        delegate: SampleBufferDelegate,
        videoQueue: DispatchQueue
    ) throws {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera],
            mediaType: .video,
            position: .unspecified
        )
        guard let camera = discovery.devices.first else {
            throw CameraManagerError.builtInCameraUnavailable
        }

        session.beginConfiguration()
        defer { session.commitConfiguration() }

        session.sessionPreset = .hd1280x720

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: camera)
        } catch {
            throw CameraManagerError.configurationFailed(error.localizedDescription)
        }

        guard session.canAddInput(input) else {
            throw CameraManagerError.configurationFailed("Cannot add built-in camera input.")
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(delegate, queue: videoQueue)

        guard session.canAddOutput(output) else {
            throw CameraManagerError.configurationFailed("Cannot add video data output.")
        }
        session.addOutput(output)
    }
}

/// Runs exclusively on `videoQueue`; all stored state is immutable or Mutex-protected.
private nonisolated final class SampleBufferDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let handTracker: HandTrackingEngine
    private let minimumConfidence: Mutex<Float>
    private let continuation: AsyncStream<FrameTrackingResult>.Continuation

    init(
        handTracker: HandTrackingEngine,
        minimumConfidence: Float,
        continuation: AsyncStream<FrameTrackingResult>.Continuation
    ) {
        self.handTracker = handTracker
        self.minimumConfidence = Mutex(minimumConfidence)
        self.continuation = continuation
    }

    func updateMinimumConfidence(_ value: Float) {
        minimumConfidence.withLock { $0 = value }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let minConf = minimumConfidence.withLock { $0 }
        let result = handTracker.process(sampleBuffer: sampleBuffer, minimumConfidence: minConf)
        if case .skipped = result { return }
        continuation.yield(result)
    }
}
