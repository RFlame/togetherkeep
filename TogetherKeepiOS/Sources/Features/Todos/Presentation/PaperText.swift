import CoreText
import Foundation
import SwiftUI
import UIKit

// 设计稿 v1.6 的文字机制：按 Chromium（Blink）的行盒模型排版和绘制。
// SwiftUI 的 Text 无法复现设计稿的行盒（Text(AttributedString) 忽略 NSParagraphStyle 的最小 / 最大行高，
// lineSpacing 只能加不能减），所以所有渲染文字都走这个 CoreText 组件。
// 本文件不依赖工程里的其他类型，harness 可以单独编译它；颜色由调用点传 Color。

// MARK: - 字重

extension Font.Weight {
    /// 与 SwiftUI 文字按钮相同的系统字重；PingFang SC 只有常规 / 中等 / 半粗三档，超出的一律并档。
    var uiWeight: UIFont.Weight {
        switch self {
        case .medium: return .medium
        case .semibold, .bold, .heavy, .black: return .semibold
        default: return .regular
        }
    }
}

// MARK: - 字体与行盒模型

/// 设计稿 iOS 端的字体栈是 `-apple-system, "PingFang SC", …`，实际渲染出来的拉丁字母、数字和汉字
/// 都是 PingFang SC（实测「在 2026-12-18 创建」「0/6」「今天 08:08」的宽度与 PingFang SC 逐像素一致），
/// 所以所有文字统一用 PingFang SC 的字面，不按「含不含汉字」分流。
/// PingFang SC 只有常规 / 中等 / 半粗三档：设计稿的 400–499 归常规，500–599 归中等，600 以上归半粗。
enum PaperFont {
    static func face(_ weight: Font.Weight) -> String {
        switch weight {
        case .medium: return "PingFangSC-Medium"
        case .semibold, .bold, .heavy, .black: return "PingFangSC-Semibold"
        default: return "PingFangSC-Regular"
        }
    }

    static func uiFont(size: CGFloat, weight: Font.Weight = .regular) -> UIFont {
        UIFont(name: face(weight), size: size) ?? .systemFont(ofSize: size, weight: weight.uiWeight)
    }

    /// 一个空格在指定字号下的宽度。SwiftUI 的 Text 会吞掉行尾空格，分成两段排版时用它补回。
    static func spaceWidth(size: CGFloat, weight: Font.Weight = .regular) -> CGFloat {
        (" " as NSString).size(withAttributes: [.font: uiFont(size: size, weight: weight)]).width
    }

    // MARK: Chromium 行盒模型（规格 1，全部用公式，不查表）

    /// round_half_up：四舍五入，恰好 .5 时进位（= floor(v + 0.5)）。
    static func roundHalfUp(_ value: CGFloat) -> CGFloat { (value + 0.5).rounded(.down) }

    /// Hq：行高量化到 1/64 pt（Blink 的 LayoutUnit）。
    static func lineHeightQ(_ lineHeight: CGFloat) -> CGFloat { roundHalfUp(lineHeight * 64) / 64 }

    /// A：PingFang SC 的 ascent（hhea 1060）取整。
    static func ascent(_ size: CGFloat) -> CGFloat { roundHalfUp(1.06 * size) }

    /// B：descent（hhea −340）取整。
    static func descent(_ size: CGFloat) -> CGFloat { roundHalfUp(0.34 * size) }

    /// 未指定行高时的行高（设计稿根样式 line-height 1.6）。
    static func defaultLineHeight(_ size: CGFloat) -> CGFloat { 1.6 * size }

    /// hl：half-leading = (Hq − A − B) / 2。
    static func halfLeading(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        (lineHeightQ(lineHeight) - ascent(size) - descent(size)) / 2
    }

    /// asc = A + hl：行盒顶到基线的距离。
    static func lineAscent(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        ascent(size) + halfLeading(size: size, lineHeight: lineHeight)
    }

    /// desc = B + hl：基线到行盒底的距离。
    static func lineDescent(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        descent(size) + halfLeading(size: size, lineHeight: lineHeight)
    }

    /// 首行基线 = 行盒顶 + floor(asc)。
    static func firstBaseline(size: CGFloat, lineHeight: CGFloat? = nil) -> CGFloat {
        lineAscent(size: size, lineHeight: lineHeight ?? defaultLineHeight(size)).rounded(.down)
    }

    /// 删除线的上沿 / 下沿（pt，相对基线向上）。下沿 = 上沿 − 粗细。
    /// Blink 的 line-through 上下沿都落在整数 pt 上，粗细与字重、行高、文案无关，只随字号变：
    /// 实测 10…27pt 步长 0.05 的 341 个样本（0 个非整数沿），台阶边界取相邻样本的中点，
    /// 边界不确定度 ±0.025pt。字号 < 20 粗细恒为 1pt，≥ 20 恒为 2pt（切换点在 (19.95, 20.00]）。
    static func strikeEdges(size: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        let top: CGFloat
        switch size {
        case ..<10.825: top = 4
        case ..<13.675: top = 5
        case ..<16.525: top = 6
        case ..<18.375: top = 7
        case ..<21.225: top = 8
        case ..<23.325: top = 9
        case ..<25.925: top = 10
        default: top = 11
        }
        return (top, top - (size < 20 ? 1 : 2))
    }
}

// MARK: - 模型

