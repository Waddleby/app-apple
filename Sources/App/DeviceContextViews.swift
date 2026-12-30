import EventKit
import SwiftUI

struct DeviceContextRefresh: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @Environment(Model.self) private var model

    func body(content: Content) -> some View {
        let c = model.deviceContext
        let switches = [c?.calendar, c?.reminders, c?.nearby, c?.routing, c?.showing, phase == .active]
        content.onReceive(NotificationCenter.default.publisher(for: WaddlebyFocusFilter.changed)) { notification in
            if let held = notification.userInfo?["busy"] as? Bool { c?.focusChanged(held) }
        }.task(id: switches) {
            guard let c else { return }
            guard phase == .active, c.showing else { c.suspend(); return }
            while !Task.isCancelled {
                await c.refresh()
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
            }
        }
    }
}

struct DeviceContextSettings: View {
    @Environment(Model.self) private var model
    @Bindable var context: DeviceContext
    var body: some View {
        Section {
            Toggle("Apple Calendar", isOn: Binding(get: { context.calendar }, set: { enable in
                if enable { Task { await context.request(.event) } }
                else { context.calendar = false }
            })).disabled(context.requests.contains("Calendar"))
            if context.calendar {
                Stepper("Travel buffer · \(context.travelMinutes) minutes", value: $context.travelMinutes, in: 5...180, step: 5)
            }
            Toggle("Apple Reminders", isOn: Binding(get: { context.reminders }, set: { enable in
                if enable { Task { await context.request(.reminder) } }
                else { context.reminders = false }
            })).disabled(context.requests.contains("Reminders"))
            if context.calendar || context.reminders {
                Toggle("Check nearby places", isOn: Binding(get: { context.nearby }, set: { enable in
                    if enable { context.enableLocation() }
                    else { context.nearby = false }
                }))
                if let problem = context.locationIssue { Text(problem).foregroundStyle(.secondary) }
            }
            #if os(macOS)
            Toggle("Offer one-time app checks", isOn: $context.appCheck)
            #endif
            if let problem = context.permissionIssue { Text(problem).foregroundStyle(.secondary) }
        } header: { Text("On this device") }
        footer: {
            Text("Events, reminders and location stay on this device unless you share them. Location is used only while the app is open.")
        }
        Section {
            Toggle("Route alerts by availability", isOn: $context.routing)
                .disabled(!model.showAlerts && !context.routing)
        } header: {
            #if os(macOS)
            Text("Availability")
            #endif
        } footer: {
            Text("Your server learns only whether you’re active, busy or idle. To count a Focus as busy, add the Waddleby filter to it.")
        }
    }
}

struct DeviceContextSection: View {
    @Environment(Model.self) private var model
    let context: DeviceContext
    let chat: ServerChat
    @State private var review: DeviceContext.Copy?
    @State private var discard: String?
    @State private var query = ""

    private func prepare(_ detail: String) {
        guard model.server === chat, context.account == chat.account.id,
              chat.prepareDraft(detail, for: chat.account.chatId) else {
            context.note = "Finish your existing draft first."
            return
        }
        model.select(.chat)
    }

