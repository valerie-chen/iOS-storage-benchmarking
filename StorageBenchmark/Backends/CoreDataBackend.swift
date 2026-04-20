import Foundation
import CoreData

/// Inserts each write as a LogEntry record into a SQLite-backed Core Data store.
/// Default flush: saves every 100 inserts (mimics typical app usage).
/// Aggressive flush: saves after every insert.
final class CoreDataBackend: StorageBackend {
    let name = "core_data"

    private var container: NSPersistentContainer?
    private var context: NSManagedObjectContext?
    private var writeCount = 0

    func setup(in directory: URL) throws {
        let model = Self.buildModel()
        let storeURL = directory.appendingPathComponent("store.sqlite")

        let desc = NSPersistentStoreDescription(url: storeURL)
        desc.type = NSSQLiteStoreType

        let pc = NSPersistentContainer(name: "StorageBenchmark", managedObjectModel: model)
        pc.persistentStoreDescriptions = [desc]

        var loadError: Error?
        pc.loadPersistentStores { _, err in loadError = err }
        if let err = loadError { throw err }

        container = pc
        context = pc.newBackgroundContext()
        context?.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        writeCount = 0
    }

    func write(_ data: Data, flushMode: FlushMode) throws {
        guard let ctx = context,
              let entity = container?.managedObjectModel.entitiesByName["LogEntry"]
        else { throw StorageError.notSetUp }

        var writeError: Error?
        ctx.performAndWait {
            let obj = NSManagedObject(entity: entity, insertInto: ctx)
            obj.setValue(data, forKey: "payload")
            obj.setValue(Date(), forKey: "timestamp")
            writeCount += 1

            if flushMode == .aggressive || writeCount % 100 == 0 {
                do { try ctx.save() } catch { writeError = error }
            }
        }
        if let err = writeError { throw err }
    }

    func teardown() throws {
        guard let ctx = context, let pc = container else { return }
        ctx.performAndWait {
            if ctx.hasChanges { try? ctx.save() }
        }
        for store in pc.persistentStoreCoordinator.persistentStores {
            try? pc.persistentStoreCoordinator.remove(store)
        }
        context = nil
        container = nil
        writeCount = 0
        // SQLite files are cleaned up when the caller deletes the scratch directory.
    }

    // Build the managed object model in code — no .xcdatamodeld file required.
    private static func buildModel() -> NSManagedObjectModel {
        let payloadAttr = NSAttributeDescription()
        payloadAttr.name = "payload"
        payloadAttr.attributeType = .binaryDataAttributeType
        payloadAttr.isOptional = true

        let timestampAttr = NSAttributeDescription()
        timestampAttr.name = "timestamp"
        timestampAttr.attributeType = .dateAttributeType
        timestampAttr.isOptional = true

        let entity = NSEntityDescription()
        entity.name = "LogEntry"
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        entity.properties = [payloadAttr, timestampAttr]

        let model = NSManagedObjectModel()
        model.entities = [entity]
        return model
    }
}
