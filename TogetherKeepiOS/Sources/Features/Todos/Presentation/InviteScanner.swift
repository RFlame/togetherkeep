import AVFoundation
import SwiftUI

/// 扫码页（设计稿 `.scan-shell`）：整页深色 #151310，内容垂直居中、间距 16；
/// 15pt 标题、196pt 取景框、提示文字、「手动输入邀请码」整行按钮、「取消」文字按钮。
struct InviteScanner: View {
    var onUnavailable: (String) -> Void = { _ in }
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var device: AVCaptureDevice?
    @State private var cameraError: String?
    @State private var invalidCode = false

    private static let paperText = Color(red: 244 / 255, green: 239 / 255, blue: 227 / 255)   // #f4efe3
    private static let scanGold = Color(red: 238 / 255, green: 211 / 255, blue: 151 / 255)    // #eed397

    var body: some View {
        ZStack {
            Color(red: 21 / 255, green: 19 / 255, blue: 16 / 255).ignoresSafeArea()
            VStack(spacing: 16) {
                PaperText("扫描邀请二维码", size: 15, weight: .semibold, color: Self.paperText, lineHeight: 24)
                viewfinder
                PaperText("将收到的邀请二维码对准相机", size: 12.5,
                          color: Color(red: 207 / 255, green: 199 / 255, blue: 182 / 255), lineHeight: 19.375)
                Button { dismiss() } label: {
                    PaperText("手动输入邀请码", size: 13.5, weight: .semibold, color: Self.paperText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color(red: 43 / 255, green: 38 / 255, blue: 32 / 255), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("手动输入邀请码"))
                if invalidCode {
                    // 设计稿 `.scan-note`：上边框 1pt #3a342b，上内边距 10，11pt，#b9b0a0。
                    PaperText("未识别为 TogetherKeep 邀请，请重扫或手动输入邀请码。", size: 11,
                              color: Color(red: 185 / 255, green: 176 / 255, blue: 160 / 255), lineHeight: 17.6,
                              alignment: .center)
                        .padding(.top, 10)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color(red: 58 / 255, green: 52 / 255, blue: 43 / 255)).frame(height: 1)
                        }
                }
                Button { dismiss() } label: {
                    PaperText("取消", size: 12.5, weight: .semibold,
                              color: Color(red: 232 / 255, green: 201 / 255, blue: 138 / 255))
                        // 设计稿的「取消」是 44×44 的点击区（文字 25pt 宽）。
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("取消"))
            }
            .foregroundStyle(Self.paperText)
            .padding(.horizontal, 22).padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                cameraError = "当前设备没有可用相机，请手动输入邀请码。"
            }
        }
        .onChange(of: cameraError) { _, error in if let error { onUnavailable(error) } }
        .preferredColorScheme(.dark)
    }

    /// 设计稿 `.viewfinder`：196×196，圆角 14，底色 #26221b；左上 / 右下各一个 26pt 的金色取景角
    /// （2.5pt 线、圆角 4、内缩 9），中间一条 1.5pt 的渐变扫描线。相机画面裁在这个框里。
    private var viewfinder: some View {
        ZStack {
            Color(red: 38 / 255, green: 34 / 255, blue: 27 / 255)
            if let device, scenePhase == .active {
                QRScannerCamera(device: device, onCode: onCode, onInvalid: { invalidCode = true },
                                onUnavailable: { cameraError = "当前设备没有可用相机，请手动输入邀请码。" })
            } else if cameraError == nil {
                ProgressView().tint(Self.paperText)
            }
            LinearGradient(colors: [.clear, Self.scanGold, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1.5)
                .padding(.horizontal, 12)
                .offset(y: -1.25)
            CornerBracket(topLeading: true)
                .stroke(Self.scanGold, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt, lineJoin: .round))
                .frame(width: 26, height: 26)
                .padding(9)
                .frame(width: 196, height: 196, alignment: .topLeading)
            CornerBracket(topLeading: false)
                .stroke(Self.scanGold, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt, lineJoin: .round))
                .frame(width: 26, height: 26)
                .padding(9)
                .frame(width: 196, height: 196, alignment: .bottomTrailing)
        }
        .frame(width: 196, height: 196)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}

/// 取景角：26×26 的框里沿两条外边走的折线（描边 2.5pt 画在框内，外沿贴齐框边）。
private struct CornerBracket: Shape {
    let topLeading: Bool

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 1.25
        let radius: CGFloat = 4 - inset
        var path = Path()
        if topLeading {
            let left = rect.minX + inset, top = rect.minY + inset
            path.move(to: CGPoint(x: rect.maxX, y: top))
            path.addLine(to: CGPoint(x: left + radius, y: top))
            path.addQuadCurve(to: CGPoint(x: left, y: top + radius), control: CGPoint(x: left, y: top))
            path.addLine(to: CGPoint(x: left, y: rect.maxY))
        } else {
            let right = rect.maxX - inset, bottom = rect.maxY - inset
            path.move(to: CGPoint(x: rect.minX, y: bottom))
            path.addLine(to: CGPoint(x: right - radius, y: bottom))
            path.addQuadCurve(to: CGPoint(x: right, y: bottom - radius), control: CGPoint(x: right, y: bottom))
            path.addLine(to: CGPoint(x: right, y: rect.minY))
        }
        return path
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
