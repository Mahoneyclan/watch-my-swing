// The live camera picture, kept upright as the device turns. Shows the whole frame being filmed.
import AVFoundation
import SwiftUI

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession?
    /// Changes when filming starts, so the picture can be turned upright once the camera exists.
    let isRunning: Bool

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.videoGravity = .resizeAspect
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ view: PreviewUIView, context: Context) {
        view.previewLayer.session = session
        view.updateRotation()
    }
}

final class PreviewUIView: UIView {
    override static var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // The layer class is set just above, so this cast can't fail.
        layer as! AVCaptureVideoPreviewLayer
    }

    private var rotation: AVCaptureDevice.RotationCoordinator?

    override func layoutSubviews() {
        super.layoutSubviews()
        updateRotation()
    }

    func updateRotation() {
        if rotation == nil, let camera = previewLayer.session?.inputs
            .compactMap({ ($0 as? AVCaptureDeviceInput)?.device })
            .first(where: { $0.hasMediaType(.video) }) {
            rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: previewLayer)
        }
        guard let rotation, let connection = previewLayer.connection else { return }
        let angle = rotation.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
}
