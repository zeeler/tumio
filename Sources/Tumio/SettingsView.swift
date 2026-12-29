import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case models = "模型"
    case system = "系统检查"
    case general = "通用"
    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: AppModel
    @State private var tab: SettingsTab = .models

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置")
                    .font(.title2.weight(.semibold))
                Spacer()
                Text("Tumio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Picker("设置页", selection: $tab) {
                ForEach(SettingsTab.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, 22)
            .padding(.bottom, 14)

            Divider()

            Group {
                switch tab {
                case .models:
                    ModelsSettingsTab(model: model, selectedTab: $tab)
                case .system:
                    SystemCheckTab(model: model)
                case .general:
                    GeneralSettingsTab(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 900, height: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.refreshModelState()
            if model.systemProfile == nil { model.runSystemCheck() }
        }
        .onDisappear {
            model.refreshModelState()
            model.runSystemCheck()
        }
    }
}

struct GeneralSettingsTab: View {
    @ObservedObject var model: AppModel
    @AppStorage("outputDirectory") private var outputDirectory = AppDefaults.outputDirectory
    @AppStorage("downloadEndpoint") private var downloadEndpoint = "auto"
    @AppStorage("customDownloadEndpoint") private var customDownloadEndpoint = ""
    @AppStorage("backendPythonPath") private var pythonPath = AppDefaults.pythonPath
    @AppStorage("backendDataDirectory") private var dataDirectory = AppDefaults.dataDirectory
    @State private var showAdvancedPaths = false

    private let knownDownloadSources = [
        "auto",
        "https://huggingface.co",
        "https://hf-mirror.com",
        "https://hf-mirror.net"
    ]

    var body: some View {
        Form {
            Section("运行环境") {
                RuntimeSetupControls(model: model)
            }

            Section("模型与输出") {
                LabeledContent("输出目录") {
                    HStack {
                        TextField("", text: $outputDirectory)
                            .textFieldStyle(.roundedBorder)
                        Button("选择…") {
                            chooseDirectory { outputDirectory = $0 }
                        }
                    }
                }
                LabeledContent("下载源") {
                    Picker("下载源", selection: downloadSourceSelection) {
                        Text("自动测速（推荐）").tag("auto")
                        Text("Hugging Face 官方").tag("https://huggingface.co")
                        Text("hf-mirror.com（社区）").tag("https://hf-mirror.com")
                        Text("hf-mirror.net（社区）").tag("https://hf-mirror.net")
                        Text("自定义镜像…").tag("custom")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 360)
                }
                if downloadSourceSelection.wrappedValue == "custom" {
                    LabeledContent("自定义地址") {
                        TextField("https://example.com", text: customEndpointBinding)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                Text("自动测速会在每次下载前测试 Hugging Face 官方、hf-mirror.com 和 hf-mirror.net 的可用性与速度，选择最快源；如果失败会自动换下一个。后两者是社区镜像。模型下载到 ~/Library/Application Support/Tumio/Models/。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("高级路径") {
                DisclosureGroup(isExpanded: $showAdvancedPaths) {
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledContent("当前 Python 解释器") {
                            HStack {
                                TextField("", text: $pythonPath)
                                    .textFieldStyle(.roundedBorder)
                                Button("选择…") { choosePython() }
                            }
                        }
                        LabeledContent("现有模型缓存目录") {
                            HStack {
                                TextField("", text: $dataDirectory)
                                    .textFieldStyle(.roundedBorder)
                                Button("选择…") {
                                    chooseDirectory { dataDirectory = $0 }
                                }
                            }
                        }
                        Text("仅在需要手动指定后端环境时使用。新用户通常不需要修改；准备运行环境会自动使用 App 自己的虚拟环境。修改后关闭设置生效。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                } label: {
                    Label("手动指定路径", systemImage: "gearshape.2")
                }
            }

            Section {
                Text("首次启动会先检查 Apple Silicon、内存、磁盘，再检查 Python / MLX / MFLUX。运行环境准备和模型下载都只在你点击后开始。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            model.refreshPythonCandidates()
            if model.systemProfile == nil { model.runSystemCheck() }
        }
    }

    private func choosePython() {
        let panel = NSOpenPanel()
        panel.title = "选择 Python 解释器"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            pythonPath = url.path
        }
    }

    private var downloadSourceSelection: Binding<String> {
        Binding(
            get: {
                knownDownloadSources.contains(downloadEndpoint) ? downloadEndpoint : "custom"
            },
            set: { newValue in
                if newValue == "custom" {
                    downloadEndpoint = customDownloadEndpoint
                } else {
                    downloadEndpoint = newValue
                }
            }
        )
    }

    private var customEndpointBinding: Binding<String> {
        Binding(
            get: { customDownloadEndpoint },
            set: { newValue in
                customDownloadEndpoint = newValue
                downloadEndpoint = newValue
            }
        )
    }

    private func chooseDirectory(_ apply: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "选择目录"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.folder]
        if panel.runModal() == .OK, let url = panel.url {
            apply(url.path)
        }
    }
}
