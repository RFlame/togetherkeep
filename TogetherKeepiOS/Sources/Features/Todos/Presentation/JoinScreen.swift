import SwiftUI

/// 「用邀请码加入」：输入或扫码回填邀请码，点「查看邀请」核对范围，本人确认后才加入。
struct JoinScreen: View {
    let model: TodoListModel
    @State private var value = ""
    /// 相机不可用等本地提示；与 model.error 一样显示在页面顶部的横幅里。
    @State private var notice: String?
    @State private var scanning = false
    @State private var focused = false

    private var banner: String? { notice ?? model.error }
    private var disabled: Bool { value.isEmpty || model.busy }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 顶部提示条用共享的 PaperBanner（设计稿 `.phone .banner`：ⓘ 18pt + 15pt/24 文案，圆角 10）。
                if let banner { PaperBanner(message: banner) }
                // 设计稿 `.group` 的上边框算在分组框内：有提示条时，提示条下面是 1pt 分隔线，再是 12pt 上内边距。
                if banner != nil { Rectangle().fill(TodoPalette.line).frame(height: 1) }
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("邀请码", size: 11.5, weight: .bold, color: TodoPalette.muted, lineHeight: 18.4, tracking: 0.69)
                    VStack(alignment: .leading, spacing: 6) {
                        PaperText("输入收到的邀请码", size: 12, weight: .semibold, color: TodoPalette.muted, lineHeight: 19.2)
                        // 设计稿的占位文字是 #757575（深浅两套主题同色），PaperTextField 自带这个颜色和 `.input` 的外观。
                        PaperTextField(text: $value, placeholder: "例如 8A0C2D6E74F190B3", label: "邀请码",
                                       autocapitalization: .characters, autocorrectionDisabled: true,
                                       isFocused: $focused)
                            .onChange(of: value) { _, newValue in
                                let cleaned = newValue.filter { !$0.isWhitespace }.uppercased()
                                if cleaned != newValue { value = cleaned }
                                notice = nil
                                model.error = nil
                            }
                    }
                    Button {
                        focused = false
                        notice = nil
                        model.error = nil
                        scanning = true
                    } label: {
                        HStack(spacing: 5) {
                            PaperIcon(name: .camera, size: 14)
                            PaperText("扫描邀请二维码", size: 12.5, weight: .semibold, color: TodoPalette.ink)
                        }
                        .foregroundStyle(TodoPalette.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(TodoPalette.paper, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TodoPalette.line, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("扫描邀请二维码"))
                    .paperDisabled(model.busy)
                    PaperText("扫码识别成功后自动回填邀请码，点「查看邀请」核对范围，本人确认后才加入。相机不可用时仍可手动输入。",
                              size: 11.5, color: TodoPalette.muted, lineHeight: 17.825)
                }
                .padding(.top, 12).padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                // 设计稿 `.callout`：通栏（370pt），1pt 描边算在框内，内边距 11/13，线性 ⓘ 16pt。
                HStack(alignment: .top, spacing: 10) {
                    PaperIcon(name: .info, size: 16).foregroundStyle(TodoPalette.accent)
                        .frame(width: 16, height: 16).padding(.top, 2)
                    PaperText("已使用、已过期或不属于 TogetherKeep 的邀请码由服务端拒绝，并给出「邀请码无效或已过期」提示。",
                              size: 12.5, color: TodoPalette.muted, lineHeight: 20)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12).padding(.horizontal, 14)
                .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TodoPalette.line, lineWidth: 1))
                .padding(.top, 6)
            }
            .padding(.horizontal, 16)
        }
        .background(TodoPalette.paper)
        .scrollDismissesKeyboard(.interactively)
        .paperNavigation(title: "加入协作",
                         left: [.textButton("取消", disabled: model.busy) { model.error = nil; model.sheet = nil }],
                         right: [.textButton("查看邀请", disabled: disabled) {
                            focused = false
                            notice = nil
                            Task { await model.previewInvite(value) }
                         }])
        .navigationDestination(isPresented: Binding(get: { model.invitePreview != nil }, set: { if !$0 { model.dismissPreview() } })) {
            if let preview = model.invitePreview { InvitePreviewScreen(model: model, preview: preview) }
        }
        .fullScreenCover(isPresented: $scanning) {
            InviteScanner(onUnavailable: { message in
                notice = message
                scanning = false
            }) { code in
                value = code
                scanning = false
                model.showToast("已识别邀请码，请核对共享范围")
            }
        }
    }
}

/// 邀请码预览页：复用「确认邀请」版面；返回加入页时保留输入、不带横幅。
struct InvitePreviewScreen: View {
    let model: TodoListModel
    let preview: InvitePreview

    var body: some View {
        InvitationConfirmPage(title: preview.todo.title, inviter: preview.inviter.readableName, expiresAt: preview.expiresAt,
                              busy: model.busy, back: { model.dismissPreview() },
                              decline: { model.declinePreview() },
                              accept: { Task { await model.joinPreviewed() } })
    }
}
