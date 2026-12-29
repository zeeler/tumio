import Foundation

enum ModelRuntimeConfig: String {
    case qwenImage21 = "qwen_image_21"
    case qwenImage21Turbo = "qwen_image_21_turbo"
    case flux3ImageKlein = "flux3_klein"
}

struct ModelDownloadSource: Hashable {
    let repoID: String
    let revision: String
    let subdirectory: String
    let allowPatterns: [String]?
}

struct ModelSpec: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let quantization: String
    let runtimeConfig: ModelRuntimeConfig
    let supportedSteps: [Int]
    let defaultSteps: Int
    let downloadBytes: Int64
    let minimumRAMGB: Int
    let comfortableRAMGB: Int
    let supportsReferenceImages: Bool
    let isUncensored: Bool
    let isExternalAdoptable: Bool
    let loraFilesByStep: [Int: String]
    let requiredModelFiles: [String]
    let downloads: [ModelDownloadSource]

    var requiresLoRA: Bool { !loraFilesByStep.isEmpty }
    var isFlux3ImageKlein: Bool { runtimeConfig == .flux3ImageKlein }
    var supportsPromptOptimization: Bool {
        runtimeConfig == .qwenImage21 || runtimeConfig == .qwenImage21Turbo
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: downloadBytes, countStyle: .decimal)
    }

    var stepsText: String {
        supportedSteps.sorted().map { "\($0)" }.joined(separator: " / ") + " 步"
    }

    var badgeText: String {
        var parts = [quantization]
        if isUncensored { parts.append("无审查微调") }
        if runtimeConfig == .qwenImage21Turbo { parts.append("官方 Turbo") }
        if runtimeConfig == .flux3ImageKlein { parts.append("FLUX 3") }
        return parts.joined(separator: " · ")
    }
}

enum ModelCatalog {
    static let chatrOmni = ModelSpec(
        id: "chatr-omni-4bit",
        name: "Qwen-Image-2.1 · ChatR Omni 4-bit",
        summary: "基于 Qwen-Image-2.1 的社区无审查 Omni 微调；支持 4/8 步 Turbo LoRA 和参考图编辑。",
        quantization: "4-bit",
        runtimeConfig: .qwenImage21,
        supportedSteps: [4, 8, 35],
        defaultSteps: 8,
        downloadBytes: 11_982_028_868,
        minimumRAMGB: 24,
        comfortableRAMGB: 32,
        supportsReferenceImages: true,
        isUncensored: true,
        isExternalAdoptable: true,
        loraFilesByStep: [
            4: "chatrlabs-omni-turbo-4step-fp32.safetensors",
            8: "chatrlabs-omni-turbo-8step-fp32.safetensors"
        ],
        requiredModelFiles: [
            "model_index.json",
            "mflux_model.json",
            "transformer/config.json",
            "transformer/0.safetensors",
            "transformer/1.safetensors",
            "transformer/model.safetensors.index.json",
            "vae/config.json",
            "vae/0.safetensors",
            "vae/model.safetensors.index.json",
            "text_encoder/config.json",
            "text_encoder/0.safetensors",
            "text_encoder/1.safetensors",
            "text_encoder/2.safetensors",
            "text_encoder/model.safetensors.index.json",
            "scheduler/scheduler_config.json"
        ],
        downloads: [
            ModelDownloadSource(
                repoID: "VisualInference/ChatR-Omni-Image-2.1-Uncensored-MLX-4bit",
                revision: "2f02ad877d551717c1e203d62e386ccf58ea6c2e",
                subdirectory: "model",
                allowPatterns: nil
            ),
            ModelDownloadSource(
                repoID: "chatrlabs/Qwen-Image-2.1-Uncensored-Omni-LoRA-v0.1",
                revision: "a0a789472436e4b350472cbcff63d8731324d2b4",
                subdirectory: "lora",
                allowPatterns: [
                    "chatrlabs-omni-turbo-4step-fp32.safetensors",
                    "chatrlabs-omni-turbo-8step-fp32.safetensors"
                ]
            )
        ]
    )

