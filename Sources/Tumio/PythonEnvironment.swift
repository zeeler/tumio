import Foundation

struct PythonCandidate: Identifiable, Hashable {
    let path: String
    let version: String
    let major: Int
    let minor: Int
    let architecture: String
    let isVenv: Bool

    var id: String { path }
    var isSupportedVersion: Bool { major > 3 || (major == 3 && minor >= 11) }
    var isAppleSiliconNative: Bool { architecture == "arm64" }
    var isUsableBase: Bool { isSupportedVersion && isAppleSiliconNative && !isVenv }

    var displayName: String {
        "Python \(version) · \(path)"
    }
}

enum PythonEnvironmentProbe {
    static func discoverCandidates(extraPaths: [String] = []) -> [PythonCandidate] {
        var paths = Set<String>()
        for path in extraPaths where !path.isEmpty {
            paths.insert(path)
        }

        for directory in ["/opt/homebrew/bin", "/usr/local/bin"] {
            paths.formUnion(executables(in: directory, prefix: "python3"))
        }
        for path in ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"] {
            paths.insert(path)
        }
        for version in ["3.11", "3.12", "3.13", "3.14", "3.15"] {
            paths.insert("/opt/homebrew/opt/python@\(version)/bin/python\(version)")
        }

        paths.formUnion(versionedPythonPaths(root: "/Library/Frameworks/Python.framework/Versions"))
        paths.formUnion(versionedPythonPaths(root: NSHomeDirectory() + "/.local/share/uv/python"))
        paths.formUnion(pyenvPaths())
        for root in ["miniconda3", "anaconda3", "miniforge3", "mambaforge"] {
            paths.insert(NSHomeDirectory() + "/\(root)/bin/python3")
        }

        if let discovered = pythonFromEnvironmentPath() {
            paths.insert(discovered)
        }

