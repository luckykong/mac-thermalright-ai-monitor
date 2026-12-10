import Foundation
import Testing
@testable import MacTR

@Suite("Dashboard number and time formats")
struct DashboardFormattingTests {
    private let renderer = MonitorRenderer()

    /// A column of "55.58万", "173.9万" and "5691万" never lined up, and
    /// carried digits nobody reads off a panel.
    @Test("Token counts are written in three figures, whole above a hundred")
    func tokenCounts() {
        let zh = AppLanguage.simplifiedChinese
        #expect(renderer.formatTokens(9_999, language: zh) == "9999")
        #expect(renderer.formatTokens(13_200, language: zh) == "1.32万")
        #expect(renderer.formatTokens(573_000, language: zh) == "57.3万")
        #expect(renderer.formatTokens(1_740_000, language: zh) == "174万")
        #expect(renderer.formatTokens(58_510_000, language: zh) == "5851万")
        #expect(renderer.formatTokens(123_400_000, language: zh) == "1.23亿")

        #expect(renderer.formatTokens(999, language: .english) == "999")
        #expect(renderer.formatTokens(1_500, language: .english) == "1.50K")
        #expect(renderer.formatTokens(512_000, language: .english) == "512K")
        #expect(renderer.formatTokens(48_300_000, language: .english) == "48.3M")
        #expect(renderer.formatTokens(2_340_000_000, language: .english) == "2.34B")
    }

    /// The content layer is redrawn once a minute. Anything that counted
    /// seconds would be wrong for most of it.
    @Test("Ages are never finer than a minute")
    func ages() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func age(_ seconds: TimeInterval, _ language: AppLanguage) -> String {
            renderer.ageText(
                since: now.addingTimeInterval(-seconds), now: now, language: language)
        }
        #expect(age(0, .simplifiedChinese) == "刚刚")
        #expect(age(59, .simplifiedChinese) == "刚刚")
        #expect(age(60, .simplifiedChinese) == "1 分钟前")
        #expect(age(3_599, .simplifiedChinese) == "59 分钟前")
        #expect(age(3_600, .simplifiedChinese) == "1 小时前")
        #expect(age(2 * 86_400, .simplifiedChinese) == "2 天前")
        #expect(age(300, .english) == "5m ago")
        // A clock that was set back must not print a negative age.
        #expect(age(-30, .english) == "just now")
    }
}
