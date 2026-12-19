import SwiftUI
import UIKit

// 设计稿 v1.6 的通用零件：字体、线性图标、自绘导航栏、分段、底部按钮、说明块、底部操作面板、
// 短提示和左滑删除。尺寸按 1 CSS px = 1pt 换算。

// 字体、字重与行盒模型都在 PaperText.swift（`PaperFont`）；这里只留 SwiftUI 侧的固定字号字体。

extension Font {
    /// 固定字号的 PingFang SC（设计稿的 px 即 pt，不随动态字号缩放）。
    /// 这台模拟器上语义字体（.body / .caption 等）实际只有标称字号的约 0.89 倍，凡是要量尺寸的文字都用这个。
    static func paper(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font(PaperFont.uiFont(size: size, weight: weight))
    }
}

// MARK: - 文字样式（PaperText 版）

extension PaperText {
    /// 把每一行的高度精确设为设计稿的行高（1 CSS px = 1pt），同时覆盖字号和字重
    /// （参数语义与旧的 `View.lineHeight(_:size:weight:)` 一致）。
    func lineHeight(_ target: CGFloat, size: CGFloat, weight: Font.Weight = .regular) -> PaperText {
        var copy = self
        copy.runs = runs.map { run in
            var updated = run
            updated.size = size
            updated.weight = weight
            updated.lineHeight = target
            return updated
        }
        return copy
    }

    /// 字距（letter-spacing，pt）。
    func tracking(_ value: CGFloat) -> PaperText {
        var copy = self
        copy.runs = runs.map { run in
            var updated = run
            updated.tracking = value
            return updated
        }
        return copy
    }

    /// 文字颜色。
    func paperColor(_ color: Color) -> PaperText {
        var copy = self
        copy.runs = runs.map { run in
            var updated = run
            updated.color = color
            return updated
        }
        return copy
    }

    /// 分组标题：11.5pt/720，行高 18.4，字距 .06em，弱化色。
    func groupTitle() -> PaperText {
        lineHeight(18.4, size: 11.5, weight: .bold).tracking(0.69).paperColor(TodoPalette.muted)
    }

    /// 底部面板里的分组标题（`.sheet .group-title`）：13pt/720，行高 20.8，字距 .06em，弱化色。
    func sheetGroupTitle() -> PaperText {
        lineHeight(20.8, size: 13, weight: .bold).tracking(0.78).paperColor(TodoPalette.muted)
    }

    /// 补充说明：11.5pt，行高 1.55，弱化色。
    func hintText() -> PaperText {
        lineHeight(17.825, size: 11.5).paperColor(TodoPalette.muted)
    }

    /// 底部面板里的提示（`.sheet .hint`）：12pt，行高 1.7，弱化色。
    func sheetHint() -> PaperText {
        lineHeight(20.4, size: 12).paperColor(TodoPalette.muted)
    }
}

extension View {
    /// 次要按钮：最小高 44，圆角 10，描边 #E9E3D7，纸色底，12.5pt/620。
    /// 默认通栏；`fillsWidth == false` 时按内容取宽，左右内边距 12（设计稿 `.actions .mini`）。
    func miniBox(fillsWidth: Bool = true) -> some View {
        foregroundStyle(TodoPalette.ink)
            // 设计稿 `.actions .mini { padding-inline: 12px }` 之外还有 1pt 描边：按内容宽时文字离外缘 13pt。
            .padding(.horizontal, fillsWidth ? 0 : 13)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
            .background(TodoPalette.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TodoPalette.line, lineWidth: 1))
            .contentShape(Rectangle())
    }

    /// 文字按钮：金色（危险操作用红色），12.5pt/620，无底色，最小 44×44，文字居中。
    func linkButton(_ danger: Bool = false) -> some View {
        foregroundStyle(danger ? TodoPalette.danger : TodoPalette.accent)
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    /// 通栏文字按钮（设计稿 `.scroll` 里直接铺满的 `.linkbtn`）：整行宽、最小高 44，文字左对齐。
    func linkRow(_ danger: Bool = false) -> some View {
        foregroundStyle(danger ? TodoPalette.danger : TodoPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
    }

    /// 整行次要按钮：最小高 44，圆角 12，浅底，13.5pt/650（危险操作用红色）。
    func ghostBox(_ danger: Bool = false) -> some View {
        foregroundStyle(danger ? TodoPalette.danger : TodoPalette.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
    }

    /// 设计稿的禁用态：整体 0.55 透明度。
    /// 不用 `.disabled`：系统会再叠一层自己的变淡，叠在 0.55 上比设计稿浅得多。
    func paperDisabled(_ disabled: Bool) -> some View {
        opacity(disabled ? 0.55 : 1)
            .allowsHitTesting(!disabled)
            .accessibilityValue(Text(disabled ? "已停用" : ""))
    }

    /// 设计稿 `.phone .detail-foot`：通栏 1pt 分隔线 + 8pt 间距，内容左右各 16pt，底边贴齐安全区。
    func paperDetailFoot() -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(TodoPalette.line).frame(height: 1)
            self.padding(.horizontal, 16).padding(.top, 8)
        }
        .background(TodoPalette.paper)
    }

    /// 设计稿的删除确认面板：标题 + 说明 + 红色确认行 + 取消。
    func deletionPanel(_ title: String?, item: Bool, cancel: @escaping () -> Void, confirm: @escaping () -> Void) -> some View {
        overlay {
            if let title {
                PaperMenu(title: "永久删除「\(title)」？",
                          message: (item ? "这条事项及其操作记录" : "整张清单、全部事项及操作记录")
                              + "将对所有成员永久删除，归档中也会消失，无法恢复。",
                          cancel: cancel) {
                    PaperMenuRow(title: "确认永久删除", icon: .trash, danger: true, action: confirm)
                }
            }
        }
    }
}

// MARK: - 线性图标

/// 设计稿的线性图标（24 单位画布，描边 1.7，圆头圆角）。
enum PaperIconName: String, CaseIterable {
    case check, plus
    case chevronLeft = "chevron-left"
    case chevronRight = "chevron-right"
    case lock, pencil, users
    case userPlus = "user-plus"
    case camera, share, copy, archive, trash, grid, list, more, clock, x, info, checklist
    case arrowRight = "arrow-right"
}

enum PaperIconPath {
    private static let base: [PaperIconName: CGPath] = {
        var result: [PaperIconName: CGPath] = [:]
        for name in PaperIconName.allCases { result[name] = make(name) }
        return result
    }()

