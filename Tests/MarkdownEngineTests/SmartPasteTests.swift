//
//  SmartPasteTests.swift
//  MarkdownEngineTests
//
//  Created by Luca Chen on 22.12.26.
//
//  A paste into a list item, a heading or a quote takes the line's own marker
//  and never brings a second one. `|` is the caret, `«…»` a selection.
//

import AppKit
import SwiftUI
import Testing
@testable import MarkdownEngine

@MainActor
@Suite("Smart paste")
struct SmartPasteTests {

    /// The document after pasting `pasted` into `marked`.
    private func paste(_ pasted: String, into marked: String, lists: Bool = true) -> String {
        var document = marked as NSString
        var selection = document.range(of: "|")
        if selection.location == NSNotFound {
            let open = document.range(of: "«"), close = document.range(of: "»")
            selection = NSRange(location: open.location, length: close.location - open.location - 1)
            document = document.replacingCharacters(in: close, with: "") as NSString
            document = document.replacingCharacters(in: open, with: "") as NSString
        } else {
            document = document.replacingCharacters(in: selection, with: "") as NSString
            selection.length = 0
        }
        let result = SmartPaste.adapt(pasted, replacing: selection, in: document as String, listHelpers: lists)
        let text = MarkdownLists.blockquoteContinuedPaste(result.text, at: selection.location, in: document as String)
        return document.replacingCharacters(in: result.range, with: text)
    }

