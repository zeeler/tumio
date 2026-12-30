import Foundation

struct ModelUpdateDownloadSource: Codable, Hashable {
    let repoID: String
    let revision: String
    let subdirectory: String
    let allowPatterns: [String]?
}

enum ModelUpdateCandidateKind: String, Codable {
    case current
    case family
}

struct ModelUpdateCandidate: Codable, Identifiable, Equatable {
    let id: String
    let modelID: String?
    let kind: ModelUpdateCandidateKind
    let title: String
    let summary: String
    let sources: [String]
    let sourceURL: String?
    let compatible: Bool
    let downloads: [ModelUpdateDownloadSource]?
    let estimatedBytes: Int64?
    let notes: [String]?

    var estimatedSizeText: String? {
        guard let estimatedBytes, estimatedBytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: estimatedBytes, countStyle: .decimal)
    }
}

struct ModelUpdateSourceStatus: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let ok: Bool
    let detail: String
}

struct ModelUpdateReport: Codable {
    let modelID: String
    let modelName: String
    let checkedAt: String
    let currentModelChecked: Bool
    let candidates: [ModelUpdateCandidate]
    let sources: [ModelUpdateSourceStatus]
    let errors: [String]
}

struct ModelUpdateEvent: Decodable {
    let type: String
    let message: String?
    let report: ModelUpdateReport?
}

struct ModelUpdateQuery: Encodable {
    let huggingFaceEndpoints: [String]
    let model: ModelUpdateQueryModel

    static func make(
        spec: ModelSpec,
        downloads: [ModelUpdateDownloadSource],
        hfEndpoints: [String]
    ) -> ModelUpdateQuery {
        ModelUpdateQuery(
            huggingFaceEndpoints: hfEndpoints,
            model: ModelUpdateQueryModel(
                id: spec.id,
                name: spec.name,
                runtimeConfig: spec.runtimeConfig.rawValue,
                family: spec.updateFamily,
                familyVersion: spec.updateFamilyVersion,
                quantization: spec.quantization,
                downloads: downloads,
                requiredModelFiles: spec.requiredModelFiles,
                requiredLoraFiles: Array(spec.loraFilesByStep.values).sorted(),
                sizeBytes: spec.downloadBytes
            )
        )
    }
}

struct ModelUpdateQueryModel: Encodable {
    let id: String
    let name: String
    let runtimeConfig: String
    let family: String
    let familyVersion: String
    let quantization: String
    let downloads: [ModelUpdateDownloadSource]
    let requiredModelFiles: [String]
    let requiredLoraFiles: [String]
    let sizeBytes: Int64
}

struct ModelInstallRecord: Codable {
    let modelID: String
    let updatedAt: String
    let downloads: [ModelUpdateDownloadSource]
}

extension ModelSpec {
    var updateFamily: String {
        switch runtimeConfig {
        case .qwenImage21, .qwenImage21Turbo:
            return "qwen-image"
        case .flux3ImageKlein:
            return "flux"
        }
    }

    var updateFamilyVersion: String {
        switch runtimeConfig {
        case .qwenImage21, .qwenImage21Turbo:
            return "2.1"
        case .flux3ImageKlein:
            return "3"
        }
    }
}

enum ModelUpdateStore {
    static let installRecordFilename = "tumio-install.json"

    static func recordURL(in modelRoot: URL) -> URL {
        modelRoot.appendingPathComponent(installRecordFilename, isDirectory: false)
    }

    static func recordURL(for spec: ModelSpec) -> URL {
        recordURL(in: ModelStore.appManagedModelURL(for: spec))
    }

    static func loadRecord(for spec: ModelSpec) -> ModelInstallRecord? {
        let url = recordURL(for: spec)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ModelInstallRecord.self, from: data)
    }

    static func saveRecord(_ record: ModelInstallRecord, in modelRoot: URL) throws {
        try FileManager.default.createDirectory(at: modelRoot, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: recordURL(in: modelRoot), options: .atomic)
    }

    static func saveRecord(_ record: ModelInstallRecord, for spec: ModelSpec) throws {
        try saveRecord(record, in: ModelStore.appManagedModelURL(for: spec))
    }

    static func recordFromSpec(_ spec: ModelSpec) -> ModelInstallRecord {
        record(
            modelID: spec.id,
            downloads: spec.downloads.map {
                ModelUpdateDownloadSource(
                    repoID: $0.repoID,
                    revision: $0.revision,
                    subdirectory: $0.subdirectory,
                    allowPatterns: $0.allowPatterns
                )
            }
        )
    }

    static func record(
        modelID: String,
        downloads: [ModelUpdateDownloadSource]
    ) -> ModelInstallRecord {
        ModelInstallRecord(
            modelID: modelID,
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            downloads: downloads
        )
    }

    static func currentDownloads(
        for spec: ModelSpec,
        installed: InstalledModel
    ) -> [ModelUpdateDownloadSource] {
        if installed.isAppManaged,
           let record = loadRecord(for: spec),
           !record.downloads.isEmpty {
            return record.downloads
        }

        return spec.downloads.map { source in
            var revision = source.revision
            if !installed.isAppManaged {
                if source.subdirectory == "model" {
                    revision = installed.modelURL.lastPathComponent
                } else if source.subdirectory == "lora",
                          let loraRoot = installed.loraRootURL {
                    revision = loraRoot.lastPathComponent
                }
            }
            return ModelUpdateDownloadSource(
                repoID: source.repoID,
                revision: revision,
                subdirectory: source.subdirectory,
                allowPatterns: source.allowPatterns
            )
        }
    }
}

