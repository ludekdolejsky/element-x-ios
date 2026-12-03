//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import iosMath
import SwiftUI
import Testing

struct NitroMathTests {
    @Test("Bitmap math has the same upright orientation as direct CoreText rendering")
    func bitmapOrientation() throws {
        for latex in [#"x^2"#, #"\frac{1}{23456}"#, #"\begin{pmatrix}1&2\\3&4\end{pmatrix}"#] {
            let expression = try #require(NitroMathExpression(latex: latex, isBlock: true))
            let rendered = try #require(NitroMathRenderer.render(expression, fontSize: 24, dark: false, scale: 2))
            let label = MTMathUILabel()
            label.fontSize = 24
            label.latex = latex
            label.frame = CGRect(origin: .zero, size: rendered.image.size)
            label.layoutIfNeeded()
            let display = try #require(label.displayList)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = false
            let reference = UIGraphicsImageRenderer(size: rendered.image.size, format: format).image { context in
                context.cgContext.translateBy(x: 0, y: rendered.image.size.height)
                context.cgContext.scaleBy(x: 1, y: -1)
                display.draw(context.cgContext)
            }
            let actual = try alphaPixels(rendered.image)
            let upright = try alphaPixels(reference)
            #expect(actual.count == upright.count)
            let width = try #require(reference.cgImage).width
            let height = try #require(reference.cgImage).height
            var uprightDifference = 0
            var flippedDifference = 0
            for y in 0..<height {
                for x in 0..<width {
                    let index = y * width + x
                    uprightDifference += abs(Int(actual[index]) - Int(upright[index]))
                    flippedDifference += abs(Int(actual[index]) - Int(upright[(height - 1 - y) * width + x]))
                }
            }
            #expect(uprightDifference < flippedDifference)
        }
    }

