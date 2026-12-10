// DesignTokens.swift — Colors, fonts, and 1920×480 dashboard layout constants

import AppKit
import CoreGraphics

// MARK: - Colors

/// Colour has three jobs on this panel and each hue does one of them.
///
///   neutral   white and two greys: every title, label and reading.
///   accent    one blue: data in its ordinary state — a gauge, a bar, a chart.
///   status    green, amber, red: an agent at work; something that wants a
///             look; something that wants one now.
///
/// It used to be a hue per card (blue CPU, magenta GPU, green memory, cyan
/// network, purple weather, amber clock) *and* green/amber/red for load *and*
/// a hue per data series, nine in all at full saturation. Amber meant "warm",
/// "wired memory", "the clock card" and a mascot; green meant "fine", "memory",
/// "download", "fan" and "quota". A glance could not tell which. Now a screen
/// with nothing to report is white and blue, and amber or red anywhere on it
/// is something to read.
enum Color {
    static let bgTop = CGColor(red: 8/255, green: 10/255, blue: 16/255, alpha: 1)
    static let bgBot = CGColor(red: 12/255, green: 14/255, blue: 22/255, alpha: 1)
    static let panelBG = CGColor(red: 20/255, green: 23/255, blue: 34/255, alpha: 1)
    static let border = CGColor(red: 44/255, green: 49/255, blue: 68/255, alpha: 1)

    /// Readings and names.
    static let textW = CGColor(red: 238/255, green: 242/255, blue: 250/255, alpha: 1)
    /// Titles, units and running text: 9:1 on a card. Was (140,148,168),
    /// 5:1, which is the floor for small print rather than a level to set
    /// most of a dashboard in.
    static let textS = CGColor(red: 176/255, green: 184/255, blue: 204/255, alpha: 1)
    /// Captions, the least of what is still information: 5.9:1.
    static let textL = CGColor(red: 140/255, green: 148/255, blue: 170/255, alpha: 1)
    /// Placeholders only ("N/A", "script off"): 3:1.
    static let textD = CGColor(red: 92/255, green: 100/255, blue: 122/255, alpha: 1)

    /// Data in its ordinary state.
    static let accent = CGColor(red: 96/255, green: 165/255, blue: 250/255, alpha: 1)
    /// A second series beside the accent: upload under download, efficiency
    /// cores beside performance ones. The same blue two steps deeper, and
    /// like the accent already at full strength in its brightest channel — so
    /// the brightness curve has nowhere to push it, and the pair is as far
    /// apart at level 10 as at level 1. A grey here went nearly white at
    /// level 6 and outshone the series it was meant to stand behind.
    static let accentSoft = CGColor(red: 37/255, green: 99/255, blue: 235/255, alpha: 1)
    /// The memory bar's three segments, neighbours of the accent so the bar
    /// reads as one thing in three parts.
    static let segmentA = accent
    static let segmentB = CGColor(red: 129/255, green: 140/255, blue: 248/255, alpha: 1)
    static let segmentC = CGColor(red: 192/255, green: 132/255, blue: 252/255, alpha: 1)

    static let green = CGColor(red: 52/255, green: 211/255, blue: 153/255, alpha: 1)
    static let orange = CGColor(red: 251/255, green: 191/255, blue: 36/255, alpha: 1)
    static let red = CGColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1)
    /// `red` as text: the fill colour is 4.6:1 on a card, too dark for a
    /// reading that is the one thing on the panel that must be read.
    static let redText = CGColor(red: 255/255, green: 112/255, blue: 112/255, alpha: 1)

    static let claude = CGColor(red: 217/255, green: 119/255, blue: 87/255, alpha: 1)  // Claude brand terracotta
    static let codex = CGColor(red: 34/255, green: 211/255, blue: 238/255, alpha: 1)

    static let barBG = CGColor(red: 36/255, green: 41/255, blue: 58/255, alpha: 1)

    /// How much a reading wants attention.
    enum Level: Equatable {
        case normal, warning, critical

        /// For a gauge, a bar or a rotor.
        var fill: CGColor {
            switch self {
            case .normal: Color.accent
            case .warning: Color.orange
            case .critical: Color.red
            }
        }

        /// For a number.
        var text: CGColor {
            switch self {
            case .normal: Color.textW
            case .warning: Color.orange
            case .critical: Color.redText
            }
        }
    }

    /// A share of capacity in use — CPU, GPU, a fan. Busy is not a fault, so
    /// this stays quiet until the thing is nearly flat out: it was amber from
    /// 50% and red from 75%, which on a Mac compiling something is most of
    /// the afternoon.
    static func level(forPercent pct: Double) -> Level {
        pct >= 95 ? .critical : (pct >= 80 ? .warning : .normal)
    }

    /// A die temperature in °C.
    ///
    /// Banded for a HOTTEST-core reading, not an average. Apple Silicon runs a
    /// busy core in the 80s and 90s as a matter of course and throttles
    /// around 110, so the bands start where that stops being routine. They
    /// were 70 and 90, which had the reading amber whenever anything ran.
    static func level(forTemperature celsius: Double) -> Level {
        celsius > 100 ? .critical : (celsius > 90 ? .warning : .normal)
    }

    /// macOS memory pressure (1=normal, 2=warn, 4=critical). Severity comes
    /// from pressure, not from used% — a Mac using RAM as cache is not "in
    /// danger".
    static func level(forPressure level: Int) -> Level {
        level >= 4 ? .critical : (level >= 2 ? .warning : .normal)
    }

    /// What is left of a rate limit, in percent.
    static func level(forRemaining pct: Double) -> Level {
        pct <= 10 ? .critical : (pct <= 25 ? .warning : .normal)
    }
}

