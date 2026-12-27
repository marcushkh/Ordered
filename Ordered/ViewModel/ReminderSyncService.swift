import CoreData
import EventKit
import SwiftUI

enum ReminderRules {
    static func isToday(_ due: Date?, now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due else { return false }
        return calendar.isDate(due, inSameDayAs: now)
    }
    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    static func match(title: String, list: String, events: [Event]) -> Event? {
        for name in [title, list] {
            let matches = events.filter { normalized($0.name ?? "") == normalized(name) }
            if matches.count == 1 { return matches[0] }
            if matches.count > 1 { return nil }
        }
        return nil
    }
}

/// Resolve display colors without linking a reminder to a different event or changing its statistics.
struct CompletionCategoryColors {
    private let byName: [String: String]

    init<Events: Sequence, Categories: Sequence>(events: Events, categories: Categories)
        where Events.Element == Event, Categories.Element == Category {
        var colors: [String: String] = [:]
        let categoryGroups = Dictionary(grouping: categories) { ReminderRules.normalized($0.name ?? "") }
        for (name, matches) in categoryGroups where !name.isEmpty && matches.count == 1 {
            colors[name] = matches.first?.color
        }
        let eventGroups = Dictionary(grouping: events) { ReminderRules.normalized($0.name ?? "") }
        for (name, matches) in eventGroups where !name.isEmpty && matches.count == 1 {
            if let category = matches.first?.category, category.isActive, let color = category.color {
                colors[name] = color
            }
        }
        byName = colors
    }

    func hex(for completion: Event_Cal) -> String? {
        if let category = completion.parent?.category, category.isActive, let color = category.color {
            return color
        }
        // Recurring reminders retain their due date after the link moves to the next occurrence.
        guard completion.hasReminderLink || completion.reminderDueDate != nil else { return nil }
        return byName[ReminderRules.normalized(completion.name ?? "")]
    }
}

struct ReminderSnapshot {
    let id: String
    let title: String
    let list: String
    let due: Date?
    let completed: Bool
    let completedAt: Date?
    var repeats = false

    init(id: String, title: String, list: String, due: Date?, completed: Bool = false, completedAt: Date? = nil, repeats: Bool = false) {
        self.id = id; self.title = title; self.list = list; self.due = due
        self.completed = completed; self.completedAt = completedAt; self.repeats = repeats
    }

    init(_ reminder: EKReminder) {
        id = reminder.calendarItemIdentifier
        title = reminder.title ?? "Reminder"
        list = reminder.calendar.title
        due = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
        completed = reminder.isCompleted
        completedAt = reminder.completionDate
        repeats = reminder.hasRecurrenceRules
    }
}

extension Event_Cal {
    var hasReminderLink: Bool { reminderID != nil || reminderToken != nil }
}

