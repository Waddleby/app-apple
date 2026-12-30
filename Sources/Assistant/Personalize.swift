import ImageIO
import PhotosUI
import SwiftUI

struct Personalize: View {
    @Environment(Model.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var initial: AssistantIdentity?
    @State private var ready = false
    @State private var name = ""
    @State private var palette: Plumage = .lake
    @State private var hex = ""
    @Environment(\.self) private var environment
    @State private var photoData: Data?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var photoError = false
    @State private var sample: GestureStateName = .idle
    @State private var saving = false
    @State private var problem: String?
    @ScaledMetric(relativeTo: .caption) private var choiceWidth: CGFloat = 58

    private var photo: Image? { Model.decodePhoto(photoData) }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var issue: String? {
        if model.readOnly { return model.server?.waiting("Reconnect to save changes.") ?? "Reconnect to save changes." }
        if ready && initial != model.server?.workspace?.identity { return "This profile changed on another device. Reopen it." }
        if ready && photo == nil && (!hex.hasPrefix("#") || Plumage(rawValue: hex) == nil) { return "Enter a color like #246BCE." }
        if cleanName.unicodeScalars.count > 48 { return "Choose a name up to 48 characters." }
        if cleanName.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "[]<>*_`"))) != nil {
            return "Use plain text for the name."
        }
        if initial?.rev == 0 { return "Finish setting up your assistant in web settings first." }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                portrait
                nameField
                if let message = issue ?? problem {
                    Text(verbatim: message).font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            .frame(maxWidth: 410)
            .frame(maxWidth: .infinity)
            .disabled(saving)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Edit Assistant").inlineTitle()
        .interactiveDismissDisabled(saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }.disabled(saving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!ready || saving || cleanName.isEmpty || issue != nil
                        || selectedPhoto != nil || model.server?.changingWork == true)
            }
        }
        .onAppear {
            guard !ready else { return }
            initial = model.server?.workspace?.identity
            name = model.name
            palette = model.plumage
            hex = palette.hex
            photoData = model.photoData
            ready = true
        }
        .task(id: selectedPhoto) {
            guard let selectedPhoto else { return }
            let data = try? await selectedPhoto.loadTransferable(type: Data.self)
            guard !Task.isCancelled, self.selectedPhoto == selectedPhoto else { return }
            self.selectedPhoto = nil
            guard let data, let thumbnail = Self.thumbnail(data) else {
                photoError = true
                return
            }
            photoData = thumbnail
        }
        .alert("Couldn’t open this photo", isPresented: $photoError) {
            Button("OK", role: .cancel) {}
        } message: { Text("Try choosing another photo.") }
    }

    private var nameField: some View {
        TextField("Assistant name", text: $name, prompt: Text("Name"))
            .softField().controlSize(.large)
            .multilineTextAlignment(.center).frame(maxWidth: 300)
    }

    private func save() {
        guard let server = model.server, !saving, issue == nil else { return }
        saving = true
        Task {
            defer { saving = false }
            if let initial {
                let result = await server.perform("set_identity", rev: initial.rev, title: cleanName,
                                                  status: palette.rawValue)
                guard model.server === server else { return }
                guard result != nil else {
                    problem = server.workProblem?.localizedDescription ?? "Couldn’t save. Try again."
                    server.workProblem = nil
                    return
                }
            } else {
                model.givenName = cleanName
                model.localPlumage = palette
            }
            model.photoData = photoData
            dismiss()
        }
    }

    private var colorControls: some View {
        HStack {
            ColorPicker("Bird color", selection: Binding(get: {
                (Plumage(rawValue: palette.hex) ?? palette).colors.0
            }, set: { color in
                let rgb = color.resolve(in: environment)
                func byte(_ x: Float) -> Int { Int((max(0, min(1, x)) * 255).rounded()) }
                hex = String(format: "#%02X%02X%02X", byte(rgb.red), byte(rgb.green), byte(rgb.blue))
            }), supportsOpacity: false)
            TextField("Hex color", text: $hex)
                .font(.system(.body, design: .monospaced))
                .softField()
                .frame(width: 100)
        }
        .fixedSize()
        .onChange(of: hex) {
            if hex != palette.hex, let custom = Plumage(rawValue: hex), case .custom = custom {
                palette = custom
            }
        }
    }

    private var portrait: some View {
        VStack(spacing: 12) {
            Companion(palette: palette, custom: photo, state: sample, size: 104)
                .overlay(alignment: .bottomTrailing) {
                    Menu {
                        previewPicker.pickerStyle(.inline)
                    } label: {
                        Image(systemName: "chevron.down.circle.fill").font(.title2)
                            .symbolRenderingMode(.hierarchical)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Preview expression")
                    .accessibilityValue(sample.rawValue)
                    .help("Preview expression")
                }
            // Each half fits one or two choices, so Photo never wraps onto a row by itself.
            let column = GridItem(.adaptive(minimum: max(56, choiceWidth)), spacing: 8)
            LazyVGrid(columns: [column, column], spacing: 12) {
                ForEach(Plumage.presets, id: \.self) { style in
                    let selected = palette == style && photo == nil
                    Button {
                        selectedPhoto = nil
                        photoData = nil
                        palette = style
                        hex = style.hex
                    } label: {
                        choice(style.rawValue, selected: selected) {
                            Companion(palette: style, size: 46, frozen: true)
                        }
                    }
                    .accessibilityLabel(style.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                let photoChoice = choice("Photo", selected: photo != nil) {
                    if selectedPhoto != nil {
                        ProgressView().controlSize(.small)
                    } else if let photo = photo {
                        photo.resizable().scaledToFill()
                            .frame(width: 42, height: 42).clipShape(.circle)
                    } else {
                        Image(systemName: "photo").resizable().scaledToFit()
                            .frame(width: 24, height: 24).foregroundStyle(.secondary)
                    }
                }
                Button { showPhotos = true } label: { photoChoice }
                    .photosPicker(isPresented: $showPhotos, selection: $selectedPhoto, matching: .images)
                    .accessibilityLabel(photo == nil ? "Choose photo" : "Change photo")
                    .accessibilityValue(selectedPhoto == nil ? "" : "Loading photo")
                    .accessibilityAddTraits(photo == nil ? [] : .isSelected)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 300)
            if photo == nil { colorControls }
        }
        .frame(maxWidth: .infinity)
    }

    private var previewPicker: some View {
        Picker("Preview", selection: $sample) {
            ForEach(GestureStateName.allCases, id: \.self) { Text($0.rawValue) }
        }
    }

    private func choice<Content: View>(
        _ title: String, selected: Bool, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 4) {
            content()
                .frame(width: 52, height: 52)
                .background(.quaternary.opacity(0.5), in: .circle)
                .overlay {
                    if selected {
                        Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
            Text(title)
                .font(.caption)
                .fontWeight(selected ? .semibold : .regular)
                .foregroundStyle(selected ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private static func thumbnail(_ data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 384,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        #if os(iOS)
            return UIImage(cgImage: image).pngData()
        #else
            return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        #endif
    }
}
