#if os(macOS)
import CoreServices
import Foundation
import Testing

/// Temporary: why is a file on the Mac not marked as left out of the backup?
struct BackupProbe {
    @Test func probe() throws {
        let name = "com.apple.metadata:com_apple_backup_excludeItem"
        func names(_ url: URL) -> String {
            var buffer = [CChar](repeating: 0, count: 2_000)
            let size = listxattr(url.path, &buffer, buffer.count, 0)
            guard size > 0 else { return "none (\(size), errno \(errno))" }
            return buffer[..<size].split(separator: 0).map { String(decoding: $0.map(UInt8.init(bitPattern:)), as: UTF8.self) }.joined(separator: ",")
        }
        func state(_ url: URL) -> String {
            let fresh = URL(filePath: url.path)
            let value = try? fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
            return "excluded \(String(describing: value)), CS \(CSBackupIsItemExcluded(fresh as CFURL, nil)), xattrs \(names(url))"
        }
        for (place, parent) in [("temp", URL.temporaryDirectory), ("support", URL.applicationSupportDirectory)] {
            let folder = parent.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            for way in ["resource value", "CSBackup", "CSBackup by path", "xattr"] {
                var file = folder.appending(path: way)
                try Data("x".utf8).write(to: file)
                var result = "ok"
                switch way {
                case "resource value":
                    var values = URLResourceValues()
                    values.isExcludedFromBackup = true
                    do { try file.setResourceValues(values) } catch { result = "\(error)" }
                case "CSBackup": result = "\(CSBackupSetItemExcluded(file as CFURL, true, false))"
                case "CSBackup by path": result = "\(CSBackupSetItemExcluded(file as CFURL, true, true))"
                default:
                    let data = try PropertyListSerialization.data(fromPropertyList: "com.apple.backupd", format: .binary, options: 0)
                    let status = data.withUnsafeBytes { setxattr(file.path, name, $0.baseAddress, data.count, 0, 0) }
                    result = "\(status), errno \(errno)"
                }
                print("➜ backup \(place), \(way): set \(result); \(state(file))")
            }
        }
    }
}
#endif