/// 换行与空白的处理方式（对应 CSS 的 white-space）。
enum PaperNewlines {
    /// normal：换行符和连续空格折叠成单个空格。
    case collapse
    /// pre-wrap：保留换行与空格。
    case preserve
    /// pre-line：保留换行、折叠空格。
    case preserveLines
}

/// 宽度取值方式。
enum PaperTextWidth {
    /// 收缩到内容（放得下就不换行）。
    case fit
    /// 块级铺满。
    case fill
}

/// 一段同样式文字。
struct PaperRun: Equatable {
    var text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var color: Color
    var lineHeight: CGFloat? = nil      // nil → 1.6·size
    var tracking: CGFloat = 0           // letter-spacing，pt（调用点把 em 换算成 pt）
    var strikethrough: Bool = false

    var resolvedLineHeight: CGFloat { lineHeight ?? PaperFont.defaultLineHeight(size) }
}

/// 无障碍处理。
enum PaperTextAccessibility: Equatable {
    /// 静态文本（label = 全文）。
    case text
    /// 不进无障碍树。
    case hidden
    /// 自定义 label / identifier 的静态文本。
    case custom(label: String, identifier: String?)

    /// 规格里的 `.text(label:identifier:)` 写法（Swift 的枚举 case 不能重载名字，用静态方法补）。
    static func text(label: String, identifier: String? = nil) -> PaperTextAccessibility {
        .custom(label: label, identifier: identifier)
    }
}

/// PaperText 的全部参数（排版、绘制、无障碍）。
struct PaperTextContent: Equatable {
    var runs: [PaperRun]
    var alignment: TextAlignment
    var lineLimit: Int?
    var wraps: Bool
    var truncates: Bool
    var breakAnywhere: Bool
    var newlines: PaperNewlines
    var width: PaperTextWidth
    var accessibility: PaperTextAccessibility

    var labelText: String { runs.map(\.text).joined() }
}

// MARK: - 排版结果

struct PaperStrikeSegment {
    var x: CGFloat
    var width: CGFloat
    var size: CGFloat
    var color: UIColor
}

struct PaperLine {
    /// 实际绘制的 CoreText 行；空行（空段落 / 空文本）为 nil。
    var ctLine: CTLine?
    /// ctLine 里位置 0 对应的原串下标。
    var indexBase: Int
    /// 这一行在原串里占的范围（含行尾空格）。
    var range: NSRange
    /// 原串里实际画出的范围（截断行只到前缀为止）。
    var visible: NSRange
    /// 行宽：不含行尾空格，含最后一个字符之后的 tracking。
    var width: CGFloat
    /// asc = A + hl（混排行取各 run 的最大值）。
    var asc: CGFloat
    /// desc = B + hl。
    var desc: CGFloat
    var strikes: [PaperStrikeSegment]

    var height: CGFloat { asc + desc }
}

struct PaperTextLayout {
    var lines: [PaperLine]
    /// 不换行布局的最大行宽。
    var idealWidth: CGFloat
    /// 排版所用的可用宽度（nil = 不换行）。
    var availableWidth: CGFloat?

    var height: CGFloat { lines.reduce(0) { $0 + $1.height } }
}

// MARK: - 排版引擎

private func isDocumentSpace(_ c: unichar) -> Bool {
    c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0B || c == 0x0C || c == 0x0D
}

/// 行尾悬挂、不计入行宽的空白。
private func isHangingSpace(_ c: unichar) -> Bool {
    c == 0x20 || c == 0x09 || c == 0x0B || c == 0x0C || c == 0x0D || c == 0x3000
}

private func isSegmentBreak(_ c: unichar) -> Bool {
    c == 0x0A || c == 0x0B || c == 0x0C || c == 0x0D || c == 0x2028 || c == 0x2029
}

private func isCJK(_ c: unichar) -> Bool {
    (0x2E80...0x2FDF).contains(c) || (0x3000...0x303F).contains(c) || (0x3040...0x30FF).contains(c)
        || (0x3400...0x4DBF).contains(c) || (0x4E00...0x9FFF).contains(c) || (0xF900...0xFAFF).contains(c)
        || (0xAC00...0xD7AF).contains(c) || (0xFF00...0xFFEF).contains(c)
}

private func isHyphenLike(_ c: unichar) -> Bool {
    c == 0x2D || c == 0x2010 || c == 0x2013 || c == 0x2014 || c == 0x5C
}

/// 前面不能断行的闭合标点（CSS / ICU 的「行首禁则」）。
private let paperNoBreakBefore: Set<unichar> = Set("。，、；：！？）」』】》〉”’%…·ー々ゝゞヽヾ".utf16.map { $0 })

private struct PreparedText {
    var units: [unichar]
    var string: NSString
    var segments: [(range: NSRange, run: Int)]
}

