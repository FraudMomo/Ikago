import Foundation

/// Desktop apps an extension talks to (native messaging: password managers, the companion apps of other extensions).
/// Chromium finds them through small JSON files in `NativeMessagingHosts` in its data folder, which apps never write
/// for Ikago, so Ikago copies the ones they wrote for other browsers: from the system-wide folders at launch, and from
/// a browser's own folder when the person imports from it (the one moment Ikago may read it). Every file is checked
/// first: a plain name, a program that exists, and only extension origins.
enum ChromiumNativeHosts {
    /// Folders every user's Chromium browsers read; reading them needs no permission.
    static let systemFolders = ["/Library/Google/Chrome/NativeMessagingHosts", "/Library/Application Support/Chromium/NativeMessagingHosts",
                                "/Library/Microsoft/Edge/NativeMessagingHosts", "/Library/Application Support/BraveSoftware/Brave-Browser/NativeMessagingHosts"]
    static let maxHosts = 200
    static let maxSize = 64 * 1024

    static func folder(in root: URL) -> URL { root.appending(path: "NativeMessagingHosts", directoryHint: .isDirectory) }

    /// At launch: copies the system-wide hosts and drops copies whose program is gone.
    static func prepare(root: URL) {
        let target = folder(in: root)
        for file in (try? FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "json" {
            if (try? Data(contentsOf: file)).flatMap({ host($0) }) == nil { try? FileManager.default.removeItem(at: file) }
        }
        for source in systemFolders { adopt(from: URL(filePath: source, directoryHint: .isDirectory), into: root) }
    }

    /// The valid host files in `source` (a browser's `NativeMessagingHosts`).
    static func collect(from source: URL) -> [Data] {
        ((try? FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .filter { $0.pathExtension == "json" }.prefix(maxHosts).compactMap { file in
                guard ((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max) <= maxSize,
                      let data = try? Data(contentsOf: file), host(data) != nil else { return nil }
                return data
            }
    }

    /// Copies the valid hosts in `source` into Chromium's folder under `root`.
    @discardableResult
    static func adopt(from source: URL, into root: URL) -> Int { install(collect(from: source), into: root) }

    /// Writes host files (checked again) into Chromium's folder under `root`, returning how many are there now.
    @discardableResult
    static func install(_ hosts: [Data], into root: URL) -> Int {
        let target = folder(in: root)
        var installed = 0
        for data in hosts.prefix(maxHosts) {
            guard let name = host(data) else { continue }
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let destination = target.appending(path: name + ".json")
                if (try? Data(contentsOf: destination)) != data { try data.write(to: destination, options: .atomic) }
                installed += 1
            } catch { continue }
        }
        return installed
    }

    /// The host's name when `data` is a manifest Chromium may use: `stdio`, an absolute path to a program that exists,
    /// and `allowed_origins` that are all extension origins.
    static func host(_ data: Data) -> String? {
        guard data.count <= maxSize, let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = manifest["name"] as? String, name.count <= 128, !name.isEmpty,
              name.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "." || $0 == "_") }),
              !name.hasPrefix("."), !name.hasSuffix("."), !name.contains(".."),
              manifest["type"] as? String == "stdio", let path = manifest["path"] as? String, path.hasPrefix("/"),
              FileManager.default.isExecutableFile(atPath: path),
              let origins = manifest["allowed_origins"] as? [String], !origins.isEmpty,
              origins.allSatisfy(isExtensionOrigin) else { return nil }
        return name
    }

    private static func isExtensionOrigin(_ origin: String) -> Bool {
        guard origin.hasPrefix("chrome-extension://"), origin.hasSuffix("/") else { return false }
        let id = origin.dropFirst("chrome-extension://".count).dropLast()
        return id.count == 32 && id.allSatisfy { ("a"..."p").contains($0) }
    }
}
