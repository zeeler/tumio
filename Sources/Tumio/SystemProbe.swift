import Darwin
import Foundation

struct SystemProfile: Equatable {
    let chip: String
    let cpuCores: Int
    let gpuCores: Int?
    let memoryGB: Int
    let macOSVersion: String
    let architecture: String
    let metalSupport: String?
    let freeDiskBytes: Int64
    let pythonVersion: String?
    let mlxVersion: String?
    let mfluxVersion: String?
    let pythonError: String?
    let checkedAt: Date

    var runtimeOK: Bool { pythonError == nil && mfluxVersion != nil }
    var freeDiskGB: Double { Double(freeDiskBytes) / 1_000_000_000 }
    var isAppleSilicon: Bool {
        architecture == "arm64" && chip.localizedCaseInsensitiveContains("Apple")
    }

    var summaryLine: String {
        "\(chip) · \(cpuCores) CPU / \(gpuCores.map(String.init) ?? "?") GPU · \(memoryGB)GB 内存"
    }
}

enum SystemProbe {
    static func collect(pythonPath: String, dataDirectory: URL) -> SystemProfile {
        let memoryBytes = sysctlUInt64("hw.memsize") ?? 0
        let chip = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let productVersion = sysctlString("kern.osproductversion") ?? "?"
        let buildVersion = sysctlString("kern.osversion") ?? ""
        let macOSVersion = buildVersion.isEmpty ? "macOS \(productVersion)" : "macOS \(productVersion) (\(buildVersion))"
        let graphics = graphicsInfo()
        let python = pythonInfo(pythonPath: pythonPath, dataDirectory: dataDirectory)
        return SystemProfile(
            chip: chip,
            cpuCores: ProcessInfo.processInfo.processorCount,
            gpuCores: graphics.cores,
            memoryGB: Int(memoryBytes / 1_073_741_824),
            macOSVersion: macOSVersion,
            architecture: architectureName,
            metalSupport: graphics.metal,
            freeDiskBytes: freeDiskBytes(),
            pythonVersion: python.python,
            mlxVersion: python.mlx,
            mfluxVersion: python.mflux,
            pythonError: python.error,
            checkedAt: Date()
        )
    }

    static func freeDiskBytes() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        if let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]) {
            if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                return important
            }
            if let capacity = values.volumeAvailableCapacity {
                return Int64(capacity)
            }
        }
        return 0
    }

    private static var architectureName: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    private static func graphicsInfo() -> (cores: Int?, metal: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPDisplaysDataType", "-json"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (nil, nil)
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let displays = root["SPDisplaysDataType"] as? [[String: Any]],
              let first = displays.first else { return (nil, nil) }
        let cores = (first["sppci_cores"] as? String).flatMap(Int.init)
        let rawMetal = first["spdisplays_mtlgpufamilysupport"] as? String
        let metal = rawMetal?.replacingOccurrences(of: "spdisplays_", with: "")
            .replacingOccurrences(of: "metal", with: "Metal ")
        return (cores, metal)
    }

    private static func pythonInfo(
        pythonPath: String,
        dataDirectory: URL
    ) -> (python: String?, mlx: String?, mflux: String?, error: String?) {
        let script = """
import json, platform, importlib.metadata as md
r = {"python": platform.python_version()}
try:
    import mlx.core
    import mflux
    from mflux.models.qwen21.variants.txt2img.qwen_image_21 import QwenImage21
    r["mlx"] = md.version("mlx")
    r["mflux"] = md.version("mflux")
    r["ok"] = True
except Exception as e:
    r["ok"] = False
    r["error"] = str(e)
print(json.dumps(r))
"""
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = ["-c", script]
        process.currentDirectoryURL = dataDirectory
        var environment = ProcessInfo.processInfo.environment
        environment["HF_HOME"] = dataDirectory.appendingPathComponent("hf_cache").path
        environment["HF_HUB_OFFLINE"] = "1"
        environment["HF_HUB_DISABLE_TELEMETRY"] = "1"
        environment["PYTHONUNBUFFERED"] = "1"
        process.environment = environment
        let output = Pipe()
        let errorOutput = Pipe()
        process.standardOutput = output
        process.standardError = errorOutput
        do {
            try process.run()
        } catch {
            return (nil, nil, nil, "无法启动 Python：\(error.localizedDescription)")
        }
        let deadline = Date().addingTimeInterval(45)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
            return (nil, nil, nil, "Python / MFLUX 检测超时")
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorOutput.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let line = String(data: data, encoding: .utf8)?
                .split(separator: "\n").last,
              let payload = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            let message = String(data: errorData, encoding: .utf8) ?? "未知错误"
            return (nil, nil, nil, "MFLUX 导入失败：\(message.suffix(240))")
        }
        if (payload["ok"] as? Bool) == true {
            return (
                payload["python"] as? String,
                payload["mlx"] as? String,
                payload["mflux"] as? String,
                nil
            )
        }
        return (nil, nil, nil, payload["error"] as? String ?? "MFLUX 导入失败")
    }
}
