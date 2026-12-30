//
//  AuthoredListNumberTests.swift
//  MarkdownEngineTests
//
//  Created by Nicolas Mallinckrodt on 30.12.26.
//
//  Numbers someone gave the items of a list themselves (55, then 32) are content.
//  They are drawn as the file has them, and neither a paste nor a copy counts them anew.
//

import AppKit
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("List numbers someone typed")
struct AuthoredListNumberTests {

    /// What stands beside each item on screen.
    private func shown(_ numbers: [Int], scopedToLast: Bool = false) -> [Int] {
        let text = numbers.map { "\($0). x" }.joined(separator: "\n") + "\n"
        let ns = text as NSString
        let last = ns.lineRange(for: NSRange(location: ns.length - 1, length: 0))
        let attrs = MarkdownASTStyler.styleAttributes(
            text: text, fontName: NSFont.systemFont(ofSize: 14).fontName, fontSize: 14,
            caretLocation: -1, scopedRanges: scopedToLast ? [last] : nil)
        var painted: [Int: Int] = [:]
        for (range, values) in attrs {
            if let marker = values[.orderedMarker] as? String { painted[range.location] = Int(marker.dropLast()) }
        }
        var location = 0
        let all = numbers.map { number -> Int in
            defer { location += "\(number). x\n".utf16.count }
            return painted[location] ?? number
        }
        return scopedToLast ? [all.last!] : all
    }

    @Test("numbers that do not count on are drawn as written", arguments: [
        [55, 32],
        [55, 32, 7, 100, 1],
        [3, 2, 1],
        [1, 5, 9],
        [55, 32, 33, 7],
        [1, 3, 2, 4],
        // Once a run has shown it is numbered by hand, a repeat is meant too.
        [55, 32, 55, 32],
    ])
    func drawnAsWritten(numbers: [Int]) {
        #expect(shown(numbers) == numbers)
        // A click restyles one line only and has to reach the same number.
        #expect(shown(numbers, scopedToLast: true) == [numbers.last!])
    }

    @Test("numbers nobody meant are still counted", arguments: [
        ([1, 1, 1], [1, 2, 3]),
        ([5, 5, 5], [5, 6, 7]),
        // Return in the middle writes the next number and leaves the rest as it is.
        ([1, 2, 3, 3, 4], [1, 2, 3, 4, 5]),
        ([1, 2, 3, 4, 3, 4], [1, 2, 3, 4, 5, 6]),
        ([1, 2, 3, 4, 5, 3, 4], [1, 2, 3, 4, 5, 6, 7]),
        // The same in a list an item was deleted from: the gap stays, the rest counts.
        ([1, 2, 4, 5, 5, 6], [1, 2, 4, 5, 6, 7]),
    ])
    func stillCounted(numbers: [Int], expected: [Int]) {
        #expect(shown(numbers) == expected)
        #expect(shown(numbers, scopedToLast: true) == [expected.last!])
    }

    private func editor(_ text: String) -> (NativeTextView, NativeTextViewCoordinator) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(text), fontName: "SF Pro", fontSize: 16,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil)
        let tv = NativeTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        tv.isEditable = true
        tv.delegate = coordinator
        coordinator.textView = tv
        coordinator.rebuildTextStorageAndStyle(tv, from: text)
        coordinator.lastSyncedText = text
        return (tv, coordinator)
    }

    /// Return writes the new item, one past the item it was pressed in, and nothing else.
    @Test("Return adds the next number and touches no other", arguments: [
        ("1. a\n2. b\n5. c\n8. d", "d", "1. a\n2. b\n5. c\n8. d\n9. "),
        ("55. a\n32. b", "b", "55. a\n32. b\n33. "),
        ("1. a\n2. b\n5. c\n8. d", "b", "1. a\n2. b\n3. \n5. c\n8. d"),
        ("55. a\n32. b", "a", "55. a\n56. \n32. b"),
    ])
    func returnAddsTheNextNumber(text: String, after item: String, expected: String) {
        let (tv, coordinator) = editor(text)
        defer { withExtendedLifetime(coordinator) {} }
        tv.setSelectedRange(NSRange(location: NSMaxRange((text as NSString).range(of: item)), length: 0))
        tv.insertText("\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(tv.string == expected)
        // Every number on screen is the one in the text.
        tv.textStorage?.enumerateAttribute(.orderedMarker, in: NSRange(location: 0, length: tv.textStorage!.length)) { value, range, _ in
            guard let painted = value as? String else { return }
            #expect(painted == (tv.string as NSString).substring(with: range))
        }
    }

    @Test("editing, clicking and selecting leave the file's numbers alone")
    func theTextIsNeverRewritten() {
        let text = "55. a\n32. b\n7. c\n"
        let (tv, coordinator) = editor(text)
        defer { withExtendedLifetime(coordinator) {} }
        for location in 0...(text as NSString).length { tv.setSelectedRange(NSRange(location: location, length: 0)) }
        tv.setSelectedRange(NSRange(location: 0, length: (text as NSString).length))
        #expect(tv.string == text)
        tv.insertText("!", replacementRange: NSRange(location: 5, length: 0))
        #expect(tv.string == "55. a!\n32. b\n7. c\n")
    }

    // MARK: Paste

    private func paste(_ pasted: String, after line: String) -> String {
        let result = SmartPaste.adapt(pasted, replacing: NSRange(location: (line as NSString).length, length: 0),
                                      in: line, listHelpers: true)
        return (line as NSString).replacingCharacters(in: result.range, with: result.text)
    }

    @Test("a paste keeps numbers that do not count on", arguments: [
        ("5. ", "32. a\n33. b\n7. c"),
        ("5. ", "1. a\n9. b"),
        ("- ", "1. a\n2. b\n40. c"),
        ("5. have", "55. a\n56. b\n3. c"),
    ])
    func pasteKeeps(line: String, pasted: String) {
        #expect(paste(pasted, after: line) == line + pasted)
    }

    @Test("a counted list still takes the line's numbers")
    func pasteCounts() {
        #expect(paste("1. a\n2. b\n3. c", after: "5. ") == "5. a\n6. b\n7. c")
        #expect(paste("1. a\n1. b\n1. c", after: "5. ") == "5. a\n6. b\n7. c")
        // A bullet among them says nothing about the numbers.
        #expect(paste("1. a\n- b", after: "- ") == "- a\n- b")
        #expect(paste("1. a\n- b\n40. c", after: "- ") == "- 1. a\n- b\n40. c")
    }

    // MARK: HTML

    @Test("a copy as HTML carries the numbers, and they come back", arguments: [
        ("55. a\n32. b\n33. c", "<ol start=\"55\">\n<li>a</li>\n<li value=\"32\">b</li>\n<li>c</li>\n</ol>"),
        ("5. a\n6. b", "<ol start=\"5\">\n<li>a</li>\n<li>b</li>\n</ol>"),
        ("1. a\n2. b", "<ol>\n<li>a</li>\n<li>b</li>\n</ol>"),
    ])
    func html(markdown: String, html: String) {
        #expect(MarkdownHTMLRenderer.html(from: markdown) == html)
        #expect(HTMLToMarkdownConverter.markdown(fromHTML: html) == markdown)
    }

    @Test("a lazily numbered list is copied as it is drawn")
    func lazyHTML() {
        #expect(MarkdownHTMLRenderer.html(from: "1. a\n1. b") == "<ol>\n<li>a</li>\n<li>b</li>\n</ol>")
    }
}