/// 按 newlines 处理空白与换行，返回 UTF-16 单元串和每个单元所属的 run。
private func prepareText(runs: [PaperRun], newlines: PaperNewlines) -> PreparedText {
    var units: [unichar] = []
    var owners: [Int] = []
    var pendingSpace: Int?          // 折叠中的空格属于哪个 run
    var atLineStart = true          // 块首 / 强制换行之后

    func flushSpace() {
        if let owner = pendingSpace {
            units.append(0x20)
            owners.append(owner)
            pendingSpace = nil
        }
    }

    for (runIndex, run) in runs.enumerated() {
        let ns = run.text as NSString
        var i = 0
        while i < ns.length {
            let c = ns.character(at: i)
            // 代理对必须成对追加
            if c >= 0xD800, c <= 0xDBFF, i + 1 < ns.length {
                let next = ns.character(at: i + 1)
                if next >= 0xDC00, next <= 0xDFFF {
                    flushSpace()
                    atLineStart = false
                    units.append(c)
                    units.append(next)
                    owners.append(runIndex)
                    owners.append(runIndex)
                    i += 2
                    continue
                }
            }
            // CRLF 当成一个换行
            if c == 0x0D, i + 1 < ns.length, ns.character(at: i + 1) == 0x0A {
                i += 1
                continue
            }
            let isBreak = isSegmentBreak(c)
            switch newlines {
            case .collapse:
                if isBreak || isDocumentSpace(c) {
                    if pendingSpace == nil { pendingSpace = runIndex }
                } else {
                    flushSpace()
                    atLineStart = false
                    units.append(c)
                    owners.append(runIndex)
                }
            case .preserveLines:
                if isBreak {
                    pendingSpace = nil          // 行尾空格折叠掉
                    units.append(0x0A)
                    owners.append(runIndex)
                    atLineStart = true
                } else if isDocumentSpace(c) {
                    if !atLineStart, pendingSpace == nil { pendingSpace = runIndex }
                } else {
                    flushSpace()
                    atLineStart = false
                    units.append(c)
                    owners.append(runIndex)
                }
            case .preserve:
                if isBreak {
                    units.append(0x0A)
                    owners.append(runIndex)
                } else {
                    units.append(c)
                    owners.append(runIndex)
                }
            }
            i += 1
        }
    }

    var segments: [(range: NSRange, run: Int)] = []
    var index = 0
    while index < owners.count {
        var end = index + 1
        while end < owners.count, owners[end] == owners[index] { end += 1 }
        segments.append((NSRange(location: index, length: end - index), owners[index]))
        index = end
    }
    let string = NSString(characters: units, length: units.count)
    return PreparedText(units: units, string: string, segments: segments)
}

private struct PaperLayoutEngine {
    let units: [unichar]
    let segments: [(range: NSRange, run: Int)]
    let runs: [PaperRun]
    let attr: NSAttributedString
    let typesetter: CTTypesetter
    let colors: [UIColor]

    // MARK: 度量

    func trimmedLength(of range: NSRange) -> Int {
        var end = range.location + range.length
        while end > range.location, isHangingSpace(units[end - 1]) { end -= 1 }
        return end - range.location
    }

