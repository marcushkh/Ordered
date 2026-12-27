import CoreData
import Foundation

// Standalone test harness uses production PlanStore, matching, and completion logic.
enum Model { static var viewContext: NSManagedObjectContext! }
final class PersistenceController {
    static let shared = PersistenceController()
    let isReady = false // Never contact real Reminders from this test executable.
}

@main
struct ReminderSyncTests {
    @MainActor static func main() throws {
        let model = NSManagedObjectModel(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))!
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        Model.viewContext = context
        let reading = Event(context: context)
        reading.name = "Reading"
        reading.isActive = true
        reading.planOrder = -1
        let titleEvent = Event(context: context)
        titleEvent.name = "Read chapter 3"
        titleEvent.isActive = true
        titleEvent.planOrder = -1
        let events = [reading, titleEvent]
        precondition(ReminderRules.match(title: "read chapter 3", list: "Reading", events: events) == titleEvent)
        precondition(ReminderRules.match(title: "Chapter 4", list: " Reading ", events: events) == reading)
        precondition(ReminderRules.match(title: "Groceries", list: "Personal", events: events) == nil)
        let duplicate = Event(context: context)
        duplicate.name = "Reading"
        precondition(ReminderRules.match(title: "Reading", list: "Personal", events: events + [duplicate]) == nil)
        context.delete(duplicate)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 12))!
        precondition(ReminderRules.isToday(calendar.startOfDay(for: today), now: today, calendar: calendar))
        precondition(!ReminderRules.isToday(calendar.date(byAdding: .day, value: -1, to: today), now: today, calendar: calendar))
        precondition(!ReminderRules.isToday(calendar.date(byAdding: .day, value: 1, to: today), now: today, calendar: calendar))
        precondition(!ReminderRules.isToday(nil, now: today, calendar: calendar))
        let first = Event_Cal(context: context)
        first.parent = reading
        first.name = "Chapter 3"
        first.isOneTime = true
        first.planOrder = 0
        first.reminderID = "reminder-3"
        let second = Event_Cal(context: context)
        second.parent = reading
        second.name = "Chapter 4"
        second.isOneTime = true
        second.planOrder = 1
        second.reminderID = "reminder-4"
        try context.save()
        try ReminderSyncService.applyCompletion(first, completed: true, date: today, in: context)
        try context.save()
        precondition(first.is_finish && !second.is_finish)
        precondition(first.parent == reading && first.planOrder == -1)
        precondition(first.cal?.date == MyCalendar.day(containing: today, startingAt: MyCalendar.dayStartHour).getYYMMDD())
        let books = Category(context: context)
        books.name = "Books"
        books.isActive = true
        books.color = "AB1234"
        reading.category = books
        let colors = CompletionCategoryColors(events: events, categories: [books])
        precondition(colors.hex(for: first) == books.color)
        let imported = Event_Cal(context: context)
        imported.isOneTime = true
        imported.reminderID = "external"
        imported.name = "  READING "
        precondition(colors.hex(for: imported) == books.color)
        imported.name = "books"
        precondition(colors.hex(for: imported) == books.color && imported.parent == nil)
        imported.name = "Unmatched"
        precondition(colors.hex(for: imported) == nil)
        imported.name = "Books"
        imported.reminderID = nil
        imported.reminderDueDate = today
        precondition(colors.hex(for: imported) == books.color)
        imported.reminderDueDate = nil
        precondition(colors.hex(for: imported) == nil)
        context.delete(imported)
        // Applying the same remote completion twice never creates history twice.
        try ReminderSyncService.applyCompletion(first, completed: true, date: today, in: context)
        let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
        let count = try context.count(for: request)
        precondition(count == 2)
        try ReminderSyncService.applyCompletion(second, completed: true, date: today, in: context)
        try ReminderSyncService.applyCompletion(first, completed: false, date: today, in: context)
        try context.save()
        precondition(!first.is_finish && first.cal == nil && first.planOrder >= 0)
        precondition(second.is_finish && second.parent == reading)
        // Deleting from the plan is a durable tombstone until EventKit succeeds.
        try PlanStore.remove(first.objectID, in: context)
        precondition(first.reminderPending == "delete" && first.planOrder == -1)
        precondition(!first.isDeleted && second.is_finish)
        let pending = Event_Cal(context: context)
        pending.isOneTime = true
        pending.name = "Pending offline"
        pending.planOrder = 0
        pending.reminderToken = UUID().uuidString
        pending.reminderPending = "create"
        try context.save()
        try PlanStore.clear(in: context)
        precondition(pending.reminderPending == "delete")
        let remaining = try PlanStore.items(in: context)
        precondition(remaining.isEmpty)
        let sync = ReminderSyncService()
        let now = Date.now
        let dueToday = Calendar.current.startOfDay(for: now)
        let overdue = Calendar.current.date(byAdding: .day, value: -1, to: dueToday)!
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: dueToday)!
        let snapshots = [
            ReminderSnapshot(id: "a", title: "Chapter A", list: "Reading", due: dueToday),
            ReminderSnapshot(id: "b", title: "Chapter B", list: "Reading", due: dueToday),
            ReminderSnapshot(id: "c", title: "Read chapter 3", list: "Reading", due: dueToday),
            ReminderSnapshot(id: "d", title: "Buy milk", list: "Shopping", due: dueToday),
            ReminderSnapshot(id: "old", title: "Overdue", list: "Personal", due: overdue),
            ReminderSnapshot(id: "future", title: "Tomorrow", list: "Personal", due: tomorrow)
        ]
        try sync.reconcile(snapshots)
        try sync.reconcile(snapshots)
        func linked(_ id: String) throws -> Event_Cal? {
            let request: NSFetchRequest<Event_Cal> = Event_Cal.fetchRequest()
            request.predicate = NSPredicate(format: "reminderID == %@", id)
            return try context.fetch(request).first
        }
        let a = try linked("a")!
        let b = try linked("b")!
        let c = try linked("c")!
        let d = try linked("d")!
        let missingOld = try linked("old")
        let missingFuture = try linked("future")
        precondition(a != b && a.parent == reading && b.parent == reading)
        precondition(c.parent == titleEvent && d.parent == nil && d.isOneTime)
        precondition(missingOld == nil && missingFuture == nil)
        var updated = snapshots
        updated[0] = ReminderSnapshot(id: "a", title: "Chapter A", list: "Reading", due: dueToday, completed: true, completedAt: now)
        try sync.reconcile(updated)
        try sync.reconcile(updated)
        precondition(a.is_finish && !b.is_finish)
        let linkedCount = try context.count(for: request)
        try sync.reconcile(snapshots)
        precondition(!a.is_finish && a.planOrder >= 0)
        let afterUndoCount = try context.count(for: request)
        precondition(afterUndoCount == linkedCount)
        a.reminderPending = "update"
        try context.save()
        try sync.reconcile(updated)
        precondition(!a.is_finish && a.reminderPending == "update", "Pending local intent must win over stale remote snapshots")
        a.reminderPending = nil
        try context.save()
        try sync.reconcile(updated)
        var advanced = updated
        advanced[0] = ReminderSnapshot(id: "a", title: "Chapter A", list: "Reading", due: tomorrow, repeats: true)
        try sync.reconcile(advanced)
        precondition(a.is_finish && a.reminderID == nil, "Recurring advance must preserve yesterday's completion")
        advanced[1] = ReminderSnapshot(id: "b", title: "Chapter B", list: "Reading", due: tomorrow)
        try sync.reconcile(advanced)
        precondition(b.planOrder == -1)
        try sync.reconcile(snapshots)
        precondition(b.planOrder >= 0)
        print("PASS: reconciliation imports today only, preserves separate matches, avoids duplicates, supports undo, respects pending writes and preserves recurring history")
        print("PASS: title/list matching, ambiguous names, today-only dates, separate completions, idempotency, undo isolation, and durable deletion")
    }
}