    @Test("A disclosure keeps its identity when inline math changes layout after resizing")
    func disclosureResize() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let source = try #require(builder.fromHTML(#"<details><summary>Proof</summary><span data-mx-maths="x^2+y^2=z^2">formula</span></details>"#))
        #expect(source.formattedComponents.count == 1)
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 30, dark: false, scale: 2)
        let wide = NitroMathLayout.promotingWideInline(in: source, availableWidth: 1000, dark: false, scale: 2)
        #expect(narrow.runs.compactMap(\.mathBlock).contains(true))
        #expect(wide.runs.compactMap(\.mathBlock).isEmpty)
        #expect(narrow.formattedComponents[0].id == wide.formattedComponents[0].id)
        #expect(source.formattedComponents[0].id == wide.formattedComponents[0].id)
        #expect(narrow.formattedComponents[0].attributedString.string == wide.formattedComponents[0].attributedString.string)
    }
    
    @Test("Promoted math inside a quote remains a scrollable block after unwrapping quote styling")
    func quotedMathLayout() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let latex = String(repeating: "x+", count: 25) + "1"
        let source = try #require(builder.fromHTML("<blockquote>Before <span data-mx-maths='\(latex)'>fallback</span> after</blockquote>"))
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 200, dark: false, scale: 2)
        let content = NitroMathLayout.blockquoteContent(narrow)
        #expect(content.runs.compactMap(\.blockquote).isEmpty)
        #expect(content.string == source.string)
        #expect(content.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
    }
    
    @Test("Wide inline math becomes a scrollable block without changing text and returns inline when space allows")
    func wideInlineLayout() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let latex = String(repeating: "x+", count: 25) + "1"
        let source = try #require(builder.fromHTML("Before <span data-mx-maths='\(latex)'>fallback</span> after"))
        #expect(source.formattedComponents.count == 1)
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 200, dark: false, scale: 2)
        #expect(narrow.string == source.string)
        #expect(narrow.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
        let wide = NitroMathLayout.promotingWideInline(in: source, availableWidth: 2000, dark: false, scale: 2)
        #expect(wide.formattedComponents.count == 1)
    }
    
    @Test("A disclosure remains one component around math and lays out its children only after removing the outer details marker")
    func detailsMathLayout() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let source = try #require(builder.fromHTML(#"<details><summary>Proof</summary><p>Before</p><div data-mx-maths="x^2">x squared</div><p>After</p></details>"#))
        #expect(source.formattedComponents.count == 1)
        #expect(source.formattedComponents.first?.type == .details(summary: "Proof"))
        let content = NitroMathLayout.detailsContent(source)
        #expect(content.runs.compactMap(\.details).isEmpty)
        #expect(content.string == source.string)
        #expect(content.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
    }
    
    @Test("Inline math keeps surrounding text in one component and preserves the fallback")
    func inlineMath() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let text = try #require(builder.fromHTML(#"Before <span data-mx-maths="x^2">x squared</span> after"#))
        #expect(text.string == "Before x squared after")
        #expect(text.formattedComponents.count == 1)
        #expect(text.formattedComponents.first?.type == .plainText)
        #expect(text.runs.compactMap(\.math).map(\.latex) == ["x^2"])
    }
    
    @Test("Block math is a separate component and decodes HTML entities in the source")
    func blockMath() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let text = try #require(builder.fromHTML(#"<p>Before</p><div data-mx-maths="a &lt; b">a is less than b</div><p>After</p>"#))
        #expect(text.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
        #expect(text.runs.compactMap(\.math).first?.latex == "a < b")
    }
    
    @Test("Plaintext delimiters and code samples are never interpreted as math")
    func codeAndPlaintext() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        for html in [#"Price $5 and $$x$$"#, #"<code><span data-mx-maths="x">source</span></code>"#,
                     #"<pre><span data-mx-maths="x">source</span></pre>"#] {
            let text = try #require(builder.fromHTML(html))
            #expect(text.runs.compactMap(\.math).isEmpty)
        }
    }
    
    @Test("Invalid and oversized source leaves the fallback intact")
    func invalidSource() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let text = try #require(builder.fromHTML("<span data-mx-maths='\(String(repeating: "x", count: 2049))'>fallback</span>"))
        #expect(text.string == "fallback")
        #expect(text.runs.compactMap(\.math).isEmpty)
        #expect(NitroMathExpression(latex: String(repeating: "{", count: 33), isBlock: false) == nil)
        #expect(NitroMathExpression(latex: "", isBlock: false) == nil)
    }
    
    @Test("Math edit protection recognises actual tags, not escaped HTML examples")
    func editProtection() {
        #expect(NitroMathExpression.containsMath(#"<SPAN data-mx-maths='x'>x</SPAN>"#))
        #expect(NitroMathExpression.containsMath(#"<div data-mx-maths=''>fallback</div>"#))
        #expect(!NitroMathExpression.containsMath("&lt;span data-mx-maths='x'&gt;"))
        #expect(!NitroMathExpression.containsMath("$x$"))
        #expect(!NitroMathExpression.containsMath(#"<code><span data-mx-maths="x">source</span></code>"#))
        #expect(!NitroMathExpression.containsMath(nil))
    }
    
    @Test("Native rendering produces a cached image and separates font, theme, scale and display mode")
    func nativeRendering() throws {
        let expression = try #require(NitroMathExpression(latex: #"\frac{1}{3}+x^2"#, isBlock: false))
        let first = try #require(NitroMathRenderer.render(expression, fontSize: 17, dark: false, scale: 2))
        #expect(first.image.size.width > 0)
        #expect(first.image.size.height > 0)
        let pixels = try #require(first.image.cgImage?.dataProvider?.data)
        #expect((pixels as Data).contains { $0 != 0 })
        #expect(first === NitroMathRenderer.render(expression, fontSize: 17, dark: false, scale: 2))
        #expect(first !== NitroMathRenderer.render(expression, fontSize: 24, dark: false, scale: 2))
        #expect(first !== NitroMathRenderer.render(expression, fontSize: 17, dark: true, scale: 2))
        #expect(first !== NitroMathRenderer.render(expression, fontSize: 17, dark: false, scale: 3))
        let block = try #require(NitroMathExpression(latex: expression.latex, isBlock: true))
        #expect(first !== NitroMathRenderer.render(block, fontSize: 17, dark: false, scale: 2))
        #expect(NitroMathRenderer.render(expression, fontSize: .infinity, dark: false, scale: 2) == nil)
    }
    
    @Test("Inline replacement adds an image while unsupported LaTeX remains readable")
    func attachmentFallback() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let source = try #require(builder.fromHTML(#"<span data-mx-maths="x^2">x squared</span> and <span data-mx-maths="\invalidcommand">fallback</span>"#))
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2)
        #expect((text.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.image != nil)
        #expect(text.string.hasSuffix(" and fallback"))
        #expect(source.string == "x squared and fallback")
    }
    
    @Test("Adjacent identical formulas stay distinct instead of merging into one image")
    func adjacentMath() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder())
        let source = try #require(builder.fromHTML(#"<span data-mx-maths="x">x</span><span data-mx-maths="x">x</span>"#))
        #expect(source.runs.compactMap(\.math).count == 2)
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2)
        #expect(text.length == 2)
        for index in 0..<2 {
            #expect((text.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment)?.image != nil)
        }
    }

    private func alphaPixels(_ image: UIImage) throws -> [UInt8] {
        let cgImage = try #require(image.cgImage)
        var pixels = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(data: bytes.baseAddress,
                                                 width: cgImage.width, height: cgImage.height,
                                                 bitsPerComponent: 8, bytesPerRow: cgImage.width * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        }
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }
}
