//
//  LinkClickModifierTests.swift
//  MarkdownEngineTests
//
//  Created by Luca Chen on 16.12.26.
//
//  A link click hands the embedder the keys held for it, and a ⌘-click opens
//  the link even on its outer edge, where a plain click edits it. XCTest, not
//  Swift Testing: the callback goes to the main queue, which a Swift Testing
//  test, itself a main-queue job, cannot drain.
//

import AppKit
import SwiftUI
import XCTest
@testable import MarkdownEngine

@MainActor
final class LinkClickModifierTests: XCTestCase {
    private struct Resolver: WikiLinkResolver {
        func resolve(displayName: String, range: NSRange) -> WikiLinkResolution? {
            WikiLinkResolution(id: displayName, exists: true)
        }
    }

    // The name `Alpha Note` is {6, 10}; the caret starts in `here`.
    private static let text = "see [[Alpha Note]] here\n"
    private static let nameStart = 6
    private static let caret = NSRange(location: 20, length: 0)

    private var opened: [(link: String, modifiers: NSEvent.ModifierFlags)] = []
    private var coordinator: NativeTextViewCoordinator!
    private var textView: NativeTextView!
    private var window: NSWindow!

    /// AppKit's click tracking takes the posted mouse-up only in a window on screen.
    override func setUp() async throws {
        _ = NSApplication.shared
        coordinator = NativeTextViewCoordinator(
            text: .constant(Self.text), fontName: "SF Pro", fontSize: 16,
            isWikiLinkActive: .constant(false),
            onLinkClick: { [weak self] in self?.opened.append(($0, $1)) },
            onInlineSelectionChange: nil
        )
        var configuration = coordinator.configuration
        configuration.services = MarkdownEditorServices(wikiLinks: Resolver())
        coordinator.configuration = configuration
        textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        textView.configuration = configuration
        textView.isEditable = true
        textView.delegate = coordinator
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scrollView.documentView = textView
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        coordinator.textView = textView
        coordinator.rebuildTextStorageAndStyle(textView, from: Self.text)
        textView.layoutSubtreeIfNeeded()
        textView.setSelectedRange(Self.caret)
    }

    override func tearDown() async throws {
        // A mouse-up no click took would end the next test's click, with its own keys.
        while NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) != nil {}
        window.close()
    }

    private func mouse(_ type: NSEvent.EventType, _ index: Int, at fraction: CGFloat,
                       with flags: NSEvent.ModifierFlags) throws -> NSEvent {
        let screen = textView.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
        let point = window.convertPoint(fromScreen: NSPoint(x: screen.minX + screen.width * fraction, y: screen.midY))
        return try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// A single click at `fraction` across the character at `index`; then the
    /// main queue runs, where the link callback goes.
    private func click(_ index: Int, at fraction: CGFloat, with flags: NSEvent.ModifierFlags) throws {
        NSApp.postEvent(try mouse(.leftMouseUp, index, at: fraction, with: flags), atStart: false)
        textView.mouseDown(with: try mouse(.leftMouseDown, index, at: fraction, with: flags))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    /// AppKit's link click on the character at `index`, as it reports it: with the
    /// press as the current event. True when the link opened.
    private func linkClick(at index: Int, _ fraction: CGFloat, with flags: NSEvent.ModifierFlags) throws -> Bool {
        textView.linkClickDidNavigate = false
        NSApp.postEvent(try mouse(.leftMouseDown, index, at: fraction, with: flags), atStart: true)
        _ = NSApp.nextEvent(matching: .any, until: .distantPast, inMode: .default, dequeue: true)
        let link = try XCTUnwrap(textView.textStorage?.attribute(.link, at: index, effectiveRange: nil))
        _ = coordinator.textView(textView, clickedOnLink: link, at: index)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        return textView.linkClickDidNavigate
    }

    func testACommandClickHandsOverTheLinkAndCommand() throws {
        try click(Self.nameStart + 4, at: 0.5, with: .command)

        XCTAssertEqual(opened.map(\.link), ["Alpha Note"])
        XCTAssertEqual(opened.first?.modifiers, .command)
        XCTAssertEqual(textView.selectedRange(), Self.caret, "a link click leaves the caret where it was")
    }

    func testACommandClickOnALinksOuterEdgeOpensIt() throws {
        XCTAssertFalse(try linkClick(at: Self.nameStart, 0.1, with: []), "a plain click there edits the link")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: Self.nameStart - 2, length: 0), "before `[[`")

        // The caret beside it opened the link's source; close it again.
        textView.setSelectedRange(Self.caret)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertTrue(try linkClick(at: Self.nameStart, 0.1, with: .command))
        XCTAssertEqual(opened.map(\.link), ["Alpha Note"])
        XCTAssertEqual(opened.first?.modifiers, .command)
    }

    /// The word that did not fit leaves the row's end blank, with the link running on below.
    func testAClickBesideAWrappedLinkPlacesTheCaret() throws {
        let row = "Alpha Beta"
        let text = "see [[\(row) \(String(repeating: "x", count: 60))]] here\n"
        coordinator.rebuildTextStorageAndStyle(textView, from: text)
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let last = Self.nameStart + row.utf16.count - 1

        try click(last, at: 4, with: [])
        XCTAssertEqual(opened.map(\.link), [], "the blank is not the link")

        textView.setSelectedRange(NSRange(location: 1, length: 0))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        try click(last - 2, at: 0.5, with: [])
        XCTAssertEqual(opened.count, 1, "the words still open it")
    }
}
