import AVKit
import SwiftUI

#if os(iOS)
    /// A call with the assistant. What you read is on one side and what you touch is on the other,
    /// so a propped iPhone Duo stands the captions up and lays the controls flat.
    struct MobileCallView: View {
        @Environment(Model.self) private var model
        @Environment(\.horizontalSizeClass) private var width

        var body: some View {
            NavigationStack {
                Group {
                    if width == .compact {
                        GeometryReader { proxy in
                            // A phone on its side has room for two columns and no room for two rows.
                            // Height can't tell: the keyboard makes an upright phone just as short.
                            let sideways = proxy.size.width > 500
                            let layout = sideways ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                            layout {
                                CallStage()
                                CallDeck(centered: sideways).layoutPriority(sideways ? 0 : 1)
                            }
                        }
                    } else {
                        ArrangementView { CallStage() } secondary: { CallDeck(centered: true) }
                            .arrangementViewStyle(.split)
                    }
                }
                .background { CallBackdrop() }
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .toolbar { CallToolbar() }
            }
            .modifier(MakesRoomForTyping())
            .tint(.white)
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled()
        }
    }

    /// The call in the conversation's place, next to the item it is about.
    struct CallPane: View {
        /// With the item above the call, the captions stand up with it and only the controls lie flat.
        var controlsOnly = false

        var body: some View {
            VStack(spacing: 0) {
                if !controlsOnly { CallStage() }
                CallDeck(centered: controlsOnly).layoutPriority(1)
            }
            .background { if controlsOnly { Color(uiColor: .systemBackground) } else { CallBackdrop() } }
            .modifier(MakesRoomForTyping())
            .transformEnvironment(\.colorScheme) { if !controlsOnly { $0 = .dark } }
        }
    }

    /// Pip's own color fills the screen, as a caller's does. It is lighter behind Pip, so the dark wings stay visible.
    private struct CallBackdrop: View {
        @Environment(Model.self) private var model
        var body: some View {
            let shade = model.plumage.stage
            LinearGradient(colors: [shade.mix(with: .white, by: 0.14), shade.mix(with: .black, by: 0.45)], startPoint: .top, endPoint: .bottom)
                .overlay {
                    RadialGradient(colors: [shade.mix(with: .white, by: 0.34), .clear], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 380)
                }
                .ignoresSafeArea()
        }
    }

    /// Pip and the newest caption, above an open item.
    struct CallCaptions: View {
        @Environment(\.dynamicTypeSize) private var type
        var body: some View { CallStage().frame(height: type.isAccessibilitySize ? 220 : 150) }
    }

    private struct MakesRoomForTyping: ViewModifier {
        @State private var typing = false
        func body(content: Content) -> some View {
            content.environment(\.typingInCall, typing)
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                    // A hardware keyboard only shows a short bar.
                    let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                    typing = (frame?.height ?? 0) > 150
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in typing = false }
        }
    }

    struct CallToolbar: ToolbarContent {
        @Environment(Model.self) private var model
        var body: some ToolbarContent {
            // A call that has ended only needs Done.
            if model.call.live?.closed != true {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Minimize call", systemImage: "chevron.down") { model.call.expanded = false }
                }
                if let live = model.call.live {
                    ToolbarItem(placement: .primaryAction) {
                        Menu("More", systemImage: "ellipsis") { CaptionsOnly(live: live) }
                    }
                }
            }
        }
    }

    /// What Pip sees. The camera's own view replaces the black once calls send video.
    private struct CallPicture: View {
        let corner: CGFloat
        var body: some View {
            Color.black
                .clipShape(.rect(cornerRadius: corner, style: .continuous))
                .accessibilityElement().accessibilityLabel("Your camera")
        }
    }

    private struct CaptionRoom: Equatable {
        let content, container: CGFloat
        let atEnd: Bool
    }

    private struct CallStage: View {
        @Environment(Model.self) private var model
        @Environment(\.dynamicTypeSize) private var type
        @Environment(\.typingInCall) private var typing
        @State private var position = ScrollPosition()
        private var call: VoiceSession { model.call }

        var body: some View {
            GeometryReader { proxy in
                let video = call.live?.videoOn == true
                // Below this the caption would cover the picture, so it becomes a tile beside Pip.
                let filled = video && proxy.size.height >= (type.isAccessibilitySize ? 380 : 200)
                let short = proxy.size.height < 300 || proxy.size.width < 340
                let large = proxy.size.width > 420 && proxy.size.height > 360 && !type.isAccessibilitySize
                // Without anything to answer, Pip is the call. A question makes Pip step aside.
                let question = call.live?.closed == true ? nil : model.server.flatMap(CallQuestion.question)
                // A card needs the space as much as a question does.
                let aside = question != nil || call.live?.closed != true && model.server?.showsCallCard(call.live) == true
                let said = typing && proxy.size.height < 110 ? [] : captioned(besides: question?.title)
                // Beside a card, only the exchange it belongs to.
                let earlier = question == nil && aside ? model.server?.callCards.dropLast().first { $0.id == call.live?.pickedCard }?.plainWords : nil
                let segments = earlier.map { [LiveConversation.Segment(owner: false, text: $0, start: 0, end: 0)] } ?? (aside ? Array(said.suffix(2)) : said)
                if filled {
                    picture(segments.last)
                } else if !aside && !video && !short && !typing && !type.isAccessibilitySize && proxy.size.height > 380 {
                    face(segments, in: proxy.size)
                } else {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            identity(size: min(short || aside ? 72 : 150, proxy.size.height * (segments.isEmpty ? 0.4 : 0.26)), short: short || aside)
                            if video {
                                CallPicture(corner: 12).frame(width: 84, height: 64).padding(.trailing, 20)
                            }
                        }
                        if !segments.isEmpty {
                            captions(segments, large: large)
                        }
                    }
                    .padding(.top, 8)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: segments.isEmpty ? .center : .top)
                }
            }
            // The controls take what they need. This much always stays readable.
            .frame(minHeight: typing ? 60 : type.isAccessibilitySize ? 220 : 150)
        }

        /// The timer over a large name, then Pip, as big as the space allows. The newest words stay just above the controls.
        private func face(_ segments: [LiveConversation.Segment], in size: CGSize) -> some View {
            VStack(spacing: 0) {
                title(center: true)
                Companion(palette: model.plumage, custom: model.photo, state: call.indicator,
                          size: min(size.width * 0.86, size.height * 0.56, 400), inCall: true)
                    .frame(maxHeight: .infinity)
                if !segments.isEmpty {
                    captions(segments, large: false, centered: true).frame(height: min(120, size.height * 0.21))
                }
            }
            .frame(width: size.width, height: size.height)
        }

        /// Once Pip has asked, the question beside its answers is enough.
        private func captioned(besides prompt: String?) -> [LiveConversation.Segment] {
            let all = call.live?.segments ?? []
            func plain(_ text: String) -> String {
                text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            }
            guard let prompt, let last = all.last, !last.owner, call.live?.speaking != true, plain(last.text).hasSuffix(plain(prompt)) else { return all }
            return all.dropLast()
        }

        private func title(center: Bool) -> some View {
            VStack(alignment: center ? .center : .leading, spacing: 2) {
                if let start = call.timerStart {
                    Text(start, style: .timer).monospacedDigit().font(center ? .title3 : .subheadline).foregroundStyle(.secondary)
                }
                Text(verbatim: call.title).font((center ? Font.largeTitle : .title2).bold()).lineLimit(1).accessibilityAddTraits(.isHeader)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { status }
                    VStack(alignment: center ? .center : .leading, spacing: 2) { status }
                }
                .font(center ? .body : .subheadline).foregroundStyle(.secondary).multilineTextAlignment(center ? .center : .leading)
            }
        }

        private func captions(_ segments: [LiveConversation.Segment], large: Bool, centered: Bool = false) -> some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(segments.enumerated(), id: \.offset) { index, segment in
                        let latest = index >= segments.count - 1
                        let words = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if centered && latest {
                            Text(verbatim: segment.owner ? "You" : model.name).font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.bottom, -10).accessibilityHidden(true)
                        }
                        Text(verbatim: words)
                            .font(centered ? (latest ? Font.title3.weight(.medium) : .callout) : latest ? (large ? Font.largeTitle : .title2).weight(.semibold) : large ? .title2 : .title3)
                            .multilineTextAlignment(centered ? .center : .leading)
                            .foregroundStyle(segment.owner || !latest ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                            .accessibilityLabel("\(segment.owner ? "You" : model.name): \(words)")
                    }
                }
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .padding(.horizontal, 24).padding(.vertical, 12)
            }
            // Captions start under Pip and follow the newest line once they fill the space.
            .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
            .scrollPosition($position)
            // The newest line stays in view, also after folding, rotating or a new question.
            // Someone who scrolled back to read keeps their place.
            .onScrollGeometryChange(for: CaptionRoom.self) {
                CaptionRoom(content: $0.contentSize.height, container: $0.containerSize.height,
                            atEnd: $0.visibleRect.maxY >= $0.contentSize.height - 30)
            } action: { old, new in
                if old.atEnd && (old.container != new.container || old.content != new.content) {
                    position.scrollTo(edge: .bottom)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityElement(children: .contain).accessibilityLabel("Transcript")
            // Earlier captions fade out instead of being cut through a line.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    Color.black
                }
            }
        }

        /// Like a FaceTime call: the picture fills the space and the other one, here Pip, sits in the corner.
        private func picture(_ latest: LiveConversation.Segment?) -> some View {
            CallPicture(corner: 28)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 8) {
                        if let start = call.timerStart { Text(start, style: .timer).monospacedDigit() }
                        status
                    }
                        .font(.subheadline).padding(.horizontal, 14).padding(.vertical, 8)
                        .glassEffect(in: .capsule).padding(12)
                }
                .overlay(alignment: .topTrailing) {
                    Button("Flip camera", systemImage: "arrow.triangle.2.circlepath.camera") { call.live?.flipCamera() }
                        .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).padding(12)
                }
                .overlay(alignment: .bottom) {
                    HStack(alignment: .bottom, spacing: 6) {
                        Companion(palette: model.plumage, custom: model.photo, state: call.indicator, size: 54, inCall: true)
                            .padding(5).background(.thickMaterial, in: .rect(cornerRadius: 18, style: .continuous))
                        if let latest {
                            let words = latest.text.trimmingCharacters(in: .whitespacesAndNewlines)
                            ScrollView {
                                Text(verbatim: words).font(.title3.weight(latest.owner ? .regular : .semibold))
                                    .foregroundStyle(latest.owner ? .secondary : .primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityLabel("\(latest.owner ? "You" : model.name): \(words)")
                            }
                            .defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize)
                            .frame(maxHeight: type.isAccessibilitySize ? 190 : 100).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(.thickMaterial, in: .rect(cornerRadius: 20, style: .continuous))
                        }
                    }
                    .frame(maxWidth: 560).padding(12)
                }
                .padding(8)
        }

        private func identity(size: CGFloat, short: Bool) -> some View {
            let layout = short ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 6))
            return layout {
                Companion(palette: model.plumage, custom: model.photo, state: call.indicator, size: max(44, size), inCall: true)
                title(center: !short)
            }
            .padding(.horizontal, 24)
        }

        @ViewBuilder private var status: some View {
            let doing = call.doing
            if call.live?.connected == true {
                // Show the microphone state first.
                // Orange, like the system's own microphone indicator.
                Label { Text(doing) } icon: {
                    Image(systemName: call.micOn ? "microphone.fill" : "microphone.slash.fill")
                        .foregroundStyle(call.micOn ? .orange : .primary)
                }
                    .labelStyle(.titleAndIcon).labelIconToTitleSpacing(4)
                    .fontWeight(.semibold).foregroundStyle(.primary)
                    .accessibilityLabel("\(doing), microphone \(call.micOn ? "on" : "off")")
                if call.live?.captionsOnly == true { Text("Captions only") }
            } else {
                Text(doing)
            }
        }
    }

    private struct CallDeck: View {
        var centered = false
        @Environment(Model.self) private var model
        @Environment(\.typingInCall) private var typing
        @State private var cancellation: LiveCall.Cancellation?
        @State private var extrasHeight: CGFloat = 0
        @State private var side: CGFloat = 60
        @State private var output = AudioOutput()
        @State private var position = ScrollPosition()
        private var call: VoiceSession { model.call }
        private var chosen: Bool { model.server?.promptDrafts.values.contains { !$0.selected.isEmpty } == true }

        var body: some View {
            VStack(spacing: 0) {
                // One scroll view at every size. Swapping layouts would drop an answer that is being typed.
                ScrollView {
                    extras.frame(maxWidth: 560).padding(.horizontal, 20).padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { extrasHeight = $0 }
                }
                .defaultScrollAnchor(centered ? .center : .top, for: .alignment)
                .scrollPosition($position)
                // The answer field and Send come last. Keep them in view above the keyboard and after rotating.
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height - $0.containerSize.height } action: { _, hidden in
                    if (typing || chosen) && hidden > 0 { position.scrollTo(edge: .bottom) }
                }
                // A choice still has to be sent, so bring the Send button into view.
                .onChange(of: model.server?.promptDrafts.mapValues(\.selected)) { withAnimation { position.scrollTo(edge: .bottom) } }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
                .frame(maxHeight: centered ? nil : extrasHeight)
                Group {
                    if call.live?.closed == true {
                        Button { call.end(model) } label: { Text("Done").foregroundStyle(.black).frame(maxWidth: 280) }
                            .buttonStyle(.glassProminent).controlSize(.extraLarge)
                    } else {
                        controls
                    }
                }
                // A large Pip must not squeeze the names of the buttons.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, typing ? 8 : 20)
            }
            .frame(maxWidth: .infinity)
            .cancelWorkDialog($cancellation, live: call.live)
        }

        private var extras: some View {
            VStack(alignment: .leading, spacing: 14) {
                // Another call had the sound. It usually comes back by itself, and this is for when it doesn't.
                if call.live?.held == true, call.system?.canResume == true {
                    Button("Resume Call", systemImage: "play.fill") { call.system?.resume() }
                        .buttonStyle(.bordered).controlSize(.large).frame(maxWidth: .infinity)
                }
                if let problem = call.live?.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.callout)
                }
                if let chat = model.server, let live = call.live, !live.closed {
                    if !typing { CallCards(chat: chat, live: live) }
                    CallQuestion(chat: chat)
                }
                if let target = call.live?.cancellation, call.live?.connected == true {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(model.name) is working on this").font(.subheadline.weight(.medium))
                            Text("It continues in your chat after you hang up.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button("Cancel work", role: .destructive) { cancellation = target }.buttonStyle(.bordered)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private var controls: some View {
            GlassEffectContainer(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    labeled(output.name) {
                        // The system's list of speakers and headphones, under a symbol people know from phone calls.
                        AudioRoutes(output: output.name).frame(width: side, height: side)
                            .overlay { Image(systemName: output.symbol).font(.title2).dynamicTypeSize(...DynamicTypeSize.xxLarge).allowsHitTesting(false).accessibilityHidden(true) }
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
                        output = AudioOutput()
                    }
                    if LiveCall.sendsVideo {
                        let on = call.live?.videoOn == true
                        control(on ? "Stop video" : "Video", on ? "video.fill" : "video", on: false, live: on ? .green : nil) {
                            withAnimation(.snappy) { call.live?.setVideo(!on) }
                        }
                        .disabled(call.live?.connected != true)
                        .accessibilityHint("Turns your camera on or off. Doesn’t change your microphone.")
                    }
                    let muted = !call.micOn
                    control(muted ? "Unmute" : "Mute", muted ? "microphone.slash.fill" : "microphone.fill", on: muted) { call.live?.toggleMic() }
                        .disabled(call.live?.canToggleMic != true)
                    control("End", "phone.down.fill", on: false, tint: .red, spoken: "End call") { call.end(model) }
                }
                // The controls still fit a narrow half, at no less than 44 points each.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    side = min(60, max(44, width / (LiveCall.sendsVideo ? 4 : 3) - 6))
                }
            }
        }

        private func control(_ title: String, _ symbol: String, on: Bool, tint: Color? = nil, live: Color? = nil, spoken: String? = nil,
                             action: @escaping () -> Void) -> some View {
            Button(action: action) {
                labeled(title) {
                    Image(systemName: symbol).font(.title2).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(tint != nil ? Color.white : on ? Color(uiColor: .systemBackground) : live ?? .primary)
                        .frame(width: side, height: side).accessibilityHidden(true)
                        .glassEffect((tint ?? (on ? .primary : nil)).map { .regular.tint($0).interactive() } ?? .regular.interactive(), in: .circle)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken ?? title)
            .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
        }

        private func labeled(_ title: String, @ViewBuilder content: () -> some View) -> some View {
            VStack(spacing: 6) {
                content()
                if !typing {
                    Text(title).font(.footnote).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Where Pip's voice comes out, named the way Phone names it.
    private struct AudioOutput {
        var name = "Speaker", symbol = "speaker.wave.2.fill"
        init() {
            guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return }
            switch port.portType {
            case .builtInSpeaker: break
            case .builtInReceiver: (name, symbol) = ("iPhone", "iphone")
            default: (name, symbol) = (port.portName, "headphones")
            }
        }
    }

    private struct AudioRoutes: UIViewRepresentable {
        let output: String
        func makeUIView(context: Context) -> AVRoutePickerView {
            let view = AVRoutePickerView()
            view.tintColor = .clear
            view.activeTintColor = .clear
            return view
        }
        func updateUIView(_ view: AVRoutePickerView, context: Context) {
            // The system calls its button AirPlay.
            for case let button as UIButton in view.subviews {
                button.accessibilityLabel = "Audio output"
                button.accessibilityValue = output
            }
        }
    }
#endif
