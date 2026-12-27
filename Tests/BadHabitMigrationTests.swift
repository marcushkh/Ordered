import CoreData

extension Event {
    var activeCategories: [Category] {
        if let category, category.isActive { return [category] }
        return []
    }
}

@main
struct BadHabitMigrationTests {
    static func main() throws {
        for source in ["BadHabitCategory", "ReminderSync"] {
            for scenario in ["empty", "populated", "renamed", "custom", "unseeded"] {
                try check(source: source, scenario: scenario)
            }
        }
        print("PASS: category retirement, preserved relationships, history and reminder links across upgrades and relaunch")
    }

    static func check(source: String, scenario: String) throws {
        let models = URL(fileURLWithPath: CommandLine.arguments[1])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("test.sqlite")
        func open(_ path: String) throws -> NSManagedObjectContext {
            let model = NSManagedObjectModel(contentsOf: models.appendingPathComponent(path + ".mom"))!
            if path != "StandardCategories" {
                model.entities.forEach { $0.managedObjectClassName = "NSManagedObject" }
            }
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
            try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil,
                at: storeURL, options: [NSMigratePersistentStoresAutomaticallyOption: true,
                                       NSInferMappingModelAutomaticallyOption: true])
            let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            return context
        }
        func close(_ context: NSManagedObjectContext) throws {
            context.reset()
            let coordinator = context.persistentStoreCoordinator!
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }
        let old = try open(source)
        let category = NSEntityDescription.insertNewObject(forEntityName: "Category", into: old)
        category.setValue(scenario == "renamed" ? "Routine" : "Bad habit", forKey: "name")
        category.setValue(scenario == "custom" ? "⭐️" : "🚫", forKey: "icon")
        category.setValue("F8CACF", forKey: "color")
        category.setValue(scenario != "unseeded", forKey: "isBadHabit")
        let event = NSEntityDescription.insertNewObject(forEntityName: "Event", into: old)
        event.setValue("Read", forKey: "name")
        if scenario == "populated" { event.setValue(category, forKey: "category") }
        let completion = NSEntityDescription.insertNewObject(forEntityName: "Event_Cal", into: old)
        completion.setValue(event, forKey: "parent")
        completion.setValue("09:00", forKey: "aEndTime")
        if source == "ReminderSync" { completion.setValue("link", forKey: "reminderID") }
        try old.save()
        let id = category.objectID.uriRepresentation()
        let eventID = event.objectID.uriRepresentation()
        let key = "Ordered.BadHabitCategory.v1"
        if scenario != "unseeded" {
            let coordinator = old.persistentStoreCoordinator!
            let store = coordinator.persistentStores[0]
            var metadata = coordinator.metadata(for: store)
            metadata[key] = true
            coordinator.setMetadata(metadata, for: store)
            try old.save()
        }
        try close(old)

        for _ in 0..<2 {
            let context = try open("StandardCategories")
            let coordinator = context.persistentStoreCoordinator!
            try PersistenceController.retireDefaultCategory(in: coordinator)
            precondition(coordinator.metadata(for: coordinator.persistentStores[0])[key] == nil)
            precondition(coordinator.managedObjectModel.entitiesByName["Category"]!.attributesByName["isBadHabit"] == nil)
            let categories = try context.fetch(Category.fetchRequest())
            precondition(categories.count == (scenario == "empty" ? 0 : 1), scenario)
            if let restored = categories.first { precondition(restored.objectID.uriRepresentation() == id) }
            let restoredEvent = try context.fetch(Event.fetchRequest())[0]
            precondition(restoredEvent.objectID.uriRepresentation() == eventID)
            if scenario == "populated" { precondition(restoredEvent.category == categories.first) }
            let history = try context.fetch(Event_Cal.fetchRequest())[0]
            precondition(history.parent == restoredEvent && history.aEndTime == "09:00")
            if source == "ReminderSync" { precondition(history.reminderID == "link") }
            try close(context)
        }
    }
}
