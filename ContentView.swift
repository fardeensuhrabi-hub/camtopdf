import AVFoundation
import SwiftUI
import UIKit

/// One scanned page. Kept in memory only — never saved to disk or Photos.
struct ScannedPage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Single flow: Welcome -> Camera -> Pages -> PDF ready sheet.
/// No settings, no accounts, nothing stored after sharing.
struct ContentView: View {
    private enum Screen {
        case welcome
        case camera
        case pages
    }

    @StateObject private var camera = CameraManager()
    @State private var screen: Screen
    @State private var permissionStatus: AVAuthorizationStatus
    @State private var pages: [ScannedPage] = []
    @State private var builtPDF: BuiltPDF?
    /// Kept separately so the sheet's onDismiss can still delete the file
    /// after `builtPDF` has been set to nil to dismiss it.
    @State private var pdfToCleanUp: BuiltPDF?
    @State private var errorMessage: String?

    init() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        _permissionStatus = State(initialValue: status)
        _screen = State(initialValue: status == .authorized ? .camera : .welcome)
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            switch screen {
            case .welcome:
                WelcomeView(status: permissionStatus) {
                    requestCameraAccess()
                }
            case .camera:
                CameraView(camera: camera, pages: pages) {
                    screen = .pages
                }
            case .pages:
                PagesView(
                    pages: $pages,
                    onBack: { screen = .camera },
                    onCreatePDF: createPDF
                )
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            camera.onPageCaptured = { image in
                pages.append(ScannedPage(image: image))
            }
        }
        .sheet(item: $builtPDF, onDismiss: {
            // The temporary PDF is deleted whenever its sheet closes,
            // whether it was shared, or the user went back to scanning.
            PDFBuilder.delete(pdfToCleanUp)
            pdfToCleanUp = nil
        }) { pdf in
            PDFReadyView(
                pdf: pdf,
                onClose: { builtPDF = nil },
                onScanMore: {
                    builtPDF = nil
                    screen = .camera
                },
                onShared: {
                    // Give the share UI a moment to finish dismissing.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        builtPDF = nil
                    }
                }
            )
            .presentationDetents([.height(640), .large])
            .presentationDragIndicator(.visible)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func requestCameraAccess() {
        switch permissionStatus {
        case .authorized:
            screen = .camera
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    permissionStatus = AVCaptureDevice.authorizationStatus(for: .video)
                    if granted {
                        screen = .camera
                    }
                }
            }
        default:
            // Denied or restricted: send the user to Settings.
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }

    private func createPDF() {
        do {
            let pdf = try PDFBuilder.makePDF(from: pages.map(\.image))
            pdfToCleanUp = pdf
            builtPDF = pdf
        } catch {
            errorMessage = "The PDF could not be created. Please try again."
        }
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    let status: AVAuthorizationStatus
    let onAllowCamera: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.13, blue: 0.10), Theme.background],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // A simple document card, echoing the paper on a desk.
            DocumentCard()
                .frame(width: 230, height: 300)
                .rotationEffect(.degrees(-4))
                .offset(y: -150)
                .opacity(0.95)

            VStack(spacing: 10) {
                Spacer()
                Text("Welcome")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Scan. Combine. Send.")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(status == .denied || status == .restricted
                     ? "Camera access is off. Turn it on in Settings to scan documents and turn them into a single PDF."
                     : "Allow camera access to scan documents and turn them into a single PDF.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)

                LimePillButton(
                    title: status == .denied || status == .restricted ? "Open Settings" : "Allow Camera",
                    systemImage: "camera",
                    action: onAllowCamera
                )
                .padding(.top, 14)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
        }
    }
}

/// Decorative sample document used on the Welcome screen.
struct DocumentCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Invoice")
                .font(.headline)
                .foregroundStyle(.black)
            ForEach(0..<9, id: \.self) { row in
                HStack(spacing: 12) {
                    Capsule().fill(Color.black.opacity(0.55))
                        .frame(width: row % 3 == 0 ? 90 : 64, height: 5)
                    Spacer()
                    Capsule().fill(Color.black.opacity(0.35))
                        .frame(width: 36, height: 5)
                }
            }
            Spacer()
            Capsule().fill(Color.black.opacity(0.7))
                .frame(width: 110, height: 6)
        }
        .padding(20)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
    }
}

// MARK: - Camera

