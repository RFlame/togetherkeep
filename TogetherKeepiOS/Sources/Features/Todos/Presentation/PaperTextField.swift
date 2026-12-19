import SwiftUI
import UIKit

// 设计稿 `.input` 的输入框：最小高 42，内边距 8/11，1pt #DCD5C6 描边，圆角 10，14.5pt / 1.6。
// 正文基线在框顶下 25pt（1 描边 + 8 内边距 + floor(asc) = 16），占位符颜色 #757575（Chromium 默认），
// 光标色 = 正文色。
//
// 用法：`PaperTextField` 自带输入框外观（描边 / 圆角 / 底色 / 最小高 42），调用点不要再额外加描边或内边距。
// 焦点：SwiftUI 的 `.focused` 驱动不了自定义的 UIView，所以用 `isFocused: Binding<Bool>?` 双向绑定，
// 写法见 ios-papertext-usage.md。

private enum PaperInputMetrics {
    static let size: CGFloat = 14.5
    static let minHeight: CGFloat = 42
    static let border: CGFloat = 1
    static let paddingHorizontal: CGFloat = 11
    static let baselineFromTop: CGFloat = 25
    static let cornerRadius: CGFloat = 10
    static let placeholderColor = UIColor(red: 117 / 255, green: 117 / 255, blue: 117 / 255, alpha: 1)
}

/// 文字区域：top inset = 基线 − font.ascender（按绝对坐标吸附小数），左右各 11。
final class PaperInputTextField: UITextField {
    var baselineFromTop: CGFloat = PaperInputMetrics.baselineFromTop
    var horizontalInset: CGFloat = PaperInputMetrics.paddingHorizontal

    override func textRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }

    private func fieldRect(_ bounds: CGRect) -> CGRect {
        let font = self.font ?? PaperFont.uiFont(size: PaperInputMetrics.size)
        var baseline = baselineFromTop
        if window != nil {
            // 基线落在整数 pt 上（视图原点是小数时先吸附绝对坐标）
            let originY = convert(CGPoint.zero, to: nil).y
            baseline = (originY + baseline).rounded(.toNearestOrAwayFromZero) - originY
        }
        return CGRect(x: bounds.minX + horizontalInset,
                      y: bounds.minY + baseline - font.ascender,
                      width: max(0, bounds.width - horizontalInset * 2),
                      height: font.lineHeight)
    }
}

/// 输入框外观 + 文字框。文字框左右各缩进 1pt（描边），所以框内文字左右内边距正好是 11。
final class PaperInputBox: UIView {
    let field = PaperInputTextField()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = PaperInputMetrics.cornerRadius
        layer.borderWidth = PaperInputMetrics.border
        clipsToBounds = true
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.contentVerticalAlignment = .top
        field.font = PaperFont.uiFont(size: PaperInputMetrics.size)
        field.clearButtonMode = .never
        addSubview(field)
        applyAppearance()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (self: PaperInputBox, _: UITraitCollection) in
            self.applyAppearance()
            self.field.setNeedsLayout()
            self.field.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: PaperInputMetrics.minHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        field.frame = CGRect(x: PaperInputMetrics.border,
                             y: 0,
                             width: max(0, bounds.width - PaperInputMetrics.border * 2),
                             height: bounds.height)
    }

    func applyAppearance() {
        let traits = traitCollection
        backgroundColor = TodoPalette.uiPaper.resolvedColor(with: traits)
        layer.borderColor = TodoPalette.uiRim.resolvedColor(with: traits).cgColor
        let ink = TodoPalette.uiInk.resolvedColor(with: traits)
        field.textColor = ink
        field.tintColor = ink
    }
}

/// 首字母自动大写。SwiftUI 的 `TextInputAutocapitalization` 在 iOS 17 目标下不能比较，
/// 没法直接映射到 UIKit，所以用同名同义的四个 case 代替（调用点写法不变：`.never` / `.characters` / `.words` / `.sentences`）。
enum PaperAutocapitalization {
    case never, characters, words, sentences

    var uiType: UITextAutocapitalizationType {
        switch self {
        case .never: return .none
        case .characters: return .allCharacters
        case .words: return .words
        case .sentences: return .sentences
        }
    }
}

