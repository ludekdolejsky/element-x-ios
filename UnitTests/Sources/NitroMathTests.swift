//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

struct NitroMathTests {
    @Test("WebKit termination detaches the old view and the next request creates a working replacement")
    func webKitTermination() async throws {
        let engine = NitroKaTeXEngine()
        let expression = try #require(NitroMathExpression(latex: #"x^2+1"#, isBlock: false))
        #expect(engine.webView == nil)
        #expect(await engine.render(expression, fontSize: 17, dark: false, scale: 2) != nil)
        let oldView = try #require(engine.webView)
        let container = UIView()
        container.addSubview(oldView)
        #expect(oldView.superview === container)
        engine.webViewWebContentProcessDidTerminate(oldView)
        #expect(oldView.superview == nil)
        #expect(container.subviews.isEmpty)
        #expect(engine.webView == nil)
        #expect(await engine.render(expression, fontSize: 17, dark: false, scale: 2) != nil)
        let replacement = try #require(engine.webView)
        #expect(replacement !== oldView)
        // A delayed callback from the previous process must not dispose its replacement.
        engine.webViewWebContentProcessDidTerminate(oldView)
        #expect(engine.webView === replacement)
    }
    
    @Test("Large bitmaps stop at the message byte budget and cached overflow stays readable")
    func messageBudget() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let html = (0..<8).map { #"<span data-mx-maths="\rule{20em}{20em}+\#($0)">large \#($0)</span>"# }.joined(separator: " ")
        var source = try #require(builder.fromHTML(html))
        var attributes = AttributeContainer()
        attributes.font = UIFont.systemFont(ofSize: 24)
        source.mergeAttributes(attributes)
        #expect(source.runs.compactMap(\.math).count == 8)
        let budget = NitroMathRenderer.ImageBudget()
        let images = await NitroMathRenderer.prepare(in: source, dark: false, scale: 2, budget: budget)
        #expect(!images.isEmpty)
        #expect(images.count < 8)
        #expect(images.values.reduce(0) { $0 + $1.byteCount } <= NitroMathRenderer.messageImageBudget)
        for image in images.values {
            let bitmap = try #require(image.image.cgImage)
            #expect(image.byteCount == bitmap.bytesPerRow * bitmap.height)
            #expect(image.byteCount > 1_000_000)
        }
        let overflow = try #require(source.runs.compactMap(\.math).last)
        let sibling = try #require(builder.fromHTML(#"<span data-mx-maths="\rule{20em}{20em}+7">sibling fallback</span>"#))
            .mergingAttributes(attributes)
        let remaining = budget.remainingBytes
        let siblingImages = await NitroMathRenderer.prepare(in: sibling, dark: false, scale: 2, budget: budget)
        #expect(siblingImages.isEmpty)
        #expect(budget.remainingBytes == remaining)
        // Populate the shared cache after the snapshot, proving it cannot bypass the decision.
        #expect(await NitroMathRenderer.prepare(overflow, fontSize: 24, dark: false, scale: 2) != nil)
        #expect(NitroMathRenderer.render(overflow, fontSize: 24, dark: false, scale: 2, images: images) == nil)
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2, images: images)
        var attachments = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if value is NSTextAttachment {
                attachments += 1
            }
        }
        #expect(attachments == images.count)
        #expect(text.string.hasSuffix("large 7"))
        let layout = NitroMathLayout.promotingWideInline(in: source, availableWidth: 10, dark: false, scale: 2, images: images)
        #expect(layout.runs.last?.mathBlock != true)
    }
    
    @Test("Duplicate occurrences share the same bitmap budget")
    func duplicateBudget() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let html = String(repeating: #"<span data-mx-maths="\rule{20em}{20em}">large</span> "#, count: 8)
        let source = try #require(builder.fromHTML(html))
        #expect(source.runs.compactMap(\.math).count == 8)
        let images = await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        #expect(images.count == 1)
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2, images: images)
        #expect(!text.string.contains("large"))
    }
    
    @Test("An active message retains every image even when it exceeds the global cache")
    func messageRetention() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let html = (0..<70).map { "<span data-mx-maths='x+\($0)'>formula</span>" }.joined(separator: " ")
        let source = try #require(builder.fromHTML(html))
        let images = await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        #expect(images.count == 70)
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2, images: images)
        var attachments = 0
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if value is NSTextAttachment {
                attachments += 1
            }
        }
        #expect(attachments == 70)
        #expect(source.string.contains("formula"))
    }
    
    @Test("An abandoned queued job is skipped while another consumer keeps a shared job alive")
    func queuedCancellation() async throws {
        let queue = NitroMathQueue()
        var release: CheckedContinuation<NitroMathRenderer.Rendered?, Never>?
        var abandonedRan = false
        let started = deferFulfillment(queue.observe(\.isRendering)) { $0 }
        let first = Task {
            await queue.request(key: "shared") {
                await withCheckedContinuation { release = $0 }
            }
        }
        try await started.fulfill()
        defer { release?.resume(returning: nil) }
        let sharedRegistered = deferFulfillment(queue.observe(\.consumerCount)) { $0 == 2 }
        let second = Task { await queue.request(key: "shared") { Issue.record("Duplicate render"); return nil } }
        try await sharedRegistered.fulfill()
        let queued = deferFulfillment(queue.observe(\.pendingCount)) { $0 == 2 }
        let abandoned = Task { await queue.request(key: "abandoned") { abandonedRan = true; return nil } }
        try await queued.fulfill()
        abandoned.cancel()
        #expect(await abandoned.value == nil)
        #expect(queue.pendingCount == 1)
        first.cancel()
        #expect(await first.value == nil)
        #expect(queue.consumerCount == 1)
        let image = NitroMathRenderer.Rendered(image: UIImage(), descent: 0)
        release?.resume(returning: image)
        release = nil
        #expect(await second.value === image)
        #expect(!abandonedRan)
        #expect(queue.pendingCount == 0)
    }
    
    @Test("KaTeX preview covers upright powers, fractions, matrices, themes and formerly unsupported commands")
    func visualPreview() async throws {
        let formulas = [#"x^2+y^2=z^2"#, #"\frac{9}{3}+2=3+2=5\quad\checkmark"#,
                        #"\int_{-\infty}^{\infty}e^{-x^2}\,dx=\sqrt{\pi}"#,
                        #"\begin{pmatrix}1&2\\3&4\end{pmatrix}\begin{pmatrix}x\\y\end{pmatrix}"#,
                        #"\boxed{x=9}\qquad\operatorname{clip}(x)\xrightarrow{f}y"#]
        var images = [UIImage]()
        for dark in [false, true] {
            for latex in formulas {
                let expression = try #require(NitroMathExpression(latex: latex, isBlock: true))
                let rendered = try #require(await NitroMathRenderer.prepare(expression, fontSize: 24, dark: dark, scale: 2))
                images.append(rendered.image)
            }
        }
        for index in formulas.indices {
            let light = try alphaPixels(images[index])
            let dark = try alphaPixels(images[index + formulas.count])
            #expect(light.count == dark.count)
            #expect(zip(light, dark).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
            let darkColors = try rgbaPixels(images[index + formulas.count])
            #expect(stride(from: 0, to: darkColors.count, by: 4).contains { darkColors[$0] > 200 && darkColors[$0 + 3] > 200 })
        }
        let preview = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 900)).image { context in
            for (index, image) in images.enumerated() {
                let dark = index >= formulas.count
                let x = dark ? 500 : 0
                let y = (index % formulas.count) * 180
                (dark ? UIColor.black : UIColor.white).setFill()
                context.fill(CGRect(x: x, y: y, width: 500, height: 180))
                image.draw(at: CGPoint(x: x + 20, y: y + 40))
            }
        }
        try Attachment.record(#require(preview.pngData()), named: "NitroKaTeX-preview.png")
    }
    
    @Test("Duplicate requests share a result and an invalid formula does not break the next render")
    func concurrentRequests() async throws {
        let expression = try #require(NitroMathExpression(latex: #"\boxed{123}"#, isBlock: false))
        #expect(NitroMathRenderer.render(expression, fontSize: 21, dark: false, scale: 2) == nil)
        async let first = NitroMathRenderer.prepare(expression, fontSize: 21, dark: false, scale: 2)
        async let second = NitroMathRenderer.prepare(expression, fontSize: 21, dark: false, scale: 2)
        let results = await (first, second)
        #expect(try #require(results.0) === results.1)
        let invalid = try #require(NitroMathExpression(latex: #"\notARealCommand"#, isBlock: false))
        #expect(await NitroMathRenderer.prepare(invalid, fontSize: 21, dark: false, scale: 2) == nil)
        #expect(await NitroMathRenderer.prepare(expression, fontSize: 21, dark: true, scale: 2) != nil)
    }
    
    @Test("KaTeX renders basic formulas and commands unsupported by the old native engine")
    func compatibility() async throws {
        for latex in [#"x^2"#, #"\frac{1}{23456}"#, #"\begin{pmatrix}1&2\\3&4\end{pmatrix}"#,
                      #"\frac{9}{3}+2=5\quad\checkmark"#, #"\operatorname{clip}(x)"#,
                      #"\boxed{x=9}"#, #"\sum_{\substack{i>0\\j>0}} x_i"#, #"A\xrightarrow{f}B"#] {
            let expression = try #require(NitroMathExpression(latex: latex, isBlock: true))
            let rendered = try #require(await NitroMathRenderer.prepare(expression, fontSize: 24, dark: false, scale: 2))
            #expect(rendered.image.size.width > 0)
            #expect(rendered.image.scale == 2)
            #expect(try alphaPixels(rendered.image).contains { $0 > 0 })
        }
    }
    
    @Test("A disclosure keeps its identity when inline math changes layout after resizing")
    func disclosureResize() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let source = try #require(builder.fromHTML(#"<details><summary>Proof</summary><span data-mx-maths="x^2+y^2=z^2">formula</span></details>"#))
        #expect(source.formattedComponents.count == 1)
        await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 30, dark: false, scale: 2)
        let wide = NitroMathLayout.promotingWideInline(in: source, availableWidth: 1000, dark: false, scale: 2)
        #expect(narrow.runs.compactMap(\.mathBlock).contains(true))
        #expect(wide.runs.compactMap(\.mathBlock).isEmpty)
        #expect(narrow.formattedComponents[0].id == wide.formattedComponents[0].id)
        #expect(source.formattedComponents[0].id == wide.formattedComponents[0].id)
        #expect(narrow.formattedComponents[0].attributedString.string == wide.formattedComponents[0].attributedString.string)
    }
    
    @Test("Promoted math inside a quote remains a scrollable block after unwrapping quote styling")
    func quotedMathLayout() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let latex = String(repeating: "x+", count: 25) + "1"
        let source = try #require(builder.fromHTML("<blockquote>Before <span data-mx-maths='\(latex)'>fallback</span> after</blockquote>"))
        await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 200, dark: false, scale: 2)
        let content = NitroMathLayout.blockquoteContent(narrow)
        #expect(content.runs.compactMap(\.blockquote).isEmpty)
        #expect(content.string == source.string)
        #expect(content.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
    }
    
    @Test("Wide inline math becomes a scrollable block without changing text and returns inline when space allows")
    func wideInlineLayout() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let latex = String(repeating: "x+", count: 25) + "1"
        let source = try #require(builder.fromHTML("Before <span data-mx-maths='\(latex)'>fallback</span> after"))
        #expect(source.formattedComponents.count == 1)
        await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        let narrow = NitroMathLayout.promotingWideInline(in: source, availableWidth: 200, dark: false, scale: 2)
        #expect(narrow.string == source.string)
        #expect(narrow.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
        let wide = NitroMathLayout.promotingWideInline(in: source, availableWidth: 2000, dark: false, scale: 2)
        #expect(wide.formattedComponents.count == 1)
    }
    
    @Test("A disclosure remains one component around math and lays out its children only after removing the outer details marker")
    func detailsMathLayout() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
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
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let text = try #require(builder.fromHTML(#"Before <span data-mx-maths="x^2">x squared</span> after"#))
        #expect(text.string == "Before x squared after")
        #expect(text.formattedComponents.count == 1)
        #expect(text.formattedComponents.first?.type == .plainText)
        #expect(text.runs.compactMap(\.math).map(\.latex) == ["x^2"])
    }
    
    @Test("Block math is a separate component and decodes HTML entities in the source")
    func blockMath() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let text = try #require(builder.fromHTML(#"<p>Before</p><div data-mx-maths="a &lt; b">a is less than b</div><p>After</p>"#))
        #expect(text.formattedComponents.map(\.type) == [.plainText, .mathBlock, .plainText])
        #expect(text.runs.compactMap(\.math).first?.latex == "a < b")
    }
    
    @Test("Plaintext delimiters and code samples are never interpreted as math")
    func codeAndPlaintext() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        for html in [#"Price $5 and $$x$$"#, #"<code><span data-mx-maths="x">source</span></code>"#,
                     #"<pre><span data-mx-maths="x">source</span></pre>"#] {
            let text = try #require(builder.fromHTML(html))
            #expect(text.runs.compactMap(\.math).isEmpty)
        }
    }
    
    @Test("Invalid and oversized source leaves the fallback intact")
    func invalidSource() throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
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
    
    @Test("KaTeX rendering produces a cached image and separates font, theme, scale and display mode")
    func cachedRendering() async throws {
        let expression = try #require(NitroMathExpression(latex: #"\frac{1}{3}+x^2"#, isBlock: false))
        let first = try #require(await NitroMathRenderer.prepare(expression, fontSize: 17, dark: false, scale: 2))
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
    func attachmentFallback() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let source = try #require(builder.fromHTML(#"<span data-mx-maths="x^2">x squared</span> and <span data-mx-maths="\invalidcommand">fallback</span>"#))
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2)
        #expect((text.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.image != nil)
        #expect(text.string.hasSuffix(" and fallback"))
        #expect(source.string == "x squared and fallback")
    }
    
    @Test("Adjacent identical formulas stay distinct instead of merging into one image")
    func adjacentMath() async throws {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let source = try #require(builder.fromHTML(#"<span data-mx-maths="x">x</span><span data-mx-maths="x">x</span>"#))
        #expect(source.runs.compactMap(\.math).count == 2)
        await NitroMathRenderer.prepare(in: source, dark: false, scale: 2)
        let text = try NSMutableAttributedString(attributedString: NSAttributedString(source, including: \.elementX))
        NitroMathRenderer.replaceMath(in: text, dark: false, scale: 2)
        #expect(text.length == 2)
        for index in 0..<2 {
            #expect((text.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment)?.image != nil)
        }
    }
    
    private func alphaPixels(_ image: UIImage) throws -> [UInt8] {
        let pixels = try rgbaPixels(image)
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }
    
    private func rgbaPixels(_ image: UIImage) throws -> [UInt8] {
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
        return pixels
    }
}