struct CameraView: View {
    @ObservedObject var camera: CameraManager
    let pages: [ScannedPage]
    let onDone: () -> Void

    @State private var flashOpacity: Double = 0

    var body: some View {
        ZStack {
            if camera.cameraUnavailable {
                VStack(spacing: 12) {
                    Image(systemName: "camera.metering.unknown")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.secondaryText)
                    Text("No camera available on this device.")
                        .foregroundStyle(.white)
                }
                .padding()
            } else {
                CameraPreview(session: camera.session)
                    .ignoresSafeArea()
                quadOverlay
            }

            Color.white
                .opacity(flashOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 14) {
                topBar
                if camera.detectedQuad != nil {
                    Text("Document detected")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.limeText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 7)
                        .background(Theme.lime)
                        .clipShape(Capsule())
                        .transition(.opacity)
                }
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 18)
            .animation(.easeInOut(duration: 0.2), value: camera.detectedQuad != nil)
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.lastCaptureID) { _, _ in
            flashOpacity = 0.85
            withAnimation(.easeOut(duration: 0.35)) {
                flashOpacity = 0
            }
        }
    }

    private var topBar: some View {
        HStack {
            Text("Camera")
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
            Spacer()
            Button {
                camera.toggleTorch()
            } label: {
                Image(systemName: camera.isTorchOn ? "bolt.fill" : "bolt")
                    .font(.headline)
                    .foregroundStyle(camera.isTorchOn ? Theme.lime : .white)
                    .frame(width: 42, height: 42)
                    .background(.black.opacity(0.35))
                    .clipShape(Circle())
            }
            .accessibilityLabel(camera.isTorchOn ? "Turn flash off" : "Turn flash on")
        }
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            // Page counter with the latest page thumbnail.
            HStack(spacing: 8) {
                if let last = pages.last {
                    Image(uiImage: last.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 34, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                } else {
                    Image(systemName: "doc.on.doc")
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 44)
                }
                Text(pages.count == 1 ? "1 page" : "\(pages.count) pages")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.black.opacity(0.45))
            .clipShape(Capsule())
            .accessibilityLabel("\(pages.count) pages scanned")

            Spacer()

            // Manual shutter: lime ring, dark center.
            Button {
                camera.capturePhoto()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(Theme.lime, lineWidth: 5)
                        .frame(width: 76, height: 76)
                    Circle()
                        .fill(Theme.lime.opacity(0.9))
                        .frame(width: 58, height: 58)
                }
            }
            .disabled(camera.cameraUnavailable)
            .accessibilityLabel("Take photo")

            Spacer()

            Button(action: onDone) {
                Text("Done")
                    .font(.headline)
                    .foregroundStyle(pages.isEmpty ? .white.opacity(0.4) : .white)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .background(.black.opacity(0.45))
                    .clipShape(Capsule())
            }
            .disabled(pages.isEmpty)
            .accessibilityLabel("Done scanning")
        }
    }

    /// Lime outline with corner dots over the detected document.
    private var quadOverlay: some View {
        GeometryReader { geometry in
            if let quad = camera.detectedQuad {
                let points = quad.corners.map {
                    previewPoint(for: $0, in: geometry.size, videoAspect: camera.videoAspect)
                }
                ZStack {
                    Path { path in
                        path.move(to: points[0])
                        for point in points.dropFirst() {
                            path.addLine(to: point)
                        }
                        path.closeSubpath()
                    }
                    .stroke(Theme.lime, lineWidth: 3)

                    ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                        Circle()
                            .fill(Theme.lime)
                            .frame(width: 12, height: 12)
                            .position(point)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Maps a normalized Vision point (bottom-left origin) into preview
    /// coordinates, accounting for the aspect-fill crop.
    private func previewPoint(for point: CGPoint, in size: CGSize, videoAspect: CGFloat) -> CGPoint {
        let viewAspect = size.width / size.height
        let contentSize: CGSize
        if viewAspect > videoAspect {
            contentSize = CGSize(width: size.width, height: size.width / videoAspect)
        } else {
            contentSize = CGSize(width: size.height * videoAspect, height: size.height)
        }
        let origin = CGPoint(
            x: (size.width - contentSize.width) / 2,
            y: (size.height - contentSize.height) / 2
        )
        return CGPoint(
            x: origin.x + point.x * contentSize.width,
            y: origin.y + (1 - point.y) * contentSize.height
        )
    }
}

#Preview {
    ContentView()
}