    /// 一段文字的排版宽度（CoreText 的行宽已经含最后一个字符之后的 kern）。
    func measuredWidth(of range: NSRange) -> CGFloat {
        guard range.length > 0 else { return 0 }
        let line = CTLineCreateWithAttributedString(attr.attributedSubstring(from: range))
        var asc: CGFloat = 0
        var desc: CGFloat = 0
        var lead: CGFloat = 0
        return CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, &lead))
    }

    func metrics(for range: NSRange) -> (asc: CGFloat, desc: CGFloat) {
        var asc: CGFloat = 0
        var desc: CGFloat = 0
        var found = false
        let end = range.location + range.length
        for segment in segments
        where segment.range.location < end && range.location < segment.range.location + segment.range.length {
            let run = runs[segment.run]
            asc = max(asc, PaperFont.lineAscent(size: run.size, lineHeight: run.resolvedLineHeight))
            desc = max(desc, PaperFont.lineDescent(size: run.size, lineHeight: run.resolvedLineHeight))
            found = true
        }
        if !found, let first = runs.first {
            asc = PaperFont.lineAscent(size: first.size, lineHeight: first.resolvedLineHeight)
            desc = PaperFont.lineDescent(size: first.size, lineHeight: first.resolvedLineHeight)
        }
        return (asc, desc)
    }

    func strikes(in visible: NSRange, ctLine: CTLine, indexBase: Int) -> [PaperStrikeSegment] {
        var result: [PaperStrikeSegment] = []
        let end = visible.location + visible.length
        for segment in segments where runs[segment.run].strikethrough {
            let start = max(segment.range.location, visible.location)
            let stop = min(segment.range.location + segment.range.length, end)
            guard stop > start else { continue }
            let x0 = CTLineGetOffsetForStringIndex(ctLine, start - indexBase, nil)
            let x1 = CTLineGetOffsetForStringIndex(ctLine, stop - indexBase, nil)
            guard x1 > x0 else { continue }
            result.append(PaperStrikeSegment(x: x0, width: x1 - x0, size: runs[segment.run].size,
                                             color: colors[segment.run]))
        }
        return result
    }

    /// range 内每个字素（组合字符序列）的结束下标。
    func graphemeBoundaries(in range: NSRange) -> [Int] {
        var result: [Int] = []
        (attr.string as NSString).enumerateSubstrings(in: range, options: [.byComposedCharacterSequences]) { _, subRange, _, _ in
            result.append(subRange.location + subRange.length)
        }
        return result
    }

    // MARK: 造行

    func makeLine(range: NSRange) -> PaperLine {
        let ctLine = CTTypesetterCreateLine(typesetter, CFRange(location: range.location, length: range.length))
        let trimmed = NSRange(location: range.location, length: trimmedLength(of: range))
        let value = metrics(for: range)
        return PaperLine(ctLine: ctLine,
                         indexBase: range.location,
                         range: range,
                         visible: range,
                         width: measuredWidth(of: trimmed),
                         asc: value.asc,
                         desc: value.desc,
                         strikes: strikes(in: range, ctLine: ctLine, indexBase: range.location))
    }

    func emptyLine(at location: Int) -> PaperLine {
        let range = NSRange(location: location, length: 0)
        let value = metrics(for: range)
        return PaperLine(ctLine: nil, indexBase: location, range: range, visible: range,
                         width: 0, asc: value.asc, desc: value.desc, strikes: [])
    }

    /// 在 limit 处截断并加「…」。
    func truncatedLine(range: NSRange, width limit: CGFloat) -> PaperLine {
        let boundaries = graphemeBoundaries(in: range)
        var low = 0
        var high = boundaries.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            let length = boundaries[mid] - range.location
            if fitsWithEllipsis(range: range, length: length, limit: limit) {
                best = length
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        var prefixLength = best
        while prefixLength > 0, isHangingSpace(units[range.location + prefixLength - 1]) { prefixLength -= 1 }
        let prefix = NSRange(location: range.location, length: prefixLength)
        let combined = NSMutableAttributedString(attributedString: attr.attributedSubstring(from: prefix))
        combined.append(NSAttributedString(string: "…", attributes: ellipsisAttributes(range: range, prefixLength: prefixLength)))
        let ctLine = CTLineCreateWithAttributedString(combined)
        var asc: CGFloat = 0
        var desc: CGFloat = 0
        var lead: CGFloat = 0
        let value = CGFloat(CTLineGetTypographicBounds(ctLine, &asc, &desc, &lead))
        let metrics = metrics(for: prefixLength > 0 ? prefix : range)
        return PaperLine(ctLine: ctLine,
                         indexBase: range.location,
                         range: range,
                         visible: prefix,
                         width: value,
                         asc: metrics.asc,
                         desc: metrics.desc,
                         strikes: strikes(in: prefix, ctLine: ctLine, indexBase: range.location))
    }

    private func ellipsisAttributes(range: NSRange, prefixLength: Int) -> [NSAttributedString.Key: Any] {
        if prefixLength > 0 {
            return attr.attributes(at: range.location + prefixLength - 1, effectiveRange: nil)
        }
        return attr.attributes(at: min(range.location, max(0, attr.length - 1)), effectiveRange: nil)
    }

    private func fitsWithEllipsis(range: NSRange, length: Int, limit: CGFloat) -> Bool {
        var trimmed = length
        while trimmed > 0, isHangingSpace(units[range.location + trimmed - 1]) { trimmed -= 1 }
        let prefix = NSRange(location: range.location, length: trimmed)
        let combined = NSMutableAttributedString(attributedString: attr.attributedSubstring(from: prefix))
        combined.append(NSAttributedString(string: "…", attributes: ellipsisAttributes(range: range, prefixLength: trimmed)))
        let line = CTLineCreateWithAttributedString(combined)
        var asc: CGFloat = 0
        var desc: CGFloat = 0
        var lead: CGFloat = 0
        return CGFloat(CTLineGetTypographicBounds(line, &asc, &desc, &lead)) <= limit + 0.01
    }

    // MARK: 断行修正

    /// overflow-wrap: anywhere —— 把超宽的不可断词按字素边界贪心拆开，返回本行长度。
    func greedySplit(from start: Int, end: Int, width limit: CGFloat) -> Int {
        let boundaries = graphemeBoundaries(in: NSRange(location: start, length: end - start))
        guard let first = boundaries.first else { return max(1, end - start) }
        var low = 0
        var high = boundaries.count - 1
        var best = 0
        while low <= high {
            let mid = (low + high) / 2
            let length = boundaries[mid] - start
            let trimmed = NSRange(location: start, length: trimmedLength(of: NSRange(location: start, length: length)))
            if measuredWidth(of: trimmed) <= limit + 0.01 {
                best = length
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return max(best, first - start)
    }

    /// overflow-wrap: normal —— CoreText 会把超宽的不可断词按字符拆开，CSS 会让整个词溢出。
    /// 把本行延长到这个词的结尾（下一个可断位置）。
    func extendToWordEnd(from start: Int, lineEnd: Int, end: Int) -> Int {
        var position = lineEnd
        while position < end, !canBreakBetween(position - 1, position) { position += 1 }
        return max(1, position - start)
    }

    private func canBreakBetween(_ before: Int, _ after: Int) -> Bool {
        guard before >= 0, after < units.count else { return true }
        let a = units[before]
        let b = units[after]
        if isHangingSpace(a) || isDocumentSpace(b) { return true }
        if isCJK(a) || isCJK(b) { return !paperNoBreakBefore.contains(b) }
        return isHyphenLike(a)
    }

    func paragraphEnd(from location: Int) -> Int {
        var index = location
        while index < units.count, units[index] != 0x0A { index += 1 }
        return index
    }

    func paragraphs() -> [NSRange] {
        var result: [NSRange] = []
        var start = 0
        for (index, unit) in units.enumerated() where unit == 0x0A {
            result.append(NSRange(location: start, length: index - start))
            start = index + 1
        }
        result.append(NSRange(location: start, length: units.count - start))
        return result
    }

    // MARK: 段落排版

    func layoutParagraph(_ paragraph: NSRange, content: PaperTextContent, width: CGFloat?) -> [PaperLine] {
        if paragraph.length == 0 { return [emptyLine(at: paragraph.location)] }
        if width == nil || !content.wraps {
            let line = makeLine(range: paragraph)
            if content.truncates, let limit = width, line.width > limit + 0.01 {
                return [truncatedLine(range: paragraph, width: limit)]
            }
            return [line]
        }
        let limit = width!
        var lines: [PaperLine] = []
        var start = paragraph.location
        let end = paragraph.location + paragraph.length
        while start < end {
            var count = CTTypesetterSuggestLineBreak(typesetter, start, Double(limit))
            count = max(1, min(count, end - start))
            var range = NSRange(location: start, length: count)
            var line = makeLine(range: range)
            if line.width > limit + 0.01 {
                let length = content.breakAnywhere
                    ? greedySplit(from: start, end: end, width: limit)
                    : extendToWordEnd(from: start, lineEnd: start + count, end: end)
                range = NSRange(location: start, length: min(length, end - start))
                line = makeLine(range: range)
            }
            lines.append(line)
            start += range.length
        }
        return lines
    }

    func layout(content: PaperTextContent, width: CGFloat?) -> PaperTextLayout {
        let paragraphRanges = paragraphs()
        var ideal: CGFloat = 0
        for paragraph in paragraphRanges {
            let trimmed = NSRange(location: paragraph.location, length: trimmedLength(of: paragraph))
            ideal = max(ideal, measuredWidth(of: trimmed))
        }
        var lines: [PaperLine] = []
        for paragraph in paragraphRanges {
            lines.append(contentsOf: layoutParagraph(paragraph, content: content, width: width))
        }
        if let limit = content.lineLimit, limit > 0, lines.count > limit {
            let head = Array(lines.prefix(limit - 1))
            let last = lines[limit - 1]
            let end = paragraphEnd(from: last.range.location)
            let rest = NSRange(location: last.range.location, length: max(0, end - last.range.location))
            let clamped: PaperLine
            if let limit = width, rest.length > 0 {
                clamped = truncatedLine(range: rest, width: limit)
            } else {
                clamped = makeLine(range: rest)
            }
            lines = head + [clamped]
        }
        return PaperTextLayout(lines: lines, idealWidth: ideal, availableWidth: width)
    }
}

// MARK: - 排版缓存

final class PaperTextLayoutCache {
    static let shared = PaperTextLayoutCache()

    /// 面板上「不同文字 × 不同宽度」的组合很容易过百（卡片瀑布流每张卡片宽度都不同）：
    /// 容量取 512，按插入顺序淘汰最旧的一条，不整体清空（整体清空会把刚排好的版也丢掉，下一帧又要重建 CTTypesetter）。
    private static let capacity = 512

    private let lock = NSLock()
    private var storage: [Key: PaperTextLayout] = [:]
    /// 插入顺序，键与 `storage` 一一对应。
    private var order: [Key] = []
    private var generation = 0

    private struct Key: Hashable {
        var signature: Int
        var width: CGFloat
        var wraps: Bool
        var truncates: Bool
        var breakAnywhere: Bool
        var lineLimit: Int
        var style: Int
        var contrast: Int
        var generation: Int
    }

    static func signature(_ content: PaperTextContent) -> Int {
        var hasher = Hasher()
        for run in content.runs {
            hasher.combine(run.text)
            hasher.combine(run.size)
            hasher.combine(run.weight)
            hasher.combine(run.color)
            hasher.combine(run.lineHeight)
            hasher.combine(run.tracking)
            hasher.combine(run.strikethrough)
        }
        hasher.combine(content.newlines)
        return hasher.finalize()
    }

    func layout(for content: PaperTextContent, width: CGFloat?, traits: UITraitCollection) -> PaperTextLayout {
        let key = Key(signature: PaperTextLayoutCache.signature(content),
                      width: width ?? -1,
                      wraps: content.wraps,
                      truncates: content.truncates,
                      breakAnywhere: content.breakAnywhere,
                      lineLimit: content.lineLimit ?? 0,
                      style: traits.userInterfaceStyle.rawValue,
                      contrast: traits.accessibilityContrast.rawValue,
                      generation: currentGeneration())
        lock.lock()
        if let cached = storage[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let prepared = prepareText(runs: content.runs, newlines: content.newlines)
        let colors = content.runs.map { UIColor($0.color).resolvedColor(with: traits) }
        let attr = NSMutableAttributedString(string: prepared.string as String)
        for segment in prepared.segments {
            let run = content.runs[segment.run]
            var attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): PaperFont.uiFont(size: run.size, weight: run.weight),
                .foregroundColor: colors[segment.run]
            ]
            if run.tracking != 0 {
                attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = run.tracking
            }
            attr.addAttributes(attributes, range: segment.range)
        }
        let engine = PaperLayoutEngine(units: prepared.units,
                                       segments: prepared.segments,
                                       runs: content.runs,
                                       attr: attr,
                                       typesetter: CTTypesetterCreateWithAttributedString(attr),
                                       colors: colors)
        let result = engine.layout(content: content, width: width)

        lock.lock()
        if storage[key] == nil {
            if storage.count >= Self.capacity, let oldest = order.first {
                order.removeFirst()
                storage.removeValue(forKey: oldest)
            }
            order.append(key)
        }
        storage[key] = result
        lock.unlock()
        return result
    }

    /// 外观（深浅色 / 对比度）变化后让旧排版失效：颜色已经解析进属性串了。
    /// 旧 generation 的条目已经取不到，顺手清掉，免得它们占着容量。
    func bumpAppearance() {
        lock.lock()
        generation &+= 1
        let current = generation
        storage = storage.filter { $0.key.generation == current }
        order.removeAll { $0.generation != current }
        lock.unlock()
    }

    private func currentGeneration() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }
}

