import ImageIO
import PhotosUI
import SwiftUI

/// 设计稿 `.mini` 的内容宽度版本（个人资料页的「更换头像」）：
/// 文字左右各 6pt + 1pt 描边，最小高 44，圆角 10，纸色底，正文色 12.5pt/620。
private func compactMini(_ title: String) -> some View {
    PaperText(title, size: 12.5, weight: .semibold, color: TodoPalette.ink)
        .padding(.horizontal, 7).frame(minHeight: 44)
        .background(TodoPalette.paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TodoPalette.line, lineWidth: 1))
        .contentShape(Rectangle())
}

struct ProfileScreen: View {
    let model: TodoListModel
    @State private var original: Member
    @State private var name: String
    @State private var avatar: String?
    @State private var gender: String?
    @State private var photo: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var photoError: String?

    init(model: TodoListModel, profile: Member) {
        self.model = model
        _original = State(initialValue: profile)
        _name = State(initialValue: profile.name)
        _avatar = State(initialValue: profile.avatar)
        _gender = State(initialValue: profile.gender)
    }

    /// 设计稿 `.segment button`：12pt/620，内边距 2，未选中弱化色，选中纸面底 + 正文色，圆角 9，高 44。
    /// 宽度按 `.phone .segment button { flex: auto }`：内容宽 + 均分剩余，文字居中，选中底块铺满整项。
    private func genderOption(_ title: String, _ value: String?) -> some View {
        let selected = gender == value
        return Button { gender = value } label: {
            PaperText(title, size: 12, weight: .semibold, color: selected ? TodoPalette.ink : TodoPalette.muted,
                      alignment: .center, wraps: false)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? TodoPalette.surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .paperDisabled(model.busy || loadingPhoto)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿 `.profile-head`：上内边距 24、72pt 头像、间距 8、操作区、下内边距 16。
                VStack(spacing: 8) {
                    MemberAvatar(model: model, member: Member(id: original.id, name: name, avatar: avatar), size: 72)
                    HStack(spacing: 8) {
                        PhotosPicker(selection: $photo, matching: .images) {
                            compactMini("更换头像")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("更换头像"))
                        .paperDisabled(model.busy || loadingPhoto)
                        if avatar != nil {
                            Button { avatar = nil; photo = nil; photoError = nil } label: {
                                PaperText("移除头像", size: 12.5, weight: .semibold, color: TodoPalette.danger)
                                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("移除头像"))
                            .paperDisabled(model.busy || loadingPhoto)
                        }
                    }
                    if loadingPhoto { ProgressView() }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 24).padding(.bottom, 16)
                // 设计稿 `.group` 的上边框：1pt 分隔线贯穿内容区。
                Rectangle().fill(TodoPalette.line).frame(height: 1)
                // 设计稿 `.group`：上内边距 12、下内边距 4、块间距 8。
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        PaperText("昵称", size: 12, weight: .semibold, color: TodoPalette.muted, lineHeight: 19.2)
                        // PaperTextField 自带输入框外观（`.input`）；占位符和自动大写保持原样。
                        PaperTextField(text: $name, placeholder: "昵称", label: "昵称", textContentType: .name,
                                       autocapitalization: .never, autocorrectionDisabled: false)
                            .paperDisabled(model.busy)
                    }
                    PaperText("性别", size: 11.5, weight: .bold, color: TodoPalette.muted, lineHeight: 18.4, tracking: 0.69)
                    PaperFlexRow(spacing: 2) {
                        genderOption("未填写", nil)
                        genderOption("女", "female")
                        genderOption("男", "male")
                        if original.gender == "other" { genderOption("其他", "other") }
                    }
                    .padding(3)
                    .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                }
                .padding(.top, 12).padding(.bottom, 4)
                if let photoError {
                    PaperText(photoError, size: 11.5, color: TodoPalette.danger, lineHeight: 17.825).padding(.top, 8)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollContentBackground(.hidden).background(TodoPalette.paper)
        .paperNavigation(title: "个人资料",
                         left: [.textButton("取消", disabled: model.busy) { model.error = nil; model.sheet = nil }],
                         right: [.textButton("保存", disabled: model.busy || loadingPhoto || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                            Task { await model.saveProfile(original: original, name: name, avatar: avatar, gender: gender) }
                         }])
        .task(id: photo) {
            guard let photo else { return }
            loadingPhoto = true
            photoError = nil
            defer { if self.photo == photo { loadingPhoto = false } }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self),
                      let encoded = Self.encodeAvatar(data) else {
                    throw ServiceError(status: 0, message: "无法读取这张照片，请选择另一张")
                }
                guard !Task.isCancelled, self.photo == photo else { return }
                avatar = encoded
            } catch {
                guard !Task.isCancelled, self.photo == photo else { return }
                photoError = "无法读取这张照片，请选择另一张"
            }
        }
    }

    private static func encodeAvatar(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for size in [512, 256] {
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size
            ] as [CFString: Any]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
               let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.8),
               jpeg.count <= 256 * 1024 {
                return "data:image/jpeg;base64," + jpeg.base64EncodedString()
            }
        }
        return nil
    }
}

struct MemberProfileScreen: View {
    let model: TodoListModel
    let member: Member
    @Environment(\.dismiss) private var dismiss
    @State private var profile: Member?
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let profile {
                    // 设计稿 `.profile-head`：上内边距 24、72pt 头像、下内边距 16。
                    MemberAvatar(model: model, member: profile, size: 72)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24).padding(.bottom, 16)
                    // 设计稿 `.group` 的上边框：1pt 分隔线贯穿内容区。
                    Rectangle().fill(TodoPalette.line).frame(height: 1)
                    // 设计稿 `.group`：上内边距 12、两行 15pt 正文（行高 24）、行距 8、下内边距 4。
                    VStack(alignment: .leading, spacing: 8) {
                        PaperText("昵称：" + profile.readableName, size: 15, color: TodoPalette.ink, lineHeight: 24)
                        PaperText("性别：" + (["male": "男", "female": "女", "other": "其他"][profile.gender ?? ""] ?? "未填写"),
                                  size: 15, color: TodoPalette.ink, lineHeight: 24)
                    }
                    .padding(.top, 12).padding(.bottom, 4)
                } else if let failure {
                    PaperText(failure, size: 11.5, color: TodoPalette.muted, lineHeight: 17.825).padding(.top, 16)
                    Button { attempt += 1 } label: {
                        PaperText("重试", size: 12.5, weight: .semibold, color: TodoPalette.accent)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("重试"))
                } else {
                    ProgressView("正在读取成员资料").padding(.top, 16)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollContentBackground(.hidden).background(TodoPalette.paper)
        // 设计稿：成员资料页的返回是纯文字按钮（没有箭头）。
        .paperNavigation(title: "成员资料", restoresPopGesture: true,
                         left: [.textButton("返回") { dismiss() }])
        .task(id: attempt) {
            failure = nil
            do { profile = try await model.memberProfile(member.id) }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }
}
