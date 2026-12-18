import AVFoundation
import SwiftUI

struct InviteScanner: View {
    var onUnavailable: (String) -> Void = { _ in }
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var device: AVCaptureDevice?
    @State private var cameraError: String?
    @State private var invalidCode = false

    var body: some View {
        NavigationStack {
            Group {
                if let cameraError {
                    ContentUnavailableView("无法扫码", systemImage: "camera",
                                           description: Text(cameraError))
                } else if let device, scenePhase == .active {
                    QRScannerCamera(device: device, onCode: onCode, onInvalid: { invalidCode = true },
                                    onUnavailable: { cameraError = "相机暂时不可用，请手动输入邀请码。" })
                        .overlay {
                            RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: 2)
                                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 240).padding()
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                        .safeAreaInset(edge: .bottom) {
                            Text(invalidCode ? "未识别为相互记邀请，请扫描创建者出示的二维码。"
                                             : "将收到的邀请二维码对准相机")
                                .multilineTextAlignment(.center).padding()
                                .frame(maxWidth: .infinity).background(.regularMaterial)
                        }
                } else {
                    ProgressView("正在打开相机")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("手动输入邀请码") { dismiss() }
                    .frame(maxWidth: .infinity, minHeight: 44).background(.thinMaterial)
            }
            .navigationTitle("扫描邀请二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .task {
                guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video) else {
                    cameraError = "当前设备没有可用相机，请手动输入邀请码。"
                    return
                }
                let authorization = AVCaptureDevice.authorizationStatus(for: .video)
                let allowed = authorization == .notDetermined
                    ? await AVCaptureDevice.requestAccess(for: .video) : authorization == .authorized
                guard !Task.isCancelled else { return }
                if allowed {
                    device = camera
                } else {
                    cameraError = "请手动输入邀请码，或在系统设置中允许相互记访问相机。"
                }
            }
        }
        .onChange(of: cameraError) { _, error in if let error { onUnavailable(error) } }
        .preferredColorScheme(.dark)
    }
}

private final class CameraPreview: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?

    func followRotation(of device: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,
                                                  options: [.initial, .new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                guard let connection = self?.previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                connection.videoRotationAngle = angle
            }
        }
    }
}

private struct QRScannerCamera: UIViewRepresentable {
    let device: AVCaptureDevice
    let onCode: (String) -> Void
    let onInvalid: () -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(camera: self) }

    func makeUIView(context: Context) -> CameraPreview {
        let view = CameraPreview()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = context.coordinator.session
        context.coordinator.start(preview: view)
        return view
    }

    func updateUIView(_ view: CameraPreview, context: Context) {}

    static func dismantleUIView(_ view: CameraPreview, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "com.togetherkeep.scanner.camera")
        private let camera: QRScannerCamera
        // Delegate results, notifications and teardown all use the main queue.
        private var acceptingResults = true
        private var observations: [NSObjectProtocol] = []

        init(camera: QRScannerCamera) { self.camera = camera }

        func start(preview: CameraPreview) {
            for event in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
                let observer = NotificationCenter.default.addObserver(forName: event, object: session,
                                                                      queue: .main) { [weak self] _ in
                    self?.unavailable()
                }
                observations.append(observer)
            }
            let device = camera.device
            queue.async {
                guard let input = try? AVCaptureDeviceInput(device: device) else {
                    DispatchQueue.main.async { self.unavailable() }
                    return
                }
                let output = AVCaptureMetadataOutput()
                self.session.beginConfiguration()
                if self.session.canAddInput(input) { self.session.addInput(input) }
                if self.session.canAddOutput(output) { self.session.addOutput(output) }
                let canScan = output.availableMetadataObjectTypes.contains(.qr)
                if canScan {
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    output.metadataObjectTypes = [.qr]
                }
                self.session.commitConfiguration()
                guard canScan else {
                    DispatchQueue.main.async { self.unavailable() }
                    return
                }
                self.session.startRunning()
                DispatchQueue.main.async { [weak preview] in
                    if self.acceptingResults { preview?.followRotation(of: device) }
                }
            }
        }

        func stop() {
            acceptingResults = false
            observations.forEach(NotificationCenter.default.removeObserver)
            observations.removeAll()
            queue.async {
                if self.session.isRunning { self.session.stopRunning() }
            }
        }

        private func unavailable() {
            guard acceptingResults else { return }
            acceptingResults = false
            camera.onUnavailable()
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard acceptingResults, !objects.isEmpty else { return }
            for case let barcode as AVMetadataMachineReadableCodeObject in objects {
                if let payload = barcode.stringValue, let code = InviteQRCode.code(from: payload) {
                    acceptingResults = false
                    camera.onCode(code)
                    return
                }
            }
            camera.onInvalid()
        }
    }
}
