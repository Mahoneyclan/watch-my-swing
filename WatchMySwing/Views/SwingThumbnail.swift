// A small picture of a swing at impact (or the middle of a kept clip), made when first shown and kept in
// Caches so the Swings list stays quick; iOS may clear them, and they're simply made again.
import AVFoundation
import SwiftUI
import UIKit

struct SwingThumbnail: View {
    let swing: CapturedSwing

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "figure.golf").foregroundStyle(.secondary)
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
        .task(id: swing.url) { image = await Self.picture(for: swing.url, at: swing.impactInClip) }
    }

    /// Nil when the clip can't be read: the placeholder stays, and opening the swing shows what's wrong.
    @concurrent private static func picture(for clip: URL, at impact: Double?) async -> UIImage? {
        guard let folder = try? WorkingFolder(name: "Thumbnails").url() else { return nil }
        let saved = folder.appending(path: clip.deletingPathExtension().lastPathComponent + ".jpg")
        if let data = try? Data(contentsOf: saved), let image = UIImage(data: data) { return image }

        let asset = AVURLAsset(url: clip)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)
        let seconds: Double
        if let impact {
            seconds = impact
        } else {
            guard let duration = try? await asset.load(.duration) else { return nil }
            seconds = duration.seconds / 2
        }
        guard let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        else { return nil }
        let image = UIImage(cgImage: frame)
        if let jpeg = image.jpegData(compressionQuality: 0.7) {
            // Losing a saved thumbnail only means making it again next time.
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? jpeg.write(to: saved)
        }
        return image
    }
}
