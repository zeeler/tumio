import AppKit
import CryptoKit
import Foundation

struct AppVersion: Comparable, Equatable, CustomStringConvertible {
    let components: [Int]
    let prerelease: String?

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        if let plus = text.firstIndex(of: "+") {
            text = String(text[..<plus])
        }
        let pieces = text.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = String(pieces[0])
        prerelease = pieces.count > 1 ? String(pieces[1]) : nil
        guard !core.isEmpty else { return nil }
        var parsed: [Int] = []
        for part in core.split(separator: ".", omittingEmptySubsequences: false) {
            guard let number = Int(part) else { return nil }
            parsed.append(number)
        }
        guard !parsed.isEmpty else { return nil }
        components = parsed
    }

    var description: String {
        let base = components.map(String.init).joined(separator: ".")
        if let prerelease, !prerelease.isEmpty {
            return base + "-" + prerelease
        }
        return base
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return false }
        }
        return lhs.prerelease == rhs.prerelease
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, .some):
            return false
        case (.some, nil):
            return true
        case (.some(let left), .some(let right)):
            return left.compare(right, options: [.numeric]) == .orderedAscending
        case (nil, nil):
            return false
        }
    }
}

struct AppUpdateRelease: Equatable {
    let version: AppVersion
    let tag: String
    let name: String
    let notes: String
    let pageURL: URL
    let assetName: String
    let assetURL: URL
    let assetSize: Int64
    let checksumURL: URL?
    let expectedSHA256: String?

    var versionText: String { version.description }
}

struct PreparedAppUpdate {
    let release: AppUpdateRelease
    let runRoot: URL
    let newAppURL: URL
}

enum AppUpdateError: LocalizedError {
    case invalidFeedResponse
    case httpStatus(Int)
    case missingAsset(String)
    case missingChecksum
    case missingVersion
    case checksumMismatch(expected: String, actual: String)
    case downloadFailed
    case extractionFailed(String)
    case invalidBundle
    case versionMismatch(expected: String, actual: String)
    case signatureCheckFailed(String)
    case unsupportedSystemVersion(String)
    case installLocationNotWritable(String)
    case installHelperFailed(String)
    case installFilesMissing

    var errorDescription: String? {
        switch self {
        case .invalidFeedResponse:
            return "GitHub Release 返回了无法识别的数据。"
        case .httpStatus(let code):
            return "GitHub 请求失败（HTTP \(code)）。"
        case .missingAsset(let version):
            return "GitHub Release v\(version) 没有可下载的 Tumio ZIP 安装包。"
        case .missingChecksum:
            return "Release 缺少 SHA-256 校验信息，已拒绝安装。"
        case .missingVersion:
            return "无法读取当前 App 的版本号。"
        case .checksumMismatch(let expected, let actual):
            return "安装包校验失败（期望 \(expected)，实际 \(actual)）。"
        case .downloadFailed:
            return "下载更新包失败。"
        case .extractionFailed(let detail):
            return "解压更新包失败：\(detail)"
        case .invalidBundle:
            return "更新包内没有找到有效的 Tumio.app。"
        case .versionMismatch(let expected, let actual):
            return "更新包版本不匹配（期望 \(expected)，实际 \(actual)）。"
        case .signatureCheckFailed(let detail):
            return "更新包代码签名验证失败：\(detail)"
        case .unsupportedSystemVersion(let minimum):
            return "这个新版本需要 macOS \(minimum) 或更高版本。"
        case .installLocationNotWritable(let path):
            return "无法替换当前 App（\(path)）。请把 Tumio.app 移到 Applications 等可写目录后再更新。"
        case .installHelperFailed(let detail):
            return "无法启动更新助手：\(detail)"
        case .installFilesMissing:
            return "更新临时文件不完整，请重试。"
        }
    }
}

