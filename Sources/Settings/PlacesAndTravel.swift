import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct PlacesAndTravel: View {
    let chat: ServerChat
    @State private var profiles: [TravelPage.Profile] = []
    @State private var id = ""
    @State private var place = ""
    @State private var from = ""
    @State private var to = ""
    @State private var arrival = Date.now.addingTimeInterval(7200)
    @State private var result: TravelPage.Snapshot?
    @State private var issue: String?
    @State private var busy = false
    @State private var importing = false
    @State private var pendingText: String?
    @State private var clear = false
    private var selected: TravelPage.Profile? { profiles.first { $0.id == id } }

    var body: some View {
        Form {
            if profiles.isEmpty && !busy {
                Section { Text("Add SBB, Weather, Maps or Public holidays in web settings.") }
            }
            if let selected {
                Section {
                    Picker("Profile", selection: $id) {
                        ForEach(profiles) { item in
                            Text("\(item.name) · \(item.service)").tag(item.id)
                        }
                    }
                    .onChange(of: id) { reset() }
                    questions(for: selected)
                }
                if selected.service == "sbb" { journeys(selected) }
                if let result { answer(result, for: selected) }
            }
            if busy { ProgressView() }
            if let issue { Text(issue).foregroundStyle(.secondary) }
            action("Refresh profiles", "profiles")
        }
        .formStyle(.grouped)
        .navigationTitle("Places & Travel").inlineTitle()
        .disabled(busy)
        .task { await request("profiles") }
        .confirmationDialog("Clear all manual ticket imports?", isPresented: $clear) {
            Button("Clear imports", role: .destructive) { Task { await request("clear") } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .plainText]) { file in
            guard case let .success(url) = file else { return }
            Task { await preview(url) }
        }
    }

    @ViewBuilder private func questions(for profile: TravelPage.Profile) -> some View {
        switch profile.service {
        case "sbb":
            TextField("From", text: $from)
            TextField("To", text: $to)
            DatePicker("Arrive by", selection: $arrival, in: Date.now...)
            action("Find connections", "find_journeys", args: ["origin": from, "destination": to, "arriveBy": arrival.ISO8601Format()])
                .disabled(from.isEmpty || to.isEmpty)
        case "weather":
            action("Check forecast", "get_forecast")
        case "maps":
            TextField("Swiss address, town or station", text: $place)
            action("Look up place", "resolve_place", args: ["query": place]).disabled(place.isEmpty)
            if profile.savedRoute == true {
                action("Check saved route", "calculate_route")
            } else {
                Text("For routes, add a destination and an openrouteservice key in web settings.")
            }
        case "holidays":
            action("Upcoming holidays", "list_holidays")
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func journeys(_ profile: TravelPage.Profile) -> some View {
        if let trip = profile.watch {
            Section("Watched journey") {
                JourneySummary(trip: trip)
                action("Check journey", "check_journeys")
                action("Stop watching", "stop")
            }
        }
        Section {
            action("Show tickets", "list_tickets")
            Button("Import PDF itinerary or text receipt") { importing = true }
            Button("Clear manual imports", role: .destructive) { clear = true }
        } footer: {
            Text("Only the text goes to your server.")
        }
    }

    private func answer(_ result: TravelPage.Snapshot, for profile: TravelPage.Profile) -> some View {
        Section {
            ForEach((result.facts ?? []).filter { !$0.key.hasPrefix("ticket:") }, id: \.key) { item in
                Text(verbatim: item.text)
            }
            ForEach((result.places ?? []).enumerated(), id: \.offset) { _, match in
                if let url = URL(string: "https://maps.apple.com/?ll=\(match.point)") {
                    Link(destination: url) { Label(match.name, systemImage: "map") }
                }
            }
            ForEach((result.trips ?? []).enumerated(), id: \.offset) { _, trip in
                VStack(alignment: .leading, spacing: 6) {
                    JourneySummary(trip: trip)
                    if trip.canWatch {
                        action(profile.watch == nil ? "Watch journey" : "Replace watched journey", "watch", trip: trip)
                            .disabled(!profile.poll)
                    }
                }
            }
            ForEach((result.tickets ?? []).enumerated(), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(item.product) · \(item.date)").font(.headline)
                    Text([item.origin, item.destination, item.train, item.class, item.price].compactMap { $0 }.joined(separator: " · "))
                }
            }
            if let pendingText { action("Save tickets", "import", text: pendingText) }
            if result.tickets == nil && result.trips == nil && (result.facts ?? []).isEmpty {
                Text("No matching results.").foregroundStyle(.secondary)
            }
        } footer: {
            Text(verbatim: result.source)
            if profile.service == "sbb" && !profile.poll {
                Text("To watch a journey, turn on automatic checks in SBB permissions.")
            }
        }
    }

    private func action(_ title: LocalizedStringKey, _ name: String, args: [String: String]? = nil,
                        trip: TravelPage.Trip? = nil, text: String? = nil) -> some View {
        Button(title) { Task { await request(name, args: args, trip: trip, text: text) } }
    }

    private func preview(_ url: URL) async {
        guard url.startAccessingSecurityScopedResource() else {
            issue = "Couldn’t read this file."
            return
        }
        defer { url.stopAccessingSecurityScopedResource() }
        do {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 10_485_760 else { throw ChatError.response }
            let data = try Data(contentsOf: url)
            let text = url.pathExtension.lowercased() == "pdf" ? PDFDocument(data: data)?.string : String(data: data, encoding: .utf8)
            guard let text, !text.isEmpty, text.utf8.count <= 64000 else { throw ChatError.response }
            await request("preview", text: text)
        } catch { issue = "Choose a readable PDF or short text receipt." }
    }

    private func reset() {
        place = ""
        from = selected?.origin ?? ""
        to = selected?.destination ?? ""
        result = nil
        pendingText = nil
        issue = nil
    }

    private func request(_ action: String, args: [String: String]? = nil, trip: TravelPage.Trip? = nil, text: String? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        issue = nil
        pendingText = nil
        result = nil
        do {
            let page = try await chat.api.travel(action, profile: selected, args: args, trip: trip, text: text)
            if let snapshot = page.result {
                result = snapshot
                if action == "preview" { pendingText = text }
            } else {
                profiles = action == "profiles" ? page.profiles : try await chat.api.travel("profiles").profiles
                if selected == nil { id = profiles.first?.id ?? "" }
                reset()
            }
        } catch ChatError.rejected {
            issue = "Check the permissions, the journey or the ticket file."
        } catch { issue = error.localizedDescription }
    }
}

private struct JourneySummary: View {
    let trip: TravelPage.Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(trip.origin) → \(trip.destination)").font(.headline)
            Text("\(trip.train) · \(time(trip.departure)) – \(time(trip.arrival))")
            if let platform = trip.platform { Text("Platform \(platform)") }
            if let expected = trip.expected { Text("Estimated arrival \(time(expected))") }
            if let warning = trip.warning { Text(warning).foregroundStyle(.orange) }
        }
    }

    private func time(_ value: String) -> String {
        ISO8601DateFormatter().date(from: value)?.dayAndTime ?? value
    }
}

private extension TravelPage.Trip {
    var canWatch: Bool {
        guard cancelled != true, let date = ISO8601DateFormatter().date(from: departure) else { return false }
        return date > .now
    }
}