    /// 把图标铺进 `rect`（按短边等比缩放并居中）。
    static func path(_ name: PaperIconName, in rect: CGRect) -> CGPath {
        let unit = base[name] ?? make(name)
        let scale = min(rect.width, rect.height) / 24
        var transform = CGAffineTransform(translationX: rect.minX + (rect.width - 24 * scale) / 2,
                                          y: rect.minY + (rect.height - 24 * scale) / 2)
            .scaledBy(x: scale, y: scale)
        return unit.copy(using: &transform) ?? unit
    }

    private static func make(_ name: PaperIconName) -> CGPath {
        var b = IconPathBuilder()
        switch name {
        case .check:
            b.svg("M5 12.5 9.5 17 19 7")
        case .plus:
            b.svg("M12 5v14M5 12h14")
        case .chevronLeft:
            b.svg("m14.5 5-7 7 7 7")
        case .chevronRight:
            b.svg("m9.5 5 7 7-7 7")
        case .lock:
            b.rect(x: 5, y: 10.5, width: 14, height: 10, radius: 2.5)
            b.svg("M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5")
        case .pencil:
            b.svg("m4 20 4.5-1 10-10a2.1 2.1 0 0 0-3-3l-10 10L4 20Z")
            b.svg("m13.5 7.5 3 3")
        case .users:
            b.circle(x: 9, y: 8, radius: 3.2)
            b.svg("M3.5 19a5.5 5.5 0 0 1 11 0")
            b.svg("M16 5.3a3.2 3.2 0 0 1 0 5.4M17.5 13.8a5.5 5.5 0 0 1 3 5.2")
        case .userPlus:
            b.circle(x: 9.5, y: 8, radius: 3.3)
            b.svg("M3.5 19a6 6 0 0 1 12 0")
            b.svg("M18.5 8v6M15.5 11h6")
        case .camera:
            b.svg("M4 8.5A2.5 2.5 0 0 1 6.5 6h1.8l1.3-2h4.8l1.3 2h1.8A2.5 2.5 0 0 1 20 8.5v9A2.5 2.5 0 0 1 17.5 20h-11A2.5 2.5 0 0 1 4 17.5v-9Z")
            b.circle(x: 12, y: 13, radius: 3.4)
        case .share:
            b.svg("M12 3.5v11")
            b.svg("m8 7 4-3.5L16 7")
            b.svg("M5.5 12v7a1.5 1.5 0 0 0 1.5 1.5h10a1.5 1.5 0 0 0 1.5-1.5v-7")
        case .copy:
            b.rect(x: 8.5, y: 8.5, width: 11, height: 11, radius: 2)
            b.svg("M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5")
        case .archive:
            b.rect(x: 3.5, y: 5, width: 17, height: 4, radius: 1.2)
            b.svg("M5 9v9.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V9")
            b.svg("M10 13h4")
        case .trash:
            b.svg("M4.5 6.5h15M9 6.5V4.8A1.3 1.3 0 0 1 10.3 3.5h3.4A1.3 1.3 0 0 1 15 4.8v1.7")
            b.svg("M6.5 6.5 7.4 19a1.6 1.6 0 0 0 1.6 1.5h6a1.6 1.6 0 0 0 1.6-1.5l.9-12.5")
            b.svg("M10.5 10.5v6M13.5 10.5v6")
        case .grid:
            b.rect(x: 4, y: 4, width: 7, height: 7, radius: 1.4)
            b.rect(x: 13, y: 4, width: 7, height: 7, radius: 1.4)
            b.rect(x: 4, y: 13, width: 7, height: 7, radius: 1.4)
            b.rect(x: 13, y: 13, width: 7, height: 7, radius: 1.4)
        case .list:
            b.svg("M8.5 6.5h11M8.5 12h11M8.5 17.5h11")
            b.svg("M4.5 6.5h.01M4.5 12h.01M4.5 17.5h.01")
        case .more:
            b.circle(x: 6, y: 12, radius: 1.4)
            b.circle(x: 12, y: 12, radius: 1.4)
            b.circle(x: 18, y: 12, radius: 1.4)
        case .clock:
            b.circle(x: 12, y: 12, radius: 8.5)
            b.svg("M12 7.5V12l3 1.8")
        case .x:
            b.svg("m6 6 12 12M18 6 6 18")
        case .info:
            b.circle(x: 12, y: 12, radius: 8.5)
            b.svg("M12 11v5M12 7.8h.01")
        case .checklist:
            b.svg("m3.5 7 2 2 3.5-4M12 7h8.5M12 12h8.5M12 17h8.5")
            b.svg("m3.5 17 2 2 3.5-4")
        case .arrowRight:
            b.svg("M4.5 12h15M13.5 6l6 6-6 6")
        }
        return b.path
    }
}

/// 设计稿图标路径的最小解析器：M/m L/l H/h V/v C/c A/a Z/z，以及圆角矩形和圆。
private struct IconPathBuilder {
    let path = CGMutablePath()
    private var current = CGPoint.zero
    private var start = CGPoint.zero

    mutating func move(to point: CGPoint) {
        current = point
        start = point
        path.move(to: point)
    }

    mutating func line(to point: CGPoint) {
        current = point
        path.addLine(to: point)
    }

    mutating func close() {
        path.closeSubpath()
        current = start
    }

    mutating func rect(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, radius: CGFloat) {
        path.addRoundedRect(in: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius)
    }

