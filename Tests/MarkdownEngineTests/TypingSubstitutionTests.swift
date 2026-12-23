//
//  TypingSubstitutionTests.swift
//  MarkdownEngineTests
//
//  `typingSubstitutions`: an embedder can keep typed arrows and a Return in a
//  table as typed. The defaults keep both replacements.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Typing substitutions")
struct TypingSubstitutionTests {

    private static let table = "| a | b |\n|---|---|\n| 1 | 2 |\n| 5 | 6 |\n"

    private func makeEditor(_ text: String, _ configuration: MarkdownEditorConfiguration) -> (NativeTextView, NativeTextViewCoordinator) {
        _ = NSApplication.shared   // selection-change path reads NSApp.currentEvent
        let textView = NativeTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        textView.isEditable = true
        textView.configuration = configuration
        let coordinator = NativeTextViewCoordinator(
            text: .constant(text), fontName: "SF Pro Text", fontSize: 14,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil
        )
        coordinator.configuration = configuration
        coordinator.textView = textView
        textView.delegate = coordinator
        coordinator.rebuildTextStorageAndStyle(textView, from: text)
        return (textView, coordinator)
    }

    private func type(_ keys: String, after anchor: String, in text: String, _ configuration: MarkdownEditorConfiguration = .default) -> String {
        let (tv, coordinator) = makeEditor(text, configuration)
        let place = (tv.string as NSString).range(of: anchor)
        tv.setSelectedRange(NSRange(location: NSMaxRange(place), length: 0))
        for key in keys { tv.insertText(String(key), replacementRange: tv.selectedRange()) }
        return coordinator.lastComputedStorage
    }

    private func configuration(arrows: Bool = true, tableLineBreaks: Bool = true) -> MarkdownEditorConfiguration {
        MarkdownEditorConfiguration(
            typingSubstitutions: TypingSubstitutionPolicy(arrows: arrows, tableLineBreaks: tableLineBreaks))
    }

    @Test func arrowsAreReplacedByDefault() {
        #expect(type(" -> b <- c", after: "a", in: "a\n") == "a → b ← c\n")
    }

    @Test func arrowsStayAsTypedWhenOff() {
        #expect(type(" -> b <- c", after: "a", in: "a\n", configuration(arrows: false)) == "a -> b <- c\n")
    }

    /// With the replacement on, the typed comment never closes.
    @Test func anHTMLCommentClosesWhenOff() {
        #expect(type("<!-- x -->", after: "a ", in: "a \n", configuration(arrows: false)) == "a <!-- x -->\n")
    }

    @Test func returnInATableInsertsABreakTagByDefault() {
        #expect(type("\n", after: "| 1 | 2", in: Self.table) == "| a | b |\n|---|---|\n| 1 | 2<br> |\n| 5 | 6 |\n")
    }

    @Test func aTableRowCanBeTypedWhenOff() {
        #expect(type("\n| 3 | 4 |", after: "| 1 | 2 |", in: Self.table, configuration(tableLineBreaks: false))
                == "| a | b |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n| 5 | 6 |\n")
    }

    @Test func theSwitchesAreIndependent() {
        #expect(type("\n", after: "| 1 | 2", in: Self.table, configuration(arrows: false))
                == "| a | b |\n|---|---|\n| 1 | 2<br> |\n| 5 | 6 |\n")
        #expect(type(" ->", after: "a", in: "a\n", configuration(tableLineBreaks: false)) == "a →\n")
    }
}