struct AppUpdateBudget {
    static let maximumPerDay = 3
    private static let dateKey = "appUpdateCheckDay"
    private static let countKey = "appUpdateCheckCount"

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func used(defaults: UserDefaults = .standard, now: Date = Date()) -> Int {
        let today = dayFormatter.string(from: now)
        guard defaults.string(forKey: dateKey) == today else { return 0 }
        return max(0, min(maximumPerDay, defaults.integer(forKey: countKey)))
    }

    static func consume(defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        let today = dayFormatter.string(from: now)
        var count = defaults.string(forKey: dateKey) == today ? defaults.integer(forKey: countKey) : 0
        guard count < maximumPerDay else { return false }
        count += 1
        defaults.set(today, forKey: dateKey)
        defaults.set(count, forKey: countKey)
        return true
    }
}

private struct GitHubReleaseDTO: Decodable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let draft: Bool
    let prerelease: Bool
    let assets: [GitHubAssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name, body, assets, draft, prerelease
        case htmlURL = "html_url"
    }
}

private struct GitHubAssetDTO: Decodable {
    let name: String
    let browserDownloadURL: URL
    let size: Int64
    let digest: String?

    enum CodingKeys: String, CodingKey {
        case name, size, digest
        case browserDownloadURL = "browser_download_url"
    }
}

enum AppUpdateService {
    static let repositorySlug = "zeeler/tumio"
    static let releasesURL = URL(
        string: "https://api.github.com/repos/\(repositorySlug)/releases?per_page=20"
    )!

