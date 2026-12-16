//
// Copyright 2026 Element Creations Ltd.
// Copyright 2026 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import ImageIO
import Kingfisher
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct NitroAnimatedImageProcessor: ImageProcessor, CacheSerializer {
    let identifier = "com.nitrovery.animated-image.v1"
    
    func data(with image: UIImage, original: Data?) -> Data? {
        original ?? image.kf.frameSource?.data ?? DefaultCacheSerializer.default.data(with: image, original: nil)
    }
    
    func image(with data: Data, options: KingfisherParsedOptionsInfo) -> UIImage? {
        process(item: .data(data), options: options)
    }
    
    func process(item: ImageProcessItem, options: KingfisherParsedOptionsInfo) -> UIImage? {
        guard case .data(let data) = item,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source),
              [UTType.png.identifier, UTType.webP.identifier].contains(type as String),
              CGImageSourceGetCount(source) > 1 else {
            return DefaultImageProcessor.default.process(item: item, options: options)
        }
        
        // Kingfisher's default processor creates static UIImages for APNG and WebP.
        return KingfisherWrapper<UIImage>.animatedImage(source: FrameSource(data: data, source: source),
                                                        options: ImageCreatingOptions(scale: options.scaleFactor,
                                                                                      preloadAll: options.preloadAllAnimationData,
                                                                                      onlyFirstFrame: options.onlyLoadFirstFrame))
    }
    
    private struct FrameSource: ImageFrameSource {
        let data: Data?
        let source: CGImageSource
        
        var frameCount: Int {
            CGImageSourceGetCount(source)
        }
        
        func frame(at index: Int, maxSize: CGSize?) -> CGImage? {
            guard let maxSize else {
                return CGImageSourceCreateImageAtIndex(source, index, nil)
            }
            return CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: max(maxSize.width, maxSize.height)
            ] as CFDictionary)
        }
        
        func duration(at index: Int) -> TimeInterval {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let webP = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
            let delay = (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? Double)
                ?? (webP?[kCGImagePropertyWebPUnclampedDelayTime] as? Double)
                ?? (webP?[kCGImagePropertyWebPDelayTime] as? Double)
                ?? 0.1
            return delay.isFinite && delay >= 0.011 ? delay : 0.1
        }
        
        func copy() -> Self {
            guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return self }
            return Self(data: data, source: source)
        }
    }
}