// MARK: - Layout

/// One grid for the whole panel: 14 pt margins, 10 pt gutters, three equal
/// columns of system cards in two rows and two equal agent cards.
///
/// The two rows used to be cut differently — three equal cards over 330, 280
/// and 190 — so no gutter in one lined up with a gutter in the other, and the
/// agent cards sat inside a third, outer card whose title row took 40 pt of
/// the panel's 480.
enum Layout {
    static let width = 1920
    static let height = 480
    static let margin = 14
    static let gap = 10
    static let panelHeight = height - 2 * margin
    static let panelY = margin

    static let cardRadius: CGFloat = 16
    /// Clear space between a card's edge and what is drawn in it.
    static let cardPadding = 16

    static let systemX = margin
    static let systemColumnWidth = 266
    static let systemWidth = 3 * systemColumnWidth + 2 * gap
    /// The top row holds the three readings looked at most — CPU, GPU and
    /// memory. It was 148 pt of the 452, under a row of network history and
    /// weather that had twice that.
    static let systemTopHeight = 196
    static let systemBottomY = panelY + systemTopHeight + gap
    static let systemBottomHeight = panelHeight - systemTopHeight - gap

    static func systemColumnX(_ column: Int) -> Int {
        systemX + column * (systemColumnWidth + gap)
    }

    static let agentsX = systemX + systemWidth + gap
    static let agentsWidth = width - margin - agentsX
    static let agentCardWidth = (agentsWidth - gap) / 2
    static let agentCardPadding = 18

    static func agentCardX(_ column: Int) -> Int {
        agentsX + column * (agentCardWidth + gap)
    }

    static func agentCardRect(_ column: Int) -> CGRect {
        CGRect(
            x: agentCardX(column), y: panelY,
            width: agentCardWidth, height: panelHeight)
    }
}

/// Which of the dashboard's two arrangements is on screen.
///
/// The cards are the same eight in both; two pairs trade places. While an
/// agent has something going on, Claude and Codex have the two large cards on
/// the right and the clock and the custom card sit in the grid. Once both
/// have been quiet for half an hour nobody is reading what they last said,
/// so the clock and the custom card take the large cards — a wall clock and
/// a weather board, read from across the room — and the agents fold down to
/// a summary each in the grid.
enum LayoutMode: Equatable, Sendable {
    case work
    case ambient
}

/// What the person has chosen to have on the panel, beyond the defaults.
struct DisplayOptions: Equatable, Sendable {
    /// Seconds after the hours and minutes. Off: nobody reads them off a
    /// status panel, and they are the only thing on it that would have to be
    /// redrawn every second.
    var showSeconds = false
    /// The number of running processes, on the clock card.
    var showProcessCount = false
    /// Switch to `LayoutMode.ambient` when both agents have been quiet for
    /// `AgentUsage.dormantAfter`.
    var ambientWhenIdle = true
}

// MARK: - Type

/// The panel is 226 × 56 mm at 216 ppi: a point is 0.118 mm. Read from an
/// arm's length away, a Chinese character wants to be something over 2 mm
/// tall, so 16 pt is the smallest size anything is set in, and what is meant
/// to be read in passing is 20 pt and up. The dashboard was drawn like a
/// 1920-pt-wide desktop window, with captions at 11–12 pt — 1.3 mm.
enum TypeScale {
    /// Card titles.
    static var title: NSFont { Fonts.system(20, weight: .semibold) }
    /// The smallest text on the panel.
    static var caption: NSFont { Fonts.system(16, weight: .medium) }
    static var captionStrong: NSFont { Fonts.system(16, weight: .semibold) }
    /// A reading that is not the card's main one.
    static var value: NSFont { Fonts.system(20, weight: .semibold) }
    /// The reading beside a gauge.
    static var reading: NSFont { Fonts.system(34, weight: .bold) }
    /// The unit after a reading.
    static var unit: NSFont { Fonts.system(18, weight: .medium) }
    /// The number inside a gauge.
    static var gauge: NSFont { Fonts.system(40, weight: .bold) }
}

// MARK: - Fonts

enum Fonts {
    private struct FontKey: Hashable {
        let size: CGFloat
        let weight: NSFont.Weight
        let monospaced: Bool
        var fixedDigits = false
    }

    /// Was an unsynchronised `nonisolated(unsafe) var` dictionary, mutated from
    /// whichever thread happened to be drawing.
    private static let cache = MemoCache<FontKey, NSFont>(capacity: 128)

    static func system(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        cache.value(for: FontKey(size: size, weight: weight, monospaced: false)) {
            NSFont.systemFont(ofSize: size, weight: weight)
        }
    }

    /// The system face with every digit the same width, so a number does not
    /// shift as it counts. Unlike `mono`, punctuation keeps its own width:
    /// "18:48" set in a monospaced face spends a whole cell on the colon.
    static func digits(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        cache.value(for: FontKey(
            size: size, weight: weight, monospaced: false, fixedDigits: true)
        ) {
            NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        }
    }

    /// Cached like `system`. This one is the hot path: the custom card's font
    /// search builds a font for each of up to fourteen candidate sizes, every
    /// frame, and used to allocate a fresh one every time.
    static func mono(_ size: CGFloat) -> NSFont {
        cache.value(for: FontKey(size: size, weight: .regular, monospaced: true)) {
            NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }
}

// MARK: - Brightness

enum Brightness {
    /// Brightness levels 1-10. Factor = 1.0 + (level-1) * 0.3
    static func factor(for level: Int) -> CGFloat {
        let clamped = max(1, min(10, level))
        return 1.0 + CGFloat(clamped - 1) * 0.3
    }
}
