import SwiftUI
import UIKit

struct MediaPosterView: View {
    let posterPath: String?
    let width: CGFloat
    let height: CGFloat
    var cornerRadius: CGFloat = 8
    var size: String = "w342"

    @ObservedObject private var settings = MediaInfoSettings.shared
    @State private var image: UIImage?

    private var posterURL: URL? {
        guard let posterPath = posterPath, !posterPath.isEmpty else {
            return nil
        }
        return settings.posterURL(path: posterPath, size: size)
    }

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(.secondarySystemFill)
                    Image(systemName: "film")
                        .font(.system(size: min(width, height) * 0.3))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .task(id: "\(posterURL?.absoluteString ?? "")|\(settings.configRevision)") {
            guard let url = posterURL else {
                image = nil
                return
            }
            let loaded = await MediaImageCache.shared.image(for: url)
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}