enum ModelUpdateInstallError: LocalizedError {
    case missingSubdirectory(String)
    case missingRequiredFiles(String)
    case invalidRecord

    var errorDescription: String? {
        switch self {
        case .missingSubdirectory(let name):
            return "更新包缺少目录：\(name)"
        case .missingRequiredFiles(let name):
            return "更新包缺少必要文件：\(name)"
        case .invalidRecord:
            return "模型安装记录 id 不匹配"
        }
    }
}

enum ModelUpdateInstaller {
    /// Validate the downloaded update and swap it into the app-managed model path.
    /// The previous app-managed model is restored if any step fails.
    static func apply(
        stagingRoot: URL,
        finalRoot: URL,
        backupRoot: URL,
        spec: ModelSpec,
        record: ModelInstallRecord
    ) throws {
        guard record.modelID == spec.id else {
            throw ModelUpdateInstallError.invalidRecord
        }

        let fileManager = FileManager.default
        let requiredSubdirectories = Set(spec.downloads.map(\.subdirectory))
        for subdirectory in requiredSubdirectories {
            let url = stagingRoot.appendingPathComponent(subdirectory, isDirectory: true)
            guard fileManager.fileExists(atPath: url.path) else {
                throw ModelUpdateInstallError.missingSubdirectory(subdirectory)
            }
        }

        let stagedModel = stagingRoot.appendingPathComponent("model", isDirectory: true)
        guard ModelStore.requiredFilesExist(spec.requiredModelFiles, in: stagedModel) else {
            throw ModelUpdateInstallError.missingRequiredFiles("模型权重")
        }
        if spec.requiresLoRA {
            let stagedLoRA = stagingRoot.appendingPathComponent("lora", isDirectory: true)
            guard ModelStore.requiredFilesExist(Array(spec.loraFilesByStep.values), in: stagedLoRA) else {
                throw ModelUpdateInstallError.missingRequiredFiles("Turbo LoRA")
            }
        }

        try fileManager.createDirectory(
            at: finalRoot.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let hadExistingModel = fileManager.fileExists(atPath: finalRoot.path)
        if fileManager.fileExists(atPath: backupRoot.path) {
            try fileManager.removeItem(at: backupRoot)
        }
        if hadExistingModel {
            try fileManager.moveItem(at: finalRoot, to: backupRoot)
        }

        do {
            try fileManager.createDirectory(at: finalRoot, withIntermediateDirectories: true)
            for subdirectory in requiredSubdirectories {
                let source = stagingRoot.appendingPathComponent(subdirectory, isDirectory: true)
                let destination = finalRoot.appendingPathComponent(subdirectory, isDirectory: true)
                try fileManager.moveItem(at: source, to: destination)
            }
            guard ModelStore.requiredFilesExist(
                spec.requiredModelFiles,
                in: finalRoot.appendingPathComponent("model", isDirectory: true)
            ) else {
                throw ModelUpdateInstallError.missingRequiredFiles("模型权重")
            }
            if spec.requiresLoRA {
                guard ModelStore.requiredFilesExist(
                    Array(spec.loraFilesByStep.values),
                    in: finalRoot.appendingPathComponent("lora", isDirectory: true)
                ) else {
                    throw ModelUpdateInstallError.missingRequiredFiles("Turbo LoRA")
                }
            }
            try ModelUpdateStore.saveRecord(record, in: finalRoot)
        } catch {
            try? fileManager.removeItem(at: finalRoot)
            if hadExistingModel {
                try? fileManager.moveItem(at: backupRoot, to: finalRoot)
            }
            throw error
        }

        if hadExistingModel {
            try? fileManager.removeItem(at: backupRoot)
        }
    }
}
