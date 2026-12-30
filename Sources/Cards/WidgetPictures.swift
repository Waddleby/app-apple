import QuickLook
import SwiftUI

/// Images the owner sent before. The chosen one is large and opens full screen.
struct WidgetPictures: View {
    let chat: ServerChat
    let title: String
    let pictures: [WidgetPicture]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked = 0
    @State private var failed = false
    @State private var enlarged: SharedFile?

    private var shown: WidgetPicture { pictures[min(picked, pictures.count - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if failed {
                VStack(spacing: 10) {
                    Label("Picture unavailable", systemImage: "photo").quietWords()
                    Button("Try again") { failed = false }.buttonStyle(CardButtonStyle())
                }
                .frame(maxWidth: .infinity).aspectRatio(3 / 2, contentMode: .fit).background(.quaternary.opacity(0.5))
            } else {
                Button { enlarged = shown.file } label: {
                    ServerPicture(chat: chat, file: shown.file, whole: true) { failed = !$0 }.aspectRatio(3 / 2, contentMode: .fit).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(shown.caption ?? title).accessibilityHint("Enlarges the picture").accessibilityAddTraits(.isImage)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let caption = shown.caption { Text(verbatim: caption).font(.subheadline.weight(.medium)) }
                if pictures.count > 1 { strip }
            }
            .padding(.horizontal, cardInset)
        }
        .modifier(EnlargesPicture(chat: chat, file: $enlarged))
        .onChange(of: picked) { failed = false }
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(pictures.enumerated(), id: \.offset) { index, item in
                    Button { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { picked = index } } label: {
                        ServerPicture(chat: chat, file: item.file).frame(width: 76, height: 56).clipShape(.rect(cornerRadius: 11))
                            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: 2.5).padding(-4).opacity(index == picked ? 1 : 0) }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Picture \(index + 1) of \(pictures.count)" + (item.caption.map { ", \($0)" } ?? ""))
                    .accessibilityAddTraits(index == picked ? .isSelected : [])
                }
            }
            .padding(4)
        }
        .scrollIndicators(.never).padding(-4)
    }
}

/// The server's copy of a picture.
struct ServerPicture: View {
    let chat: ServerChat
    let file: SharedFile
    /// Shows all of a portrait picture instead of cutting off its top.
    var whole = false
    /// Says when a picture arrived or couldn't be loaded, for a card that does something with it.
    var loaded: (Bool) -> Void = { _ in }
    @State private var bitmap: CGImage?
    @State private var failed = false

    var body: some View {
        Color.clear
            .overlay {
                if let bitmap {
                    Image(decorative: bitmap, scale: 1).resizable().aspectRatio(contentMode: whole && bitmap.height > bitmap.width ? .fit : .fill)
                } else if failed {
                    Image(systemName: "photo").font(.title3).foregroundStyle(.secondary).accessibilityHidden(true)
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .clipped()
            .task(id: file.id) {
                bitmap = nil
                failed = false
                let data = try? await chat.thumbnail(file)
                guard !Task.isCancelled else { return }
                bitmap = data.flatMap(AttachmentImport.bitmap)
                failed = bitmap == nil
                loaded(!failed)
            }
    }
}

/// Opens the server's copy of a picture full screen.
struct EnlargesPicture: ViewModifier {
    let chat: ServerChat
    @Binding var file: SharedFile?
    @State private var preview: URL?

    func body(content: Content) -> some View {
        content
            .task(id: file?.id) {
                guard let file, let data = try? await chat.thumbnail(file) else { return }
                let location = URL.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("jpg")
                guard (try? data.write(to: location, options: .atomic)) != nil else { return }
                preview = location
            }
            .quickLookPreview($preview)
            .onChange(of: preview) { old, new in
                if let old { try? FileManager.default.removeItem(at: old) }
                if new == nil { file = nil }
            }
    }
}