    mutating func circle(x: CGFloat, y: CGFloat, radius: CGFloat) {
        path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    /// 每段 `d` 都从画布原点起算（与设计稿里每个 `<path>` 各自独立一致）。
    mutating func svg(_ d: String) {
        current = .zero
        start = .zero
        var tokens = SVGTokens(d)
        var command: Character?
        while true {
            if command == nil {
                guard let next = tokens.command() else { return }
                command = next
            }
            guard let cmd = command else { return }
            if cmd == "Z" || cmd == "z" {
                close()
                command = nil
                continue
            }
            guard tokens.hasNumber else {
                command = nil
                continue
            }
            let relative = cmd.isLowercase
            let origin = relative ? current : .zero
            switch cmd.uppercased() {
            case "M", "L":
                guard let x = tokens.number(), let y = tokens.number() else { return }
                let point = CGPoint(x: origin.x + x, y: origin.y + y)
                if cmd == "M" || cmd == "m" {
                    move(to: point)
                    // 后续的坐标对按隐式 L/l 处理。
                    command = relative ? "l" : "L"
                } else {
                    line(to: point)
                }
            case "H":
                guard let x = tokens.number() else { return }
                line(to: CGPoint(x: origin.x + x, y: current.y))
            case "V":
                guard let y = tokens.number() else { return }
                line(to: CGPoint(x: current.x, y: origin.y + y))
            case "C":
                guard let x1 = tokens.number(), let y1 = tokens.number(), let x2 = tokens.number(), let y2 = tokens.number(),
                      let x = tokens.number(), let y = tokens.number() else { return }
                let c1 = CGPoint(x: origin.x + x1, y: origin.y + y1)
                let c2 = CGPoint(x: origin.x + x2, y: origin.y + y2)
                let end = CGPoint(x: origin.x + x, y: origin.y + y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
            case "A":
                guard let rx = tokens.number(), let ry = tokens.number(), let rotation = tokens.number(),
                      let large = tokens.number(), let sweep = tokens.number(), let x = tokens.number(), let y = tokens.number() else { return }
                arc(to: CGPoint(x: origin.x + x, y: origin.y + y), rx: rx, ry: ry, rotation: rotation,
                    large: large != 0, sweep: sweep != 0)
            default:
                return
            }
        }
    }

    /// SVG 的端点圆弧：先换算成圆心参数，再按每段不超过 90° 拆成三次贝塞尔。
    private mutating func arc(to end: CGPoint, rx rxIn: CGFloat, ry ryIn: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool) {
        let start = current
        var rx = abs(rxIn), ry = abs(ryIn)
        guard start != end else { return }
        guard rx > 0, ry > 0 else { line(to: end); return }
        let phi = rotation * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy
        let y1 = -sinPhi * dx + cosPhi * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            let factor = lambda.squareRoot()
            rx *= factor
            ry *= factor
        }
        let numerator = max(0, rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1)
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let sign: CGFloat = large != sweep ? 1 : -1
        let coefficient = sign * (denominator > 0 ? (numerator / denominator).squareRoot() : 0)
        let cx1 = coefficient * rx * y1 / ry
        let cy1 = -coefficient * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (start.x + end.x) / 2
        let cy = sinPhi * cx1 + cosPhi * cy1 + (start.y + end.y) / 2
        func angle(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
            let dot = ux * vx + uy * vy
            let length = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            let value = acos(max(-1, min(1, length == 0 ? 1 : dot / length)))
            return ux * vy - uy * vx < 0 ? -value : value
        }
        let ux = (x1 - cx1) / rx, uy = (y1 - cy1) / ry
        let vx = (-x1 - cx1) / rx, vy = (-y1 - cy1) / ry
        let theta = angle(1, 0, ux, uy)
        var delta = angle(ux, uy, vx, vy)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        let segments = max(1, Int(ceil(abs(delta) / (.pi / 2))))
        let step = delta / CGFloat(segments)
        let k = 4 / 3 * tan(step / 4)
        for index in 0..<segments {
            let a0 = theta + step * CGFloat(index)
            let a1 = a0 + step
            let p0 = CGPoint(x: cx + rx * cos(a0), y: cy + ry * sin(a0))
            let p3 = CGPoint(x: cx + rx * cos(a1), y: cy + ry * sin(a1))
            let c1 = CGPoint(x: p0.x - k * rx * sin(a0), y: p0.y + k * ry * cos(a0))
            let c2 = CGPoint(x: p3.x + k * rx * sin(a1), y: p3.y - k * ry * cos(a1))
            if index > 0 { path.addLine(to: p0) }
            path.addCurve(to: p3, control1: c1, control2: c2)
        }
        current = end
    }
}

private struct SVGTokens {
    private let tokens: [String]
    private var index = 0

    init(_ d: String) { tokens = SVGTokens.split(d) }

    var hasNumber: Bool { index < tokens.count && Double(tokens[index]) != nil }

    mutating func number() -> CGFloat? {
        guard index < tokens.count, let value = Double(tokens[index]) else { return nil }
        index += 1
        return CGFloat(value)
    }

    mutating func command() -> Character? {
        guard index < tokens.count, tokens[index].count == 1, let letter = tokens[index].first, letter.isLetter else { return nil }
        index += 1
        return letter
    }

    private static func split(_ d: String) -> [String] {
        var result: [String] = []
        let characters = Array(d)
        var i = 0
        while i < characters.count {
            let c = characters[i]
            if c.isLetter {
                result.append(String(c))
                i += 1
                continue
            }
            if c == " " || c == "," {
                i += 1
                continue
            }
            var token = ""
            if c == "-" || c == "+" {
                token.append(c)
                i += 1
            }
            var seenDot = false
            while i < characters.count {
                let n = characters[i]
                if n.isNumber {
                    token.append(n)
                    i += 1
                } else if n == ".", !seenDot {
                    seenDot = true
                    token.append(n)
                    i += 1
                } else if (n == "e" || n == "E"), !token.isEmpty {
                    token.append(n)
                    i += 1
                    if i < characters.count, characters[i] == "-" || characters[i] == "+" {
                        token.append(characters[i])
                        i += 1
                    }
                } else {
                    break
                }
            }
            if token.isEmpty {
                i += 1
            } else {
                result.append(token)
            }
        }
        return result
    }
}

private struct PaperIconShape: Shape {
    let name: PaperIconName

    func path(in rect: CGRect) -> Path { Path(PaperIconPath.path(name, in: rect)) }
}

/// 设计稿的线性图标：默认 18pt，描边 1.7 × 尺寸 / 24，颜色取当前前景色。
struct PaperIcon: View {
    let name: PaperIconName
    var size: CGFloat = 18

