//
//  SharedEmailHandoffStore.swift
//  PayablesShareShared
//
//  App Group persistence for passing shared emails, receipts, .eml files,
//  and PDF invoice text from PayablesShareExtension to the main Payables app
//  for 100% on-device Apple Intelligence scanning.
//

import Foundation

public nonisolated struct SharedEmailPayload: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let rawContent: String
    public let sourceLabel: String
    public let sharedAt: Date

    public init(
        id: UUID = UUID(),
        rawContent: String,
        sourceLabel: String = "Shared from Mail",
        sharedAt: Date = Date()
    ) {
        self.id = id
        self.rawContent = rawContent
        self.sourceLabel = sourceLabel
        self.sharedAt = sharedAt
    }
}

public nonisolated enum SharedEmailHandoffStore {
    public static let appGroupID = "group.jhay.el.Payables"
    public static let pendingFileName = "pending_shared_emails_v1.json"
    public static let scanSharedDeepLinkURL = URL(string: "payables://scan-shared")!

    public static func defaultDirectoryURL() -> URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let dir = groupURL.appendingPathComponent("PayablesShareHandoff", isDirectory: true)
            ensureDirectoryExists(dir)
            return dir
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = fallback.appendingPathComponent("PayablesShareHandoffFallback", isDirectory: true)
        ensureDirectoryExists(dir)
        return dir
    }

    private static func fileURL(in directory: URL) -> URL {
        ensureDirectoryExists(directory)
        return directory.appendingPathComponent(pendingFileName)
    }

    private static func ensureDirectoryExists(_ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Appends shared payloads to the pending App Group handoff queue using `NSFileCoordinator`
    /// so writes from the Share Extension never race with reads/clears in the main app.
    public static func enqueue(_ items: [SharedEmailPayload], directory: URL? = nil) {
        let nonEmpty = items.filter { !$0.rawContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return }

        let targetDir = directory ?? defaultDirectoryURL()
        let url = fileURL(in: targetDir)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { coordinatedURL in
            var existing = readItemsLocked(from: coordinatedURL)
            existing.append(contentsOf: nonEmpty)
            // Keep queue bounded to the 25 most recent shared items
            if existing.count > 25 {
                existing = Array(existing.suffix(25))
            }

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(existing) else { return }
            try? data.write(to: coordinatedURL, options: .atomic)
        }
    }

    /// Reads currently queued shared payloads without deleting them.
    public static func loadPending(directory: URL? = nil) -> [SharedEmailPayload] {
        let targetDir = directory ?? defaultDirectoryURL()
        let url = fileURL(in: targetDir)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var result: [SharedEmailPayload] = []
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = readItemsLocked(from: coordinatedURL)
        }
        return result
    }

    /// Returns true if there is at least one queued shared email waiting to be scanned.
    public static func hasPendingItems(directory: URL? = nil) -> Bool {
        !loadPending(directory: directory).isEmpty
    }

    /// Atomically loads and clears all pending shared payloads under a coordinated write lock.
    public static func consumePending(directory: URL? = nil) -> [SharedEmailPayload] {
        let targetDir = directory ?? defaultDirectoryURL()
        let url = fileURL(in: targetDir)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var items: [SharedEmailPayload] = []
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { coordinatedURL in
            items = readItemsLocked(from: coordinatedURL)
            try? FileManager.default.removeItem(at: coordinatedURL)
        }
        return items
    }

    /// Deletes any queued shared payloads.
    public static func clearAll(directory: URL? = nil) {
        let targetDir = directory ?? defaultDirectoryURL()
        let url = fileURL(in: targetDir)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { coordinatedURL in
            try? FileManager.default.removeItem(at: coordinatedURL)
        }
    }

    private static func readItemsLocked(from url: URL) -> [SharedEmailPayload] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SharedEmailPayload].self, from: data)) ?? []
    }
}