    static let turbo4bit = ModelSpec(
        id: "qwen-image-2.1-turbo-4bit",
        name: "Qwen-Image-2.1 Turbo 4-bit",
        summary: "官方 8 步蒸馏版；标准权重，适合作为速度型替代。",
        quantization: "4-bit",
        runtimeConfig: .qwenImage21Turbo,
        supportedSteps: [8],
        defaultSteps: 8,
        downloadBytes: 9_963_448_387,
        minimumRAMGB: 24,
        comfortableRAMGB: 32,
        supportsReferenceImages: true,
        isUncensored: false,
        isExternalAdoptable: false,
        loraFilesByStep: [:],
        requiredModelFiles: [
            "model_index.json",
            "manifest.json",
            "transformer/config.json",
            "transformer/0.safetensors",
            "transformer/1.safetensors",
            "transformer/model.safetensors.index.json",
            "vae/config.json",
            "vae/0.safetensors",
            "vae/model.safetensors.index.json",
            "text_encoder/config.json",
            "text_encoder/0.safetensors",
            "text_encoder/1.safetensors",
            "text_encoder/2.safetensors",
            "text_encoder/model.safetensors.index.json",
            "scheduler/scheduler_config.json"
        ],
        downloads: [
            ModelDownloadSource(
                repoID: "mflux-community/qwen-image-2-1-turbo-mflux-q4",
                revision: "84970354375db04f65d3cd23ee7890ca11956e37",
                subdirectory: "model",
                allowPatterns: nil
            )
        ]
    )

    static let turbo8bit = ModelSpec(
        id: "qwen-image-2.1-turbo-8bit",
        name: "Qwen-Image-2.1 Turbo 8-bit",
        summary: "更高精度的官方 Turbo；32GB 机器可以尝试，但内存余量较小。",
        quantization: "8-bit",
        runtimeConfig: .qwenImage21Turbo,
        supportedSteps: [8],
        defaultSteps: 8,
        downloadBytes: 17_785_505_949,
        minimumRAMGB: 32,
        comfortableRAMGB: 48,
        supportsReferenceImages: true,
        isUncensored: false,
        isExternalAdoptable: false,
        loraFilesByStep: [:],
        requiredModelFiles: [
            "model_index.json",
            "manifest.json",
            "transformer/config.json",
            "transformer/0.safetensors",
            "transformer/1.safetensors",
            "transformer/2.safetensors",
            "transformer/3.safetensors",
            "transformer/model.safetensors.index.json",
            "vae/config.json",
            "vae/0.safetensors",
            "vae/model.safetensors.index.json",
            "text_encoder/config.json",
            "text_encoder/0.safetensors",
            "text_encoder/1.safetensors",
            "text_encoder/2.safetensors",
            "text_encoder/3.safetensors",
            "text_encoder/4.safetensors",
            "text_encoder/model.safetensors.index.json",
            "scheduler/scheduler_config.json"
        ],
        downloads: [
            ModelDownloadSource(
                repoID: "mflux-community/qwen-image-2-1-turbo-mflux-q8",
                revision: "1995ec1590115ef6d27c9e8b3930afa6412a5fb2",
                subdirectory: "model",
                allowPatterns: nil
            )
        ]
    )

    static let flux3Klein4bit = ModelSpec(
        id: "flux3-image-klein-4bit",
        name: "FLUX 3 Image Klein 4-bit",
        summary: "Black Forest Labs 的 5.6B 文生图/参考图编辑模型，最多 10 张参考图；提示词使用完整场景描述；MFLUX 社区 4-bit 预量化；遵循原模型 FLUX Kommunity 许可。",
        quantization: "4-bit",
        runtimeConfig: .flux3ImageKlein,
        supportedSteps: [16],
        defaultSteps: 16,
        downloadBytes: 5_333_804_349,
        minimumRAMGB: 24,
        comfortableRAMGB: 48,
        supportsReferenceImages: true,
        isUncensored: false,
        isExternalAdoptable: false,
        loraFilesByStep: [:],
        requiredModelFiles: [
            "manifest.json",
            "text_encoder/0.safetensors",
            "text_encoder/chat_template.jinja",
            "text_encoder/model.safetensors.index.json",
            "text_encoder/tokenizer.json",
            "text_encoder/tokenizer_config.json",
            "transformer/0.safetensors",
            "transformer/1.safetensors",
            "transformer/model.safetensors.index.json",
            "vae/0.safetensors",
            "vae/model.safetensors.index.json"
        ],
        downloads: [
            ModelDownloadSource(
                repoID: "mflux-community/flux-3-image-klein-mflux-q4",
                revision: "79c0034de040c460e9685bf0127f40af042a2abe",
                subdirectory: "model",
                allowPatterns: nil
            )
        ]
    )

