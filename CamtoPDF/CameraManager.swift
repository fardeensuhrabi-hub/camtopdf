import AVFoundation
import CoreImage
import SwiftUI
import UIKit
import Vision

/// A detected document outline. Points are normalized (0...1) in Vision
/// coordinates: origin at the bottom-left of the frame.
struct DocumentQuad: Equatable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    var corners: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    /// Largest corner movement between two quads, in normalized units.
    func maxMovement(from other: DocumentQuad) -> CGFloat {
        zip(corners, other.corners).map { a, b in
            hypot(a.x - b.x, a.y - b.y)
        }.max() ?? 0
    }

    /// Approximate fraction of the frame covered by the document.
    var area: CGFloat {
        var sum: CGFloat = 0
        for i in corners.indices {
            let a = corners[i]
            let b = corners[(i + 1) % corners.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }
}

/// Owns the capture session: live preview, Vision document detection on
/// video frames, auto-capture when the document is steady, manual shutter,
/// torch, and perspective flattening of each captured page.
/// Pages are handed back as UIImages and kept in memory only.
final class CameraManager: NSObject, ObservableObject {
    @Published private(set) var detectedQuad: DocumentQuad?
    /// Width / height of the (portrait) video frames, for overlay mapping.
    @Published private(set) var videoAspect: CGFloat = 9.0 / 16.0
    @Published private(set) var isTorchOn = false
    @Published private(set) var cameraUnavailable = false
    /// Changes after every captured page; the UI uses it for a flash effect.
    @Published private(set) var lastCaptureID = UUID()

    var onPageCaptured: ((UIImage) -> Void)?

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "camtopdf.session")
    private let videoQueue = DispatchQueue(label: "camtopdf.video")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let ciContext = CIContext()

    private var device: AVCaptureDevice?
    private var isConfigured = false

    // Detection / auto-capture state, touched on videoQueue (and main for
    // capture bookkeeping) — guarded by stateLock where shared.
    private let stateLock = NSLock()
    private var isActive = false
    private var isCapturingPhoto = false
    private var lastDetectionTime: TimeInterval = 0
    private var lastQuad: DocumentQuad?
    private var stableSince: TimeInterval?
    private var lastCaptureTime: TimeInterval = 0
    /// After a capture, auto-capture stays disarmed until the document
    /// leaves the frame or moves a lot, so the same page is not shot twice.
    private var autoCaptureArmed = true
    private var capturedQuad: DocumentQuad?

    // Snapshot taken when the shutter fires, used to flatten the photo.
    private var pendingQuad: DocumentQuad?
    private var pendingVideoAspect: CGFloat = 9.0 / 16.0

    // MARK: - Lifecycle

    func start() {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            // Simulator or a device without a back camera.
            cameraUnavailable = true
            return
        }
        cameraUnavailable = false
        setActive(true)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configure(with: camera)
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        setActive(false)
        setTorch(on: false)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
        DispatchQueue.main.async { [weak self] in
            self?.detectedQuad = nil
        }
        videoQueue.async { [weak self] in
            self?.lastQuad = nil
            self?.stableSince = nil
            self?.autoCaptureArmed = true
            self?.capturedQuad = nil
        }
    }

    private func setActive(_ active: Bool) {
        stateLock.lock()
        isActive = active
        stateLock.unlock()
    }

    private func configure(with camera: AVCaptureDevice) {
        device = camera
        session.beginConfiguration()
        if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }

        if let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
            session.addInput(input)
        }
        if session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        }

        // Portrait orientation for both outputs (iOS 17 rotation API).
        for output in [photoOutput, videoOutput] as [AVCaptureOutput] {
            if let connection = output.connection(with: .video),
               connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }

        if (try? camera.lockForConfiguration()) != nil {
            if camera.isFocusModeSupported(.continuousAutoFocus) {
                camera.focusMode = .continuousAutoFocus
            }
            if camera.isExposureModeSupported(.continuousAutoExposure) {
                camera.exposureMode = .continuousAutoExposure
            }
            camera.unlockForConfiguration()
        }

        session.commitConfiguration()
        isConfigured = true
    }

    // MARK: - Torch

    func toggleTorch() {
        setTorch(on: !isTorchOn)
    }

    private func setTorch(on: Bool) {
        guard let device, device.hasTorch else { return }
        sessionQueue.async { [weak self] in
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            DispatchQueue.main.async {
                self?.isTorchOn = on
            }
        }
    }

    // MARK: - Capture

    /// Manual shutter and auto-capture both come through here.
    func capturePhoto() {
        stateLock.lock()
        let busy = isCapturingPhoto
        if !busy { isCapturingPhoto = true }
        stateLock.unlock()
        guard !busy else { return }

        pendingQuad = detectedQuad
        pendingVideoAspect = videoAspect
        lastCaptureTime = Date().timeIntervalSince1970
        autoCaptureArmed = false
        capturedQuad = detectedQuad

        let settings = AVCapturePhotoSettings()
        settings.flashMode = .off // the torch toggle is the light control
        photoOutput.capturePhoto(with: settings, delegate: self)
    }
}

