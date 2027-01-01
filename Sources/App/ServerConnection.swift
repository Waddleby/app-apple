import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import VisionKit
import AVFoundation

private struct PairScanner: UIViewControllerRepresentable {
    let finish: (String?) -> Void

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var finish: ((String?) -> Void)?
        init(_ finish: @escaping (String?) -> Void) { self.finish = finish }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case let .barcode(barcode) in items {
                guard let code = barcode.payloadStringValue, code.hasPrefix("WB1|") else { continue }
                scanner.stopScanning()
                finish?(code)
                finish = nil
                return
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            finish?(nil)
            finish = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        Task { @MainActor [weak scanner] in
            guard let scanner, scanner.delegate != nil else { return }
            do { try scanner.startScanning() } catch { finish(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.delegate = nil
        scanner.stopScanning()
    }
}
#endif

struct ServerSetup: View {
    @Environment(Model.self) private var model

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Companion(palette: model.plumage, custom: model.photo, state: .idle, size: 80)
                    Text(model.restoreProblem == nil ? "Pair this device" : "Couldn’t restore your connection")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if model.restoreProblem == nil {
                        Text("In web settings, choose Pair device and copy the code.")
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
                .listRowBackground(Color.clear)
            }
            ChatConnection()
        }
        .formStyle(.grouped)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
        .withinDisplayRegion()
        #if os(iOS)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        #endif
    }
}

struct ChatConnection: View {
    @Environment(Model.self) private var model
    #if os(iOS)
    @State private var scanning = false
    @State private var cameraUnavailable = false
    @State private var requesting = false
    #endif
    @State private var setupCode = ""
    @State private var deviceName = ChatConnection.suggestedName
    private var platform: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        "Mac"
        #endif
    }
    /// iOS keeps the name someone gave their iPhone from apps and answers with "iPhone". The model says
    /// more, and the owner can type the name.
    private static var suggestedName: String {
        #if os(iOS)
        let device = UIDevice.current
        guard device.name == device.model else { return device.name }
        var system = utsname()
        uname(&system)
        let machine = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let code = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machine
        let type = UTType(tag: code, tagClass: UTTagClass(rawValue: "com.apple.device-model-code"), conformingTo: nil)
        // iOS 27 describes this one as "iPhone".
        if type?.identifier.hasPrefix("com.apple.iphone-duo") == true { return "iPhone Duo" }
        guard let model = type?.localizedDescription else { return device.model }
        return model
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }
    @State private var header = ""
    @State private var key = ""
    @State private var showsAccess = false
    @State private var saving = false
    @State private var connecting = false
    @State private var confirm = false
    @State private var problem: ChatError?