    var body: some View {
        PaperIconShape(name: name)
            .stroke(style: StrokeStyle(lineWidth: 1.7 * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

/// 导航栏（UIKit）里用的同一个图标。
final class PaperIconView: UIView {
    var name: PaperIconName { didSet { setNeedsDisplay() } }
    var color: UIColor { didSet { setNeedsDisplay() } }

    init(name: PaperIconName, color: UIColor) {
        self.name = name
        self.color = color
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let path = UIBezierPath(cgPath: PaperIconPath.path(name, in: bounds))
        path.lineWidth = 1.7 * min(bounds.width, bounds.height) / 24
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
}

// MARK: - 自绘导航栏

/// 导航栏上的一项。文字按钮 13pt/650（可带 18pt 线性图标），图标按钮 18pt 线性图标（可带角标），
/// 头像按钮 30pt 圆形头像；隐藏按钮只占左侧位置、无障碍可读、不可见也不拦截触摸之外的东西
/// （设计稿没有返回入口、但仍要保留返回操作的页面用）。
enum PaperNavItem {
    case text(String, icon: PaperIconName?, disabled: Bool, action: () -> Void)
    case icon(PaperIconName, label: String, identifier: String?, badge: Int, disabled: Bool, action: () -> Void)
    case avatar(model: TodoListModel, member: Member, label: String, identifier: String?, disabled: Bool, action: () -> Void)
    case hidden(String, action: () -> Void)

    static func textButton(_ title: String, icon: PaperIconName? = nil, disabled: Bool = false,
                           action: @escaping () -> Void) -> PaperNavItem {
        .text(title, icon: icon, disabled: disabled, action: action)
    }

    static func iconButton(_ name: PaperIconName, label: String, identifier: String? = nil, badge: Int = 0,
                           disabled: Bool = false, action: @escaping () -> Void) -> PaperNavItem {
        .icon(name, label: label, identifier: identifier, badge: badge, disabled: disabled, action: action)
    }

    static func avatarButton(model: TodoListModel, member: Member, label: String, identifier: String? = nil,
                             disabled: Bool = false, action: @escaping () -> Void) -> PaperNavItem {
        .avatar(model: model, member: member, label: label, identifier: identifier, disabled: disabled, action: action)
    }

    static func hiddenButton(_ label: String, action: @escaping () -> Void) -> PaperNavItem {
        .hidden(label, action: action)
    }

    /// 同一位置上的按钮类型没变就复用视图，只更新文字、颜色和回调。
    var key: String {
        switch self {
        case let .text(title, icon, _, _): return "text:" + title + ":" + (icon?.rawValue ?? "")
        case let .icon(name, _, _, _, _, _): return "icon:" + name.rawValue
        case let .avatar(_, member, _, _, _, _): return "avatar:" + member.id
        case let .hidden(label, _): return "hidden:" + label
        }
    }
}

/// 导航栏按钮：最小 44×44，文字按钮左右各 6pt 内边距，图标 18pt，角标 15pt 高。
fileprivate final class PaperNavButton: UIButton {
    fileprivate enum Mode { case text(hasIcon: Bool), icon, avatar, hidden }

    private let iconView = PaperIconView(name: .plus, color: .clear)
    private let textLabel = UILabel()
    private let badgeLabel = UILabel()
    private weak var owner: UIViewController?
    private var avatarHost: UIHostingController<AnyView>?
    private var mode = Mode.hidden
    fileprivate private(set) var key = ""
    private var handler: (() -> Void)?

    init(owner: UIViewController?) {
        self.owner = owner
        super.init(frame: .zero)
        backgroundColor = .clear
        addTarget(self, action: #selector(tap), for: .touchUpInside)
        textLabel.font = PaperFont.uiFont(size: 13, weight: .semibold)
        textLabel.numberOfLines = 1
        textLabel.lineBreakMode = .byClipping
        textLabel.isAccessibilityElement = false
        // 设计稿 `.nav .iconbtn .badge`：10px/720，iOS 字体栈在这一处落到 PingFang SC Semibold。
        badgeLabel.font = PaperFont.uiFont(size: 10, weight: .semibold)
        badgeLabel.textColor = TodoPalette.uiPaper
        badgeLabel.backgroundColor = TodoPalette.uiAccent
        badgeLabel.textAlignment = .center
        badgeLabel.clipsToBounds = true
        badgeLabel.isAccessibilityElement = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tap() { handler?() }

    fileprivate func configure(_ item: PaperNavItem) {
        if item.key != key {
            key = item.key
            rebuild(item)
        }
        var disabled = false
        switch item {
        case let .text(title, _, isDisabled, action):
            disabled = isDisabled
            handler = action
            textLabel.text = title
            textLabel.textColor = Self.color(disabled: isDisabled)
            iconView.color = Self.color(disabled: isDisabled)
            accessibilityLabel = title
        case let .icon(_, label, identifier, badge, isDisabled, action):
            disabled = isDisabled
            handler = action
            // 设计稿只给图标按钮降透明度（`.phone button:disabled`），不换颜色。
            iconView.color = isDisabled ? TodoPalette.uiDisabledIcon : TodoPalette.uiAccent
            badgeLabel.text = badge > 0 ? "\(badge)" : nil
            badgeLabel.isHidden = badge == 0
            accessibilityLabel = label
            accessibilityIdentifier = identifier
        case let .avatar(model, member, label, identifier, isDisabled, action):
            disabled = isDisabled
            handler = action
            accessibilityLabel = label
            accessibilityIdentifier = identifier
            // 评审 F2：fullScreenCover 往返时 didMoveToWindow 会把头像宿主摘掉，而 key 没变不会走 rebuild，
            // 所以这里发现宿主不在就补装。
            if avatarHost == nil { installAvatar(model, member) }
            avatarHost?.rootView = Self.avatar(model, member)
            avatarHost?.view.alpha = isDisabled ? 0.55 : 1
        case let .hidden(label, action):
            handler = action
            accessibilityLabel = label
        }
        isUserInteractionEnabled = !disabled
        accessibilityValue = disabled ? "已停用" : nil
        setNeedsLayout()
    }

    /// 按钮在栏里占的宽度：文字按钮 = 内容 + 左右各 6pt，最小 44。
    fileprivate var contentWidth: CGFloat {
        switch mode {
        case let .text(hasIcon):
            guard let font = textLabel.font else { return 44 }
            let text = (textLabel.text ?? "") as NSString
            let width = text.size(withAttributes: [.font: font]).width
            return max(44, 12 + (hasIcon ? 21 : 0) + width)
        default:
            return 44
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height
        switch mode {
        case let .text(hasIcon):
            // 设计稿 `.nav .text`：内容从左内边距 6pt 起排（最小宽度多出来的部分不加在左边）。
            let textWidth = (contentWidth - 12) - (hasIcon ? 21 : 0)
            let font = textLabel.font ?? PaperFont.uiFont(size: 13, weight: .semibold)
            if hasIcon {
                iconView.frame = CGRect(x: 6, y: (height - 18) / 2, width: 18, height: 18)
            }
            // 13px / 行高 20.8 的行盒在栏里垂直居中（40 高的按钮盒在 46 高的栏里居中，等价）：
            // 基线 = round_half_up(navTop + (栏高 − Hq)/2) − navTop + floor(asc)（13/20.8 → +15），栏顶下 28，与参考图一致。
            let barHeight = superview?.bounds.height ?? height
            let lineTop = (barHeight - PaperFont.lineHeightQ(20.8)) / 2
            let navTop = window == nil ? 0 : (superview?.convert(CGPoint.zero, to: nil).y ?? 0)
            let baselineInBar = PaperFont.roundHalfUp(navTop + lineTop) - navTop
                + PaperFont.firstBaseline(size: 13, lineHeight: 20.8)
            textLabel.frame = CGRect(x: 6 + (hasIcon ? 21 : 0),
                                     y: baselineInBar - frame.minY - font.ascender,
                                     width: max(0, textWidth), height: font.lineHeight)
        case .icon:
            iconView.frame = CGRect(x: (bounds.width - 18) / 2, y: (height - 18) / 2, width: 18, height: 18)
            if let text = badgeLabel.text, !text.isEmpty {
                let width = max(15, (text as NSString).size(withAttributes: [.font: badgeLabel.font as Any]).width + 8)
                badgeLabel.frame = CGRect(x: bounds.width - 4 - width, y: 5, width: width, height: 15)
                badgeLabel.layer.cornerRadius = 7.5
            }
        case .avatar:
            avatarHost?.view.frame = CGRect(x: (bounds.width - 30) / 2, y: (height - 30) / 2, width: 30, height: 30)
        case .hidden:
            break
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { removeAvatar() }
    }

    private static func color(disabled: Bool) -> UIColor {
        disabled ? TodoPalette.uiDisabledText : TodoPalette.uiAccent
    }

    private func rebuild(_ item: PaperNavItem) {
        iconView.removeFromSuperview()
        textLabel.removeFromSuperview()
        badgeLabel.removeFromSuperview()
        removeAvatar()
        switch item {
        case let .text(_, icon, _, _):
            mode = .text(hasIcon: icon != nil)
            addSubview(textLabel)
            if let icon {
                iconView.name = icon
                addSubview(iconView)
            }
        case let .icon(name, _, _, _, _, _):
            mode = .icon
            iconView.name = name
            addSubview(iconView)
            addSubview(badgeLabel)
        case let .avatar(model, member, _, _, _, _):
            mode = .avatar
            installAvatar(model, member)
        case .hidden:
            mode = .hidden
        }
    }

    private static func avatar(_ model: TodoListModel, _ member: Member) -> AnyView {
        AnyView(MemberAvatar(model: model, member: member, size: 30).frame(width: 30, height: 30))
    }

    private func installAvatar(_ model: TodoListModel, _ member: Member) {
        let host = UIHostingController(rootView: Self.avatar(model, member))
        host.view.backgroundColor = .clear
        host.view.isAccessibilityElement = false
        // 宿主视图默认会拦截触摸，按钮就收不到点击；头像只是显示用的。
        host.view.isUserInteractionEnabled = false
        host.sizingOptions = []
        owner?.addChild(host)
        addSubview(host.view)
        host.didMove(toParent: owner)
        avatarHost = host
    }

    private func removeAvatar() {
        guard let host = avatarHost else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        avatarHost = nil
    }
}

/// 导航栏的内容层：左列（最小 62）、标题列、右列（空时 72，否则最小 62），列间距 4，左右各 10。
fileprivate final class PaperNavContentView: UIView {
    private let titleLabel = UILabel()
    private var left: [PaperNavButton] = []
    private var right: [PaperNavButton] = []
    weak var owner: UIViewController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        titleLabel.font = PaperFont.uiFont(size: 14, weight: .semibold)
        titleLabel.textColor = TodoPalette.uiInk
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isAccessibilityElement = true
        addSubview(titleLabel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var elements: [Any] { left + [titleLabel] + right }

    func update(title: String, left items: [PaperNavItem], right others: [PaperNavItem]) {
        titleLabel.text = title
        left = sync(left, items)
        right = sync(right, others)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width, height = bounds.height
        let leftWidth = max(62, Self.rowWidth(left))
        let rightContent = Self.rowWidth(right)
        let rightWidth = rightContent == 0 ? 72 : max(62, rightContent)
        var x: CGFloat = 10
        for button in left {
            let buttonWidth = button.contentWidth
            button.frame = CGRect(x: x, y: (height - 44) / 2, width: buttonWidth, height: 44)
            // 只改原点不会触发按钮自己的 layoutSubviews，而文字按钮的基线依赖它在栏里的 y。
            button.setNeedsLayout()
            x += buttonWidth + 2
        }
        // 设计稿 `.nav .center` 14px / 行高 22.4：在栏里垂直居中。
        // 行盒顶 = (栏高 − Hq)/2，基线 = round_half_up(navTop + 行盒顶) − navTop + floor(asc)（14/22.4 → +16），
        // 栏顶下 28，与参考图一致。
        let titleFont = titleLabel.font ?? PaperFont.uiFont(size: 14, weight: .semibold)
        let titleLineTop = (height - PaperFont.lineHeightQ(22.4)) / 2
        let navTop = window == nil ? 0 : convert(CGPoint.zero, to: nil).y
        let titleBaseline = PaperFont.roundHalfUp(navTop + titleLineTop) - navTop
            + PaperFont.firstBaseline(size: 14, lineHeight: 22.4)
        let titleWidth = max(0, width - 20 - leftWidth - rightWidth - 8)
        // 设计稿 `.nav .center`：标题在标题列里居中；放不下时尾部省略，省略后的那一行靠左
        // （浏览器先按列宽截断再省略，不会把截断后的行居中）。UILabel 是先居中再截断，所以放不下时改成左对齐。
        let fullTitleWidth = (titleLabel.text as NSString?)?.size(withAttributes: [.font: titleFont]).width ?? 0
        titleLabel.textAlignment = fullTitleWidth > titleWidth + 0.5 ? .left : .center
        titleLabel.frame = CGRect(x: 10 + leftWidth + 4, y: titleBaseline - titleFont.ascender,
                                  width: titleWidth, height: titleFont.lineHeight)
        x = width - 10
        for button in right.reversed() {
            let buttonWidth = button.contentWidth
            x -= buttonWidth
            button.frame = CGRect(x: x, y: (height - 44) / 2, width: buttonWidth, height: 44)
            button.setNeedsLayout()
            x -= 2
        }
    }

    private func sync(_ current: [PaperNavButton], _ items: [PaperNavItem]) -> [PaperNavButton] {
        var result: [PaperNavButton] = []
        for (index, item) in items.enumerated() {
            if index < current.count, current[index].key == item.key {
                current[index].configure(item)
                result.append(current[index])
            } else {
                let button = PaperNavButton(owner: owner)
                button.configure(item)
                addSubview(button)
                result.append(button)
            }
        }
        for button in current where !result.contains(where: { $0 === button }) {
            button.removeFromSuperview()
        }
        return result
    }

    private static func rowWidth(_ buttons: [PaperNavButton]) -> CGFloat {
        guard !buttons.isEmpty else { return 0 }
        return buttons.reduce(0) { $0 + $1.contentWidth } + 2 * CGFloat(buttons.count - 1)
    }
}

/// 真正的 `UINavigationBar`：采集脚本和无障碍都按「导航栏 + 里面的按钮和标题」识别页面，
/// 所以自绘导航栏仍然是一个导航栏元素，只是内容由我们自己排。
fileprivate final class PaperUINavigationBar: UINavigationBar {
    weak var content: UIView?
    var elements: [Any] = []

    override func layoutSubviews() {
        super.layoutSubviews()
        if let content {
            content.frame = bounds
            bringSubviewToFront(content)
        }
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if let content, subview !== content { bringSubviewToFront(content) }
    }

    override var accessibilityElements: [Any]? {
        get { elements }
        set { }
    }

    override func accessibilityElementCount() -> Int { elements.count }

    override func accessibilityElement(at index: Int) -> Any? { index < elements.count ? elements[index] : nil }

    override func index(ofAccessibilityElement element: Any) -> Int {
        elements.firstIndex { ($0 as AnyObject) === (element as AnyObject) } ?? NSNotFound
    }
}

final class PaperNavBarController: UIViewController {
    private let bar = PaperUINavigationBar()
    private let content = PaperNavContentView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = TodoPalette.uiPaper
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = .clear
        appearance.shadowColor = .clear
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactAppearance = appearance
        bar.isTranslucent = true
        bar.isAccessibilityElement = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 46),
        ])
        content.owner = self
        bar.addSubview(content)
        bar.content = content
    }

    func apply(title: String, identifier: String, left: [PaperNavItem], right: [PaperNavItem]) {
        bar.accessibilityIdentifier = identifier
        content.update(title: title, left: left, right: right)
        bar.elements = content.elements
    }
}

struct PaperNavBarHost: UIViewControllerRepresentable {
    let title: String
    let identifier: String
    let left: [PaperNavItem]
    let right: [PaperNavItem]

    func makeUIViewController(context: Context) -> PaperNavBarController { PaperNavBarController() }

    func updateUIViewController(_ uiViewController: PaperNavBarController, context: Context) {
        uiViewController.apply(title: title, identifier: identifier, left: left, right: right)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController: PaperNavBarController, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 402, height: 46)
    }
}

extension View {
    /// 设计稿的 46pt 导航栏：内容放在栏下，隐藏系统导航栏和系统返回按钮。
    /// 标题居中在「左列 — 标题列 — 右列」之间；`identifier` 是导航栏元素的无障碍标识（默认等于标题）。
    /// `restoresPopGesture`：被推入的页面在隐藏系统栏后恢复左缘侧滑返回。
    func paperNavigation(title: String, identifier: String? = nil, restoresPopGesture: Bool = false,
                         left: [PaperNavItem] = [], right: [PaperNavItem] = []) -> some View {
        VStack(spacing: 0) {
            PaperNavBarHost(title: title, identifier: identifier ?? title, left: left, right: right)
                .frame(height: 46)
            if restoresPopGesture {
                self.background(PopGestureRestorer())
            } else {
                self
            }
        }
        .background(TodoPalette.paper.ignoresSafeArea(edges: .top))
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}

/// 隐藏系统返回按钮后，系统会把左缘侧滑返回一并关掉。
/// 详情页出现时清掉侧滑手势的代理、离开时恢复原代理，左缘侧滑就重新可用，
/// 同时不会在推入动画期间误触发。
struct PopGestureRestorer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> PopGestureController { PopGestureController() }
    func updateUIViewController(_ uiViewController: PopGestureController, context: Context) {}
}

final class PopGestureController: UIViewController {
    private weak var original: UIGestureRecognizerDelegate?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let gesture = navigationController?.interactivePopGestureRecognizer else { return }
        original = gesture.delegate
        gesture.delegate = nil
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard let gesture = navigationController?.interactivePopGestureRecognizer, gesture.delegate == nil else { return }
        gesture.delegate = original
    }
}

// MARK: - 分段与底部按钮

/// 设计稿手机端的分段（`.phone .segment { display:flex }` + `button { flex:auto }`）：
/// 每项先取内容宽度，剩下的宽度平均分给各项；`spacing` 是项间距。
struct PaperFlexRow: Layout {
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let content = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? content, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let gaps = spacing * CGFloat(subviews.count - 1)
        let free = max(0, bounds.width - gaps - sizes.reduce(0) { $0 + $1.width })
        let share = free / CGFloat(subviews.count)
        var x = bounds.minX
        for (subview, size) in zip(subviews, sizes) {
            let width = size.width + share
            subview.place(at: CGPoint(x: x, y: bounds.minY + (bounds.height - size.height) / 2),
                          anchor: .topLeading, proposal: ProposedViewSize(width: width, height: size.height))
            x += width + spacing
        }
    }
}

/// 设计稿 `.phone .commit`：通栏主按钮，14pt/680，圆角 13，最小高 44；
/// 危险操作用红底。禁用时是整组 0.55 透明度（不用 `.disabled`），颜色用预混色，见 `TodoPalette.actionDisabled`。
struct PaperCommitButton: View {
    let title: String
    var disabled = false
    var danger = false
    let action: () -> Void

    var body: some View {
        Button { if !disabled { action() } } label: {
            // 设计稿 `.commit`：pre-wrap，`.phone` 上 overflow-wrap: anywhere；行高 1.6 → 22.4。
            // 文字保持默认的静态文本元素：采集驱动既按 `app.buttons[文字]` 找按钮，也按 `app.staticTexts[文字]` 等文字
            // （例如「完成 · 1 人」「确认永久删除」），按钮自己带 label，两边都要有，见 ios-papertext-usage.md「无障碍」。
            PaperText(title, size: 14, weight: .semibold,
                      color: disabled ? (danger ? TodoPalette.paper : TodoPalette.actionDisabledText)
                                      : (danger ? TodoPalette.paper : TodoPalette.actionText),
                      alignment: .center, breakAnywhere: true, newlines: .preserve, width: .fill)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 10)
                .background(disabled ? (danger ? TodoPalette.dangerDisabled : TodoPalette.actionDisabled)
                                     : (danger ? TodoPalette.danger : TodoPalette.action),
                            in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .allowsHitTesting(!disabled)
        .accessibilityValue(Text(disabled ? "已停用" : ""))
    }
}

/// 设计稿 `.ghost`：整行次要按钮，13.5pt/650，浅底，圆角 12，18pt 图标 + 5pt 间距。
struct PaperGhostButton: View {
    let title: String
    var icon: PaperIconName?
    var hint: String?
    var disabled = false
    var danger = false
    let action: () -> Void

    var body: some View {
        Button { if !disabled { action() } } label: {
            HStack(spacing: 5) {
                if let icon { PaperIcon(name: icon, size: 18) }
                PaperText(title, size: 13.5, weight: .semibold,
                          color: disabled ? TodoPalette.muted : (danger ? TodoPalette.danger : TodoPalette.ink))
            }
            .foregroundStyle(disabled ? TodoPalette.muted : (danger ? TodoPalette.danger : TodoPalette.ink))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .paperDisabled(disabled)
        .accessibilityHint(Text(hint ?? ""))
    }
}

// MARK: - 说明块与勾选框

/// 设计稿的勾选框：20×20、圆角约 3；未选为白底 #767676 描边，选中为金色底加对勾。
struct PaperCheckbox: View {
    let checked: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.7)
                .fill(checked ? TodoPalette.accent : Color.white)
            if checked {
                NativeCheckboxMark().fill(TodoPalette.paper)
            } else {
                RoundedRectangle(cornerRadius: 2.7)
                    .strokeBorder(Color(red: 118 / 255, green: 118 / 255, blue: 118 / 255), lineWidth: 1)
            }
        }
        .frame(width: 20, height: 20)
    }
}

/// 参考图里浏览器原生复选框的对勾：在 20×20 的框内按实测的六个顶点填充（单位 pt / 20）。
private struct NativeCheckboxMark: Shape {
    private static let points: [(CGFloat, CGFloat)] = [
        (5.125, 8.745), (7.89, 11.51), (14.70, 3.00), (17.33, 5.02), (8.08, 16.33), (2.81, 11.06),
    ]

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 20
        var path = Path()
        for (index, point) in Self.points.enumerated() {
            let target = CGPoint(x: rect.minX + point.0 * scale, y: rect.minY + point.1 * scale)
            if index == 0 { path.move(to: target) } else { path.addLine(to: target) }
        }
        path.closeSubpath()
        return path
    }
}

/// 页面顶部的金色说明块：13pt，行高 1.65，圆角 12，内边距 12。
struct PaperNotice: View {
    let text: String
    /// 设计稿的 `.notice.alert`：浅红底 + 危险色文字。
    var alert = false