// MARK: - 绘制

final class PaperTextCanvas: UIView {
    private var content: PaperTextContent?
    private var layout: PaperTextLayout?
    private var layoutWidth: CGFloat?
    /// `sizeThatFits` 里用来排版的宽度。SwiftUI 会把视图尺寸吸附到设备像素，bounds 可能比它差不到 1px。
    private var intendedWidth: CGFloat?
    private var drawnGeometry: [CGFloat] = []
    private var observations: [NSKeyValueObservation] = []
    /// 选中叠层（只在 selectable 时创建）。
    private var selectionOverlay: PaperSelectionOverlay?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (self: PaperTextCanvas, _: UITraitCollection) in
            self.appearanceDidChange()
        }
    }

    required init?(coder: NSCoder) { nil }

    func configure(content: PaperTextContent) {
        let changed = self.content != content
        self.content = content
        applyAccessibility(content.accessibility, text: content.labelText)
        if changed {
            // 新内容要等下一次 sizeThatFits 给出排版宽度；在此之前按视图实际宽度排。
            intendedWidth = nil
            refreshLayout()
            setNeedsDisplay()
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, content: PaperTextContent) -> CGSize {
        let available = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let cache = PaperTextLayoutCache.shared
        let ideal = cache.layout(for: content, width: nil, traits: traitCollection).idealWidth
        var target: CGFloat
        var reported: CGFloat
        switch content.width {
        case .fit:
            if let available {
                target = min(ideal, available)
            } else {
                target = ideal
            }
            // 不换行又不截断：按内容取宽，文字允许溢出（与 SwiftUI Text 一致）
            if !content.wraps, !content.truncates { target = ideal }
            reported = target
        case .fill:
            if let available {
                target = available
                reported = available
            } else {
                target = ideal
                reported = ideal
            }
        }
        let result = cache.layout(for: content, width: target, traits: traitCollection)
        intendedWidth = target
        return CGSize(width: reported, height: result.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard content != nil else { return }
        let width = resolvedLayoutWidth(bounds.width)
        if layout == nil || layoutWidth != width {
            refreshLayout(width: width)
            setNeedsDisplay()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        installObservers()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let content, let layout, let context = UIGraphicsGetCurrentContext() else { return }
        let origin = window == nil ? .zero : convert(CGPoint.zero, to: nil)
        var top: CGFloat = 0
        var geometry: [CGFloat] = []
        geometry.reserveCapacity(layout.lines.count * 2)
        // UIView 的 draw(_:) 上下文在用户空间里 y 向下（fill 在 y=0 画在视图顶部），
        // 而 CTLineDraw 默认按 y 向上摆字形：直接写 textPosition 会得到上下颠倒、
        // 顶边贴在基线位置上的字。把文字矩阵竖直翻转一次，字才正立，基线才落在 textPosition。
        // 实测依据见 ios-papertext-usage.md「坐标系」一节。
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for line in layout.lines {
            let snappedTop = (origin.y + top).rounded(.toNearestOrAwayFromZero)
            let baseline = snappedTop - origin.y + line.asc.rounded(.down)
            let offsetX = PaperTextCanvas.lineOffsetX(line: line, alignment: content.alignment,
                                                      viewWidth: layoutWidth ?? bounds.width)
            let x = (origin.x + offsetX).rounded(.toNearestOrAwayFromZero) - origin.x
            if let ctLine = line.ctLine {
                context.textPosition = CGPoint(x: x, y: baseline)
                CTLineDraw(ctLine, context)
            }
            for strike in line.strikes {
                let edges = PaperFont.strikeEdges(size: strike.size)
                context.setFillColor(strike.color.cgColor)
                context.fill(CGRect(x: x + strike.x, y: baseline - edges.top,
                                    width: strike.width, height: edges.top - edges.bottom))
            }
            geometry.append(baseline)
            geometry.append(x)
            top += line.height
        }
        context.restoreGState()
        drawnGeometry = geometry
    }

    // MARK: 私有

    private static func lineOffsetX(line: PaperLine, alignment: TextAlignment, viewWidth: CGFloat) -> CGFloat {
        switch alignment {
        case .center: return (viewWidth - line.width) / 2
        case .trailing: return viewWidth - line.width
        default: return 0
        }
    }

    private func geometrySignature(content: PaperTextContent, layout: PaperTextLayout, origin: CGPoint) -> [CGFloat] {
        var top: CGFloat = 0
        var geometry: [CGFloat] = []
        geometry.reserveCapacity(layout.lines.count * 2)
        for line in layout.lines {
            let snappedTop = (origin.y + top).rounded(.toNearestOrAwayFromZero)
            let baseline = snappedTop - origin.y + line.asc.rounded(.down)
            let offsetX = PaperTextCanvas.lineOffsetX(line: line, alignment: content.alignment,
                                                      viewWidth: layoutWidth ?? bounds.width)
            geometry.append(baseline)
            geometry.append((origin.x + offsetX).rounded(.toNearestOrAwayFromZero) - origin.x)
            top += line.height
        }
        return geometry
    }

    private func refreshLayout(width: CGFloat? = nil) {
        guard let content else { return }
        let resolved = width ?? resolvedLayoutWidth(bounds.width)
        layout = PaperTextLayoutCache.shared.layout(for: content, width: resolved, traits: traitCollection)
        layoutWidth = resolved
        updateSelectionOverlay()
    }

    // MARK: 可选中

    /// 等价于 SwiftUI `Text` 的 `.textSelection(.enabled)`：叠一层透明文字的 UITextView，
    /// 行与行高跟画布一致，长按可选中、复制；画布本身仍然只负责画。
    func setSelectable(_ selectable: Bool) {
        if selectable {
            if selectionOverlay == nil {
                let overlay = PaperSelectionOverlay(frame: bounds, textContainer: nil)
                addSubview(overlay)
                selectionOverlay = overlay
            }
            isUserInteractionEnabled = true
            updateSelectionOverlay()
        } else {
            selectionOverlay?.removeFromSuperview()
            selectionOverlay = nil
            isUserInteractionEnabled = false
        }
    }

    private func updateSelectionOverlay() {
        guard let overlay = selectionOverlay, let content, let layout else { return }
        let prepared = prepareText(runs: content.runs, newlines: content.newlines)
        let out = NSMutableAttributedString()
        for (index, line) in layout.lines.enumerated() {
            if index > 0 { out.append(NSAttributedString(string: "\n")) }
            let visible = line.visible
            let end = visible.location + visible.length
            for segment in prepared.segments
            where segment.range.location < end && visible.location < segment.range.location + segment.range.length {
                let start = max(segment.range.location, visible.location)
                let stop = min(segment.range.location + segment.range.length, end)
                guard stop > start else { continue }
                let run = content.runs[segment.run]
                let style = NSMutableParagraphStyle()
                style.minimumLineHeight = run.resolvedLineHeight
                style.maximumLineHeight = run.resolvedLineHeight
                style.lineBreakMode = .byClipping
                out.append(NSAttributedString(
                    string: prepared.string.substring(with: NSRange(location: start, length: stop - start)),
                    attributes: [.font: PaperFont.uiFont(size: run.size, weight: run.weight),
                                 .kern: run.tracking,
                                 .foregroundColor: UIColor.clear,
                                 .paragraphStyle: style]))
            }
        }
        overlay.attributedText = out
    }

    /// 排版宽度：SwiftUI 把视图尺寸吸附到设备像素后，bounds 可能比 `sizeThatFits` 报的宽度小不到 1px。
    /// 这时仍按 `sizeThatFits` 用的宽度排版，否则「刚好放得下」的单行文字会因为少 1/6pt 而折行。
    /// 差得超过 1px 说明视图真的被改过尺寸，按 bounds 排。
    private func resolvedLayoutWidth(_ boundsWidth: CGFloat) -> CGFloat {
        guard let intended = intendedWidth else { return boundsWidth }
        let tolerance = 1 / effectiveScale + 0.01
        return abs(boundsWidth - intended) <= tolerance ? intended : boundsWidth
    }

    private var effectiveScale: CGFloat {
        if let scale = window?.screen.scale, scale > 0 { return scale }
        let scale = traitCollection.displayScale
        return scale > 0 ? scale : UIScreen.main.scale
    }

    private func applyAccessibility(_ mode: PaperTextAccessibility, text: String) {
        switch mode {
        case .text:
            isAccessibilityElement = true
            accessibilityTraits = .staticText
            accessibilityLabel = text
            accessibilityIdentifier = nil
            accessibilityValue = nil
        case .hidden:
            isAccessibilityElement = false
            accessibilityLabel = nil
            accessibilityIdentifier = nil
            accessibilityValue = nil
        case let .custom(label, identifier):
            isAccessibilityElement = true
            accessibilityTraits = .staticText
            accessibilityLabel = label
            accessibilityIdentifier = identifier
            accessibilityValue = nil
        }
    }

    private func appearanceDidChange() {
        PaperTextLayoutCache.shared.bumpAppearance()
        refreshLayout()
        setNeedsDisplay()
    }

    /// 视图在窗口里的位置变化会改变吸附结果，吸附结果变了才重画。
    private func positionDidChange() {
        guard window != nil, let content, let layout else { return }
        let origin = convert(CGPoint.zero, to: nil)
        if geometrySignature(content: content, layout: layout, origin: origin) != drawnGeometry {
            setNeedsDisplay()
        }
    }

    private func installObservers() {
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        guard window != nil else { return }
        observations.append(layer.observe(\.position, options: [.new]) { [weak self] _, _ in
            self?.positionDidChange()
        })
        var view: UIView? = superview
        var depth = 0
        while let current = view, depth < 16 {
            if let scrollView = current as? UIScrollView {
                observations.append(scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                    self?.positionDidChange()
                })
            } else {
                observations.append(current.layer.observe(\.position, options: [.new]) { [weak self] _, _ in
                    self?.positionDidChange()
                })
            }
            view = current.superview
            depth += 1
        }
    }
}

// MARK: - 组件

private final class PaperSelectionOverlay: UITextView {
    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isEditable = false
        isSelectable = true
        isScrollEnabled = false
        backgroundColor = .clear
        textColor = .clear
        textContainerInset = .zero
        if let container = textContainer {
            container.lineFragmentPadding = 0
            container.widthTracksTextView = true
            container.lineBreakMode = .byClipping
        }
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    required init?(coder: NSCoder) { nil }
}

private struct PaperTextRepresentable: UIViewRepresentable {
    let content: PaperTextContent
    var selectable = false

    func makeUIView(context: Context) -> PaperTextCanvas {
        let view = PaperTextCanvas()
        view.configure(content: content)
        view.setSelectable(selectable)
        return view
    }

    func updateUIView(_ uiView: PaperTextCanvas, context: Context) {
        uiView.configure(content: content)
        uiView.setSelectable(selectable)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PaperTextCanvas, context: Context) -> CGSize? {
        uiView.sizeThatFits(proposal: proposal, content: content)
    }
}

/// 按 Chromium 行盒模型排版绘制的文字。
struct PaperText: View {
    var runs: [PaperRun]
    var alignment: TextAlignment
    var lineLimit: Int?
    var wraps: Bool
    var truncates: Bool
    var breakAnywhere: Bool
    var newlines: PaperNewlines
    var width: PaperTextWidth
    var accessibility: PaperTextAccessibility
    /// 长按可选中、复制（对应 SwiftUI `Text` 的 `.textSelection(.enabled)`）。
    var selectable = false

    func selectable(_ on: Bool = true) -> PaperText {
        var copy = self
        copy.selectable = on
        return copy
    }

    init(_ text: String,
         size: CGFloat,
         weight: Font.Weight = .regular,
         color: Color,
         lineHeight: CGFloat? = nil,
         tracking: CGFloat = 0,
         alignment: TextAlignment = .leading,
         lineLimit: Int? = nil,
         wraps: Bool = true,
         truncates: Bool = false,
         breakAnywhere: Bool = false,
         newlines: PaperNewlines = .collapse,
         width: PaperTextWidth = .fit,
         strikethrough: Bool = false,
         accessibility: PaperTextAccessibility = .text) {
        self.runs = [PaperRun(text: text, size: size, weight: weight, color: color,
                              lineHeight: lineHeight, tracking: tracking, strikethrough: strikethrough)]
        self.alignment = alignment
        self.lineLimit = lineLimit
        self.wraps = wraps
        self.truncates = truncates
        self.breakAnywhere = breakAnywhere
        self.newlines = newlines
        self.width = width
        self.accessibility = accessibility
    }

    init(runs: [PaperRun],
         alignment: TextAlignment = .leading,
         lineLimit: Int? = nil,
         wraps: Bool = true,
         truncates: Bool = false,
         breakAnywhere: Bool = false,
         newlines: PaperNewlines = .collapse,
         width: PaperTextWidth = .fit,
         accessibility: PaperTextAccessibility = .text) {
        self.runs = runs
        self.alignment = alignment
        self.lineLimit = lineLimit
        self.wraps = wraps
        self.truncates = truncates
        self.breakAnywhere = breakAnywhere
        self.newlines = newlines
        self.width = width
        self.accessibility = accessibility
    }

    /// 快捷写法：`PaperText("文字", 14, .semibold, color: …)`。
    init(_ text: String,
         _ size: CGFloat,
         _ weight: Font.Weight = .regular,
         color: Color,
         lineHeight: CGFloat? = nil,
         tracking: CGFloat = 0,
         alignment: TextAlignment = .leading,
         lineLimit: Int? = nil,
         wraps: Bool = true,
         truncates: Bool = false,
         breakAnywhere: Bool = false,
         newlines: PaperNewlines = .collapse,
         width: PaperTextWidth = .fit,
         strikethrough: Bool = false,
         accessibility: PaperTextAccessibility = .text) {
        self.init(text, size: size, weight: weight, color: color, lineHeight: lineHeight,
                  tracking: tracking, alignment: alignment, lineLimit: lineLimit, wraps: wraps,
                  truncates: truncates, breakAnywhere: breakAnywhere, newlines: newlines,
                  width: width, strikethrough: strikethrough, accessibility: accessibility)
    }

    var content: PaperTextContent {
        PaperTextContent(runs: runs, alignment: alignment, lineLimit: lineLimit, wraps: wraps,
                         truncates: truncates, breakAnywhere: breakAnywhere, newlines: newlines,
                         width: width, accessibility: accessibility)
    }

    /// 首行基线（混排行取各 run 的最大值）。
    var firstBaseline: CGFloat {
        runs.reduce(CGFloat(0)) { result, run in
            max(result, PaperFont.firstBaseline(size: run.size, lineHeight: run.resolvedLineHeight))
        }
    }

    var body: some View {
        PaperTextRepresentable(content: content, selectable: selectable)
            // 画布关掉了交互（isUserInteractionEnabled = false），SwiftUI 命中测试就落不到文字上：
            // 父级 Button / onTapGesture 只有背景或 contentShape 的部分能点到（登录页「注册」页签就是这样点不动的）。
            // Text 本身可命中，这里补回同样的行为。
            .contentShape(Rectangle())
            // 用「视图顶 + floor(asc)」而不是「视图底 − floor(asc)」：SwiftUI 会把视图高度吸附到设备像素，
            // 视图底不等于块底（差不到 1px），从顶算才精确。
            .alignmentGuide(.paperFirstBaseline) { dimensions in
                dimensions[.top] + firstBaseline
            }
    }
}

// MARK: - 首基线对齐

private struct PaperFirstBaselineAlignmentID: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.bottom] }
}

extension VerticalAlignment {
    /// 首行基线对齐：不同字号的文字按基线对齐时用 `HStack(alignment: .paperFirstBaseline)`。
    static let paperFirstBaseline = VerticalAlignment(PaperFirstBaselineAlignmentID.self)
}
