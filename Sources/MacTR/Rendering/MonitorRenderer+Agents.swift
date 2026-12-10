// MonitorRenderer+Agents.swift — the AI agents panel: the two columns, their
// quota bars and step badges, and the markdown-aware message layout.

import AppKit
import CoreGraphics
import Foundation

extension MonitorRenderer {

    // MARK: - AI Agents

    /// The two agents, in the order of their cards.
    static let agentIdentities: [(name: String, accent: CGColor)] = [
        ("CLAUDE", Color.claude), ("CODEX", Color.codex),
    ]

    func drawAgentsContent(
        _ ctx: CGContext,
        agents: AgentsSnapshot,
        language: AppLanguage,
        layout: LayoutMode = .work,
        now: Date
    ) {
        // Each agent is a card of its own on the panel's grid. The two used
        // to be tinted boxes inside one outer card titled "AI 助手", whose
        // title row cost them 40 pt of height.
        for (index, usage) in [agents.claude, agents.codex].enumerated() {
            let identity = Self.agentIdentities[index]
            let card = Self.agentCard(index, layout)
            if card.isLarge {
                drawAgentCard(
                    ctx, card: card, name: identity.name, accent: identity.accent,
                    usage: usage, language: language, now: now)
            } else {
                drawCompactAgentCard(
                    ctx, card: card, name: identity.name, accent: identity.accent,
                    usage: usage, language: language)
            }
        }
    }

    // MARK: State
    //
    // What an agent is doing is the first thing this panel is looked at for,
    // so it is said three ways at once — a word at the top right of the card,
    // the card's edge, and a wash over the card — and in the status colours
    // rather than the agent's own: green is working, amber is waiting for
    // you, and a card with neither is plain.
    //
    // The cards used to carry their agent's colour whatever they were doing,
    // which made the busiest-looking thing on the panel a Codex that had
    // been idle for three hours.

    enum AgentTone: Equatable {
        case idle, working, waiting

        var color: CGColor {
            switch self {
            case .idle: Color.panelBG
            case .working: Color.green
            case .waiting: Color.orange
            }
        }
    }

    /// How one card's wash and edge are painted at an instant. Equatable so
    /// the compositor can tell a card whose edge is breathing from one that
    /// is still, and leave the second alone.
    struct TintStyle: Equatable {
        var tone = AgentTone.idle
        var fillAlpha: CGFloat = 0
        var strokeAlpha: CGFloat = 0
        var strokeWidth: CGFloat = 0

        /// True when only the edge differs: the wash, and so everything
        /// inside the edge, is pixel for pixel what it was.
        func differsOnlyInEdge(from other: TintStyle) -> Bool {
            tone == other.tone && fillAlpha == other.fillAlpha
                && strokeWidth == other.strokeWidth
        }
    }

    /// The tint layer: what moves on an agent card. It sits *under* the
    /// text, so it is drawn between the cached backdrop and the cached
    /// content rather than on top with the rest of what moves.
    func drawAgentTints(
        _ ctx: CGContext, agents: AgentsSnapshot,
        layout: LayoutMode = .work, t: TimeInterval
    ) {
        for (index, usage) in [agents.claude, agents.codex].enumerated() {
            drawAgentTint(
                ctx, rect: Self.agentCard(index, layout).rect,
                style: agentTintStyle(usage: usage, t: t))
        }
    }

    /// Four states:
    ///   needsAttention  just finished — the card blinks amber for ten seconds
    ///   isWaiting       still your turn — a steady amber edge
    ///   isWorking       running a turn — a green edge that breathes (~5 s)
    ///   idle            nothing
    ///
    /// Only the edge breathes. The wash under the text holds still, so the
    /// text's contrast does, and a working card costs four thin strips per
    /// frame to repaint rather than a quarter of the panel.
    func agentTintStyle(usage: AgentUsage, t: TimeInterval) -> TintStyle {
        if usage.needsAttention {
            let blinkOn = Int(t * 2) % 2 == 0
            return TintStyle(
                tone: .waiting, fillAlpha: blinkOn ? 0.22 : 0.06,
                strokeAlpha: blinkOn ? 1 : 0.35, strokeWidth: 3)
        }
        if usage.isWaiting {
            return TintStyle(
                tone: .waiting, fillAlpha: 0.06, strokeAlpha: 0.85, strokeWidth: 2)
        }
        if usage.isWorking {
            // Linear triangle breathing (0→1→0 over 5s). A constant per-frame delta
            // reads far smoother than cosine easing — no stutter where the cosine
            // flattens near its peaks/troughs.
            let phase = t.truncatingRemainder(dividingBy: 5) / 5        // 0..1
            // In 32 steps a side, so that at 24 fps the edge is repainted on
            // about half the frames instead of every one.
            let ramp = phase < 0.5 ? phase * 2 : (1 - phase) * 2
            let breath = CGFloat((ramp * Self.breathSteps).rounded() / Self.breathSteps)
            return TintStyle(
                tone: .working, fillAlpha: 0.045,
                strokeAlpha: 0.3 + 0.6 * breath, strokeWidth: 2)
        }
        return TintStyle()
    }

    static let breathSteps = 32.0

    func agentTintStyles(agents: AgentsSnapshot, t: TimeInterval) -> [TintStyle] {
        [agents.claude, agents.codex].map { agentTintStyle(usage: $0, t: t) }
    }

    /// Everything a card's tint can touch: the card. The edge is stroked
    /// inside it.
    func agentTintBounds(column index: Int, layout: LayoutMode = .work) -> CGRect {
        Self.agentCard(index, layout).rect
    }

