//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

extension EnvironmentValues {
    @Entry var nitroMathRevision = 0
    @Entry var nitroMathImages: [String: NitroMathRenderer.Rendered] = [:]
    @Entry var nitroMathBudget: NitroMathRenderer.ImageBudget?
}

/// Bounded local KaTeX images shared by native timeline text attachments.
enum NitroMathRenderer {
    /// One shared allocation budget for a message, including nested quotes, disclosures and table cells.
    final class ImageBudget {
        private(set) var images = [String: Rendered]()
        private(set) var remainingBytes = messageImageBudget
        
        func retain(_ image: Rendered, key: String) -> Bool {
            if images[key] != nil {
                return true
            }
            guard image.byteCount <= remainingBytes else { return false }
            images[key] = image
            remainingBytes -= image.byteCount
            return true
        }
    }
    
    final class Rendered: NSObject {
        let image: UIImage
        let descent: CGFloat
        
        var byteCount: Int {
            guard let bitmap = image.cgImage else { return 0 }
            return bitmap.bytesPerRow * bitmap.height
        }
        
        init(image: UIImage, descent: CGFloat) {
            self.image = image
            self.descent = descent
        }
    }
    
    static let messageImageBudget = 16 * 1024 * 1024
    
    private static let cache: NSCache<NSString, Rendered> = {
        let cache = NSCache<NSString, Rendered>()
        cache.countLimit = 64
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()
    
    private static let failures = NSCache<NSString, NSDate>()
    private static let engine = NitroKaTeXEngine()
    private static let queue = NitroMathQueue()
    
    static func prepare(_ expression: NitroMathExpression, fontSize: CGFloat, dark: Bool, scale: CGFloat) async -> Rendered? {
        guard valid(fontSize: fontSize, scale: scale) else { return nil }
        let key = key(expression, fontSize: fontSize, dark: dark, scale: scale)
        if let result = cache.object(forKey: key) {
            return result
        }
        if let failure = failures.object(forKey: key), -failure.timeIntervalSinceNow < 30 {
            return nil
        }
        return await queue.request(key: key as String) {
            let result = await engine.render(expression, fontSize: fontSize, dark: dark, scale: scale)
            if let result {
                cache.setObject(result, forKey: key, cost: result.byteCount)
            } else {
                failures.countLimit = 64
                failures.setObject(NSDate(), forKey: key)
            }
            return result
        }
    }
    
    @discardableResult
    static func prepare(in text: AttributedString, dark: Bool, scale: CGFloat, budget: ImageBudget = ImageBudget()) async -> [String: Rendered] {
        var images = [String: Rendered]()
        for run in text.runs {
            guard !Task.isCancelled else { return images }
            guard let expression = run.math else { continue }
            let size = run.uiKit.font?.pointSize ?? UIFont.preferredFont(forTextStyle: .body).pointSize
            let imageKey = key(expression, fontSize: size, dark: dark, scale: scale) as String
            if let retained = budget.images[imageKey] {
                images[imageKey] = retained
                continue
            }
            guard budget.remainingBytes > 0 else { break }
            if let image = await prepare(expression, fontSize: size, dark: dark, scale: scale) {
                guard !Task.isCancelled, budget.retain(image, key: imageKey) else { break }
                images[imageKey] = image
            }
        }
        return images
    }
    
    static func render(_ expression: NitroMathExpression, fontSize: CGFloat, dark: Bool, scale: CGFloat, images: [String: Rendered]? = nil) -> Rendered? {
        guard valid(fontSize: fontSize, scale: scale) else { return nil }
        let key = key(expression, fontSize: fontSize, dark: dark, scale: scale)
        // A message snapshot is authoritative, including omissions caused by its memory budget.
        if let images {
            return images[key as String]
        }
        return cache.object(forKey: key)
    }
    
    private static func valid(fontSize: CGFloat, scale: CGFloat) -> Bool {
        fontSize.isFinite && fontSize > 0 && fontSize <= 128 && scale.isFinite && scale >= 1 && scale <= 3
    }
    
    private static func key(_ expression: NitroMathExpression, fontSize: CGFloat, dark: Bool, scale: CGFloat) -> NSString {
        "\(expression.latex)|\(expression.isBlock)|\(fontSize)|\(dark)|\(scale)" as NSString
    }
    
    static func replaceMath(in text: NSMutableAttributedString, dark: Bool, scale: CGFloat, images: [String: Rendered]? = nil) {
        var replacements: [(NSRange, NitroMathExpression)] = []
        text.enumerateAttribute(.init(MathAttribute.name), in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let expression = value as? NitroMathExpression {
                replacements.append((range, expression))
            }
        }
        for (range, expression) in replacements.reversed() {
            let font = (text.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont) ?? .preferredFont(forTextStyle: .body)
            guard let rendered = render(expression, fontSize: font.pointSize, dark: dark, scale: scale, images: images) else { continue }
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