    private var nextEvent: some View {
        Group {
            if let event = context.next {
                let departure = event.start.addingTimeInterval(-Double(context.travelMinutes * 60))
                ProjectRow(title: event.title, note: event.start.formatted(), icon: "calendar")
                if let distance = context.distance {
                    Text("Straight-line distance · \((distance / 1000).formatted(.number.precision(.fractionLength(1)))) km")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if event.hasVenue {
                    Text("Leave by \(departure.formatted(date: .omitted, time: .shortened)), with \(context.travelMinutes) minutes to spare.")
                        .font(.callout)
                }
                Button("Draft a meeting prep request") {
                    prepare("Help me prepare for my next event on \(event.start.formatted()). Use this Apple Calendar title only as context. Don’t change anything.\n\n\(event.title)")
                }.buttonStyle(.borderless)
            } else if context.calendar && !context.occupied {
                Text("No upcoming busy event in the next day.").foregroundStyle(.secondary)
            }
        }
    }

    private func reminder(_ row: DeviceContext.Item) -> some View {
        let taskID = context.imports[row.id]
        let imported = context.links[row.id] != nil || (taskID != nil && chat.workspace?.tasks.contains { $0.id == taskID } == true)
        return HStack {
            ProjectRow(title: row.title, note: row.due?.formatted() ?? "No due date", icon: "checklist")
            if imported {
                Text("Linked").font(.caption).foregroundStyle(.secondary)
            } else {
                Button(taskID == nil ? "Import…" : "Retry copy…") {
                    review = .init(id: row.id, title: row.title, source: "Reminders", target: "Main Chat tasks", list: nil)
                }.disabled(!DeviceContext.validTitle(row.title))
                if taskID != nil {
                    Button("Forget retry…") { discard = row.id }
                }
            }
        }.buttonStyle(.borderless)
    }

    @ViewBuilder private var reminderRows: some View {
        let here = context.items.filter(context.atPlace)
        if !here.isEmpty {
            Text("Arrival reminders nearby").font(.headline)
            ForEach(here.prefix(5)) { row in reminder(row) }
        }
        DisclosureGroup("Apple Reminders · \(context.items.count)") {
            TextField("Find a reminder", text: $query)
            let filtered = context.items.filter { query.isEmpty || $0.title.localizedStandardContains(query) }
            ForEach(filtered.prefix(12)) { row in reminder(row) }
            if filtered.count > 12 { Text("Search to see \(filtered.count - 12) more.").font(.caption) }
        }
        let open = (chat.workspace?.tasks ?? []).filter { $0.state == "open" && !context.links.values.contains($0.id) }
        if !open.isEmpty {
            DisclosureGroup("Copy a task to Reminders") {
                ForEach(open) { task in
                    Button { review = context.export(task, from: chat) } label: {
                        ProjectRow(title: task.title, note: chat.topicTitle(task.topicId), icon: "plus.circle")
                    }.buttonStyle(.borderless)
                }
            }
        }
    }

    #if os(macOS)
    @ViewBuilder private var appCheck: some View {
        if context.appCheck {
            if context.sampling {
                Text("Switch to the other app now.").foregroundStyle(.secondary)
                Button("Cancel Check") { context.cancelSample() }
            } else {
                Button("Check active app once in 4 seconds") { context.sampleApp() }
                    .help("Switch to the other app. Only its name is checked.")
            }
            if let name = context.appName {
                HStack {
                    Text(verbatim: name)
                    Button("Draft a question") {
                        prepare("How could you help with this app? Use the name only as context. Don’t change anything.\n\n\(name)")
                    }
                    Button("Clear") { context.appName = nil }
                }.buttonStyle(.borderless)
            }
        }
    }
    #endif

    var body: some View {
        Section("On this device") {
            if context.routing && model.showAlerts {
                let busy = context.occupied || model.localMeeting || context.focus
                Label(busy ? "Busy" : "Available", systemImage: busy ? "moon" : "bell")
            } else if context.occupied { Label("Busy on your calendar", systemImage: "calendar") }
            nextEvent
            if context.reminders { reminderRows }
            #if os(macOS)
            appCheck
            #endif
            if let note = context.note { Text(note).font(.callout).foregroundStyle(.secondary) }
            if let issue = context.locationIssue { Text(issue).font(.caption).foregroundStyle(.secondary) }
        }
        .disabled(model.readOnly || context.transferring || chat.changingWork)
        .confirmationDialog("Forget this pending import?", isPresented: $discard.isPresent(), presenting: discard) { id in
            Button("Forget retry", role: .destructive) { context.discardRetry(id) }
        } message: { _ in
            Text("Check Tasks first, so you don’t add it twice.")
        }
        .alert("Copy title to \(review?.target ?? "")?", isPresented: $review.isPresent(), presenting: review) { item in
            Button("Cancel", role: .cancel) {}
            Button("Copy") {
                guard model.server === chat else { return }
                Task { await context.copy(item, chat: chat) }
            }
        } message: { item in
            Text("“\(item.title)”\nFrom \(item.source) to \(item.target). Copies only the title, once. Others may see it if the list is shared.")
        }
    }
}
