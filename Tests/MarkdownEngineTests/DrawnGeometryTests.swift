//
//  DrawnGeometryTests.swift
//  MarkdownEngineTests
//
//  Created by Luca Chen on 22.12.26.
//
//  What the editor draws or reveals against where TextKit lays the text out:
//  wrapped list lines, the band behind fenced code, find's scroll and the rect
//  a copy button stands on.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Drawn geometry", .serialized)
struct DrawnGeometryTests {

    private struct CodeColor: SyntaxHighlighter {
        var appearanceDidChangeNotification: Notification.Name? { nil }
        func codeFont(size: CGFloat) -> NSFont { .monospacedSystemFont(ofSize: size, weight: .regular) }
        func backgroundColor() -> NSColor { NSColor(srgbRed: 1, green: 0.8, blue: 0.4, alpha: 1) }
        func highlight(code: String, language: String?) -> NSAttributedString? { nil }
    }

    /// A styled editor in an off-screen window, zero insets.
    @MainActor
    private struct Editor {
        let window: NSWindow
        let tv: NativeTextView
        let coordinator: NativeTextViewCoordinator
        let layout = MarkdownLayoutManagerDelegate()

        init(_ text: String, width: CGFloat = 300) {
            _ = NSApplication.shared
            window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: width, height: 300),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            var config = MarkdownEditorConfiguration.default
            config.services = MarkdownEditorServices(syntaxHighlighter: CodeColor())
            let font = NSFont(name: "Helvetica Neue", size: 16)!
            coordinator = NativeTextViewCoordinator(
                text: .constant(text), fontName: font.fontName, fontSize: 16,
                isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil)
            coordinator.configuration = config
            tv = NativeTextView(frame: NSRect(x: 0, y: 0, width: width, height: 300))
            tv.textContainer?.lineFragmentPadding = 0
            tv.textContainerInset = .zero
            tv.configuration = config
            tv.baseFont = font
            tv.font = font
            tv.backgroundColor = .white
            tv.textLayoutManager?.delegate = layout
            tv.delegate = coordinator
            coordinator.layoutDelegate = layout
            coordinator.textView = tv
            window.contentView = tv
            window.orderFrontRegardless()
            coordinator.rebuildTextStorageAndStyle(tv, from: text)
            tv.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }

        func range(_ s: String) -> NSRange { (tv.string as NSString).range(of: s) }

        /// One rect per visual row the range covers, where TextKit laid it out.
        func rows(_ range: NSRange) -> [CGRect] { DrawnGeometryTests.rows(range, in: tv) }

        /// True where the code band is painted.
        func band(_ points: [CGPoint]) -> [Bool] {
            tv.display()
            guard let rep = tv.bitmapImageRepForCachingDisplay(in: tv.bounds) else { return [] }
            tv.cacheDisplay(in: tv.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / tv.bounds.width
            return points.map {
                guard let c = rep.colorAt(x: Int($0.x * scale), y: Int($0.y * scale))?.usingColorSpace(.sRGB)
                else { return false }
                return c.redComponent > 0.9 && c.greenComponent < 0.9 && c.blueComponent < 0.7
            }
        }
    }

