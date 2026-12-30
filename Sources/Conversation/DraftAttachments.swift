import SwiftUI

struct DraftAttachments: View {
    let chat: ServerChat
    let preparing: Bool
    /// How many files come after the one that is being prepared.
    let waiting: Int
    let remove: (Int) -> Void
    let cancel: () -> Void

    var body: some View {
        let files = chat.fileDrafts
        if let progress = chat.uploadProgress {
            let several = (chat.pending?.moreImages?.count ?? 0) > 0
            ProgressView(value: progress) { Text(several ? "Uploading images…" : "Uploading file…").font(.caption) }.padding(8)
        } else {
            if let file = files.first, file.kind != "image" {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(file.name, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
                        Text(file.sharingNote).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                    Spacer(minLength: 0)
                    DismissButton(title: "Remove attachment") { cancel(); remove(0) }.disabled(chat.sending)
                }.padding(.top, 8).padding(.trailing, 4)
            } else if !files.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(files.enumerated()), id: \.offset) { index, file in
                            DraftImage(file: file, label: files.count > 1 ? "Image \(index + 1) of \(files.count), \(file.name)" : file.name)
                                .overlay(alignment: .topTrailing) {
                                    Button { remove(index) } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.6))
                                            .font(.title3).padding(4)
                                            .frame(minWidth: .smallButton, minHeight: .smallButton, alignment: .topTrailing)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain).disabled(chat.sending)
                                    .accessibilityLabel(files.count > 1 ? "Remove image \(index + 1)" : "Remove attachment")
                                    .help("Remove image")
                                }
                        }
                    }
                }
                .scrollIndicators(.never).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .clipShape(.rect(cornerRadius: 13))
                .padding(.top, 8).padding(.trailing, 11)
            }
            if preparing {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(waiting == 0 ? "Preparing file…" : "Preparing files…").font(.caption)
                    Spacer(minLength: 0)
                    Button(action: cancel) {
                        Text("Cancel").frame(minWidth: .smallButton, minHeight: .smallButton)
                            .contentShape(.rect)
                    }.buttonStyle(.borderless)
                }.padding(.trailing, 12).padding(.top, 4)
            }
        }
    }
}

private struct DraftImage: View {
    let file: Upload
    let label: String
    @State private var bitmap: CGImage?

    var body: some View {
        Group {
            if let bitmap {
                PhotoThumbnail(bitmap: bitmap, maxHeight: 92).frame(minWidth: 56)
            } else {
                Color.clear.frame(width: 92, height: 92)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + ". " + file.sharingNote)
        .help(file.name + " · " + file.sharingNote)
        .task(id: file.preview) { bitmap = AttachmentImport.bitmap(file.preview) }
    }
}

extension CGFloat {
    /// The least a small button takes, for a pointer or for a finger.
    #if os(macOS)
    static let smallButton: CGFloat = 28
    #else
    static let smallButton: CGFloat = 44
    #endif
}

struct DismissButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "xmark.circle.fill")
                .labelStyle(.iconOnly).font(.body).foregroundStyle(.secondary)
                .frame(minWidth: .smallButton, minHeight: .smallButton)
                .contentShape(.rect)
        }
        .buttonStyle(.plain).help(Text(title))
    }
}
