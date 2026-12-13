import AppKit
import ImageIO

struct Capture: Equatable {
    let url: URL
    let date: Date
    var age: String {
        let minutes = max(0, Int(-date.timeIntervalSinceNow / 60))
        if minutes == 0 { return "Just now" }
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 1440 { return "\(minutes / 60) hr" }
        return "\(minutes / 1440) d"
    }
}

final class Thumbnails {
    private let queue = DispatchQueue(label: "NotchShelf.images", qos: .utility)
    private let cache = NSCache<NSString, NSImage>()
    private var waiting: [String: [(NSImage?) -> Void]] = [:]
    init() {
        cache.totalCostLimit = 4 * 1024 * 1024
        cache.countLimit = 36
    }

    static func decode(_ source: CGImageSource?) -> NSImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 224, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true]
        guard let source, let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return NSImage(cgImage: cg, size: .zero)
    }

    func fetch(_ file: URL, completion: @escaping (NSImage?) -> Void) {
        queue.async {
            let path = file.resolvingSymlinksInPath().path
            let modified = try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date
            DispatchQueue.main.async {
                guard let modified else { completion(nil); return }
                self.fetch(file, date: modified, completion: completion)
            }
        }
    }

    func fetch(_ file: URL, date: Date, completion: @escaping (NSImage?) -> Void) {
        let key = "\(file.path):\(date.timeIntervalSince1970)"
        if let image = cache.object(forKey: key as NSString) { completion(image); return }
        if waiting[key] != nil {
            waiting[key]?.append(completion)
            return
        }
        waiting[key] = [completion]
        queue.async {
            let image = autoreleasepool {
                Self.decode(CGImageSourceCreateWithURL(file as CFURL, nil))
            }
            DispatchQueue.main.async {
                if let image {
                    self.cache.setObject(image, forKey: key as NSString, cost: 224 * 224 * 4)
                }
                self.waiting.removeValue(forKey: key)?.forEach { $0(image) }
            }
        }
    }
    func clear() { cache.removeAllObjects() }
}

final class CaptureWatcher {
    static var defaultFolder: URL {
        let custom = UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture")?["location"] as? String
        if let custom { return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath) }
        return fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }
    static var folder: URL { prefs.url(forKey: "folder") ?? defaultFolder }

    private let queue = DispatchQueue(label: "NotchShelf.captures", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var previous: [Capture]?
    private var generation = 0
    var update: (([Capture], Capture?, String?) -> Void)?

    func watch(_ folder: URL?) {
        generation += 1
        let token = generation
        queue.async {
            self.pending?.cancel()
            self.source?.cancel()
            self.source = nil
            self.previous = nil
            guard let folder else { return }
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else { self.report([], token: token, error: "Allow folder access in Settings"); return }
            let events = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .revoke], queue: self.queue)
            events.setCancelHandler { close(fd) }
            events.setEventHandler { [weak self] in
                guard let self, let flags = self.source?.data else { return }
                if !flags.intersection([.rename, .delete, .revoke]).isEmpty {
                    self.source?.cancel()
                    self.report([], token: token, error: "Select the folder again in Settings")
                    return
                }
                self.schedule(folder, token: token, retries: 3)
            }
            self.source = events
            events.resume()
            self.scan(folder, token: token, retries: 0)
        }
    }

    private func schedule(_ folder: URL, token: Int, retries: Int) {
        pending?.cancel()
        let job = DispatchWorkItem { [weak self] in self?.scan(folder, token: token, retries: retries) }
        pending = job
        queue.asyncAfter(deadline: .now() + (retries == 3 ? 0.24 : 0.55), execute: job)
    }

    private func report(_ shots: [Capture], token: Int, error: String? = nil) {
        let newest = shots.first.flatMap { shot -> Capture? in
            guard let previous, !previous.contains(shot), shot.date.timeIntervalSinceNow > -120 else { return nil }
            if let old = previous.first, old.date > shot.date { return nil }
            return shot
        }
        previous = shots
        DispatchQueue.main.async {
            if token == self.generation { self.update?(shots, newest, error) }
        }
    }

    private func scan(_ folder: URL, token: Int, retries: Int) {
        do {
            let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .fileSizeKey]
            let files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                   options: .skipsHiddenFiles)
            var shots: [Capture] = []
            var incomplete = false
            for url in files {
                guard ["png","jpg","jpeg","tif","tiff","heic","webp","gif"].contains(url.pathExtension.lowercased()),
                      let info = try? url.resourceValues(forKeys: keys), info.isRegularFile == true,
                      let date = info.contentModificationDate else { continue }
                if (info.fileSize ?? 0) == 0 { incomplete = true; continue }
                shots.append(Capture(url: url, date: date))
            }
            shots.sort { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date > $1.date }
            if let shot = shots.first, let previous, !previous.contains(shot), retries > 0 {
                guard let src = CGImageSourceCreateWithURL(shot.url as CFURL, nil),
                      CGImageSourceGetStatus(src) == .statusComplete else {
                    schedule(folder, token: token, retries: retries - 1)
                    return
                }
            }
            report(Array(shots.prefix(48)), token: token)
            if incomplete && retries > 0 { schedule(folder, token: token, retries: retries - 1) }
        } catch { report([], token: token, error: "Choose a readable folder in Settings") }
    }
}