    @Test("an item keeps its own marker", arguments: [
        ("- |", "- milk", "- milk"),
        ("- |", "* milk", "- milk"),
        ("- |", "1. milk", "- milk"),
        ("1. |", "- milk", "1. milk"),
        ("1. |", "1) milk", "1. milk"),
        ("\t- |", "- milk", "\t- milk"),
        ("- buy |", "- milk", "- buy milk"),
        ("- «old»", "- milk", "- milk"),
        ("- | now", "- milk", "- milk now"),
        ("- |", "# milk", "- milk"),
        ("- |", "milk", "- milk"),
    ])
    func oneItem(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("several items take the list's marker and count on", arguments: [
        ("- |", "1. a\n2. b", "- a\n- b"),
        ("3. |", "- a\n- b", "3. a\n4. b"),
        ("3. |", "1. a\n2. b", "3. a\n4. b"),
        ("- |", "4. a\n   more\n5. b", "- a\n   more\n- b"),
        // Below an item that has text already, not run into it.
        ("- have|", "- a\n- b", "- have\n- a\n- b"),
        ("1. have|", "- a\n- b", "1. have\n2. a\n3. b"),
        // Nesting is kept, and so is a nested item's own kind.
        ("\t- |", "- a\n  1. b\n- c", "\t- a\n\t  1. b\n\t- c"),
        ("- |", "\t- a\n\t- b", "- a\n- b"),
        // The list ends where other text begins.
        ("1. |", "- a\n\ntext\n- b", "1. a\n\ntext\n- b"),
    ])
    func severalItems(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("a task's box is never doubled and never lost", arguments: [
        ("- [ ] |", "- [ ] milk", "- [ ] milk"),
        ("- [ ] |", "- [x] milk", "- [x] milk"),
        ("- [ ] |", "[ ] milk", "- [ ] milk"),
        ("- [ ] |", "- a\n- [x] b", "- [ ] a\n- [x] b"),
        ("- |", "- [x] a\n- b", "- [x] a\n- b"),
        ("- [ ] buy |", "- [x] milk", "- [ ] buy milk"),
    ])
    func tasks(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("a heading keeps its own level", arguments: [
        ("# |", "## Title", "# Title"),
        ("## |", "# Title\n\ntext", "## Title\n\ntext"),
        ("# |", "- Title", "# Title"),
        ("# |", "#tag", "# #tag"),
    ])
    func headings(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("a quote is not quoted twice", arguments: [
        ("> |", "> a\n> b", "> a\n> b"),
        ("> |", "> a\n> > b", "> a\n> > b"),
        ("> |", "a\nb", "> a\n> b"),
        ("> - |", "- a\n- b", "> - a\n> - b"),
    ])
    func quotes(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("what is not a second marker stays", arguments: [
        ("|", "- milk", "- milk"),
        ("text |", "- milk", "text - milk"),
        ("«- old»", "- milk", "- milk"),
        // A date, not item 24.
        ("- |", "24. Dezember", "- 24. Dezember"),
        ("1. |", "1. Mai ist frei", "1. 1. Mai ist frei"),
        ("- |", "24. Dezember\n25. Dezember", "- 24. Dezember\n25. Dezember"),
        ("- |", "24. Dezember: Heiligabend\nBitte kommen", "- 24. Dezember: Heiligabend\nBitte kommen"),
        ("- |", "24. 12. 2026", "- 24. 12. 2026"),
        // A number that belongs to the text.
        ("- |", "2. Bundesliga", "- 2. Bundesliga"),
        ("- |", "1945. war das Ende.\nText\n1949. Gründung", "- 1945. war das Ende.\nText\n1949. Gründung"),
        ("- |", "2. Bundesliga\nText\n1. FC Köln", "- 2. Bundesliga\nText\n1. FC Köln"),
        ("- Siehe |", "1. Methoden", "- Siehe 1. Methoden"),
        ("# |", "1. Einleitung", "# 1. Einleitung"),
        ("- «1. FC Köln»", "1. FC Köln", "- 1. FC Köln"),
        ("## «2. Methods»", "3. Results", "## 3. Results"),
        // Inside a link or empty backticks.
        ("- [[|]]", "1. FC Köln", "- [[1. FC Köln]]"),
        ("- [x](|)", "- a", "- [x](- a)"),
        ("- run `|`", "# comment", "- run `# comment`"),
        // Code in a pasted item.
        ("- |", "- step\n  ```yaml\n  -   x:  1\n  1) y\n  ```\n- b", "- step\n  ```yaml\n  -   x:  1\n  1) y\n  ```\n- b"),
        ("- |", "- ```sh\n  1) echo\n  ```\n- b", "- ```sh\n  1) echo\n  ```\n- b"),
        ("- |", "- a\n  ````\n  ```\n  1) y\n  ````", "- a\n  ````\n  ```\n  1) y\n  ````"),
        // A block at the margin is not the item's.
        ("\t- |", "- step\n```\ncode\n```", "\t- step\n```\ncode\n```"),
        ("\t- |", "- run\n  ```npm i``` first\n- then\n\nProse", "\t- run\n\t  ```npm i``` first\n\t- then\n\nProse"),
        ("- |", "-5 degrees", "- -5 degrees"),
        ("- |", "**bold**", "- **bold**"),
    ])
    func keeps(document: String, pasted: String, expected: String) {
        #expect(paste(pasted, into: document) == expected)
    }

    @Test("with the list helpers off a list line takes the paste as it is")
    func helpersOff() {
        #expect(paste("- milk", into: "- |", lists: false) == "- - milk")
    }

    // MARK: In the editor

    private func editor(_ text: String, caretAfter word: String) -> (NativeTextView, NativeTextViewCoordinator) {
        _ = NSApplication.shared
        let coordinator = NativeTextViewCoordinator(
            text: .constant(text), fontName: "SF Pro", fontSize: 16,
            isWikiLinkActive: .constant(false), onLinkClick: nil, onInlineSelectionChange: nil)
        let tv = NativeTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        tv.isEditable = true
        tv.allowsUndo = true
        tv.delegate = coordinator
        coordinator.textView = tv
        coordinator.rebuildTextStorageAndStyle(tv, from: text)
        tv.setSelectedRange(NSRange(location: NSMaxRange((text as NSString).range(of: word)), length: 0))
        return (tv, coordinator)
    }

    @Test("code takes a paste as it is")
    func codeIsLeftAlone() {
        let (tv, coordinator) = editor("```\n- \n```\n", caretAfter: "- ")
        tv.insertPastedMarkdown("- milk")
        #expect(tv.string == "```\n- - milk\n```\n")
        withExtendedLifetime(coordinator) {}
    }

    @Test("raw source takes a paste as it is")
    func rawSourceIsLeftAlone() {
        let (tv, coordinator) = editor("- \n", caretAfter: "- ")
        tv.configuration.rawSourceMode = true
        tv.insertPastedMarkdown("- milk")
        #expect(tv.string == "- - milk\n")
        withExtendedLifetime(coordinator) {}
    }

    @Test("Windows line ends stay in the quote")
    func windowsLineEnds() {
        let (tv, coordinator) = editor("> \n", caretAfter: "> ")
        tv.insertPastedMarkdown(tv.sanitizePastedText("> a\r\n> b"))
        #expect(tv.string == "> a\n> b\n")
        withExtendedLifetime(coordinator) {}
    }

    @Test("a box that changes leaves the caret behind the paste")
    func caretAfterAChangedBox() {
        let (tv, coordinator) = editor("- [ ] \n", caretAfter: "- [ ] ")
        tv.insertPastedMarkdown("- [x] milk")
        #expect(tv.string == "- [x] milk\n")
        #expect(tv.selectedRange() == NSRange(location: 10, length: 0))
        withExtendedLifetime(coordinator) {}
    }

    @Test("a pasted link keeps its id")
    func linksKeepTheirID() {
        let (tv, coordinator) = editor("- \n", caretAfter: "- ")
        let id = UUID().uuidString
        tv.insertPastedMarkdown("- [[Plan|\(id)]]", storageForm: true)
        #expect(tv.string == "- [[Plan]]\n")
        #expect(tv.storageMarkdown(in: NSRange(location: 0, length: 10)) == "- [[Plan|\(id)]]")
        withExtendedLifetime(coordinator) {}
    }
}
