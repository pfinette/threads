import XCTest
@testable import Threads

// Made-up content, shaped like a book outline.

final class OutlineTests: XCTestCase {
    private let book = """
    A note before the first part.

    # Part 1

    ## The first law

    It has words.

    - and a list

    ### A detail

    ```
    # not a heading
    ```

    ## The second law

    # Part 2

    """

    func testRoundTripKeepsTheFile() {
        let root = Outline.parse(book)
        XCTAssertEqual(root.text, "A note before the first part.")
        XCTAssertEqual(root.kids.map(\.title), ["Part 1", "Part 2"])
        XCTAssertEqual(root.kids[0].kids.map(\.title), ["The first law", "The second law"])
        XCTAssertEqual(root.kids[0].kids[0].text, "It has words.\n\n- and a list")
        XCTAssertEqual(root.kids[0].kids[0].kids[0].text, "```\n# not a heading\n```")
        XCTAssertEqual(Outline.markdown(root), book)
    }

    func testSkippedLevelsNest() {
        let root = Outline.parse("# A\n### B\n## C\n")
        XCTAssertEqual(root.kids[0].kids.map(\.title), ["B", "C"])
        XCTAssertEqual(Outline.markdown(root), "# A\n\n## B\n\n## C\n")
    }

    func testOddHeadings() {
        let root = Outline.parse("#hashtag\n## Closed ##\n##\r\n")
        XCTAssertEqual(root.text, "#hashtag")
        XCTAssertEqual(root.kids.map(\.title), ["Closed", ""])
    }

    func testHeadingsInTextStayText() {
        let text = "# Looks like a heading\n\\## Already escaped\n```\n# code\n```\n#tag"
        let root = Node(title: "", kids: [Node(title: "Item", text: text)])
        let file = Outline.markdown(root)
        XCTAssertTrue(file.contains("\n\\# Looks like a heading\n\\\\## Already escaped\n```\n# code\n"))
        let back = Outline.parse(file)
        XCTAssertEqual(back.kids.map(\.title), ["Item"])
        XCTAssertEqual(back.kids[0].text, text)
    }

    func testPathsAndMoves() {
        var root = Outline.parse(book)
        let detail = root.kids[0].kids[0].kids[0]
        XCTAssertEqual(root.path(to: detail.id), [0, 0, 0])
        XCTAssertEqual(root.kids[0].height, 3)
        let moved = root.remove(at: [0, 0, 0])
        root.insert(moved, at: [1, 0])
        XCTAssertEqual(root.path(to: detail.id), [1, 0])
        XCTAssertEqual(root.filtered("detail").all.map(\.title), ["Part 2", "A detail"])
    }
}
