import ImageIO
import PhotosUI
import SwiftUI

struct ProfileAvatar: View {
    let value: String?
    let size: CGFloat

    var body: some View {
        Group {
            if let value, let separator = value.firstIndex(of: ","),
               let data = Data(base64Encoded: String(value[value.index(after: separator)...])),
               let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle").resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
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

    var body: some View {
        Form {
            Section("头像") {
                HStack {
                    ProfileAvatar(value: avatar, size: 52)
                    PhotosPicker("选择照片", selection: $photo, matching: .images)
                    if loadingPhoto { ProgressView() }
                }
                if avatar != nil {
                    Button("移除头像", role: .destructive) { avatar = nil; photo = nil; photoError = nil }
                        .disabled(loadingPhoto)
                }
                if let photoError { Text(photoError).foregroundStyle(.red) }
            }
            Section("个人资料") {
                TextField("姓名", text: $name).textContentType(.name).textInputAutocapitalization(.never)
                Picker("性别", selection: $gender) {
                    Text("未设置").tag(nil as String?)
                    Text("男").tag("male" as String?)
                    Text("女").tag("female" as String?)
                    Text("其他").tag("other" as String?)
                }
            }
        }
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