    /// How far in from the card's sides the edge strips reach. The stroke is
    /// at most 3 pt and drawn inside the card; round a 16 pt corner and the
    /// curve is never more than 4.7 pt from the nearer side. 10 covers both
    /// with the anti-aliasing to spare.
    static let agentEdgeReach: CGFloat = 10

    /// The four strips along a card's sides — all that changes when only its
    /// edge does.
    func agentTintEdgeRects(column index: Int, layout: LayoutMode = .work) -> [CGRect] {
        let rect = Self.agentCard(index, layout).rect
        let reach = Self.agentEdgeReach
        return [
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: reach),
            CGRect(x: rect.minX, y: rect.maxY - reach, width: rect.width, height: reach),
            CGRect(x: rect.minX, y: rect.minY, width: reach, height: rect.height),
            CGRect(x: rect.maxX - reach, y: rect.minY, width: reach, height: rect.height),
        ]
    }

    func drawAgentTint(_ ctx: CGContext, rect: CGRect, style: TintStyle) {
        guard style.tone != .idle else { return }
        let color = style.tone.color
        if style.fillAlpha > 0 {
            ctx.setFillColor(color.copy(alpha: style.fillAlpha) ?? color)
            ctx.addPath(CGPath(
                roundedRect: rect, cornerWidth: Layout.cardRadius,
                cornerHeight: Layout.cardRadius, transform: nil))
            ctx.fillPath()
        }
        if style.strokeWidth > 0 {
            let inset = style.strokeWidth / 2
            let radius = Layout.cardRadius - inset
            ctx.setStrokeColor(color.copy(alpha: style.strokeAlpha) ?? color)
            ctx.setLineWidth(style.strokeWidth)
            ctx.addPath(CGPath(
                roundedRect: rect.insetBy(dx: inset, dy: inset),
                cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.strokePath()
        }
    }

    // MARK: Card content

    static let agentNameFont = 26.0
    /// The lowest pixel of a card's content, measured up from the card's
    /// bottom edge.
    static let agentFloorInset = 16
    /// The footer — today's tokens over the quota bars — is this tall
    /// whether or not there is a quota to show, so the message above it
    /// always ends at the same place. It used to grow by 46 pt when the
    /// quota arrived and shrink again when it went.
    static let agentFooterHeight = 84
    /// The opening sentence of what the agent said, set as a headline.
    static let headlineFontSize = 24.0
    static let headlineLineHeight = 32
    static let headlineMaxLines = 2

    /// One agent on one of the two large cards.
    func drawAgentCard(
        _ ctx: CGContext, card: CardFrame, name: String, accent: CGColor,
        usage: AgentUsage, language: AppLanguage, now: Date
    ) {
        let x = card.left
        let w = card.innerWidth
        let top = card.y
        let floor = card.y + card.h - Self.agentFloorInset

        // Name, in the agent's own colour — the one place it appears — and
        // across from it what the agent is doing.
        let nameFont = Fonts.system(Self.agentNameFont, weight: .bold)
        Draw.text(ctx, name, x: x, y: top + 11, font: nameFont, color: accent)
        let statusLeft = drawAgentStatus(
            ctx, right: x + w, y: top + 12, usage: usage, language: language)
        // Between the two, when the agent has more sessions going than this
        // one: how many, and whether any of them is waiting.
        drawOtherSessions(
            ctx, usage: usage, language: language,
            x: x + Int(TextMetrics.width(of: name, font: nameFont).rounded(.up)) + 14,
            y: top + 18, right: statusLeft - 14)

        // A card whose agent is neither working nor waiting steps back: what
        // it last said is set one grey down, so the card that has something
        // going on is the one the eye lands on. Still more than 6:1 against
        // the card — it reads, it just does not call.
        let live = usage.isWorking || usage.isWaiting
        let headlineColor = live ? Color.textW : Color.textS
        let proseColor = live ? Color.textS : Color.textL

        // Which session this is: its project, with the plan step across from
        // it. A label, in the grey of every other card's title — the
        // brightest line on the card is the headline under it.
        var y = top + 52
        if let project = usage.project {
            var projMaxW = CGFloat(w)
            if let cur = usage.stepCurrent, let total = usage.stepTotal {
                let badge = AppLocalization.format(
                    .step, language: language, cur, total)
                let bFont = Fonts.system(18, weight: .semibold)
                let left = Draw.textRight(ctx, badge, right: x + w, y: y + 3,
                                          font: bFont, color: Color.textS)
                projMaxW = CGFloat(left - x - 16)
            }
            let projectFont = Fonts.system(22, weight: .semibold)
            Draw.text(ctx, truncate(project, font: projectFont, maxW: projMaxW),
                      x: x, y: y, font: projectFont,
                      color: live ? Color.textS : Color.textL)
            y += 34
        }

        // Plan progress — compact segmented bar (the badge conveys N/M; no text line,
        // so the message below gets the room)
        if let cur = usage.stepCurrent, let total = usage.stepTotal, total > 0 {
            drawStepBar(ctx, x: x, y: y, w: w, current: cur, total: total)
            y += 16
        }

        // Latest message — what the agent last said (never the commands it ran).
        // Markdown tables/lists are laid out structurally; plain text just wraps.
        //
        // With nothing said yet, a working agent says so; an idle one leaves
        // the space empty rather than repeat the word at the top of the card.
        let tokY = floor - Self.agentFooterHeight
        let dividerY = tokY - 10
        let message = usage.activity
            ?? (usage.isWorking ? language.text(.runningEllipsis) : nil)
        if let message {
            var blocks = messageBlocks(message)
            // Its opening sentence is the news — "测试全部通过。" — and what
            // follows is the detail. Set alike, the one line worth a glance
            // was the first of six that all looked the same.
            if let split = Self.splitHeadline(blocks) {
                let font = Fonts.system(Self.headlineFontSize, weight: .semibold)
                let lines = wrap(
                    split.headline, font: font, maxW: CGFloat(w),
                    maxLines: Self.headlineMaxLines + 1)
                if lines.count <= Self.headlineMaxLines {
                    for line in lines {
                        Draw.text(ctx, line, x: x, y: y, font: font, color: headlineColor)
                        y += Self.headlineLineHeight
                    }
                    y += 4
                    blocks = split.rest
                }
            }
            renderBlocks(ctx, blocks: blocks, x: x, y: y, w: w,
                         bottom: dividerY - 8,
                         color: proseColor, headerColor: headlineColor)
        }

        // Today's tokens. A line, not the card's largest number: it was 40 pt
        // bold, brighter and three times the size of what the agent had said.
        Draw.line(ctx, from: CGPoint(x: x, y: dividerY),
                  to: CGPoint(x: x + w, y: dividerY), color: Color.border)
        let tokLabel = language.text(
            usage.countsCachedTokens ? .todayTokens : .todayTokensNet)
        let tokLabelFont = Fonts.system(17, weight: .medium)
        Draw.text(ctx, tokLabel, x: x, y: tokY + 10,
                  font: tokLabelFont, color: Color.textL)
        let totalFont = Fonts.system(30, weight: .bold)
        let totalX = x + Int(TextMetrics.width(of: tokLabel, font: tokLabelFont)) + 12
        let totalText = formatTokens(usage.todayTotalTokens, language: language)
        Draw.text(ctx, totalText, x: totalX, y: tokY - 1,
                  font: totalFont, color: Color.textW)
        let totalEnd = totalX + Int(TextMetrics.width(of: totalText, font: totalFont))

        // In / Out — on the same line, against the right edge. Out first,
        // because the text is set from the right.
        let ioFont = Fonts.system(17, weight: .medium)
        var ioRight = x + w
        let ioRows: [(String, UInt64)] = [
            (language.text(.tokenOutput), usage.todayOutputTokens),
            (language.text(.tokenInput), usage.todayInputTokens),
        ]
        for row in ioRows {
            let value = formatTokens(row.1, language: language)
            let needed = TextMetrics.width(of: value, font: ioFont)
                + TextMetrics.width(of: row.0, font: ioFont) + 7
            // Dropped rather than run into the total.
            guard CGFloat(ioRight) - needed >= CGFloat(totalEnd + 16) else { break }
            let valueX = Draw.textRight(ctx, value, right: ioRight, y: tokY + 10,
                                        font: ioFont, color: Color.textS)
            ioRight = Draw.textRight(ctx, row.0, right: valueX - 7, y: tokY + 10,
                                     font: ioFont, color: Color.textL) - 18
        }

        // Rate-limit windows, side by side on the floor of the card. Usually
        // two (5-hour and 7-day, for both Claude and Codex), which split the
        // width; a single window spans it.
        let quotaWindows = usage.quotaWindows
        if !quotaWindows.isEmpty {
            let gap = 22
            let slotW = (w - gap * (quotaWindows.count - 1)) / quotaWindows.count
            for (index, window) in quotaWindows.enumerated() {
                drawQuotaWindow(
                    ctx,
                    x: x + index * (slotW + gap),
                    floor: floor,
                    w: slotW,
                    window: window,
                    language: language,
                    now: now)
            }
        }

        drawQuotaAlarm(ctx, card: card, usage: usage)
    }

    /// A quota about to run out turns the card's edge red — unless the edge
    /// is already saying that the agent is working or waiting, which is the
    /// more pressing of the two and is said in the tint layer. The window
    /// itself is on a red plate either way.
    func drawQuotaAlarm(_ ctx: CGContext, card: CardFrame, usage: AgentUsage) {
        guard !usage.isWorking, !usage.isWaiting, !usage.needsAttention,
              Self.hasCriticalQuota(usage)
        else { return }
        drawCriticalEdge(ctx, card: card)
    }

    /// A rate-limit window is at the point where its bar turns red.
    static func hasCriticalQuota(_ usage: AgentUsage) -> Bool {
        usage.quotaWindows.contains {
            Color.level(forRemaining: max(0, 100 - $0.usedPercent)) == .critical
        }
    }

    /// "另有 2 个在工作" beside the agent's name, if there is room for it
    /// between `x` and `right`.
    func drawOtherSessions(
        _ ctx: CGContext, usage: AgentUsage, language: AppLanguage,
        x: Int, y: Int, right: Int
    ) {
        guard let text = Self.otherSessionsText(usage: usage, language: language)
        else { return }
        let font = Fonts.system(17, weight: .medium)
        guard CGFloat(x) + TextMetrics.width(of: text, font: font) <= CGFloat(right)
        else { return }
        Draw.text(ctx, text, x: x, y: y, font: font,
                  color: usage.otherSessionsWaiting > 0 ? Color.orange : Color.textL)
    }

    /// Which of the other sessions to speak of: the ones waiting, if any —
    /// they are the ones that want something — and otherwise all of them.
    static func otherSessionsText(usage: AgentUsage, language: AppLanguage) -> String? {
        if usage.otherSessionsWaiting > 0 {
            return AppLocalization.format(
                .otherSessionsWaiting, language: language, usage.otherSessionsWaiting)
        }
        if usage.otherSessions > 0 {
            return AppLocalization.format(
                .otherSessionsWorking, language: language, usage.otherSessions)
        }
        return nil
    }

    /// "工作中" — or, once the transcript has been silent for a minute and a
    /// half, how long the step in hand has been running. The card used to
    /// give up at that point and say "idle"; now that it holds on, it owes
    /// the number that tells a long build from a hung one.
    static func workingText(usage: AgentUsage, language: AppLanguage) -> String {
        guard let quiet = usage.secondsSinceActive, quiet >= 90 else {
            return language.text(.agentWorking)
        }
        return AppLocalization.format(.agentWorkingFor, language: language, quiet / 60)
    }

    /// "刚刚", "5 分钟前", "3 小时前" — how long ago the agent last did
    /// anything; nil when it never has.
    func agentAgeText(usage: AgentUsage, language: AppLanguage) -> String? {
        usage.secondsSinceActive.map { seconds -> String in
            if seconds < 90 { return language.text(.now) }
            if seconds < 3600 {
                return AppLocalization.format(.minutesAgo, language: language, seconds / 60)
            }
            if seconds < 86400 {
                return AppLocalization.format(.hoursAgo, language: language, seconds / 3600)
            }
            return AppLocalization.format(.daysAgo, language: language, seconds / 86400)
        }
    }

    /// What the agent is doing, set against the card's right edge. Returns
    /// the left edge of what was drawn.
    @discardableResult
    func drawAgentStatus(
        _ ctx: CGContext, right: Int, y: Int, usage: AgentUsage,
        language: AppLanguage
    ) -> Int {
        guard usage.available else {
            return Draw.textRight(
                ctx, language.text(.notFound), right: right, y: y + 5,
                font: Fonts.system(18, weight: .medium), color: Color.textD)
        }
        let ago = agentAgeText(usage: usage, language: language)

        if usage.needsAttention || usage.isWaiting {
            // The one state that asks for something: a solid amber plate with
            // dark lettering, the heaviest mark on the card.
            let font = Fonts.system(19, weight: .bold)
            let text = language.text(.agentWaiting)
            let textWidth = TextMetrics.width(of: text, font: font)
            let plate = CGRect(
                x: CGFloat(right) - textWidth - 28, y: CGFloat(y),
                width: textWidth + 28, height: 32)
            ctx.setFillColor(Color.orange)
            ctx.addPath(CGPath(
                roundedRect: plate, cornerWidth: 16, cornerHeight: 16, transform: nil))
            ctx.fillPath()
            Draw.text(ctx, text, x: Int(plate.minX) + 14, y: y + 4,
                      font: font, color: Color.panelBG)
            if let ago, (usage.secondsSinceActive ?? 0) >= 90 {
                return Draw.textRight(
                    ctx, ago, right: Int(plate.minX) - 12, y: y + 6,
                    font: TypeScale.caption, color: Color.textL)
            }
            return Int(plate.minX)
        }

        if usage.isWorking {
            let font = Fonts.system(20, weight: .semibold)
            let left = Draw.textRight(
                ctx, Self.workingText(usage: usage, language: language),
                right: right, y: y + 4, font: font, color: Color.green)
            ctx.setFillColor(Color.green)
            ctx.fillEllipse(in: CGRect(x: left - 20, y: y + 11, width: 11, height: 11))
            return left - 20
        }

        let text = ago.map {
            AppLocalization.format(.agentIdleFor, language: language, $0)
        } ?? language.text(.noSession)
        return Draw.textRight(
            ctx, text, right: right, y: y + 5,
            font: Fonts.system(18, weight: .medium), color: Color.textL)
    }

    // MARK: Compact card

    /// One agent on a card of the grid — where it sits in the clock layout,
    /// which is only on screen while both agents have been idle for half an
    /// hour. So there is no state to show and nothing new to read; what is
    /// worth keeping is how long ago it last ran, on what, how much it has
    /// used today and how much quota is left.
    func drawCompactAgentCard(
        _ ctx: CGContext, card: CardFrame, name: String, accent: CGColor,
        usage: AgentUsage, language: AppLanguage
    ) {
        let x = card.left
        let w = card.innerWidth
        let floor = card.bottom

        let nameFont = Fonts.system(22, weight: .bold)
        Draw.text(ctx, name, x: x, y: card.y + 11, font: nameFont, color: accent)
        let nameEnd = CGFloat(x) + TextMetrics.width(of: name, font: nameFont) + 10

        // "空闲 · 3 小时前" where it fits beside the name, the age alone
        // where it does not.
        let statusFont = TypeScale.caption
        var statusChoices: [String] = []
        if !usage.available {
            statusChoices = [language.text(.notFound)]
        } else if let ago = agentAgeText(usage: usage, language: language) {
            statusChoices = [
                AppLocalization.format(.agentIdleFor, language: language, ago), ago,
            ]
        } else {
            statusChoices = [language.text(.noSession)]
        }
        if let status = statusChoices.first(where: {
            CGFloat(x + w) - TextMetrics.width(of: $0, font: statusFont) >= nameEnd
        }) {
            Draw.textRight(ctx, status, right: x + w, y: card.y + 16,
                           font: statusFont, color: Color.textL)
        }

        var y = card.y + 46
        if let project = usage.project {
            let font = Fonts.system(19, weight: .semibold)
            Draw.text(ctx, truncate(project, font: font, maxW: CGFloat(w)),
                      x: x, y: y, font: font, color: Color.textS)
            y += 30
        }

        // The last thing it said, as running text: three lines, no tables.
        let dividerY = floor - 72
        if let message = usage.activity {
            let font = Fonts.system(16)
            let lineHeight = 23
            let lines = wrap(
                Self.plainSummary(messageBlocks(message)), font: font,
                maxW: CGFloat(w), maxLines: max((dividerY - 6 - y) / lineHeight, 0))
            for line in lines {
                Draw.text(ctx, line, x: x, y: y, font: font, color: Color.textL)
                y += lineHeight
            }
        }

        Draw.line(ctx, from: CGPoint(x: x, y: dividerY),
                  to: CGPoint(x: x + w, y: dividerY), color: Color.border)
        let tokLabel = language.text(
            usage.countsCachedTokens ? .todayTokens : .todayTokensNet)
        Draw.text(ctx, tokLabel, x: x, y: dividerY + 11,
                  font: TypeScale.caption, color: Color.textL)
        Draw.textRight(
            ctx, formatTokens(usage.todayTotalTokens, language: language),
            right: x + w, y: dividerY + 6,
            font: Fonts.system(22, weight: .bold), color: Color.textW)

        // Quota: the label and what is left over a bar. No countdown — there
        // is no room for one, and nothing is being spent.
        let quotaWindows = usage.quotaWindows
        if !quotaWindows.isEmpty {
            let gap = 14
            let slotW = (w - gap * (quotaWindows.count - 1)) / quotaWindows.count
            for (index, window) in quotaWindows.enumerated() {
                let slotX = x + index * (slotW + gap)
                let remaining = max(0, 100 - window.usedPercent)
                let level = Color.level(forRemaining: remaining)
                Draw.text(ctx, window.label, x: slotX, y: floor - 31,
                          font: TypeScale.caption, color: Color.textL)
                Draw.textRight(
                    ctx, String(format: "%.0f%%", remaining),
                    right: slotX + slotW, y: floor - 31,
                    font: TypeScale.captionStrong, color: level.text)
                Draw.bar(ctx, x: slotX, y: floor - 8, w: slotW, h: 8,
                         percent: remaining, color: level.fill)
            }
        }

        if Self.hasCriticalQuota(usage) { drawCriticalEdge(ctx, card: card) }
    }

    /// One rate-limit window, standing on `floor`: its label and what is
    /// left of it, the time to its reset against the right edge, and a bar of
    /// the remainder underneath.
    func drawQuotaWindow(
        _ ctx: CGContext,
        x: Int,
        floor: Int,
        w: Int,
        window: QuotaWindow,
        language: AppLanguage,
        now: Date
    ) {
        let remaining = max(0, 100 - window.usedPercent)
        // Quiet until it is running out. It was green above half, amber
        // above a fifth and red below — so a week's allowance at 45% shone
        // amber for days.
        let level = Color.level(forRemaining: remaining)
        let y = floor - 38

        // One wording at every width: "剩余 78%".
        let remainingText = AppLocalization.format(
            .quotaRemainingCompact, language: language, remaining)
        let remainingFont = Fonts.system(18, weight: .semibold)
        let labelWidth = window.label.isEmpty ? 0
            : Int(TextMetrics.width(of: window.label, font: TypeScale.captionStrong)) + 8
        let remainingWidth = Int(
            TextMetrics.width(of: remainingText, font: remainingFont).rounded(.up))

        // At a tenth or less the window goes onto a solid red plate, white
        // on red: the one mark on the card that is there whether its edge is
        // green, amber or nothing.
        let critical = level == .critical
        var textX = x
        if critical {
            ctx.setFillColor(Color.red)
            ctx.addPath(CGPath(
                roundedRect: CGRect(
                    x: x, y: y - 3, width: labelWidth + remainingWidth + 20, height: 28),
                cornerWidth: 8, cornerHeight: 8, transform: nil))
            ctx.fillPath()
            textX += 10
        }
        if !window.label.isEmpty {
            Draw.text(ctx, window.label, x: textX, y: y + 2,
                      font: TypeScale.captionStrong,
                      color: critical ? Color.textW : Color.textL)
            textX += labelWidth
        }
        Draw.text(ctx, remainingText, x: textX, y: y,
                  font: remainingFont, color: critical ? Color.textW : level.text)
        let textEnd = textX + remainingWidth + (critical ? 10 : 0)

        if let resets = window.resetsAt {
            let secs = max(0, Int(resets.timeIntervalSince(now)))
            let resetStr: String
            if secs >= 86400 {
                resetStr = AppLocalization.format(
                    .resetDays, language: language, secs / 86400)
            } else if secs >= 3600 {
                resetStr = AppLocalization.format(
                    .resetHours, language: language, secs / 3600)
            } else {
                resetStr = AppLocalization.format(
                    .resetMinutes, language: language, max(secs / 60, 1))
            }
            let resetW = TextMetrics.width(of: resetStr, font: TypeScale.caption)
            if CGFloat(x + w) - resetW >= CGFloat(textEnd + 10) {
                Draw.textRight(ctx, resetStr, right: x + w, y: y + 2,
                               font: TypeScale.caption, color: Color.textL)
            }
        }

        Draw.bar(ctx, x: x, y: floor - 10, w: w, h: 10,
                 percent: remaining, color: level.fill)
    }

    /// Segmented plan-progress bar: completed steps solid, current bright, pending dim.
    func drawStepBar(_ ctx: CGContext, x: Int, y: Int, w: Int,
                     current: Int, total: Int) {
        guard total > 0 else { return }
        let gap = 4
        let segW = (w - gap * (total - 1)) / total
        guard segW > 0 else { return }
        for i in 0..<total {
            let sx = x + i * (segW + gap)
            let color: CGColor
            if i < current - 1 {          // completed
                color = Color.accent.copy(alpha: 0.5) ?? Color.accent
            } else if i == current - 1 {  // current
                color = Color.accent
            } else {                      // pending
                color = Color.barBG
            }
            let rect = CGRect(x: CGFloat(sx), y: CGFloat(y), width: CGFloat(segW), height: 7)
            ctx.setFillColor(color)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()
        }
    }

    /// Locale-aware compact token quantities. Chinese uses 万/亿 while English
    /// uses K/M/B, keeping the large total readable in the same fixed-width area.
    func formatTokens(_ n: UInt64, language: AppLanguage) -> String {
        // Three significant figures below a hundred of the unit, whole
        // numbers above: "1.32万", "57.3万", "174万", "5851万". It was two
        // decimals below a hundred and one below a thousand, so a column of
        // them — "55.58万" over "173.9万" over "5691万" — never lined up and
        // carried digits no one reads off a panel.
        func compact(_ value: Double, _ unit: String) -> String {
            String(format: value < 10 ? "%.2f%@" : (value < 100 ? "%.1f%@" : "%.0f%@"),
                   value, unit)
        }
        let v = Double(n)
        if language == .english {
            if v >= 1e9 { return compact(v / 1e9, "B") }
            if v >= 1e6 { return compact(v / 1e6, "M") }
            if v >= 1e3 { return compact(v / 1e3, "K") }
            return "\(n)"
        }
        if v >= 1e8 { return compact(v / 1e8, "亿") }
        if v >= 1e4 { return compact(v / 1e4, "万") }
        return "\(n)"
    }

    // MARK: - Agent message layout (markdown-aware)

    /// One paragraph-level piece of an agent message.
    enum MessageBlock: Equatable {
        /// A paragraph or list item, markdown already stripped.
        case prose(String, bullet: Bool)
        /// A run of markdown table rows, parsed into cells.
        case table([[String]])
    }

    /// The room a block asks for: what it gets before anything else may grow,
    /// and the height at which all of it is visible.
    struct MessageExtent: Equatable {
        let minimum: Int
        let natural: Int
    }

    /// The message is set in 20 pt on a 28 pt line — 2.4 mm characters. It
    /// was 17 on 24, which fitted a third more text that could only be read
    /// by leaning in.
    static let messageFontSize = 20.0
    static let messageLineHeight = 28
    static let messageTableRowHeight = 28
    /// Air between paragraphs. Without it a three-paragraph reply read as one
    /// six-line slab with ellipses in odd places.
    static let messageBlockGap = 7
    static let messageBulletIndent = 18
    /// Lines every paragraph is given before any may take more.
    static let messageMinimumLines = 2

    /// Split a message into paragraphs, list items and tables.
    func messageBlocks(_ text: String) -> [MessageBlock] {
        var blocks: [MessageBlock] = []
        var tableRun: [String] = []
        func flushTable() {
            guard !tableRun.isEmpty else { return }
            let rows = tableCells(tableRun)
            if !rows.isEmpty { blocks.append(.table(rows)) }
            tableRun = []
        }
        for rawLine in text.components(separatedBy: "\n") {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flushTable(); continue }
            if isTableLine(line) { tableRun.append(line); continue }
            flushTable()

            var bullet = false
            for marker in ["- ", "* ", "• ", "+ "] where line.hasPrefix(marker) {
                line.removeFirst(marker.count)
                bullet = true
                break
            }
            if !bullet, line.hasPrefix("#") {
                // A heading's hashes mean nothing once the line is plain text.
                line = String(line.drop { $0 == "#" })
            }
            let prose = stripMarkdown(line).trimmingCharacters(in: .whitespaces)
            if !prose.isEmpty { blocks.append(.prose(prose, bullet: bullet)) }
        }
        flushTable()
        return blocks
    }

    /// The opening sentence of a message, when it opens with one, and the
    /// message without it.
    ///
    /// Only a paragraph can open with a headline — not a list item or a
    /// table — and only up to a mark that ends a sentence: "。", "！", "？",
    /// their Latin counterparts, or a full stop followed by a space, so that
    /// "v1.4.7" and "3.5 s" are not cut in two. A paragraph with no such mark
    /// is a headline whole. Whether it is short enough to be set as one is
    /// the caller's to decide; it has the font.
    static func splitHeadline(
        _ blocks: [MessageBlock]
    ) -> (headline: String, rest: [MessageBlock])? {
        guard case .prose(let text, bullet: false)? = blocks.first else { return nil }
        let characters = Array(text)
        var end = characters.count
        for (index, character) in characters.enumerated() {
            if "。！？!?".contains(character) {
                end = index + 1
                break
            }
            if character == ".", index + 1 < characters.count,
               characters[index + 1] == " "
            {
                end = index + 1
                break
            }
        }
        // Whatever closes a quotation or a bracket belongs to the sentence.
        while end < characters.count, "”’」』）)】》\"".contains(characters[end]) {
            end += 1
        }
        var headline = String(characters[..<end])
        // A headline does not end in a full stop.
        while let last = headline.last, "。.".contains(last) { headline.removeLast() }
        headline = headline.trimmingCharacters(in: .whitespaces)
        guard !headline.isEmpty else { return nil }

        var rest = Array(blocks.dropFirst())
        let remainder = String(characters[end...]).trimmingCharacters(in: .whitespaces)
        if !remainder.isEmpty { rest.insert(.prose(remainder, bullet: false), at: 0) }
        return (headline, rest)
    }

    /// A message as one run of text, for where there is room for a few
    /// lines and none for structure: its paragraphs and list items end to
    /// end, its tables left out.
    static func plainSummary(_ blocks: [MessageBlock]) -> String {
        blocks.compactMap { block -> String? in
            guard case .prose(let text, let bullet) = block else { return nil }
            return bullet ? "• " + text : text
        }.joined(separator: " ")
    }

    /// Share `available` points of height among the blocks, top first.
    ///
    /// Each prose block used to be capped at two lines no matter what: a reply
    /// of three long paragraphs filled six lines, cut each off with an
    /// ellipsis, and left the rest of the column blank. Every block still gets
    /// its minimum first, so a table below a long paragraph is not pushed off;
    /// whatever is left over then goes back to the paragraphs that were cut.
    static func allotMessageHeights(
        _ extents: [MessageExtent], available: Int,
        lineHeight: Int = messageLineHeight, gap: Int = messageBlockGap
    ) -> [Int] {
        var heights = [Int](repeating: 0, count: extents.count)
        var used = 0
        for (index, extent) in extents.enumerated() {
            let lead = index == 0 ? 0 : gap
            let room = available - used - lead
            guard room >= lineHeight else { break }
            // The last block that fits may be cut short — to whole lines.
            let height = extent.minimum <= room
                ? extent.minimum : room / lineHeight * lineHeight
            heights[index] = height
            used += lead + height
            if height < extent.minimum { break }
        }
        var spare = available - used
        for (index, extent) in extents.enumerated() where heights[index] > 0 {
            let extra = min(
                extent.natural - heights[index], spare / lineHeight * lineHeight)
            guard extra > 0 else { continue }
            heights[index] += extra
            spare -= extra
        }
        return heights
    }

    /// Render an agent message top-down within [y, bottom): markdown tables become
    /// aligned grids, `- ` bullets and prose wrap. Stops when vertical space runs out.
    func renderMessage(_ ctx: CGContext, text: String, x: Int, y: Int, w: Int,
                               bottom: Int, color: CGColor = Color.textS,
                               headerColor: CGColor = Color.textW) {
        renderBlocks(ctx, blocks: messageBlocks(text), x: x, y: y, w: w,
                     bottom: bottom, color: color, headerColor: headerColor)
    }

    /// `renderMessage` for a message already split into blocks.
    func renderBlocks(_ ctx: CGContext, blocks: [MessageBlock], x: Int, y: Int, w: Int,
                      bottom: Int, color: CGColor = Color.textS,
                      headerColor: CGColor = Color.textW) {
        let proseFont = Fonts.system(Self.messageFontSize)
        let lineH = Self.messageLineHeight
        let available = bottom - y
        guard available >= lineH else { return }
        let maxLines = available / lineH

        // Wrap every paragraph once, in full, to learn how tall it wants to be.
        var wrapped: [[String]] = []
        var extents: [MessageExtent] = []
        for block in blocks {
            switch block {
            case .prose(let prose, let bullet):
                let indent = bullet ? Self.messageBulletIndent : 0
                let lines = wrap(prose, font: proseFont,
                                 maxW: CGFloat(w - indent), maxLines: maxLines)
                wrapped.append(lines)
                extents.append(MessageExtent(
                    minimum: min(lines.count, Self.messageMinimumLines) * lineH,
                    natural: lines.count * lineH))
            case .table(let rows):
                wrapped.append([])
                let height = rows.count * Self.messageTableRowHeight + 6
                extents.append(MessageExtent(minimum: height, natural: height))
            }
        }

        let heights = Self.allotMessageHeights(extents, available: available)
        var cy = y
        for (index, block) in blocks.enumerated() where heights[index] > 0 {
            if cy > y { cy += Self.messageBlockGap }
            switch block {
            case .prose(_, let bullet):
                let indent = bullet ? Self.messageBulletIndent : 0
                var lines = wrapped[index]
                let allowed = heights[index] / lineH
                if lines.count > allowed {
                    // The wrapped lines concatenate back to the paragraph, so
                    // the cut-off line is the rest of it, shortened to fit.
                    let rest = lines[(allowed - 1)...].joined()
                    lines = Array(lines[..<(allowed - 1)])
                        + [truncate(rest, font: proseFont, maxW: CGFloat(w - indent))]
                }
                if bullet {
                    Draw.text(ctx, "•", x: x + 2, y: cy, font: proseFont, color: Color.textL)
                }
                for line in lines {
                    Draw.text(ctx, line, x: x + indent, y: cy,
                              font: proseFont, color: color)
                    cy += lineH
                }
            case .table(let rows):
                renderTable(ctx, rows: rows, x: x, y: cy, w: w,
                            bottom: cy + heights[index],
                            color: color, headerColor: headerColor)
                cy += heights[index]
            }
        }
    }

    func isTableLine(_ s: String) -> Bool {
        s.hasPrefix("|") && s.filter { $0 == "|" }.count >= 2
    }

    /// A markdown separator cell like `---`, `:--`, `--:`, `:-:`.
    func isSeparatorCell(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0 == "-" || $0 == ":" } && s.contains("-")
    }

    func stripMarkdown(_ s: String) -> String {
        // `[label](target)` → `label`. The target is a URL or a file path —
        // forty characters nobody can click on an LCD, pushing the sentence
        // it interrupts off the end of the line. Also matches a link the
        // collector's length limit cut off before its closing parenthesis.
        s.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]*(\)|$)"#, with: "$1",
            options: .regularExpression)
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "**", with: "")
    }

    /// Parse markdown table rows into cells, dropping the separator row and
    /// the empty cells outside the leading and trailing pipes.
    func tableCells(_ rawRows: [String]) -> [[String]] {
        var rows: [[String]] = []
        for line in rawRows {
            var cells = line.components(separatedBy: "|").map {
                stripMarkdown($0.trimmingCharacters(in: .whitespaces))
            }
            if cells.first == "" { cells.removeFirst() }
            if cells.last == "" { cells.removeLast() }
            if cells.allSatisfy({ isSeparatorCell($0) }) { continue }
            if !cells.isEmpty { rows.append(cells) }
        }
        return rows
    }

    /// Render parsed table rows as an aligned grid, stopping at `bottom`.
    func renderTable(_ ctx: CGContext, rows: [[String]], x: Int, y: Int,
                             w: Int, bottom: Int, color: CGColor = Color.textS,
                             headerColor: CGColor = Color.textW) {
        guard !rows.isEmpty else { return }

        let cols = rows.map(\.count).max() ?? 1
        let rowH = Self.messageTableRowHeight
        let colGap = 10
        let colW = (w - colGap * (cols - 1)) / max(cols, 1)
        guard colW > 20 else { return }
        let cellFont = Fonts.system(18)
        let headFont = Fonts.system(18, weight: .semibold)

        var cy = y + 2
        for (ri, row) in rows.enumerated() {
            if cy + rowH > bottom { break }
            for ci in 0..<cols {
                let cell = ci < row.count ? row[ci] : ""
                if cell.isEmpty { continue }
                let cx = x + ci * (colW + colGap)
                let font = ri == 0 ? headFont : cellFont
                Draw.text(ctx, truncate(cell, font: font, maxW: CGFloat(colW)),
                          x: cx, y: cy, font: font,
                          color: ri == 0 ? headerColor : color)
            }
            cy += rowH
            if ri == 0 {  // underline under the header row
                Draw.line(ctx, from: CGPoint(x: x, y: cy - 4),
                          to: CGPoint(x: x + w, y: cy - 4), color: Color.border)
            }
        }
    }

    /// Truncate a single line with "…" to fit maxW.
    func truncate(_ s: String, font: NSFont, maxW: CGFloat) -> String {
        if TextMetrics.width(of: s, font: font) <= maxW { return s }
        var t = s
        while !t.isEmpty {
            t.removeLast()
            if TextMetrics.width(of: t + "…", font: font) <= maxW {
                return t + "…"
            }
        }
        return "…"
    }

    /// Greedy wrap for text that mixes CJK and Latin.
    ///
    /// CJK has no word boundaries, so it breaks between any two characters —
    /// and that rule used to be applied to everything, which split "Markdown"
    /// into "Ma" and "rkdown" across a line end. A run of Latin letters,
    /// digits and the marks that join them ("14:26:50", "v1.4.7",
    /// "web-client") now stays whole unless it is wider than a line by
    /// itself. A closing mark that would start a line hangs at the end of the
    /// previous one instead.
    ///
    /// The lines always concatenate back to `s`, except that the last one is
    /// cut with "…" when `maxLines` runs out first.
    func wrap(_ s: String, font: NSFont, maxW: CGFloat, maxLines: Int) -> [String] {
        guard maxLines >= 1 else { return [] }
        func width(_ text: String) -> CGFloat {
            TextMetrics.width(of: text, font: font)
        }

        var units: [String] = []
        var word = ""
        for character in s {
            if Self.isWordCharacter(character) {
                word.append(character)
            } else {
                if !word.isEmpty { units.append(word); word = "" }
                units.append(String(character))
            }
        }
        if !word.isEmpty { units.append(word) }

        var lines: [String] = []
        var index = 0
        while index < units.count {
            if lines.count == maxLines - 1 {
                // The last line allowed takes everything left, cut to fit.
                lines.append(truncate(
                    units[index...].joined(), font: font, maxW: maxW))
                return lines
            }
            var current = ""
            while index < units.count {
                let unit = units[index]
                let fits = width(current + unit) <= maxW
                // A space at a line end is invisible, and one closing mark
                // may overhang the margin rather than open the next line.
                let hangs = unit == " "
                    || (Self.hangingPunctuation.contains(unit)
                        && !current.isEmpty && width(current) <= maxW)
                if fits || hangs {
                    current += unit
                    index += 1
                    continue
                }
                if current.isEmpty {
                    // One unit wider than a whole line: break it by character.
                    var head = ""
                    for character in unit {
                        if !head.isEmpty, width(head + String(character)) > maxW { break }
                        head.append(character)
                    }
                    current = head
                    units[index] = String(unit.dropFirst(head.count))
                    if units[index].isEmpty { index += 1 }
                }
                break
            }
            lines.append(current)
        }
        return lines
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        character.isASCII
            && (character.isLetter || character.isNumber
                || "_-./:'%+@#~".contains(character))
    }

    static let hangingPunctuation: Set<String> = [
        "，", "。", "、", "；", "：", "！", "？", "）", "」", "』", "】", "》",
        ",", ";", "!", "?", ")",
    ]

}
