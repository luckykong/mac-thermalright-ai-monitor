import AppKit
import Testing
@testable import MacTR

@Suite("Agent message layout")
struct AgentMessageLayoutTests {

    private let renderer = MonitorRenderer()
    private let font = Fonts.system(17)
    private typealias Extent = MonitorRenderer.MessageExtent

    // MARK: Wrapping

    /// Character-by-character wrapping is right for Chinese and wrong for the
    /// English inside it: "Markdown" used to end one line as "Ma" and start
    /// the next as "rkdown".
    @Test("A Latin word is never split across lines")
    func latinWordsStayWhole() {
        let text = "布局方案已定，开始改代码：先改 AI 栏（消息区行数预算、去 Markdown 链接噪声、额度条溢出、对比度），再改左侧系统卡片。"
        for width in stride(from: 120, through: 520, by: 7) {
            let lines = renderer.wrap(
                text, font: font, maxW: CGFloat(width), maxLines: 40)
            #expect(lines.joined() == text, "nothing may be lost at width \(width)")
            for (line, next) in zip(lines, lines.dropFirst()) {
                guard let last = line.last, let first = next.first else { continue }
                #expect(
                    !(MonitorRenderer.isWordCharacter(last)
                        && MonitorRenderer.isWordCharacter(first)),
                    "width \(width) broke a word: “\(line)” / “\(next)”")
            }
        }
    }

    @Test("Timestamps, versions and hyphenated names count as one word")
    func joinedTokensStayWhole() {
        let lines = renderer.wrap(
            "同步完成于 14:26:50，版本 v1.4.7，服务 web-client 已上线",
            font: font, maxW: 150, maxLines: 20)
        let whole = ["14:26:50", "v1.4.7", "web-client"]
        for token in whole {
            #expect(lines.contains { $0.contains(token) }, "\(token) was split: \(lines)")
        }
    }

    @Test("A line does not start with a closing punctuation mark")
    func closingPunctuationHangs() {
        let text = "一二三四五六七八九十，一二三四五六七八九十。一二三四五六七八九十）完"
        for width in stride(from: 60, through: 400, by: 5) {
            let lines = renderer.wrap(
                text, font: font, maxW: CGFloat(width), maxLines: 40)
            #expect(lines.joined() == text)
            for line in lines.dropFirst() {
                #expect(
                    !MonitorRenderer.hangingPunctuation.contains(String(line.prefix(1))),
                    "width \(width): “\(line)”")
            }
        }
    }

    @Test("A word wider than the column is broken rather than dropped")
    func overlongWordIsSplit() {
        let path = "/Users/someone/Library/Logs/com.example.sync-cli/2026-12-10/delete.log"
        let lines = renderer.wrap(path, font: font, maxW: 160, maxLines: 20)
        #expect(lines.count > 1)
        #expect(lines.joined() == path)
        for line in lines {
            #expect(TextMetrics.width(of: line, font: font) <= 160)
        }
    }

    @Test("Running out of lines ends the last one with an ellipsis")
    func lastLineIsCut() {
        let text = String(repeating: "这是一段很长的话。", count: 20)
        let lines = renderer.wrap(text, font: font, maxW: 200, maxLines: 3)
        #expect(lines.count == 3)
        #expect(lines[2].hasSuffix("…"))
        #expect(TextMetrics.width(of: lines[2], font: font) <= 200)
    }

    // MARK: Markdown

    @Test("A link shows its label, not its target")
    func linksCollapse() {
        #expect(renderer.stripMarkdown("见 [删除日志](/Users/x/Library/Logs/a.log)。")
            == "见 删除日志。")
        #expect(renderer.stripMarkdown("**done** — `swift build` [docs](https://example.com)")
            == "done — swift build docs")
        // Cut off by the collector's length limit before the closing bracket.
        #expect(renderer.stripMarkdown("状态。[删除日志](/Users/x/Library/Logs/com.exa")
            == "状态。删除日志")
        // Brackets that are not a link are left alone.
        #expect(renderer.stripMarkdown("数组 a[0] 和 (括号)") == "数组 a[0] 和 (括号)")
    }

    @Test("Paragraphs, list items, headings and tables become blocks")
    func blocksAreRecognised() {
        let blocks = renderer.messageBlocks("""
            ## 结果

            已完成部署：
            - 第一项 `a`
            * 第二项

            | 服务 | 提交 |
            |---|---|
            | api | a48 |
            结束。
            """)
        #expect(blocks == [
            .prose("结果", bullet: false),
            .prose("已完成部署：", bullet: false),
            .prose("第一项 a", bullet: true),
            .prose("第二项", bullet: true),
            .table([["服务", "提交"], ["api", "a48"]]),
            .prose("结束。", bullet: false),
        ])
    }

    // MARK: Sharing out the height

    @Test("Spare height goes back to the paragraphs that were cut")
    func spareHeightIsUsed() {
        // Three paragraphs of five lines each in a column ten lines tall.
        // Capped at two lines apiece they used six and left four blank.
        let paragraph = Extent(minimum: 48, natural: 120)
        let heights = MonitorRenderer.allotMessageHeights(
            [paragraph, paragraph, paragraph], available: 252, lineHeight: 24, gap: 6)
        // 252 − 2 gaps = 240 pt = ten lines: the first is shown whole, the
        // second gets the one line left over, the third keeps its minimum.
        #expect(heights == [120, 72, 48])
    }

    @Test("A long paragraph does not push the table below it off the card")
    func minimumsComeFirst() {
        let paragraph = Extent(minimum: 48, natural: 480)
        let table = Extent(minimum: 126, natural: 126)
        let heights = MonitorRenderer.allotMessageHeights(
            [paragraph, table], available: 200, lineHeight: 24, gap: 6)
        #expect(heights[1] == 126, "the table is shown whole")
        // 200 − 6 − 126 = 68 → two lines; the odd 20 pt is not a line.
        #expect(heights[0] == 48)
    }

    @Test("A block that fits exactly is not rounded down to whole lines")
    func exactFitIsKept() {
        // A one-line paragraph, then a five-row table (126 pt) with 130 pt
        // left: it fits, and must not lose a row to line-height rounding.
        let heights = MonitorRenderer.allotMessageHeights(
            [Extent(minimum: 24, natural: 24), Extent(minimum: 126, natural: 126)],
            available: 160, lineHeight: 24, gap: 6)
        #expect(heights == [24, 126])
    }

    @Test("What does not fit is cut to whole lines, and what follows is dropped")
    func overflowIsCut() {
        let paragraph = Extent(minimum: 48, natural: 96)
        let heights = MonitorRenderer.allotMessageHeights(
            [paragraph, paragraph, paragraph, paragraph],
            available: 140, lineHeight: 24, gap: 6)
        // 48 + 6 + 48 = 102; the third has 140 − 102 − 6 = 32 → one line.
        #expect(heights == [48, 48, 24, 0])
    }
}
