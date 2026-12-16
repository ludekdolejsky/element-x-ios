// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct NitroUploadImagePreview<Fallback: View>: View {
    let mediaURLs: [URL]
    let mediaEditVersion: Int
    @Binding var currentIndex: Int
    @ViewBuilder let fallback: (URL) -> Fallback
    
    var body: some View {
        if mediaURLs.count == 1, let url = mediaURLs.first {
            page(for: url)
        } else {
            TabView(selection: $currentIndex) {
                ForEach(mediaURLs.indices, id: \.self) { index in
                    page(for: mediaURLs[index]).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }
    
    private func page(for url: URL) -> some View {
        NitroUploadImagePage(url: url, revision: mediaEditVersion) { fallback(url) }
    }
}

private struct NitroUploadImagePage<Fallback: View>: View {
    let url: URL
    let revision: Int
    @ViewBuilder let fallback: () -> Fallback
    @State private var image: UIImage?
    @State private var isLoading = true
    
    private struct LoadID: Hashable {
        let url: URL
        let revision: Int
    }
    
    var body: some View {
        Group {
            if let image {
                NitroUploadZoomableImage(image: image)
                    .accessibilityLabel(L10n.a11yPhotoPreview)
            } else if isLoading {
                ProgressView()
            } else {
                fallback()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: LoadID(url: url, revision: revision)) {
            image = nil
            isLoading = true
            let loaded = await Task.detached(priority: .userInitiated) { NitroUploadImageLoader.load(url) }.value
            guard !Task.isCancelled else { return }
            image = loaded
            isLoading = false
        }
    }
}

nonisolated enum NitroUploadImageLoader {
    static func supports(_ urls: [URL]) -> Bool {
        !urls.isEmpty && urls.allSatisfy { url in
            guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else { return false }
            return [UTType.jpeg, .png, .heic, .heif, .tiff, .bmp].contains { type.conforms(to: $0) }
        }
    }
    
    static func load(_ url: URL) -> UIImage? {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) == 1,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 2048,
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}

private struct NitroUploadZoomableImage: UIViewRepresentable {
    let image: UIImage
    
    func makeUIView(context: Context) -> ImageScrollView {
        ImageScrollView()
    }
    
    func updateUIView(_ view: ImageScrollView, context: Context) {
        guard view.imageView.image !== image else { return }
        view.imageView.image = image
        view.viewport = .zero
        view.setNeedsLayout()
    }
    
    final class ImageScrollView: UIScrollView, UIScrollViewDelegate {
        let imageView = UIImageView()
        var viewport: CGSize = .zero
        
        init() {
            super.init(frame: .zero)
            delegate = self
            contentInsetAdjustmentBehavior = .never
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            imageView.contentMode = .scaleAspectFit
            addSubview(imageView)
        }
        
        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError()
        }
        
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let image = imageView.image, bounds.width > 0, bounds.height > 0,
                  image.size.width > 0, image.size.height > 0 else { return }
            if viewport != bounds.size {
                viewport = bounds.size
                maximumZoomScale = max(1, maximumZoomScale)
                minimumZoomScale = min(1, minimumZoomScale)
                zoomScale = 1
                imageView.frame = CGRect(origin: .zero, size: image.size)
                contentSize = image.size
                let fit = min(bounds.width / image.size.width, bounds.height / image.size.height)
                maximumZoomScale = fit * 4
                minimumZoomScale = fit
                zoomScale = fit
            }
            centreImage()
        }
        
        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }
        
        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centreImage()
        }
        
        private func centreImage() {
            let horizontal = max(0, (bounds.width - imageView.frame.width) / 2)
            let vertical = max(0, (bounds.height - imageView.frame.height) / 2)
            let inset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
            if contentInset != inset {
                contentInset = inset
            }
        }
    }
}