    private static func rows(_ range: NSRange, in tv: NativeTextView) -> [CGRect] {
        guard let tlm = tv.textLayoutManager, let tcm = tlm.textContentManager,
              let start = tcm.location(tlm.documentRange.location, offsetBy: range.location),
              let end = tcm.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end) else { return [] }
        tlm.ensureLayout(for: tlm.documentRange)
        var result: [CGRect] = []
        tlm.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            result.append(frame.offsetBy(dx: tv.textContainerOrigin.x, dy: tv.textContainerOrigin.y))
            return true
        }
        return result
    }

    // MARK: Lists

    @Test("a wrapped line hangs under its item's content, whatever nests the item",
          arguments: ["", "\t", "  ", "    ", "  \t"], ["- ", "1. ", "- [ ] "])
    func wrappedLinesHangUnderTheContent(nesting: String, marker: String) throws {
        let words = "alpha beta gamma delta epsilon zeta eta theta iota kappa"
        let editor = Editor("- top\n\(nesting)\(marker)\(words)\nend")
        defer { editor.window.close() }
        let rows = editor.rows(editor.range(words))
        try #require(rows.count > 1)
        #expect(abs(rows[1].minX - rows[0].minX) < 0.5)
    }

    // MARK: The band behind fenced code

    @Test("a find match at a line's start keeps the line's band")
    func aFindMatchKeepsTheBand() throws {
        let editor = Editor("a\n```\nlet a = 1\nlet b = 2\n```\nend")
        defer { editor.window.close() }
        editor.coordinator.handleFindQuery(Notification(name: .init("find"), userInfo: ["query": "let", "currentIndex": 0]))
        let points = try ["a = 1", "b = 2"].map {
            CGPoint(x: 250, y: try #require(editor.rows(editor.range($0)).first).midY)
        }
        #expect(editor.band(points) == [true, true])
    }

    @Test("a selection in one row of a wrapped code line keeps the band in the other")
    func aSelectionKeepsTheBandInTheOtherRow() throws {
        let editor = Editor("a\n```\nlet alpha = beta + gamma + delta + epsilon + zeta\n```\nend")
        defer { editor.window.close() }
        let selected = editor.range("gamma +")
        editor.tv.setSelectedRange(selected)
        let row = try #require(editor.rows(selected).first)
        let below = try #require(editor.rows(editor.range("zeta")).first)
        let x = row.maxX - 4
        try #require(below.minY > row.minY && x > below.maxX, "blank band under the selection")
        #expect(editor.band([CGPoint(x: x, y: below.midY)]) == [true])
    }

    @Test("a fence inside a list item or quote has its band", arguments: [
        "- item\n  ```\n  CODE\n  more\n  ```\nend",
        "1. item\n\t```\n\tCODE\n\t```\nend",
        "> ```\n> CODE\n> ```\nend",
    ])
    func aNestedFenceHasItsBand(text: String) throws {
        let editor = Editor(text)
        defer { editor.window.close() }
        let row = try #require(editor.rows(editor.range("CODE")).first)
        #expect(editor.band([CGPoint(x: 250, y: row.midY)]) == [true])
    }

    @Test("a selection over several code lines shows no band between them")
    func aSelectionOverSeveralLinesIsSolid() throws {
        let editor = Editor("```\nlet a = 1\nlet b = 2\nlet c = 3\n```\nend")
        defer { editor.window.close() }
        let first = editor.range("let a"), last = editor.range("c = 3")
        editor.tv.setSelectedRange(NSRange(location: first.location, length: NSMaxRange(last) - first.location))
        let top = try #require(editor.rows(first).first).midY
        let bottom = try #require(editor.rows(last).first).midY
        let points = stride(from: top, to: bottom, by: 0.5).map { CGPoint(x: 40, y: $0) }
        #expect(!editor.band(points).contains(true))
    }

    @Test("inline code over a line break gets no full-width band")
    func inlineCodeOverALineBreakGetsNoBand() throws {
        let editor = Editor("see `one\ntwo` rest\nend")
        defer { editor.window.close() }
        let row = try #require(editor.rows(editor.range("two")).first)
        #expect(editor.band([CGPoint(x: 250, y: row.midY)]) == [false])
    }

    // MARK: Hosted editor

    private static let find = Notification.Name("DrawnGeometryTests.find")

    private final class Model: ObservableObject {
        @Published var headerHeight: CGFloat = 40
        var codeBlocks: [CodeBlockSelection] = []
    }

    private struct Host: View {
        let text: String
        @ObservedObject var model: Model
        var body: some View {
            var config = MarkdownEditorConfiguration.default
            config.readingWidth = 400
            config.services.bus.findQuery = DrawnGeometryTests.find
            return NativeTextViewWrapper(
                text: .constant(text), configuration: config,
                onCodeBlockSelectionChange: { model.codeBlocks = $0 },
                header: AnyView(Color.clear.frame(height: model.headerHeight)))
        }
    }

    private static func editor(in root: NSView) -> NativeTextView? {
        if let scroll = root as? NSScrollView, let tv = scroll.nativeTextView { return tv }
        return root.subviews.lazy.compactMap { editor(in: $0) }.first
    }

    /// Runs `body` with the hosted text view and a reader for where a word stands in the viewport.
    private static func hosted<T>(_ text: String, _ model: Model,
                                  _ body: @escaping @MainActor ((String) -> CGRect) -> T) async -> T? {
        await MainRunLoop.callout {
            _ = NSApplication.shared
            let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: 600, height: 400),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: Host(text: text, model: model))
            window.orderFrontRegardless()
            MainRunLoop.spin()
            guard let root = window.contentView, let tv = editor(in: root),
                  let clip = tv.enclosingScrollView?.contentView else { return nil }
            return body { word in
                guard let row = rows((tv.string as NSString).range(of: word), in: tv).first else { return .null }
                return tv.convert(row, to: clip).offsetBy(dx: -clip.bounds.minX, dy: -clip.bounds.minY)
            }
        }
    }

    @Test("find reveals the match's line, not the start of its paragraph")
    func findRevealsAMatchDeepInALongParagraph() async throws {
        let words = (0..<900).map { "word\($0)" }.joined(separator: " ")
        let match = try #require(await Self.hosted(words + " needle tail\n\nafter " + words, Model()) { place in
            NotificationCenter.default.post(name: Self.find, object: nil, userInfo: ["query": "needle", "currentIndex": 0])
            MainRunLoop.spin(0.1)
            return place("needle")
        })
        #expect(match.minY >= 0 && match.maxY <= 400)
    }

    @Test("a code block's rect follows the text when the header grows")
    func aCodeBlockRectFollowsTheHeader() async throws {
        let model = Model()
        let moved = try #require(await Self.hosted("intro\n\n```swift\nlet a = 1\n```\n\nend", model) { place in
            let text = place("let a").minY, rect = model.codeBlocks.first?.rect.minY ?? .nan
            model.headerHeight = 150
            MainRunLoop.spin(0.6)
            return (text: place("let a").minY - text, rect: (model.codeBlocks.first?.rect.minY ?? .nan) - rect)
        })
        try #require(moved.text > 50, "the header pushed the text down")
        #expect(abs(moved.rect - moved.text) < 0.5)
    }
}