/// Save local intents before EventKit writes. Failed writes remain queued across
/// launches. Each reminder has its own occurrence, also used for completion history.
@MainActor
final class ReminderSyncService: ObservableObject {
    static let shared = ReminderSyncService()
    private let store = EKEventStore()
    @Published var errorMessage: String?
    @Published private(set) var isSyncing = false
    @Published private(set) var authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    @Published private(set) var lastSync: Date?
    private var observer: NSObjectProtocol?
    private var syncAgain = false
    private var requestingPermission = false

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
    }

    func connect() async {
        guard !requestingPermission else { return }
        requestingPermission = true
        defer { requestingPermission = false }
        do {
            if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
                authorized = try await store.requestFullAccessToReminders()
            } else {
                authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
            }
            guard authorized else {
                errorMessage = "Your plan is saved in Ordered. Allow Reminders access in Settings to sync it with Apple Reminders."
                return
            }
            await sync()
        } catch { errorMessage = error.localizedDescription }
    }

    func scheduleSync(requestPermission: Bool = false) {
        Task {
            if requestPermission { await connect() }
            else { await sync() }
        }
    }

    func plan(_ events: [Event]) throws {
        let ids = events.map(\.objectID)
        try PlanStore.save(in: Model.viewContext) { context in
            var order = try PlanStore.nextOrder(in: context)
            let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
            request.predicate = NSPredicate(format: "isOneTime == true AND aEndTime == nil AND planOrder >= 0")
            let pending = try context.fetch(request)
            for id in ids {
                guard let event = try context.existingObject(with: id) as? Event, event.isActive else { continue }
                if pending.contains(where: { $0.parent == event }) { continue }
                let item = Event_Cal(context: context)
                item.name = event.name
                item.icon = event.icon
                item.parent = event
                item.isOneTime = true
                item.duration = -1
                item.planOrder = event.planOrder >= 0 ? event.planOrder : order
                if event.planOrder < 0 { order += 1 }
                event.planOrder = -1
                item.reminderToken = UUID().uuidString
                item.reminderPending = "create"
                item.reminderDueDate = Calendar.current.startOfDay(for: .now)
            }
        }
        scheduleSync(requestPermission: true)
    }

    func firstPlannedItem(for event: Event) throws -> Event_Cal? {
        let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
        request.predicate = NSPredicate(format: "parent == %@ AND isOneTime == true AND aEndTime == nil AND planOrder >= 0", event)
        request.sortDescriptors = [NSSortDescriptor(key: "planOrder", ascending: true)]
        request.fetchLimit = 1
        return try Model.viewContext.fetch(request).first
    }

    func setCompleted(_ item: Event_Cal, completed: Bool, date: Date = .now) throws {
        try PlanStore.save(in: Model.viewContext) { context in
            guard let local = try context.existingObject(with: item.objectID) as? Event_Cal else { return }
            try Self.applyCompletion(local, completed: completed, date: date, in: context)
            if local.hasReminderLink { local.reminderPending = local.reminderID == nil ? "create" : "update" }
        }
        scheduleSync()
    }

    static func applyCompletion(_ item: Event_Cal, completed: Bool, date: Date, in context: NSManagedObjectContext) throws {
        if completed {
            let dayKey = MyCalendar.day(containing: date, startingAt: MyCalendar.dayStartHour).getYYMMDD()
            let request: NSFetchRequest<Cal> = Cal.fetchRequest()
            request.predicate = NSPredicate(format: "date == %@", dayKey)
            request.fetchLimit = 1
            let day = try context.fetch(request).first ?? Cal(context: context)
            day.date = dayKey
            item.cal = day
            item.aStartTime = date.getHHMM()
            item.aEndTime = date.getHHMM()
            item.durationFinished = 0
            item.reminderCompletedAt = date
            item.planOrder = -1
        } else {
            item.cal = nil
            item.aStartTime = nil
            item.aEndTime = nil
            item.reminderCompletedAt = nil
            if item.planOrder < 0 { item.planOrder = try PlanStore.nextOrder(in: context) }
        }
    }

    func fetchAll() async throws -> [EKReminder] {
        let reminders: [EKReminder]? = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: store.predicateForReminders(in: nil)) { continuation.resume(returning: $0) }
        }
        guard let reminders else {
            throw syncError("Reminders could not be loaded. Please try again.")
        }
        return reminders
    }

    func link(_ reminder: EKReminder, to event: Event) throws {
        try PlanStore.save(in: Model.viewContext) { context in
            let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
            request.predicate = NSPredicate(format: "reminderID == %@", reminder.calendarItemIdentifier)
            let existing = try context.fetch(request).first
            let item = existing ?? Event_Cal(context: context)
            guard item.reminderPending != "delete" else { throw syncError("This reminder is waiting to be deleted. Sync first, then try again.") }
            item.parent = try context.existingObject(with: event.objectID) as? Event
            item.isOneTime = true
            item.name = reminder.title
            item.icon = event.icon
            item.duration = -1
            item.reminderID = reminder.calendarItemIdentifier
            item.reminderDueDate = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
            if existing == nil {
                item.planOrder = ReminderRules.isToday(item.reminderDueDate) ? try PlanStore.nextOrder(in: context) : -1
            }
        }
        scheduleSync()
    }

    private func syncError(_ message: String) -> NSError {
        NSError(domain: "Ordered.Reminders", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func orderedList() throws -> EKCalendar {
        let lists = store.calendars(for: .reminder)
        if let existing = lists.first(where: { $0.title == "Ordered" && $0.allowsContentModifications }) { return existing }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = "Ordered"
        list.source = store.defaultCalendarForNewReminders()?.source
            ?? lists.first(where: \.allowsContentModifications)?.source
        guard list.source != nil else { throw syncError("No writable Reminders account is available. Add an account in Apple Reminders and try again.") }
        try store.saveCalendar(list, commit: true)
        return list
    }

    func sync() async {
        authorized = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
        guard authorized, PersistenceController.shared.isReady else { return }
        guard !isSyncing else { syncAgain = true; return }
        isSyncing = true
        defer {
            isSyncing = false
            if syncAgain { syncAgain = false; scheduleSync() }
        }
        do {
            var reminders = try await fetchAll()
            // No suspension between examining local intents and reconciliation.
            let failures = try pushPending(into: &reminders)
            try reconcile(reminders.map(ReminderSnapshot.init))
            lastSync = .now
            errorMessage = failures.isEmpty ? nil : "Some reminder changes are saved for retry. " + failures.joined(separator: " ")
        } catch {
            errorMessage = "Reminders sync needs attention. Your changes are saved for retry. \(error.localizedDescription)"
        }
    }

    private func pushPending(into reminders: inout [EKReminder]) throws -> [String] {
        var failures: [String] = []
        let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
        request.predicate = NSPredicate(format: "reminderPending != nil")
        let items = try Model.viewContext.fetch(request)
        for item in items {
            do {
                let tokenURL = item.reminderToken.flatMap { URL(string: "ordered://reminder/\($0)") }
                var remote = reminders.first { $0.calendarItemIdentifier == item.reminderID }
                    ?? reminders.first { tokenURL != nil && $0.url == tokenURL }
                if item.reminderPending == "delete" {
                    if let remote { try store.remove(remote, commit: true) }
                    try PlanStore.save(in: Model.viewContext) { context in
                        context.delete(try context.existingObject(with: item.objectID))
                    }
                    if let remote { reminders.removeAll { $0.calendarItemIdentifier == remote.calendarItemIdentifier } }
                    continue
                }
                if remote == nil {
                    guard item.reminderID == nil else {
                        throw syncError("The linked reminder for \(item.name ?? "this event") is unavailable. Restore its account or remove the item from your plan.")
                    }
                    let created = EKReminder(eventStore: store)
                    created.calendar = try orderedList()
                    created.title = item.name ?? "Event"
                    created.url = tokenURL
                    created.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: item.reminderDueDate ?? .now)
                    remote = created
                }
                guard let remote else { continue }
                remote.isCompleted = item.is_finish
                remote.completionDate = item.is_finish ? (item.reminderCompletedAt ?? .now) : nil
                try store.save(remote, commit: true)
                try PlanStore.save(in: Model.viewContext) { context in
                    let local = try context.existingObject(with: item.objectID) as! Event_Cal
                    local.reminderID = remote.calendarItemIdentifier
                    local.reminderPending = nil
                }
                if !reminders.contains(where: { $0.calendarItemIdentifier == remote.calendarItemIdentifier }) { reminders.append(remote) }
            } catch { failures.append(error.localizedDescription) }
        }
        return failures
    }

    func reconcile(_ reminders: [ReminderSnapshot]) throws {
        try PlanStore.save(in: Model.viewContext) { context in
            let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
            request.predicate = NSPredicate(format: "reminderID != nil OR reminderToken != nil")
            let existing = try context.fetch(request)
            var byID = Dictionary(existing.compactMap { item in item.reminderID.map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
            let eventRequest: NSFetchRequest<Event> = Event.fetchRequest()
            eventRequest.predicate = NSPredicate(format: "isActive == true")
            let events = try context.fetch(eventRequest)
            var nextOrder = try PlanStore.nextOrder(in: context)
            for remote in reminders {
                let due = remote.due
                let today = ReminderRules.isToday(due)
                var linked = byID[remote.id]
                // Some accounts advance a recurring reminder using the same ID.
                // Keep the finished occurrence as history when the next date arrives.
                if let previous = linked, previous.reminderPending == nil,
                   previous.is_finish, !remote.completed, remote.repeats,
                   previous.reminderDueDate != due {
                    previous.reminderID = nil
                    previous.reminderToken = nil
                    byID.removeValue(forKey: remote.id)
                    linked = nil
                }
                guard today || linked != nil else { continue }
                let item = linked ?? Event_Cal(context: context)
                guard item.reminderPending == nil else { continue }
                if linked == nil {
                    item.reminderID = remote.id
                    item.isOneTime = true
                    item.duration = -1
                    item.parent = ReminderRules.match(title: remote.title, list: remote.list, events: events)
                    item.icon = item.parent?.icon ?? "💡"
                    if let parent = item.parent, parent.planOrder >= 0 {
                        item.planOrder = parent.planOrder
                        parent.planOrder = -1
                    } else {
                        item.planOrder = nextOrder
                        nextOrder += 1
                    }
                }
                byID[remote.id] = item
                item.name = remote.title
                item.reminderDueDate = due
                if remote.completed {
                    let completedAt = remote.completedAt ?? item.reminderCompletedAt ?? .now
                    if !item.is_finish || item.reminderCompletedAt != completedAt {
                        try Self.applyCompletion(item, completed: true, date: completedAt, in: context)
                    }
                } else {
                    if item.is_finish { try Self.applyCompletion(item, completed: false, date: .now, in: context) }
                    if !today { item.planOrder = -1 }
                    else if item.planOrder < 0 { item.planOrder = nextOrder; nextOrder += 1 }
                }
            }
            let remoteIDs = Set(reminders.map(\.id))
            for item in existing where item.reminderPending == nil && !item.is_finish {
                if let id = item.reminderID, !remoteIDs.contains(id) { item.planOrder = -1 }
            }
        }
    }
}

struct ReminderSettingsSection: View {
    @ObservedObject private var sync = ReminderSyncService.shared
    @State private var showLinker = false
    var body: some View {
        SwiftUI.Section {
            Button(sync.authorized ? "Sync Apple Reminders" : "Connect Apple Reminders") {
                Task { await sync.connect() }
            }
            .disabled(sync.isSyncing)
            if sync.isSyncing { ProgressView("Syncing reminders…") }
            if let last = sync.lastSync { Text("Last synced \(last.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
            if let error = sync.errorMessage { Text(error).font(.caption).foregroundStyle(.red) }
            if !sync.authorized { Link("Open Settings", destination: URL(string: "app-settings:")!) }
        } header: { Text("Apple Reminders") }
        .sheet(isPresented: $showLinker) { ReminderLinkSheet() }
    }
}


private struct ReminderLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(sortDescriptors: [NSSortDescriptor(key: "name", ascending: true)],
                  predicate: NSPredicate(format: "isActive == true")) private var events: FetchedResults<Event>
    @State private var eventID: NSManagedObjectID?
    @State private var reminders: [EKReminder] = []
    @State private var query = ""
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            List {
                SwiftUI.Section("Count completion toward") {
                    Picker("Ordered event", selection: $eventID) {
                        Text("Choose an event").tag(nil as NSManagedObjectID?)
                        ForEach(events, id: \.objectID) { event in
                            Text("\(event.icon ?? "✓") \(event.name ?? "Event")")
                                .tag(Optional(event.objectID))
                        }
                    }
                }
                SwiftUI.Section("Choose a reminder") {
                    if loading { ProgressView() }
                    if let error { Text(error).foregroundStyle(.red) }
                    ForEach(reminders.filter { query.isEmpty || ($0.title ?? "").localizedCaseInsensitiveContains(query) }, id: \.calendarItemIdentifier) { reminder in
                        Button {
                            guard let event = events.first(where: { $0.objectID == eventID }) else { return }
                            do {
                                try ReminderSyncService.shared.link(reminder, to: event)
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(reminder.title ?? "Reminder")
                                Text(reminder.calendar.title).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(eventID == nil)
                    }
                    if !loading && reminders.isEmpty { Text("No incomplete reminders.") }
                }
            }
            .searchable(text: $query, prompt: "Search reminders")
            .navigationTitle("Link Reminder")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task {
                do { reminders = try await ReminderSyncService.shared.fetchAll().filter { !$0.isCompleted } }
                catch { self.error = error.localizedDescription }
                loading = false
            }
        }
    }
}