    static func currentAppVersion() -> AppVersion? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            return nil
        }
        return AppVersion(raw)
    }

    static func latestRelease(currentVersion: AppVersion) async throws -> AppUpdateRelease? {
        var request = URLRequest(
            url: releasesURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Tumio/\(currentVersion.description)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppUpdateError.invalidFeedResponse
        }
        if http.statusCode == 404 {
            return nil
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AppUpdateError.httpStatus(http.statusCode)
        }
        let releases: [GitHubReleaseDTO]
        do {
            releases = try JSONDecoder().decode([GitHubReleaseDTO].self, from: data)
        } catch {
            throw AppUpdateError.invalidFeedResponse
        }

        let stable = releases
            .filter { !$0.draft && !$0.prerelease }
            .compactMap { release -> (GitHubReleaseDTO, AppVersion)? in
                guard let version = AppVersion(release.tagName) else { return nil }
                return (release, version)
            }
        guard let latest = stable.max(by: { $0.1 < $1.1 }) else {
            return nil
        }
        let (release, version) = latest
        guard version > currentVersion else {
            return nil
        }

        let zipAssets = release.assets.filter {
            $0.name.lowercased().hasSuffix(".zip") && $0.name.lowercased().contains("tumio")
        }
        let preferredAsset = zipAssets.first {
            $0.name.localizedCaseInsensitiveContains(version.description)
        } ?? zipAssets.first
        guard let asset = preferredAsset else {
            throw AppUpdateError.missingAsset(version.description)
        }
        let checksumAsset = release.assets.first {
            $0.name == asset.name + ".sha256"
                || $0.name.lowercased() == "sha256sums.txt"
        }
        var digest: String?
        if let rawDigest = asset.digest?.lowercased(), rawDigest.hasPrefix("sha256:") {
            let value = String(rawDigest.dropFirst("sha256:".count))
            if value.count == 64, value.allSatisfy(\.isHexDigit) {
                digest = value
            }
        }
        guard checksumAsset != nil || digest != nil else {
            throw AppUpdateError.missingChecksum
        }
        return AppUpdateRelease(
            version: version,
            tag: release.tagName,
            name: release.name ?? release.tagName,
            notes: release.body ?? "",
            pageURL: release.htmlURL,
            assetName: asset.name,
            assetURL: asset.browserDownloadURL,
            assetSize: asset.size,
            checksumURL: checksumAsset?.browserDownloadURL,
            expectedSHA256: digest
        )
    }

    static func downloadAndPrepare(
        release: AppUpdateRelease,
        updatesRoot: URL = AppUpdateService.updatesRoot
    ) async throws -> PreparedAppUpdate {
        let fileManager = FileManager.default
        let runRoot = updatesRoot.appendingPathComponent(
            "run-\(UUID().uuidString)",
            isDirectory: true
        )
        do {
            try fileManager.createDirectory(at: runRoot, withIntermediateDirectories: true)
            let zipURL = runRoot.appendingPathComponent(release.assetName, isDirectory: false)
            try await download(release.assetURL, to: zipURL)

            let attributes = try fileManager.attributesOfItem(atPath: zipURL.path)
            let actualSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            if release.assetSize > 0, actualSize != release.assetSize {
                throw AppUpdateError.downloadFailed
            }

            let actualHash = try sha256(of: zipURL)
            if let expected = release.expectedSHA256,
               expected.caseInsensitiveCompare(actualHash) != .orderedSame {
                throw AppUpdateError.checksumMismatch(expected: expected, actual: actualHash)
            }
            if let checksumURL = release.checksumURL {
                let checksumData = try await fetch(checksumURL)
                guard let checksumText = String(data: checksumData, encoding: .utf8),
                      let expected = firstSHA256(in: checksumText) else {
                    throw AppUpdateError.missingChecksum
                }
                guard expected.caseInsensitiveCompare(actualHash) == .orderedSame else {
                    throw AppUpdateError.checksumMismatch(expected: expected, actual: actualHash)
                }
            } else if release.expectedSHA256 == nil {
                throw AppUpdateError.missingChecksum
            }

            let extractRoot = runRoot.appendingPathComponent("extract", isDirectory: true)
            try fileManager.createDirectory(at: extractRoot, withIntermediateDirectories: true)
            let result = try await runTool(
                "/usr/bin/ditto",
                ["-x", "-k", zipURL.path, extractRoot.path]
            )
            guard result.status == 0 else {
                throw AppUpdateError.extractionFailed(result.output)
            }
            let entries = try fileManager.contentsOfDirectory(
                at: extractRoot,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            let appBundles = entries.filter { $0.pathExtension == "app" }
            guard appBundles.count == 1, let newAppURL = appBundles.first else {
                throw AppUpdateError.invalidBundle
            }
            try await validate(newAppURL: newAppURL, release: release)
            return PreparedAppUpdate(release: release, runRoot: runRoot, newAppURL: newAppURL)
        } catch {
            try? fileManager.removeItem(at: runRoot)
            throw error
        }
    }

    static var runningAppBundleURL: URL {
        Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath()
    }

    static func validateInstallLocation(_ appURL: URL) throws {
        let path = appURL.standardizedFileURL.path
        if path.contains("/AppTranslocation/") {
            throw AppUpdateError.installLocationNotWritable(path)
        }
        let parent = appURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw AppUpdateError.installLocationNotWritable(parent.path)
        }
    }

    static func launchInstaller(
        prepared: PreparedAppUpdate,
        appURL: URL,
        updatesRoot: URL = AppUpdateService.updatesRoot
    ) throws {
        let fileManager = FileManager.default
        let newAppURL = prepared.newAppURL
        guard fileManager.fileExists(atPath: newAppURL.path),
              fileManager.fileExists(atPath: prepared.runRoot.path) else {
            throw AppUpdateError.installFilesMissing
        }
        try validateInstallLocation(appURL)
        try fileManager.createDirectory(at: updatesRoot, withIntermediateDirectories: true)
        let helperURL = updatesRoot.appendingPathComponent("update-helper.sh", isDirectory: false)
        let logURL = updatesRoot.appendingPathComponent("update.log", isDirectory: false)
        let script = #"""
        #!/bin/sh
        set -u
        pid="$1"
        target="$2"
        new="$3"
        stage="$4"
        log="$5"
        exec >> "$log" 2>&1
        echo "=== Tumio app update ==="
        echo "target=$target"
        while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
        if [ ! -d "$new" ]; then echo "new app missing"; exit 1; fi
        if [ ! -d "$target" ]; then echo "target app missing"; exit 1; fi
        parent="$(dirname "$target")"
        if [ ! -w "$parent" ]; then echo "target directory not writable"; exit 1; fi
        backup="${target}.tumio-update-backup"
        rm -rf "$backup"
        if ! mv "$target" "$backup"; then echo "backup failed"; exit 1; fi
        if mv "$new" "$target"; then
            echo "replacement complete"
            /usr/bin/xattr -dr com.apple.quarantine "$target" 2>/dev/null || true
            if /usr/bin/open "$target"; then
                rm -rf "$stage"
                rm -rf "$backup"
                echo "relaunched"
            else
                echo "relaunch failed; restoring"
                rm -rf "$target"
                mv "$backup" "$target" || true
                /usr/bin/open "$target" || true
                exit 1
            fi
        else
            echo "replacement failed; restoring"
            mv "$backup" "$target" || true
            exit 1
        fi
        """#
        try script.write(to: helperURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperURL.path)
        if !fileManager.fileExists(atPath: logURL.path) {
            fileManager.createFile(atPath: logURL.path, contents: nil)
        }
        guard let logHandle = try? FileHandle(forWritingTo: logURL) else {
            throw AppUpdateError.installHelperFailed("无法写入更新日志")
        }
        try logHandle.seekToEnd()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            helperURL.path,
            String(getpid()),
            appURL.path,
            newAppURL.path,
            prepared.runRoot.path,
            logURL.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = logHandle
        process.standardError = logHandle
        do {
            try process.run()
        } catch {
            throw AppUpdateError.installHelperFailed(error.localizedDescription)
        }
    }

    static var updatesRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent("Tumio/AppUpdates", isDirectory: true)
    }

    private static func validate(newAppURL: URL, release: AppUpdateRelease) async throws {
        guard let bundle = Bundle(url: newAppURL),
              let executableURL = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw AppUpdateError.invalidBundle
        }
        guard bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw AppUpdateError.invalidBundle
        }
        guard let rawVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let version = AppVersion(rawVersion) else {
            throw AppUpdateError.invalidBundle
        }
        guard version == release.version else {
            throw AppUpdateError.versionMismatch(
                expected: release.version.description,
                actual: version.description
            )
        }
        if let minimum = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String,
           let minimumVersion = AppVersion(minimum) {
            let os = ProcessInfo.processInfo.operatingSystemVersion
            if let currentOS = AppVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
               currentOS < minimumVersion {
                throw AppUpdateError.unsupportedSystemVersion(minimum)
            }
        }
        let signature = try await runTool(
            "/usr/bin/codesign",
            ["--verify", "--deep", "--strict", newAppURL.path]
        )
        guard signature.status == 0 else {
            throw AppUpdateError.signatureCheckFailed(signature.output)
        }
    }

    private static func download(_ url: URL, to destination: URL) async throws {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 120
        )
        request.setValue("Tumio/\(currentAppVersion()?.description ?? "unknown")", forHTTPHeaderField: "User-Agent")
        let (temporaryURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw AppUpdateError.downloadFailed
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Tumio/\(currentAppVersion()?.description ?? "unknown")", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw AppUpdateError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return data
    }

    private static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func firstSHA256(in text: String) -> String? {
        for token in text.split(whereSeparator: { $0.isWhitespace }) {
            let candidate = String(token).lowercased()
            if candidate.count == 64, candidate.allSatisfy(\.isHexDigit) {
                return candidate
            }
        }
        return nil
    }

    private static func runTool(
        _ executable: String,
        _ arguments: [String]
    ) async throws -> (status: Int32, output: String) {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return (
                process.terminationStatus,
                String(data: data, encoding: .utf8) ?? ""
            )
        }.value
    }
}