    var body: some View {
        // 设计稿 `.notice`：13pt，行高 1.65（21.45），pre-line，`.phone` 上 overflow-wrap: anywhere。
        PaperText(text, size: 13, color: alert ? TodoPalette.danger : TodoPalette.accent,
                  lineHeight: 21.45, breakAnywhere: true, newlines: .preserveLines, width: .fill)
            .padding(12)
            .background(alert ? TodoPalette.dangerFill : TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// 加入页顶部的提示条：线性 ⓘ + 文案，15pt，行高 24，圆角 10，内边距 9/10。
struct PaperBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 9) {
            PaperIcon(name: .info, size: 18).frame(width: 18, height: 18)
            PaperText(message, size: 15, color: TodoPalette.accent, lineHeight: 24, width: .fill)
        }
        .foregroundStyle(TodoPalette.accent)
        .padding(.vertical, 9).padding(.horizontal, 10)
        .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - 底部操作面板

/// 底部操作面板：左右 16pt、距底 18pt，圆角 18，1pt 描边画在面板内侧（内容再内缩 1pt），
/// 标题区 37.4pt，说明区 54.75pt，每个动作 48.2pt（含 1pt 分隔线）。
struct PaperMenu<Rows: View>: View {
    let title: String
    var message: String?
    let cancel: () -> Void
    @ViewBuilder let rows: Rows

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(red: 20 / 255, green: 18 / 255, blue: 14 / 255).opacity(0.2588)
                .ignoresSafeArea().onTapGesture(perform: cancel)
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿 `.menu-title`：11.5pt/720，字距 .04em，没有 line-height（根样式 1.6 → 18.4）。
                PaperText(title, size: 11.5, weight: .bold, color: TodoPalette.muted,
                          lineHeight: 18.4, tracking: 0.46, width: .fill)
                    .padding(.horizontal, 16).padding(.top, 11).padding(.bottom, 8)
                if let message {
                    PaperText(message, size: 12.5, color: TodoPalette.muted, lineHeight: 19.375, width: .fill)
                        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 12)
                }
                rows
                Rectangle().fill(TodoPalette.line).frame(height: 1)
                Button(action: cancel) {
                    PaperText("取消", size: 14.5, weight: .semibold, color: TodoPalette.muted,
                              lineHeight: 23.2, alignment: .center, width: .fill)
                        .frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("取消"))
            }
            .frame(maxWidth: .infinity)
            .padding(1)
            .background(TodoPalette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(TodoPalette.line, lineWidth: 1))
            // 设计稿：box-shadow 0 16px 40px #1a150c33。
            .shadow(color: Color(red: 0x1a / 255, green: 0x15 / 255, blue: 0x0c / 255).opacity(0.2), radius: 20, x: 0, y: 16)
            .padding(.horizontal, 16).padding(.bottom, 18)
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// 面板里的动作行：顶部分隔线 + 47.2pt 行高（合计 48.2pt），图标 17pt，行内边距 16/12。
struct PaperMenuRow: View {
    let title: String
    let icon: PaperIconName
    var hint: String?
    var danger = false
    var disabled = false
    /// 无障碍标识符，直接挂在按钮上（不靠外层容器往下传播）。
    var identifier: String? = nil
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(TodoPalette.line).frame(height: 1)
            Button(action: action) {
                HStack(spacing: 10) {
                    PaperIcon(name: icon, size: 17)
                        .foregroundStyle(danger ? TodoPalette.danger : TodoPalette.muted)
                    PaperText(title, size: 14.5, color: danger ? TodoPalette.danger : TodoPalette.ink,
                              lineHeight: 23.2)
                    Spacer(minLength: 8)
                    if let hint {
                        PaperText(hint, size: 11, color: TodoPalette.muted, wraps: false, truncates: true)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .paperDisabled(disabled)
            .accessibilityLabel(hint.map { "\(title)，\($0)" } ?? title)
            .modifier(PaperOptionalIdentifier(identifier))
        }
    }
}

/// 只在有值时挂 `.accessibilityIdentifier`（没有值时保持视图不变）。
private struct PaperOptionalIdentifier: ViewModifier {
    let identifier: String?

