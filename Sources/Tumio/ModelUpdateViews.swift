import AppKit
import SwiftUI

struct ModelUpdateSection: View {
    @ObservedObject var model: AppModel
    @State private var candidateToInstall: ModelUpdateCandidate?

    private var visibleCandidates: [ModelUpdateCandidate] {
        guard model.modelUpdateResultsMatchCurrentModel else { return [] }
        return model.modelUpdateCandidates
    }

    private var showsResults: Bool {
        model.modelUpdateResultsMatchCurrentModel && model.modelUpdateCheckedAt != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if model.modelUpdateChecking {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(model.modelUpdateStatus.isEmpty ? "正在检查更新…" : model.modelUpdateStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if let error = model.modelUpdateError {
                notice(error, icon: "exclamationmark.triangle.fill", color: Color(hex: "#B45309"))
            }

            if let message = model.modelUpdateInstalledMessage {
                notice(message, icon: "checkmark.seal.fill", color: Color(hex: "#0F9F8F"))
            }

            if let id = model.modelUpdateDownloadingID {
                VStack(alignment: .leading, spacing: 5) {
                    ProgressView(value: model.modelUpdateDownloadProgress, total: 1)
                        .progressViewStyle(.linear)
                    HStack(spacing: 8) {
                        Text(model.modelUpdateDownloadStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer()
                        Text("\(Int(model.modelUpdateDownloadProgress * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("取消更新") {
                            model.cancelModelUpdateDownload()
                        }
                        .controlSize(.small)
                    }
                }
                .id(id)
            }

            if let error = model.modelUpdateDownloadError {
                notice("更新失败：\(error)", icon: "exclamationmark.triangle.fill", color: Color(hex: "#B45309"))
            }

            if !model.modelUpdateResultsMatchCurrentModel,
               model.modelUpdateTargetModelID != nil,
               !model.modelUpdateChecking {
                Text("默认模型已变化，请重新检查更新。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if showsResults {
                resultsView
            }
        }
        .padding(14)
        .background(
            Color(hex: "#0EA5E9").opacity(0.055),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(hex: "#0EA5E9").opacity(0.18), lineWidth: 1)
        )
        .alert(
            "下载并替换模型？",
            isPresented: Binding(
                get: { candidateToInstall != nil },
                set: { newValue in
                    if !newValue { candidateToInstall = nil }
                }
            )
        ) {
            Button("取消", role: .cancel) {
                candidateToInstall = nil
            }
            Button("下载并替换") {
                if let candidate = candidateToInstall {
                    candidateToInstall = nil
                    model.startModelUpdate(candidate)
                }
            }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(Color(hex: "#0EA5E9"))
                    Text("模型更新")
                        .font(.headline)
                }
                Text("只检查当前默认模型；来源：Hugging Face、ModelScope、Civitai。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("当前默认：\(model.currentModelName)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                model.checkDefaultModelUpdates()
            } label: {
                HStack(spacing: 5) {
                    if model.modelUpdateChecking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "magnifyingglass")
                    }
                    Text(model.modelUpdateChecking ? "检查中…" : "检查更新")
                }
            }
            .controlSize(.small)
            .disabled(!model.canCheckModelUpdates)
            .help("只检查当前默认模型；不会检查其他已安装模型")
        }
    }

    private var resultsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let checkedAt = model.modelUpdateCheckedAt {
                Text("最近检查：\(Self.dateFormatter.string(from: checkedAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if !model.modelUpdateSources.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.modelUpdateSources) { source in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: source.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(source.ok ? Color(hex: "#0F9F8F") : Color(hex: "#B45309"))
                                .font(.caption2)
                            Text(source.name)
                                .font(.caption2.weight(.medium))
                            Text(source.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .help(source.detail)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }

            if visibleCandidates.isEmpty, model.modelUpdateInstalledMessage == nil,
               model.modelUpdateDownloadingID == nil {
                if model.modelUpdateCurrentChecked {
                    let allSourcesOK = model.modelUpdateSources.allSatisfy(\.ok)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: allSourcesOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(allSourcesOK ? Color(hex: "#0F9F8F") : Color(hex: "#B45309"))
                        Text(allSourcesOK
                             ? "当前模型已是最新，未发现同系列更新的模型。"
                             : "当前模型上游仓库未发现更新；部分同系列来源检查失败，可能没有覆盖全部新版本。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                } else {
                    Text("尚未能完成当前模型的上游检查，请查看上面的来源状态。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(visibleCandidates) { candidate in
                candidateCard(candidate)
            }

            if model.modelUpdateInstalledMessage == nil, !visibleCandidates.isEmpty {
                Text("“下载并替换”只会在校验通过后替换 App 管理的模型；如果当前模型来自 chatr_mlx，旧缓存会保留。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func candidateCard(_ candidate: ModelUpdateCandidate) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: candidate.kind == .current
                      ? "arrow.down.circle.fill"
                      : "sparkles")
                    .foregroundStyle(candidate.kind == .current
                                     ? Color(hex: "#0F9F8F")
                                     : Color(hex: "#7C3AED"))
                    .font(.body)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(candidate.title)
                            .font(.callout.weight(.semibold))
                        if candidate.kind == .current {
                            badge(candidate.compatible ? "可更新" : "需适配",
                                  color: candidate.compatible ? Color(hex: "#0F9F8F") : Color(hex: "#B45309"))
                        } else {
                            badge("同系列新版本", color: Color(hex: "#7C3AED"))
                        }
                    }
                    Text(candidate.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !candidate.sources.isEmpty {
                        Text("来源：\(candidate.sources.joined(separator: " / "))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if let notes = candidate.notes {
                        ForEach(notes, id: \.self) { note in
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Spacer(minLength: 4)
            }

            if candidate.kind == .current {
                HStack(spacing: 8) {
                    if let size = candidate.estimatedSizeText {
                        Text("预计下载约 \(size)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    if candidate.compatible,
                       candidate.downloads?.isEmpty == false,
                       model.modelUpdateDownloadingID == nil {
                        Button("下载并替换") {
                            candidateToInstall = candidate
                        }
                        .controlSize(.small)
                        .disabled(
                            model.isGenerating
                                || model.isDownloadingModel
                                || model.isUpdatingModel
                                || model.modelUpdateChecking
                                || model.appUpdateInstalling
                                || !model.runtimeReady
                        )
                    } else if model.modelUpdateDownloadingID != candidate.id {
                        Text(candidate.compatible ? "暂不可替换" : "暂不能自动替换")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else if let urlString = candidate.sourceURL, let url = URL(string: urlString) {
                HStack {
                    Spacer()
                    Button("查看模型页面") {
                        NSWorkspace.shared.open(url)
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func notice(_ text: String, icon: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.caption)
                .foregroundStyle(color)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var confirmationMessage: String {
        guard let candidate = candidateToInstall else { return "" }
        var lines: [String] = []
        let size = candidate.estimatedSizeText.map { "约 \($0)" } ?? "更新文件"
        lines.append("将下载 \(size) 并替换当前默认模型 \(model.currentModelName)。")
        if let install = model.currentInstall, !install.isAppManaged {
            lines.append("新版本会安装到 App 自己的模型目录并优先使用；原 chatr_mlx 缓存不会删除。")
        } else {
            lines.append("新版本下载并校验成功后会替换旧版本；如果失败，原模型保持不变。")
        }
        if model.isGenerating {
            lines.append("当前正在生成图片，请等待生成完成后再更新。")
        } else {
            lines.append("更新期间暂时不能生成图片。")
        }
        return lines.joined(separator: "\n")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()
}