    static let flux3Klein8bit = ModelSpec(
        id: "flux3-image-klein-8bit",
        name: "FLUX 3 Image Klein 8-bit",
        summary: "FLUX 3 Image Klein 的 8-bit MFLUX 预量化版；提示词使用完整场景描述；更高精度，32GB 机器建议实测；最多 10 张参考图。",
        quantization: "8-bit",
        runtimeConfig: .flux3ImageKlein,
        supportedSteps: [16],
        defaultSteps: 16,
        downloadBytes: 9_918_473_924,
        minimumRAMGB: 32,
        comfortableRAMGB: 48,
        supportsReferenceImages: true,
        isUncensored: false,
        isExternalAdoptable: false,
        loraFilesByStep: [:],
        requiredModelFiles: [
            "manifest.json",
            "text_encoder/0.safetensors",
            "text_encoder/1.safetensors",
            "text_encoder/chat_template.jinja",
            "text_encoder/model.safetensors.index.json",
            "text_encoder/tokenizer.json",
            "text_encoder/tokenizer_config.json",
            "transformer/0.safetensors",
            "transformer/1.safetensors",
            "transformer/2.safetensors",
            "transformer/model.safetensors.index.json",
            "vae/0.safetensors",
            "vae/model.safetensors.index.json"
        ],
        downloads: [
            ModelDownloadSource(
                repoID: "mflux-community/flux-3-image-klein-mflux-q8",
                revision: "7e46237dea3999a9792959f5e000aeb1b9f9e7df",
                subdirectory: "model",
                allowPatterns: nil
            )
        ]
    )

    static let all: [ModelSpec] = [
        chatrOmni, turbo4bit, turbo8bit, flux3Klein4bit, flux3Klein8bit
    ]

    static func spec(for id: String?) -> ModelSpec? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }
}

struct InstalledModel: Identifiable {
    let spec: ModelSpec
    let modelURL: URL
    let loraRootURL: URL?
    let isAppManaged: Bool

    var id: String { spec.id }

    func loraURL(for step: Int) -> URL? {
        guard let filename = spec.loraFilesByStep[step], let loraRootURL else { return nil }
        return loraRootURL.appendingPathComponent(filename)
    }
}

enum ModelFitLevel {
    case checking
    case recommended
    case compatible
    case optional
    case insufficientMemory
    case insufficientDisk
    case unsupportedPlatform
}

struct ModelFit {
    let level: ModelFitLevel
    let title: String
    let detail: String

    var canInstall: Bool {
        switch level {
        case .insufficientMemory, .insufficientDisk, .unsupportedPlatform, .checking:
            return false
        case .recommended, .compatible, .optional:
            return true
        }
    }
}