    init(_ identifier: String?) { self.identifier = identifier }

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

/// 面板里的只读信息行（例如服务地址）。
struct PaperMenuInfoRow: View {
    let title: String
    let icon: PaperIconName
    let detail: String

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(TodoPalette.line).frame(height: 1)
            HStack(spacing: 10) {
                PaperIcon(name: icon, size: 17).foregroundStyle(TodoPalette.muted)
                PaperText(title, size: 14.5, color: TodoPalette.ink, lineHeight: 23.2)
                Spacer(minLength: 8)
                // 设计稿用 `text-overflow: ellipsis`（尾部省略）；PaperText 只实现尾部省略。
                PaperText(detail, size: 11, color: TodoPalette.muted, wraps: false, truncates: true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 短提示与左滑删除

/// 底部短提示：距底 84pt，居中，胶囊形，2.4 秒后自动消失，不拦截触摸。
struct ToastLayer: View {
    let model: TodoListModel

    var body: some View {
        if let toast = model.toast {
            // 设计稿 `.toast`：width max-content、max-width 88%（= 两侧各 24pt）、text-align center。
            PaperText(toast, size: 12, color: TodoPalette.paper, lineHeight: 16.8, alignment: .center)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(TodoPalette.ink, in: Capsule())
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .task(id: toast) {
                    do { try await Task.sleep(for: .milliseconds(2400)) } catch { return }
                    model.dismissToast(toast)
                }
        }
    }
}

/// 同一屏只允许一行处于左滑展开状态。
@MainActor @Observable
final class SwipeCoordinator {
    var open: String?
}

/// 左滑露出 64pt 的「删除」：通高、直角、浅红底。
/// 系统 swipeActions 固定圆角且宽度不可控，所以自绘；左滑手势与列表滚动并存。
struct SwipeReveal: ViewModifier {
    static let width: CGFloat = 64

    /// 一次拖拽的方向判定与横向位移；手势结束或被取消时自动复位。
    struct Drag: Equatable {
        /// 0 未判定，1 横向，2 纵向。
        var axis = 0
        var width: CGFloat = 0
    }

    let id: String
    let enabled: Bool
    let coordinator: SwipeCoordinator
    let press: BoardPressState
    /// 设计稿：面板里的行整体左移 64pt（`.swipe-row.is-revealed .row`）；详情页的事项只把右侧收窄 64pt（`.item`）。
    var narrows = false
    let action: () -> Void
    @GestureState private var drag = Drag()

    private var offset: CGFloat {
        guard enabled else { return 0 }
        let settled = press.revealed ? Self.width : 0
        guard drag.axis == 1 else { return -settled }
        return -min(Self.width, max(0, settled - drag.width))
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($drag) { value, state, _ in
                if state.axis == 0 {
                    guard abs(value.translation.width) > abs(value.translation.height) else {
                        state.axis = 2
                        return
                    }
                    state.axis = 1
                }
                guard state.axis == 1 else { return }
                state.width = value.translation.width
            }
    }

    func body(content: Content) -> some View {
        gestures(
            content
                // 设计稿：外框宽度不变；整体左移的行在行左缘被裁掉（`overflow: hidden`）。
                .modifier(SwipeRowShift(amount: -offset, narrows: narrows))
                .overlay(alignment: .trailing) {
                    // 静止时不画「删除」：行内容右侧是透明的，画了会从行尾透出来。
                    if enabled, press.revealed || drag.axis == 1 {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { press.revealed = false }
                            coordinator.open = nil
                            action()
                        } label: {
                            PaperText("删除", size: 15, color: TodoPalette.danger)
                                .frame(width: Self.width).frame(maxHeight: .infinity)
                                .background(TodoPalette.dangerFill)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("删除"))
                        .accessibilityHidden(!press.revealed)
                    }
                }
                .clipped()
                .onChange(of: coordinator.open) { _, open in
                    if open != id, press.revealed {
                        withAnimation(.easeOut(duration: 0.2)) { press.revealed = false }
                    }
                }
                .onChange(of: press.revealed) { _, revealed in
                    if !revealed, coordinator.open == id { coordinator.open = nil }
                }
                .onChange(of: drag) { old, new in
                    if new.axis == 1, old.axis != 1 {
                        // A swipe must never also open the long-press panel or fire the row tap.
                        press.swiping = true
                        press.suppressTap = true
                        press.armedAt = nil
                        if coordinator.open != id { coordinator.open = id }
                    } else if new.axis != 1, old.axis == 1 {
                        let settled = press.revealed ? Self.width : 0
                        let open = settled - old.width > Self.width / 2
                        withAnimation(.easeOut(duration: 0.2)) { press.revealed = open }
                        // 松手后的那次点按不算行点击。
                        DispatchQueue.main.async { press.endSwipe() }
                    }
                }
        )
    }

    @ViewBuilder
    private func gestures<V: View>(_ view: V) -> some View {
        if enabled {
            view.simultaneousGesture(gesture).accessibilityAction(named: Text("删除"), action)
        } else {
            view
        }
    }
}

/// 左滑时让出右侧的 64pt：`narrows` 时内容右侧收窄，否则内容整体左移。两种情况下外框宽度都不变。
private struct SwipeRowShift: ViewModifier {
    let amount: CGFloat
    let narrows: Bool

    func body(content: Content) -> some View {
        SwipeRowLayout(shift: narrows ? 0 : -amount, narrow: narrows ? amount : 0) { content }
    }
}

private struct SwipeRowLayout: Layout {
    var shift: CGFloat
    var narrow: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let width = proposal.width ?? child.sizeThatFits(.unspecified).width
        let size = child.sizeThatFits(ProposedViewSize(width: max(0, width - narrow), height: proposal.height))
        return CGSize(width: width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: CGPoint(x: bounds.minX + shift, y: bounds.minY), anchor: .topLeading,
                    proposal: ProposedViewSize(width: max(0, bounds.width - narrow), height: bounds.height))
    }
}