    var body: some View {
        Section {
            if let chat = model.server {
                LabeledContent("Server address") {
                    Text(verbatim: chat.account.origin.absoluteString)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                let transport = chat.live ? "Connected over WebSocket" : (chat.mode == nil ? "Connecting…" : "Using HTTP fallback")
                LabeledContent("Main Chat", value: chat.readProblem == nil ? transport : "Connection interrupted")
                    .help(chat.readProblem?.localizedDescription ?? transport)
                if let error = chat.readProblem {
                    connectionError(error)
                    Button("Retry Connection") { Task { await chat.refresh() } }
                }
                accessFields(saved: chat.account.access) { access in
                    saving = true
                    Task {
                        defer { saving = false }
                        do { try await chat.use(access) } catch { problem = error as? ChatError ?? .keychain }
                    }
                }
                .onAppear { if chat.readProblem == .blocked { showsAccess = true } }
                Button("Disconnect…", role: .destructive) { confirm = true }.disabled(chat.sending || chat.savingMemory || chat.changingWork)
            } else if let error = model.restoreProblem {
                connectionError(error)
                Button("Try Again") { model.restoreConnection() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Button("Forget connection…", role: .destructive) { confirm = true }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    #if os(iOS)
                    if DataScannerViewController.isSupported {
                        Button {
                            requesting = true
                            Task { @MainActor in
                                defer { requesting = false }
                                guard await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable else {
                                    cameraUnavailable = true
                                    return
                                }
                                if !connecting && model.server == nil { scanning = true }
                            }
                        } label: {
                            Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(connecting || requesting)
                        .alert("Camera unavailable", isPresented: $cameraUnavailable) {
                            Button("OK") {}
                        } message: { Text("Allow the camera in Settings, or paste the code below.") }
                        .sheet(isPresented: $scanning) {
                            NavigationStack {
                                PairScanner { result in
                                    scanning = false
                                    guard let result else { cameraUnavailable = true; return }
                                    do {
                                        _ = try ChatAPI.setupDestination(result)
                                        setupCode = result
                                        problem = nil
                                    } catch { problem = error as? ChatError ?? .setupCode }
                                }
                                .navigationTitle("Scan setup code")
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } }
                                }
                            }
                        }
                    }
                    #endif
                    SecureField("Setup code", text: $setupCode, prompt: Text("Paste setup code"))
                        .softField()
                        .controlSize(.large)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { if !setupCode.isEmpty && !connecting { connecting = true } }
                        .onChange(of: setupCode) { problem = nil }
                        .disabled(connecting)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    if let destination = try? ChatAPI.setupDestination(setupCode) {
                        Label(destination.url.absoluteString, systemImage: "server.rack")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                TextField("Device name", text: $deviceName, prompt: Text(platform))
                    .disabled(connecting)
                accessFields().disabled(connecting)
                Button { connecting = true } label: {
                    HStack {
                        if connecting { ProgressView().controlSize(.small).accessibilityHidden(true) }
                        Text(connecting ? "Connecting…" : "Connect")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(setupCode.isEmpty || connecting)
            }
            if let problem {
                if problem == model.restoreProblem {
                    Text("Couldn’t forget the connection.").fontWeight(.medium)
                } else {
                    connectionError(problem)
                }
            }
        } footer: {
            if model.server == nil && model.restoreProblem == nil {
                Text("The device name appears in web settings. The access key stays in your Keychain.")
            } else {
                Text("The access key stays in your Keychain.")
            }
        }
        .task(id: connecting) {
            guard connecting else { return }
            defer { connecting = false }
            problem = nil
            do {
                let access = header.isEmpty && key.isEmpty ? nil : try AccessHeader(name: header, value: key)
                model.server = try await ServerChat.connect(code: setupCode, platform: platform, name: deviceName, access: access)
                (setupCode, header, key, showsAccess) = ("", "", "", false)
            } catch {
                if !Task.isCancelled { problem = error as? ChatError ?? .unavailable }
                if problem == .blocked || problem == .accessHeader { showsAccess = true }
            }
        }
        .confirmationDialog(
            model.restoreProblem == nil ? "Disconnect from this server?" : "Forget this connection?",
            isPresented: $confirm, titleVisibility: .visible
        ) {
            Button("Forget connection", role: .destructive) {
                #if os(macOS)
                model.meetingNotes.askToDisconnect(forget)
                #else
                forget()
                #endif
            }
        } message: {
            Text("You’ll need a new code to reconnect. Drafts stay on this device.")
        }
    }

    /// The key for a proxy in front of the server. The saved one is never shown, only its name.
    private func accessFields(saved: AccessHeader? = nil, save: ((AccessHeader?) -> Void)? = nil) -> some View {
        DisclosureGroup(isExpanded: $showsAccess) {
            Text("Only if a proxy in front of your server, such as NetBird, asks apps for a key.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Header name", text: $header, prompt: Text(verbatim: "X-Access-Key"))
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            SecureField("Header value", text: $key, prompt: Text("Paste the key"))
            if let save {
                HStack {
                    Button("Save") {
                        problem = nil
                        do {
                            save(try AccessHeader(name: header, value: key))
                            key = ""
                        } catch { problem = error as? ChatError }
                    }
                    .disabled(header.isEmpty || key.isEmpty)
                    if saved != nil {
                        Button("Remove", role: .destructive) {
                            problem = nil
                            save(nil)
                            (header, key) = ("", "")
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(saving)
            }
        } label: {
            LabeledContent("Access header") { Text(verbatim: saved?.name ?? "") }
        }
        .onAppear { if header.isEmpty { header = saved?.name ?? "" } }
    }

    private func forget() {
        do {
            if let chat = model.server {
                guard !chat.sending, !chat.savingMemory, !chat.changingWork else { return }
            }
            if let chat = model.server, chat.pushEnabled {
                Task { try? await chat.api.registerPush(device: chat.account.id, token: "", quiet: false) }
            }
            model.server?.forgetSaved()
            RecentMessages.wipe()
            try ChatAccount.forget()
            model.deviceContext?.forget()
            model.server = nil
            model.restoreProblem = nil
            problem = nil
        } catch {
            problem = error as? ChatError ?? .keychain
        }
    }

    private func connectionError(_ error: ChatError) -> some View {
        Label {
            Text(error.localizedDescription).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }
}
