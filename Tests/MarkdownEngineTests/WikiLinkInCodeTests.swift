//
//  WikiLinkInCodeTests.swift
//  MarkdownEngineTests
//
//  `[[a|b]]` in code is code: nothing is hidden, and an edit keeps every other
//  character. Links outside code keep hiding their id.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Wiki links in code", .serialized)
struct WikiLinkInCodeTests {

    private static let shell = "Run:\n\n```bash\nif [[ -f a || -f b ]]; then\n```\n\nend\n"

    private func makeEditor(_ text: String) -> (NativeTextView, NativeTextViewCoordinator) {
        _ = NSApplication.shared   // selection-change path reads NSApp.currentEvent
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        textView.isEditable = true
        let coordinator = NativeTextViewCoordinator(
            text: .constant(text), fontName: "SF Pro Text", fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        coordinator.textView = textView
        textView.delegate = coordinator
        coordinator.rebuildTextStorageAndStyle(textView, from: text)
        return (textView, coordinator)
    }

    private func insert(_ string: String, at location: Int, in textView: NativeTextView) {
        textView.setSelectedRange(NSRange(location: location, length: 0))
        textView.insertText(string, replacementRange: NSRange(location: location, length: 0))
    }

    @Test(arguments: [
        shell,
        "Use `[[ -f a || -f b ]]` here\n",
        "Write `[[Note|id]]` or `![[Photo|id|300]]`\n",
    ])
    func codeShowsAsWritten(text: String) {
        #expect(makeEditor(text).0.string == text)
    }

    @Test func anEditInFrontOfThePipeKeepsTheRest() {
        let (textView, coordinator) = makeEditor(Self.shell)
        insert("b", at: (Self.shell as NSString).range(of: " || ").location, in: textView)
        #expect(coordinator.lastComputedStorage == Self.shell.replacingOccurrences(of: "-f a ", with: "-f ab "))
    }

    /// One editor per position: the edit must change nothing but its own character.
    @Test(arguments: [shell, "Use `[[ a || b ]]` and [[Note|id]] here\n"])
    func anEditAnywhereInCodeKeepsEveryOtherCharacter(text: String) {
        let source = text as NSString
        let link = source.range(of: "[[")
        let end = source.range(of: "]]")
        for location in link.location...NSMaxRange(end) {
            let (textView, coordinator) = makeEditor(text)
            insert("z", at: location, in: textView)
            #expect(coordinator.lastComputedStorage
                    == source.replacingCharacters(in: NSRange(location: location, length: 0), with: "z"),
                    "position \(location)")
        }
    }

    @Test func linksOutsideCodeStillHideTheirID() {
        let text = "[[One|id-1]] `[[a|b]]` [[Two|id-2]]\n\n```\n[[c|d]]\n```\n\n[[Three|id-3]]\n"
        let (textView, coordinator) = makeEditor(text)
        #expect(textView.string == "[[One]] `[[a|b]]` [[Two]]\n\n```\n[[c|d]]\n```\n\n[[Three]]\n")
        // Shifts the links behind it.
        insert("x", at: (textView.string as NSString).range(of: "[[c").location + 3, in: textView)
        #expect(coordinator.lastComputedStorage == text.replacingOccurrences(of: "[[c|", with: "[[cx|"))
    }

    /// With its fence gone the text is a link. It must still be complete.
    @Test func removingTheFenceKeepsTheText() {
        let text = "`[[a|b]]`\n"
        let (textView, coordinator) = makeEditor(text)
        for location in [8, 0] { textView.insertText("", replacementRange: NSRange(location: location, length: 1)) }
        #expect(coordinator.lastComputedStorage == "[[a|b]]\n")
    }

    @Test func aCopiedLinePastesIntoCodeAsWritten() {
        let board = NSPasteboard.general
        let saved = board.string(forType: .string)
        defer {
            board.clearContents()
            if let saved { board.setString(saved, forType: .string) }
        }
        board.clearContents()
        board.setString("[[ -f c || -f d ]]", forType: MarkdownPasteboardWriter.markdownType)

        let text = "```bash\n\n```\n\n\n"
        let (inCode, coordinator) = makeEditor(text)
        inCode.setSelectedRange(NSRange(location: 8, length: 0))
        inCode.paste(nil)
        #expect(inCode.string == "```bash\n[[ -f c || -f d ]]\n```\n\n\n")
        #expect(coordinator.lastComputedStorage == inCode.string)

        // Outside code a pasted link hides its id, as before.
        let (outside, other) = makeEditor("\n")
        outside.setSelectedRange(NSRange(location: 0, length: 0))
        outside.paste(nil)
        #expect(outside.string == "[[ -f c ]]\n")
        #expect(other.lastComputedStorage == "[[ -f c || -f d ]]\n")
    }
}