// MARK: - Document detection on video frames

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date().timeIntervalSince1970
        // Throttle Vision to roughly 8 frames per second.
        guard now - lastDetectionTime >= 0.12 else { return }
        lastDetectionTime = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let height = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        if height > 0 {
            let aspect = width / height
            DispatchQueue.main.async { [weak self] in
                guard let self, abs(self.videoAspect - aspect) > 0.01 else { return }
                self.videoAspect = aspect
            }
        }

        let request = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([request])

        var quad: DocumentQuad?
        if let observation = request.results?.first as? VNRectangleObservation {
            let candidate = DocumentQuad(
                topLeft: observation.topLeft,
                topRight: observation.topRight,
                bottomRight: observation.bottomRight,
                bottomLeft: observation.bottomLeft
            )
            // Ignore tiny or full-frame false positives.
            if candidate.area > 0.10 && candidate.area < 0.98 {
                quad = candidate
            }
        }

        publish(quad)
        updateAutoCapture(with: quad, now: now)
        lastQuad = quad
    }

    private func publish(_ quad: DocumentQuad?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch (self.detectedQuad, quad) {
            case (nil, nil):
                return
            case let (old?, new?) where old.maxMovement(from: new) < 0.002:
                return // avoid pointless SwiftUI updates
            default:
                self.detectedQuad = quad
            }
        }
    }

    private func updateAutoCapture(with quad: DocumentQuad?, now: TimeInterval) {
        guard let quad else {
            stableSince = nil
            autoCaptureArmed = true
            capturedQuad = nil
            return
        }

        // Re-arm once the document has clearly moved from the captured spot.
        if !autoCaptureArmed, let captured = capturedQuad,
           quad.maxMovement(from: captured) > 0.06 {
            autoCaptureArmed = true
            capturedQuad = nil
        }

        if let last = lastQuad, quad.maxMovement(from: last) < 0.012 {
            if stableSince == nil { stableSince = now }
        } else {
            stableSince = now
        }

        stateLock.lock()
        let active = isActive
        let busy = isCapturingPhoto
        stateLock.unlock()

        guard active, !busy, autoCaptureArmed,
              let stableSince, now - stableSince >= 0.9,
              now - lastCaptureTime >= 2.5 else { return }

        self.stableSince = nil
        DispatchQueue.main.async { [weak self] in
            self?.capturePhoto()
        }
    }
}

// MARK: - Photo capture + perspective flattening

extension CameraManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        stateLock.lock()
        isCapturingPhoto = false
        stateLock.unlock()

        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let rawImage = UIImage(data: data) else { return }

        let upright = rawImage.normalizedOrientation()
        let page: UIImage
        if let quad = pendingQuad {
            page = flattened(upright, quad: quad, videoAspect: pendingVideoAspect) ?? upright
        } else {
            page = upright
        }
        pendingQuad = nil

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lastCaptureID = UUID()
            self.onPageCaptured?(page)
        }
    }

    /// Crops and perspective-corrects the photo to the detected document.
    /// The quad was measured on the video frame, whose aspect differs from
    /// the photo's; both are center crops of the same sensor, so the quad is
    /// remapped between the two aspects before flattening.
    private func flattened(_ image: UIImage, quad: DocumentQuad, videoAspect: CGFloat) -> UIImage? {
        guard let ciImage = CIImage(image: image) else { return nil }
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }
        let photoAspect = extent.width / extent.height

        func remap(_ point: CGPoint) -> CGPoint {
            var x = point.x
            var y = point.y
            if videoAspect < photoAspect {
                x = 0.5 + (x - 0.5) * (videoAspect / photoAspect)
            } else if photoAspect < videoAspect {
                y = 0.5 + (y - 0.5) * (photoAspect / videoAspect)
            }
            // Vision and Core Image both use a bottom-left origin.
            return CGPoint(x: x * extent.width, y: y * extent.height)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgPoint: remap(quad.topLeft)), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: remap(quad.topRight)), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: remap(quad.bottomRight)), forKey: "inputBottomRight")
        filter.setValue(CIVector(cgPoint: remap(quad.bottomLeft)), forKey: "inputBottomLeft")

        guard let output = filter.outputImage,
              let cgImage = ciContext.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

private extension UIImage {
    /// Redraws the image so its orientation is baked in (.up).
    func normalizedOrientation() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

// MARK: - Live preview

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        if let connection = view.previewLayer.connection,
           connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        // The connection may only exist after the session is configured.
        if let connection = uiView.previewLayer.connection,
           connection.isVideoRotationAngleSupported(90),
           connection.videoRotationAngle != 90 {
            connection.videoRotationAngle = 90
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer {
            // swiftlint:disable:next force_cast
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
