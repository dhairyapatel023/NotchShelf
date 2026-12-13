import AppKit

let fm = FileManager.default
let prefs = UserDefaults.standard
let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("NotchShelf", isDirectory: true)

func privateDirectory(_ directory: URL) throws {
    try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                           attributes: [.posixPermissions: 0o700])
}

struct VaultItem: Codable, Equatable {
    let id: UUID
    let name: String
    let original: URL?
    var isCopy: Bool { original == nil }
}

enum ShelfError: LocalizedError {
    case invalidIndex, recursive, temporary, busy
    var errorDescription: String? {
        switch self {
        case .invalidIndex: return "The Vault index is damaged. Check Application Support/NotchShelf."
        case .recursive: return "Choose a location outside the Vault that doesn’t contain it."
        case .temporary: return "Use Keep a copy for clipboard images or managed files."
        case .busy: return "This item is unavailable."
        }
    }
}

// All index changes and file operations run on a single serial queue.
final class Vault {
    private let root: URL
    private let session: URL
    private let queue = DispatchQueue(label: "NotchShelf.vault", qos: .utility)
    private var index: URL { root.appendingPathComponent("Vault.json") }
    private(set) var items: [VaultItem] = []
    private var loadError: Error?
    var changed: ((Error?) -> Void)?
    private var stored: [VaultItem] = []

    init(root: URL = support, session: URL = Clipboard.folder) {
        self.root = root
        self.session = session
    }

    func load() {
        submit {
            try privateDirectory(self.root)
            guard fm.fileExists(atPath: self.index.path) else { return }
            do {
                let decoded = try JSONDecoder().decode([VaultItem].self, from: Data(contentsOf: self.index))
                guard decoded.allSatisfy({ !$0.name.isEmpty && !$0.name.contains("/") &&
                    $0.name != "." && $0.name != ".." && ($0.original?.isFileURL ?? true) })
                else { throw ShelfError.invalidIndex }
                self.stored = decoded
            } catch {
                self.loadError = ShelfError.invalidIndex
                throw ShelfError.invalidIndex
            }
        }
    }

    func url(_ item: VaultItem) -> URL {
        item.original ?? directory(item).appendingPathComponent(item.name)
    }

    private func directory(_ item: VaultItem) -> URL {
        root.appendingPathComponent("Copies").appendingPathComponent(item.id.uuidString)
    }

    private func submit(completed: ((Bool) -> Void)? = nil, _ work: @escaping () throws -> Void) {
        queue.async {
            var failure: Error?
            do {
                if let error = self.loadError { throw error }
                try work()
            } catch { failure = error }
            let snapshot = self.stored
            DispatchQueue.main.async { [failure] in
                self.items = snapshot
                self.changed?(failure)
                completed?(failure == nil)
            }
        }
    }

    func afterPendingWrites(_ completion: @escaping () -> Void) {
        queue.async {
            RunLoop.main.perform(inModes: [.default, .modalPanel], block: completion)
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    private func save(_ next: [VaultItem]) throws {
        try JSONEncoder().encode(next).write(to: index, options: .atomic)
        stored = next
    }

    func add(_ urls: [URL], copy: Bool, completed: ((Bool) -> Void)? = nil) {
        submit(completed: completed) {
            var firstError: Error?
            for source in urls {
                do { try self.insert(source, copy: copy) }
                catch { firstError = firstError ?? error }
            }
            if let error = firstError { throw error }
        }
    }

    private func insert(_ source: URL, copy: Bool) throws {
        guard source.isFileURL, fm.fileExists(atPath: source.path) else { throw ShelfError.busy }
        let path = source.resolvingSymlinksInPath().pathComponents
        let home = root.resolvingSymlinksInPath().pathComponents
        if path.starts(with: home) || home.starts(with: path) { throw ShelfError.recursive }
        if !copy {
            guard !path.starts(with: session.resolvingSymlinksInPath().pathComponents) else {
                throw ShelfError.temporary
            }
            if stored.contains(where: { $0.original?.path == source.path }) { return }
        }
        let item = VaultItem(id: UUID(), name: source.lastPathComponent, original: copy ? nil : source)
        do {
            if copy {
                try privateDirectory(directory(item))
                try fm.copyItem(at: source.resolvingSymlinksInPath(), to: url(item))
            }
            try save([item] + stored)
        } catch {
            if copy { try? fm.removeItem(at: directory(item)) }
            throw error
        }
    }

    func remove(_ item: VaultItem) {
        submit {
            guard self.stored.contains(item) else { return }
            let previous = self.stored
            try self.save(previous.filter { $0 != item })
            if item.isCopy, fm.fileExists(atPath: self.directory(item).path) {
                do { try fm.trashItem(at: self.directory(item), resultingItemURL: nil) }
                catch {
                    try self.save(previous)
                    throw error
                }
            }
        }
    }
}