private struct PaperTextFieldRepresentable: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var label: String?
    var identifier: String?
    var isSecure: Bool
    var keyboardType: UIKeyboardType
    var textContentType: UITextContentType?
    var autocapitalization: PaperAutocapitalization
    var autocorrectionDisabled: Bool
    var isFocused: Binding<Bool>?
    var isEnabled: Bool
    var onSubmit: (() -> Void)?

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>?
        var onSubmit: (() -> Void)?

        init(text: Binding<String>, isFocused: Binding<Bool>?, onSubmit: (() -> Void)?) {
            self.text = text
            self.isFocused = isFocused
            self.onSubmit = onSubmit
        }

        @objc func editingChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            isFocused?.wrappedValue = true
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            isFocused?.wrappedValue = false
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            onSubmit?()
            textField.resignFirstResponder()
            return true
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: isFocused, onSubmit: onSubmit)
    }

    func makeUIView(context: Context) -> PaperInputBox {
        let box = PaperInputBox()
        box.field.delegate = context.coordinator
        box.field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        apply(to: box, coordinator: context.coordinator)
        return box
    }

    func updateUIView(_ uiView: PaperInputBox, context: Context) {
        context.coordinator.text = $text
        context.coordinator.isFocused = isFocused
        context.coordinator.onSubmit = onSubmit
        apply(to: uiView, coordinator: context.coordinator)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PaperInputBox, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 0
        return CGSize(width: width, height: PaperInputMetrics.minHeight)
    }

    private func apply(to box: PaperInputBox, coordinator: Coordinator) {
        let field = box.field
        box.applyAppearance()
        // 每次按键都会触发 updateUIView：只在取值变化时才写属性，避免重建键盘 / 重新触发自动填充。
        let font = PaperFont.uiFont(size: PaperInputMetrics.size)
        if field.font != font { field.font = font }
        if field.text != text { field.text = text }
        if field.attributedPlaceholder?.string != placeholder {
            field.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [
                .font: font,
                .foregroundColor: PaperInputMetrics.placeholderColor
            ])
        }
        if field.isSecureTextEntry != isSecure { field.isSecureTextEntry = isSecure }
        if field.keyboardType != keyboardType { field.keyboardType = keyboardType }
        if field.textContentType != textContentType { field.textContentType = textContentType }
        let autocapitalizationType = autocapitalization.uiType
        if field.autocapitalizationType != autocapitalizationType { field.autocapitalizationType = autocapitalizationType }
        let autocorrectionType: UITextAutocorrectionType = autocorrectionDisabled ? .no : .default
        if field.autocorrectionType != autocorrectionType { field.autocorrectionType = autocorrectionType }
        let spellCheckingType: UITextSpellCheckingType = autocorrectionDisabled ? .no : .default
        if field.spellCheckingType != spellCheckingType { field.spellCheckingType = spellCheckingType }
        let smartDashesType: UITextSmartDashesType = autocorrectionDisabled ? .no : .default
        if field.smartDashesType != smartDashesType { field.smartDashesType = smartDashesType }
        let smartQuotesType: UITextSmartQuotesType = autocorrectionDisabled ? .no : .default
        if field.smartQuotesType != smartQuotesType { field.smartQuotesType = smartQuotesType }
        if field.isUserInteractionEnabled != isEnabled { field.isUserInteractionEnabled = isEnabled }
        // 禁用态：除了外层的变淡，字段本身也要带「未启用」特征（UITextField 不会因为 isUserInteractionEnabled 自动加）。
        var traits = field.accessibilityTraits
        if isEnabled { traits.remove(.notEnabled) } else { traits.insert(.notEnabled) }
        if field.accessibilityTraits != traits { field.accessibilityTraits = traits }
        let accessibilityLabel = label ?? placeholder
        if field.accessibilityLabel != accessibilityLabel { field.accessibilityLabel = accessibilityLabel }
        if field.accessibilityIdentifier != identifier { field.accessibilityIdentifier = identifier }
        if let isFocused, isFocused.wrappedValue != field.isFirstResponder {
            if isFocused.wrappedValue {
                field.becomeFirstResponder()
            } else {
                field.resignFirstResponder()
            }
        }
    }
}

/// 设计稿 `.input`。自带描边 / 圆角 / 底色 / 最小高 42，调用点不要再额外加描边或内边距。
struct PaperTextField: View {
    @Binding var text: String
    var placeholder: String = ""
    /// 无障碍标签；nil 时用占位符。
    var label: String? = nil
    var identifier: String? = nil
    var isSecure: Bool = false
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType? = nil
    var autocapitalization: PaperAutocapitalization = .never
    var autocorrectionDisabled: Bool = true
    var isFocused: Binding<Bool>? = nil
    var onSubmit: (() -> Void)? = nil

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        PaperTextFieldRepresentable(text: $text,
                                    placeholder: placeholder,
                                    label: label,
                                    identifier: identifier,
                                    isSecure: isSecure,
                                    keyboardType: keyboardType,
                                    textContentType: textContentType,
                                    autocapitalization: autocapitalization,
                                    autocorrectionDisabled: autocorrectionDisabled,
                                    isFocused: isFocused,
                                    isEnabled: isEnabled,
                                    onSubmit: onSubmit)
    }
}
