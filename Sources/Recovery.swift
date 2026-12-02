import AppKit
import Darwin

struct Receipt: Codable, Identifiable {
    let id: UUID, original: URL, identity: Stamp, parent: Stamp, bin: URL, time: Date
    var trashed: URL?, restored: Bool
}
enum RecoveryState: String {
    case available = "可放回"
    case missingTrash = "废纸篓中已不存在"
    case missingParent = "原位置已不存在"
    case changed = "文件已变化，请在访达中核对"
    case unreadable = "无法读取，请检查权限或磁盘连接"
}
struct HistoryItem: Identifiable {
    let receipt: Receipt
    let state: RecoveryState
    var id: UUID { receipt.id }
}
struct Recovery {
    let directory: URL
    private func write(_ r: Receipt) throws {
        let data = try JSONEncoder().encode(r)
        try data.write(to: directory.appendingPathComponent(r.id.uuidString + ".json"), options:.atomic)
    }
    func receipts() throws -> [Receipt] {
        guard fm.fileExists(atPath: directory.path) else { return [] }
        return try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [])
            .filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(Receipt.self, from: Data(contentsOf:$0)) }
            .sorted { $0.time > $1.time }
    }
    func deposit(_ item: Entry) throws {
        let src = item.url, parent = src.deletingLastPathComponent()
        guard item.eligible, src.canonical.path == src.path, let snapshot = item.stamp,
              Stamp(src) == snapshot, let parentStamp = Stamp(parent) else { throw DiskError("项目已变化或只可查看，请重新扫描。") }
        if item.directory && item.kind == "文件夹" {
            // Recount ordinary folder trees immediately before trashing the previewed item.
            let size = FileSizeCalculator.directorySize(of:src, includeHidden:true)
            guard size == item.bytes else { throw DiskError("目录占用已变化，请重新扫描。") }
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        let bin = try fm.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: src, create:false)
        var r = Receipt(id:UUID(), original:src, identity:snapshot, parent:parentStamp, bin:bin, time:Date(), trashed:nil, restored:false)
        if let owner = item.owner, let reason = owner.lockReason(running: AppOwner.runningNames()) {
            throw DiskError(reason)
        }
        try write(r)
        var moved: NSURL?
        try fm.trashItem(at: src, resultingItemURL:&moved)
        r.trashed = moved as URL?
        try write(r)
    }
    private func destinationState(_ r: Receipt) -> RecoveryState {
        let parent = r.original.deletingLastPathComponent()
        guard let stamp = Stamp(parent) else { return errno == ENOENT || errno == ENOTDIR ? .missingParent : .unreadable }
        guard parent.canonical.path == parent.path, stamp.device == r.parent.device,
              stamp.inode == r.parent.inode else { return .missingParent }
        return .available
    }

    private func source(_ r: Receipt) -> (URL?, RecoveryState) {
        if let url = r.trashed {
            guard url.under(r.bin), url.canonical.path == url.path else { return (nil, .changed) }
            guard let stamp = Stamp(url) else {
                let missing = errno == ENOENT || errno == ENOTDIR
                return (nil, missing && fm.isReadableFile(atPath: r.bin.path) ? .missingTrash : .unreadable)
            }
            return stamp == r.identity ? (url, .available) : (nil, .changed)
        }
        // Old receipts may lack the final Trash URL if the process stopped during a move.
        do {
            let children = try fm.contentsOfDirectory(at: r.bin, includingPropertiesForKeys: [])
            if let url = children.first(where: { Stamp($0) == r.identity && $0.canonical.path == $0.path }) {
                return (url, .available)
            }
            return (nil, .missingTrash)
        } catch { return (nil, .unreadable) }
    }

    func history() throws -> [HistoryItem] {
        try receipts().compactMap { r in
            guard !r.restored else { return nil }
            // A prepared receipt with the original still in place did not complete its move.
            if r.trashed == nil && Stamp(r.original) == r.identity { return nil }
            let (_, state) = source(r)
            return HistoryItem(receipt: r, state: state == .available ? destinationState(r) : state)
        }
    }

    func restore(_ receipt: Receipt) throws {
        var r = receipt
        guard !r.restored else { throw DiskError("项目已放回。") }
        let (url, sourceState) = source(r)
        guard let from = url else { throw DiskError(sourceState.rawValue) }
        let destination = destinationState(r)
        guard destination == .available else { throw DiskError(destination.rawValue) }
        guard renamex_np(from.path, r.original.path, UInt32(RENAME_EXCL)) == 0 else {
            throw DiskError(errno == EEXIST ? "原位置已有同名项目，已保留两份。" : String(cString:strerror(errno)))
        }
        r.restored = true; try write(r)
    }
    func move(_ items: [Entry]) async -> (Int, [String]) {
        var count = 0, errors: [String] = []
        let finder = DuplicateFinder(trashHandler: { url in
            guard let entry = items.first(where: { $0.url == url }) else { throw DiskError("文件未在预览中。") }
            try deposit(entry)
        })
        for item in items {
            do {
                if let group = item.duplicate {
                    let result = try await finder.moveToTrash(group:group, selectedIDs:[item.url])
                    if let failure = result.failures.first { throw DiskError(failure.message) }
                    count += result.trashedFiles.count
                } else {
                    try deposit(item); count += 1
                }
            } catch { errors.append(item.url.lastPathComponent + " · " + error.localizedDescription) }
        }
        return (count, errors)
    }
}
