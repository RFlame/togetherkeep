import ImageIO
import PhotosUI
import SwiftUI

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

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    MemberAvatar(model: model, member: Member(id: original.id, name: name, avatar: avatar), size: 80)
                    PhotosPicker("更换头像", selection: $photo, matching: .images)
                    if loadingPhoto { ProgressView() }
                    if avatar != nil {
                        Button("移除头像", role: .destructive) { avatar = nil; photo = nil; photoError = nil }
                            .disabled(loadingPhoto)
                    }
                }.buttonStyle(.borderless).frame(maxWidth: .infinity).padding(.vertical, 12)
                if let photoError { Text(photoError).foregroundStyle(.red) }
            }
            Section("个人资料") {
                TextField("昵称", text: $name).textContentType(.name).textInputAutocapitalization(.never)
                Picker("性别", selection: $gender) {
                    Text("未设置").tag(nil as String?)
                    Text("男").tag("male" as String?)
                    Text("女").tag("female" as String?)
                    Text("其他").tag("other" as String?)
                }
            }
        }
        .scrollContentBackground(.hidden).background(TodoPalette.paper)
        .disabled(model.busy)
        .navigationTitle("个人资料")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { model.error = nil; model.sheet = nil }.disabled(model.busy)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    Task { await model.saveProfile(original: original, name: name, avatar: avatar, gender: gender) }
                }
                .disabled(model.busy || loadingPhoto || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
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
    @State private var profile: Member?
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        Form {
            if let profile {
                MemberAvatar(model: model, member: profile, size: 80)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                LabeledContent("昵称", value: profile.readableName)
                LabeledContent("性别", value: ["male": "男", "female": "女", "other": "其他"][profile.gender ?? ""] ?? "未设置")
            } else if let failure {
                Text(failure)
                Button("重试") { attempt += 1 }
            } else {
                ProgressView("正在读取成员资料")
            }
        }
        .navigationTitle("成员资料").navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden).background(TodoPalette.paper)
        .task(id: attempt) {
            failure = nil
            do { profile = try await model.memberProfile(member.id) }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }
}
