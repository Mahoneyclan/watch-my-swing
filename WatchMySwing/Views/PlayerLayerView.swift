// Shows one video player's picture: the whole picture scaled to fit, or, with a framing, zoomed in on the
// golfer so both views of a swing show them the same size.
import AVFoundation
import SwiftUI

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    var framing: GolferFraming?

    func makeUIView(context: Context) -> PlayerUIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.framing = framing
        return view
    }

    func updateUIView(_ view: PlayerUIView, context: Context) {
        view.playerLayer.player = player
        view.framing = framing
    }
}

final class PlayerUIView: UIView {
    let playerLayer = AVPlayerLayer()
    var framing: GolferFraming? {
        didSet { if framing != oldValue { setNeedsLayout() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        layer.addSublayer(playerLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let framing, bounds.width > 0 else {
            playerLayer.videoGravity = .resizeAspect
            playerLayer.frame = bounds
            return
        }
        // Scale the whole picture so the crop fills this view, then slide it so the crop is what shows.
        let crop = framing.crop(for: bounds.size)
        let scale = bounds.width / crop.width
        playerLayer.videoGravity = .resize
        playerLayer.frame = CGRect(x: -crop.minX * scale, y: -crop.minY * scale,
                                   width: framing.picture.width * scale, height: framing.picture.height * scale)
    }
}
