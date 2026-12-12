import AVFoundation
import SwiftUI

/// Renders the live AVCaptureSession preview on GPU with horizontal mirroring.
struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewNSView {
        PreviewNSView(session: session)
    }

    func updateNSView(_ nsView: PreviewNSView, context: Context) {
        nsView.updateMirroring()
    }
}

final class PreviewNSView: NSView {
    private let previewLayer: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        self.previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspect
        layer = previewLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unsupported")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
        updateMirroring()
    }

    func updateMirroring() {
        guard let connection = previewLayer.connection, connection.isVideoMirroringSupported else {
            return
        }
        if connection.automaticallyAdjustsVideoMirroring {
            connection.automaticallyAdjustsVideoMirroring = false
        }
        if !connection.isVideoMirrored {
            connection.isVideoMirrored = true
        }
    }
}
