//
//  ListNumberSettlingTests.swift
//  MarkdownEngineTests
//
//  Created by Luca Chen on 30.12.26.
//
//  Return leaves the numbers below it as they are (1 2 3 4 3 4), counted on screen.
//  Taking one of the new items out must not bring those leftovers to light.
//

import AppKit
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Deleting an item keeps an ascending list in order")
struct ListNumberSettlingTests {

    private func editor(_ text: String) -> (NativeTextViewCoordinator, NativeTextView) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(text), fontName: "SF Pro", fontSize: 16,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil)
        let tv = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        tv.isEditable = true
        tv.allowsUndo = true
        tv.delegate = coordinator
        coordinator.textView = tv
        coordinator.rebuildTextStorageAndStyle(tv, from: text)
        coordinator.lastSyncedText = text
        coordinator.lastComputedStorage = text
        coordinator.previousDisplayLength = (text as NSString).length
        return (coordinator, tv)
    }

    private func delete(_ part: String, in tv: NSTextView) {
        tv.insertText("", replacementRange: (tv.string as NSString).range(of: part))
    }

    private func hasOverlay(_ tv: NSTextView) -> Bool {
        var found = false
        tv.textStorage?.enumerateAttribute(.orderedMarker, in: NSRange(location: 0, length: tv.textStorage!.length)) { value, _, _ in
            if value != nil { found = true }
        }
        return found
    }

    @Test("two items added in the middle, the first taken out again")
    func addTwoDeleteOne() {
        let (coordinator, tv) = editor("1. a\n2. b\n3. c\n4. d")
        defer { withExtendedLifetime(coordinator) {} }
        tv.setSelectedRange(NSRange(location: 9, length: 0))
        for text in ["\n", "x", "\n", "y"] {
            tv.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        #expect(tv.string == "1. a\n2. b\n3. x\n4. y\n3. c\n4. d")
        delete("3. x\n", in: tv)
        #expect(tv.string == "1. a\n2. b\n4. y\n5. c\n6. d")
        #expect(!hasOverlay(tv))
    }

    @Test("every way to take an item out", arguments: [
        // The marker alone, a line joined to the one above, a selection over lines.
        ("1. a\n2. b\n3. x\n4. y\n3. c\n4. d", "3. x", "1. a\n2. b\n\n4. y\n5. c\n6. d"),
        ("1. a\n2. b\n3. x\n4. y\n3. c\n4. d", "\n3. ", "1. a\n2. bx\n4. y\n5. c\n6. d"),
        ("1. a\n2. b\n3. x\n4. y\n5. z\n3. c", "3. x\n4. y\n", "1. a\n2. b\n5. z\n6. c"),
        // The item below joins and is no item any more: its number stays.
        ("1. a\n2. b\n3. c\n4. d\n3. e\n4. f", "\n4. ", "1. a\n2. b\n3. cd\n3. e\n4. f"),
    ])
    func waysOut(text: String, part: String, expected: String) {
        let (coordinator, tv) = editor(text)
        defer { withExtendedLifetime(coordinator) {} }
        delete(part, in: tv)
        #expect(tv.string == expected)
    }

    @Test("Tab takes an item out of its level too")
    func tab() {
        let (coordinator, tv) = editor("1. a\n2. b\n3. x\n4. y\n3. c\n4. d")
        defer { withExtendedLifetime(coordinator) {} }
        tv.setSelectedRange(NSRange(location: 14, length: 0))
        tv.insertText("\t", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "1. a\n2. b\n\t3. x\n4. y\n5. c\n6. d")
        #expect(tv.selectedRange() == NSRange(location: 15, length: 0))
    }

    @Test("Return on an empty item ends it without mixing up the rest")
    func returnOnEmptyItem() {
        let (coordinator, tv) = editor("1. a\n2. b\n3. \n4. y\n3. c\n4. d")
        defer { withExtendedLifetime(coordinator) {} }
        tv.setSelectedRange(NSRange(location: 13, length: 0))
        tv.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == "1. a\n2. b\n\n4. y\n5. c\n6. d")
        #expect(tv.selectedRange() == NSRange(location: 10, length: 0))
    }

    @Test("numbers somebody typed, lazy lists and code are never rewritten", arguments: [
        ("55. a\n32. b\n7. c\n100. d", "32. b\n"),
        ("1. a\n3. b\n2. c\n4. d", "3. b\n"),
        ("1. a\n2. b\n5. c\n8. d", "2. b\n"),
        ("1. a\n1. b\n1. c\n1. d", "1. b\n"),
        ("1. a\n2. b\n3. c\n3. d\n4. e", "3. c\n"),
        ("```\n1. a\n2. b\n3. x\n4. y\n3. c\n4. d\n```", "3. x\n"),
    ])
    func leftAlone(text: String, part: String) {
        let (coordinator, tv) = editor(text)
        defer { withExtendedLifetime(coordinator) {} }
        let expected = (text as NSString).replacingCharacters(in: (text as NSString).range(of: part), with: "")
        delete(part, in: tv)
        #expect(tv.string == expected)
    }

    @Test("one undo brings the item and the numbers back, one redo takes both")
    func undo() throws {
        let text = "1. a\n2. b\n3. x\n4. y\n3. c\n4. d"
        let (coordinator, tv) = editor(text)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = tv
        defer { window.contentView = nil }
        let manager = try #require(coordinator.undoManager(for: tv))
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        delete("3. x\n", in: tv)
        manager.endUndoGrouping()
        #expect(tv.string == "1. a\n2. b\n4. y\n5. c\n6. d")
        manager.undo()
        #expect(tv.string == text)
        manager.redo()
        #expect(tv.string == "1. a\n2. b\n4. y\n5. c\n6. d")
    }

    @Test("a longer number keeps the attributes and the saved text in step")
    func widerNumbers() async {
        let text = "8. a\n9. x\n10. y\n9. c [[Note|11111111-1111-1111-1111-111111111111]]\n10. d"
        let (coordinator, tv) = editor(text)
        delete("9. x\n", in: tv)
        #expect(tv.string.hasPrefix("8. a\n10. y\n11. c"))
        #expect(tv.string.hasSuffix("\n12. d"))
        #expect(coordinator.lastComputedStorage == "8. a\n10. y\n11. c [[Note|11111111-1111-1111-1111-111111111111]]\n12. d")
    }

    @Test("an HTML list number Markdown cannot hold is ignored", arguments: [
        "<ol><li value=\"9223372036854775807\">a</li><li>b</li></ol>",
        "<ol start=\"9223372036854775807\"><li>a</li><li>b</li></ol>",
        "<ol start=\"-9223372036854775808\"><li>a</li><li>b</li></ol>",
        "<ol><li value=\"-3\">a</li><li>b</li></ol>",
    ])
    func absurdHTMLNumbers(html: String) {
        #expect(HTMLToMarkdownConverter.markdown(fromHTML: html) == "1. a\n2. b")
    }
}
