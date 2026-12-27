import CoreData

@main
struct ReminderMigrationTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("test.sqlite")
        func open(_ modelPath: String) throws -> NSManagedObjectContext {
            let model = NSManagedObjectModel(contentsOf: URL(fileURLWithPath: modelPath))!
            model.entities.forEach { $0.managedObjectClassName = "NSManagedObject" }
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
            try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url,
                options: [NSMigratePersistentStoresAutomaticallyOption: true, NSInferMappingModelAutomaticallyOption: true])
            let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            return context
        }
        func close(_ context: NSManagedObjectContext) throws {
            context.reset()
            let coordinator = context.persistentStoreCoordinator!
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }
        let old = try open(CommandLine.arguments[1])
        let category = NSEntityDescription.insertNewObject(forEntityName: "Category", into: old)
        category.setValue("Morning", forKey: "name")
        category.setValue(true, forKey: "isBadHabit")
        let event = NSEntityDescription.insertNewObject(forEntityName: "Event", into: old)
        event.setValue("Reading", forKey: "name")
        event.setValue(category, forKey: "category")
        event.setValue(2, forKey: "planOrder")
        let completion = NSEntityDescription.insertNewObject(forEntityName: "Event_Cal", into: old)
        completion.setValue(event, forKey: "parent")
        completion.setValue("09:00", forKey: "aEndTime")
        try old.save()
        let eventURI = event.objectID.uriRepresentation()
        try close(old)
        let migrated = try open(CommandLine.arguments[2])
        let restored = try migrated.fetch(NSFetchRequest<NSManagedObject>(entityName: "Event"))[0]
        precondition(restored.objectID.uriRepresentation() == eventURI)
        precondition((restored.value(forKey: "planOrder") as? NSNumber)?.intValue == 2)
        let parent = restored.value(forKey: "category") as! NSManagedObject
        precondition(parent.value(forKey: "isBadHabit") as? Bool == true)
        let history = try migrated.fetch(NSFetchRequest<NSManagedObject>(entityName: "Event_Cal"))[0]
        precondition(history.value(forKey: "parent") as? NSManagedObject == restored)
        precondition(history.value(forKey: "aEndTime") as? String == "09:00")
        precondition(history.value(forKey: "reminderID") == nil)
        history.setValue("external-id", forKey: "reminderID")
        history.setValue("update", forKey: "reminderPending")
        try migrated.save()
        try close(migrated)
        let reopened = try open(CommandLine.arguments[2])
        let saved = try reopened.fetch(NSFetchRequest<NSManagedObject>(entityName: "Event_Cal"))[0]
        precondition(saved.value(forKey: "reminderID") as? String == "external-id")
        precondition(saved.value(forKey: "reminderPending") as? String == "update")
        try close(reopened)
        print("PASS: upgrade preserves event IDs, category flags, plan ordering and history; reminder links and pending actions survive relaunch")
    }
}
