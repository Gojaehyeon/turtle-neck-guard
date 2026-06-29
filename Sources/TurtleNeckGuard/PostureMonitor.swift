import AVFoundation
import Vision
import CoreImage

/// Captures webcam frames, runs Vision face detection, and turns the result into a
/// single "how bad is your posture right now" score in the range 0...1.
///
/// Detection strategy for a *frontal* webcam (we cannot measure the side-profile
/// craniovertebral angle, so we track change-from-baseline instead):
///   - When you crane your head forward toward the screen, your face gets CLOSER
///     to the camera, so its bounding box grows.
///   - You usually also drop your chin, so the face center slides DOWN the frame.
/// We calibrate a "good posture" baseline once, then compare every frame to it.
final class PostureMonitor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {

    // MARK: Tunables
    /// Ignore growth smaller than this (8%) — normal fidgeting, breathing.
    private let deadzone = 0.08
    /// Face area this much bigger than baseline (45%) == fully craned forward.
    private let fullCoverRange = 0.37
    /// Exponential moving-average factor (higher = snappier, more jitter).
    private let smoothing = 0.25
    /// Process Vision at ~6 fps regardless of camera fps.
    private let minFrameInterval: CFTimeInterval = 1.0 / 6.0

    /// Severity must reach this (≈ extreme forward craning) to start the timer.
    private let triggerThreshold = 0.80
    /// Severity must fall below this to dismiss the turtle (hysteresis prevents flicker).
    private let releaseThreshold = 0.45
    /// Extreme posture must be held continuously this long before the turtle appears.
    private let sustainSeconds: CFTimeInterval = 2.0

    // MARK: State
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "turtle.posture.camera")
    private let sequenceHandler = VNSequenceRequestHandler()

    private var emaArea: Double = 0
    private var emaCenterY: Double = 0
    private var hasSample = false
    private var lastProcessed: CFTimeInterval = 0

    private var baselineArea: Double = 0
    private var baselineCenterY: Double = 0
    private(set) var isCalibrated = false

    // Calibration accumulator
    private var calibrating = false
    private var calibSamples: [(area: Double, centerY: Double)] = []
    private var calibUntil: CFTimeInterval = 0

    // Sustained-trigger state
    private var aboveSince: CFTimeInterval = 0
    private var active = false

    /// Called on the main queue every processed frame.
    /// `active` is true ONLY while extreme posture has been held ≥ `sustainSeconds`.
    /// `severity` (0...1) is the raw continuous signal, for the menu-bar glyph.
    var onState: ((_ active: Bool, _ severity: Double) -> Void)?
    /// Called on the main queue when calibration finishes.
    var onCalibrated: (() -> Void)?

    // MARK: Lifecycle

    func requestAccessAndStart(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun(); completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.configureAndRun() }
                    completion(granted)
                }
            }
        default:
            completion(false)
        }
    }

    private func configureAndRun() {
        session.beginConfiguration()
        session.sessionPreset = .vga640x480 // plenty for face detection, light on CPU

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
                ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(output) { session.addOutput(output) }

        session.commitConfiguration()
        queue.async { self.session.startRunning() }
    }

    /// Capture the current pose as the "good posture" reference over ~2 seconds.
    func calibrate() {
        queue.async {
            self.calibSamples.removeAll()
            self.calibrating = true
            self.calibUntil = CACurrentMediaTime() + 2.0
        }
    }

    // MARK: Frame processing

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard now - lastProcessed >= minFrameInterval else { return }
        lastProcessed = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let request = VNDetectFaceRectanglesRequest()
        do {
            try sequenceHandler.perform([request], on: pixelBuffer, orientation: .leftMirrored)
        } catch {
            return
        }

        guard let face = request.results?
            .max(by: { $0.boundingBox.area < $1.boundingBox.area }) else {
            // No face: don't punish — treat as good posture / away from desk.
            resetTrigger()
            DispatchQueue.main.async { self.onState?(false, 0) }
            return
        }

        let area = Double(face.boundingBox.area)
        let centerY = Double(face.boundingBox.midY)

        if hasSample {
            emaArea = emaArea * (1 - smoothing) + area * smoothing
            emaCenterY = emaCenterY * (1 - smoothing) + centerY * smoothing
        } else {
            emaArea = area; emaCenterY = centerY; hasSample = true
        }

        if calibrating {
            calibSamples.append((emaArea, emaCenterY))
            if now >= calibUntil, !calibSamples.isEmpty {
                baselineArea = calibSamples.map(\.area).reduce(0, +) / Double(calibSamples.count)
                baselineCenterY = calibSamples.map(\.centerY).reduce(0, +) / Double(calibSamples.count)
                calibrating = false
                isCalibrated = true
                DispatchQueue.main.async { self.onCalibrated?() }
            }
            resetTrigger()
            DispatchQueue.main.async { self.onState?(false, 0) }
            return
        }

        guard isCalibrated, baselineArea > 0 else {
            DispatchQueue.main.async { self.onState?(false, 0) }
            return
        }

        // Primary signal: how much bigger (closer) is the face vs. baseline.
        let areaRatio = emaArea / baselineArea
        let growth = areaRatio - 1.0

        // Secondary signal: face dropped below baseline (chin tuck / slouch).
        // Vision coords are bottom-left origin, so lower in frame == smaller y.
        let drop = max(0, baselineCenterY - emaCenterY) // 0...~0.3
        let dropBoost = drop * 0.8

        let raw = (growth + dropBoost - deadzone) / fullCoverRange
        let severity = min(1.0, max(0.0, raw))

        let isActive = evaluateTrigger(severity: severity, now: now)
        DispatchQueue.main.async { self.onState?(isActive, severity) }
    }

    /// Turn the continuous severity into a sustained on/off trigger.
    /// The turtle only activates after `severity` stays ≥ triggerThreshold for
    /// `sustainSeconds`, and only deactivates once it drops below releaseThreshold.
    private func evaluateTrigger(severity: Double, now: CFTimeInterval) -> Bool {
        if active {
            if severity < releaseThreshold {
                active = false
                aboveSince = 0
            }
        } else if severity >= triggerThreshold {
            if aboveSince == 0 {
                aboveSince = now
            } else if now - aboveSince >= sustainSeconds {
                active = true
            }
        } else {
            aboveSince = 0
        }
        return active
    }

    private func resetTrigger() {
        active = false
        aboveSince = 0
    }
}

private extension CGRect {
    var area: CGFloat { width * height }
}