enum ModelStore {
    static var modelsRoot: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return support.appendingPathComponent("Tumio/Models", isDirectory: true)
    }

    static func appManagedModelURL(for spec: ModelSpec) -> URL {
        modelsRoot.appendingPathComponent(spec.id, isDirectory: true)
    }

    static func downloadModelURL(for spec: ModelSpec) -> URL {
        appManagedModelURL(for: spec).appendingPathComponent("model", isDirectory: true)
    }

    static func downloadLoraURL(for spec: ModelSpec) -> URL {
        appManagedModelURL(for: spec).appendingPathComponent("lora", isDirectory: true)
    }

    static func scan(dataDirectory: URL) -> [String: InstalledModel] {
        var found: [String: InstalledModel] = [:]
        let hfHub = dataDirectory.appendingPathComponent("hf_cache/hub", isDirectory: true)

        for spec in ModelCatalog.all {
            if let appManaged = scanAppManaged(spec) {
                found[spec.id] = appManaged
                continue
            }
            if spec.isExternalAdoptable,
               let external = scanExternal(spec, hfHub: hfHub) {
                found[spec.id] = external
            }
        }
        return found
    }

    static func scanAppManaged(_ spec: ModelSpec) -> InstalledModel? {
        let modelURL = downloadModelURL(for: spec)
        guard requiredFilesExist(spec.requiredModelFiles, in: modelURL) else { return nil }
        var loraURL: URL?
        if spec.requiresLoRA {
            let candidate = downloadLoraURL(for: spec)
            let filenames = Array(spec.loraFilesByStep.values)
            guard requiredFilesExist(filenames, in: candidate) else { return nil }
            loraURL = candidate
        }
        return InstalledModel(spec: spec, modelURL: modelURL, loraRootURL: loraURL, isAppManaged: true)
    }

    private static func scanExternal(_ spec: ModelSpec, hfHub: URL) -> InstalledModel? {
        guard let modelDownload = spec.downloads.first,
              let modelURL = cachedSnapshot(
                  repoID: modelDownload.repoID,
                  revision: modelDownload.revision,
                  hfHub: hfHub,
                  requiredFiles: spec.requiredModelFiles
              ) else { return nil }

        var loraURL: URL?
        if spec.requiresLoRA {
            guard let loraDownload = spec.downloads.first(where: { !$0.subdirectory.isEmpty && $0.subdirectory != "model" }),
                  let candidate = cachedSnapshot(
                      repoID: loraDownload.repoID,
                      revision: loraDownload.revision,
                      hfHub: hfHub,
                      requiredFiles: Array(spec.loraFilesByStep.values)
                  ) else { return nil }
            loraURL = candidate
        }
        return InstalledModel(spec: spec, modelURL: modelURL, loraRootURL: loraURL, isAppManaged: false)
    }

    static func cachedSnapshot(repoID: String, revision: String, hfHub: URL, requiredFiles: [String]) -> URL? {
        let repoFolder = hfHub.appendingPathComponent(
            "models--" + repoID.replacingOccurrences(of: "/", with: "--"),
            isDirectory: true
        )
        let snapshots = repoFolder.appendingPathComponent("snapshots", isDirectory: true)
        let directories = (try? FileManager.default.contentsOfDirectory(
            at: snapshots, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )) ?? []
        let sorted = directories.sorted {
            if $0.lastPathComponent == revision { return true }
            if $1.lastPathComponent == revision { return false }
            return $0.lastPathComponent > $1.lastPathComponent
        }
        for directory in sorted where requiredFilesExist(requiredFiles, in: directory) {
            return directory
        }
        return nil
    }

    static func requiredFilesExist(_ files: [String], in directory: URL) -> Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    static func installIsValid(_ installed: InstalledModel) -> Bool {
        guard requiredFilesExist(installed.spec.requiredModelFiles, in: installed.modelURL) else { return false }
        if installed.spec.requiresLoRA {
            guard let loraRootURL = installed.loraRootURL else { return false }
            return requiredFilesExist(Array(installed.spec.loraFilesByStep.values), in: loraRootURL)
        }
        return true
    }

    static func directoryBytes(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let fileSize = values.fileSize else { continue }
            total += Int64(fileSize)
        }
        return total
    }

    static func removeAppManaged(_ installed: InstalledModel) throws {
        guard installed.isAppManaged else { return }
        let directory = appManagedModelURL(for: installed.spec).standardizedFileURL
        let root = modelsRoot.standardizedFileURL
        guard directory.path == root.appendingPathComponent(installed.spec.id).path else {
            throw NSError(domain: "TumioModelStore", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "拒绝删除意外的目录"])
        }
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}