        var seen = Set<String>()
        var candidates: [PythonCandidate] = []
        for path in paths.sorted() where FileManager.default.isExecutableFile(atPath: path) {
            guard let candidate = inspect(path: path) else { continue }
            guard seen.insert(candidate.path).inserted else { continue }
            candidates.append(candidate)
        }
        return candidates.sorted(by: preferredSort)
    }

    static func preferredBase(from candidates: [PythonCandidate]) -> PythonCandidate? {
        candidates.filter(\.isUsableBase).first
    }

    static func inspect(path: String) -> PythonCandidate? {
        let script = """
import json, platform, sys
print(json.dumps({
  "version": platform.python_version(),
  "major": sys.version_info[0],
  "minor": sys.version_info[1],
  "arch": platform.machine(),
  "executable": sys.executable,
  "is_venv": sys.prefix != sys.base_prefix
}))
"""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-c", script]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.03)
        }
        if process.isRunning {
            process.terminate()
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        _ = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let line = String(data: data, encoding: .utf8)?
                .split(separator: "\n").last,
              let payload = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let version = payload["version"] as? String,
              let major = payload["major"] as? Int,
              let minor = payload["minor"] as? Int,
              let arch = payload["arch"] as? String,
              let executable = payload["executable"] as? String else {
            return nil
        }
        return PythonCandidate(
            path: executable,
            version: version,
            major: major,
            minor: minor,
            architecture: arch,
            isVenv: (payload["is_venv"] as? Bool) ?? false
        )
    }

    private static func preferredSort(_ lhs: PythonCandidate, _ rhs: PythonCandidate) -> Bool {
        if lhs.isUsableBase != rhs.isUsableBase { return lhs.isUsableBase }
        let order: [Int: Int] = [12: 0, 13: 1, 11: 2, 14: 3]
        let leftRank = order[lhs.minor] ?? 10
        let rightRank = order[rhs.minor] ?? 10
        if leftRank != rightRank { return leftRank < rightRank }
        if lhs.minor != rhs.minor { return lhs.minor > rhs.minor }
        return lhs.path < rhs.path
    }

    private static func executables(in directory: String, prefix: String) -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return urls.filter { $0.hasPrefix(prefix) && !$0.contains("-config") }
            .map { directory + "/" + $0 }
    }

    private static func versionedPythonPaths(root: String) -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        var found: [String] = []
        for entry in urls {
            let bin = root + "/" + entry + "/bin"
            for name in ["python3", "python3.11", "python3.12", "python3.13"] {
                let path = bin + "/" + name
                if FileManager.default.isExecutableFile(atPath: path) {
                    found.append(path)
                }
            }
        }
        return found
    }

    private static func pyenvPaths() -> [String] {
        let root = NSHomeDirectory() + "/.pyenv/versions"
        let urls = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        return urls.map { root + "/" + $0 + "/bin/python3" }
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func pythonFromEnvironmentPath() -> String? {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
            + (environment["PATH"] ?? "")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", "-c", "import sys; print(sys.executable)"]
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) else {
                return nil
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}

struct EnvironmentInstallError: Error {
    let message: String
    let logTail: String
}

enum PythonEnvironmentInstaller {
    static let mfluxVersion = "0.24.0"

    static func install(
        basePython: String,
        engineRoot: URL,
        progress: @escaping (Double, String) -> Void
    ) -> Result<Void, EnvironmentInstallError> {
        let venvURL = engineRoot.appendingPathComponent("venv", isDirectory: true)
        let venvPython = venvURL.appendingPathComponent("bin/python").path
        let logURL = engineRoot.appendingPathComponent("setup.log")
        var logHandle: FileHandle?
        do {
            try FileManager.default.createDirectory(at: engineRoot, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: logURL.path) {
                try FileManager.default.removeItem(at: logURL)
            }
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
            logHandle = try FileHandle(forWritingTo: logURL)
        } catch {
            return .failure(EnvironmentInstallError(message: "无法创建运行环境目录：\(error.localizedDescription)", logTail: ""))
        }
        guard let logHandle else {
            return .failure(EnvironmentInstallError(message: "无法创建安装日志", logTail: ""))
        }
        defer { try? logHandle.close() }

        func finish(_ error: EnvironmentInstallError) -> Result<Void, EnvironmentInstallError> {
            let tail = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
            var final = error
            final = EnvironmentInstallError(
                message: error.message,
                logTail: String(tail.suffix(1_500))
            )
            return .failure(final)
        }

        var environment = ProcessInfo.processInfo.environment
        environment["PIP_NO_INPUT"] = "1"
        environment["PIP_DISABLE_PIP_VERSION_CHECK"] = "1"
        environment["PIP_PROGRESS_BAR"] = "off"
        environment["PYTHONUNBUFFERED"] = "1"
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
            + (environment["PATH"] ?? "")

        func run(_ executable: String, _ arguments: [String]) -> Int32 {
            logHandle.write((("$ " + executable + " " + arguments.joined(separator: " ") + "\n").data(using: .utf8) ?? Data()))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.environment = environment
            process.standardOutput = logHandle
            process.standardError = logHandle
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                return process.terminationStatus
            } catch {
                logHandle.write(("启动失败：\(error.localizedDescription)\n").data(using: .utf8) ?? Data())
                return 127
            }
        }

        progress(0.05, "创建独立的 Python 虚拟环境…")
        guard run(basePython, ["-m", "venv", "--clear", venvURL.path]) == 0,
              FileManager.default.isExecutableFile(atPath: venvPython) else {
            return finish(EnvironmentInstallError(message: "无法创建 Python 虚拟环境", logTail: ""))
        }

        progress(0.18, "准备 pip…")
        if run(venvPython, ["-m", "pip", "--version"]) != 0 {
            _ = run(venvPython, ["-m", "ensurepip", "--upgrade"])
        }
        guard run(venvPython, ["-m", "pip", "--version"]) == 0 else {
            return finish(EnvironmentInstallError(message: "虚拟环境中没有可用的 pip", logTail: ""))
        }

        progress(0.30, "安装 mflux \(mfluxVersion)…（可能需要几分钟）")
        let installCode = run(venvPython, [
            "-m", "pip", "install",
            "--disable-pip-version-check",
            "--no-input",
            "mflux==\(mfluxVersion)"
        ])
        guard installCode == 0 else {
            return finish(EnvironmentInstallError(message: "mflux 安装失败（pip 退出码 \(installCode)）", logTail: ""))
        }

        progress(0.95, "验证 MLX / MFLUX…")
        let verify = run(venvPython, [
            "-c",
            "import importlib.metadata as m, mlx.core, mflux; print(m.version('mflux'))"
        ])
        guard verify == 0 else {
            return finish(EnvironmentInstallError(message: "运行环境验证失败", logTail: ""))
        }

        progress(1.0, "运行环境已就绪")
        return .success(())
    }
}
