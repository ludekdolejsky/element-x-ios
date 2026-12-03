//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import iosMath
import SwiftUI

/// Native, bounded math images shared by timeline text attachments. Never fetches remote resources.
enum NitroMathRenderer {
    final class Rendered: NSObject {
        let image: UIImage
        let descent: CGFloat
        
        init(image: UIImage, descent: CGFloat) {
            self.image = image
            self.descent = descent
        }
    }
    
    private static let cache: NSCache<NSString, Rendered> = {
        let cache = NSCache<NSString, Rendered>()
        cache.countLimit = 64
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()
    
    static func render(_ expression: NitroMathExpression, fontSize: CGFloat, dark: Bool, scale: CGFloat) -> Rendered? {
        guard fontSize.isFinite, fontSize > 0, fontSize <= 128,
              scale.isFinite, scale >= 1, scale <= 3 else { return nil }
        let key = "\(expression.latex)|\(expression.isBlock)|\(fontSize)|\(dark)|\(scale)" as NSString
        if let rendered = cache.object(forKey: key) {
            return rendered
        }
        let label = MTMathUILabel()
        label.displayErrorInline = false
        label.mode = expression.isBlock ? .display : .text
        label.fontSize = fontSize
        label.textColor = UIColor.compound.textPrimary.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        label.latex = expression.latex
        guard label.error == nil else { return nil }
        let size = label.sizeThatFits(.zero)
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width <= 4096, size.height <= 1024,
              size.width * size.height * scale * scale <= 4_000_000 else { return nil }
        label.frame = CGRect(origin: .zero, size: CGSize(width: ceil(size.width), height: ceil(size.height)))
        label.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: label.bounds.size, format: format).image { context in
            // iosMath's flipped layer uses CoreText's bottom-left origin, unlike UIKit bitmaps.
            context.cgContext.translateBy(x: 0, y: label.bounds.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            label.layer.render(in: context.cgContext)
        }
        let rendered = Rendered(image: image, descent: label.displayList?.descent ?? 0)
        cache.setObject(rendered, forKey: key, cost: Int(image.size.width * image.size.height * scale * scale * 4))
        return rendered
    }
    
    static func replaceMath(in text: NSMutableAttributedString, dark: Bool, scale: CGFloat) {
        var replacements: [(NSRange, NitroMathExpression)] = []
        text.enumerateAttribute(.init(MathAttribute.name), in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let expression = value as? NitroMathExpression {
                replacements.append((range, expression))
            }
        }
        for (range, expression) in replacements.reversed() {
            let font = (text.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont) ?? .preferredFont(forTextStyle: .body)
            guard let rendered = render(expression, fontSize: font.pointSize, dark: dark, scale: scale) else { continue }
            let attachment = NSTextAttachment()
            attachment.image = rendered.image
            attachment.bounds = CGRect(x: 0, y: -rendered.descent, width: rendered.image.size.width, height: rendered.image.size.height)
            attachment.accessibilityLabel = text.attributedSubstring(from: range).string
            let replacement = NSMutableAttributedString(attachment: attachment)
            replacement.addAttributes(text.attributes(at: range.location, effectiveRange: nil), range: NSRange(location: 0, length: replacement.length))
            text.replaceCharacters(in: range, with: replacement)
        }
    }
}
