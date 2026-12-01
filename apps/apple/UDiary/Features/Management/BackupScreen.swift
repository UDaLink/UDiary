import SwiftUI
import UniformTypeIdentifiers
import UDiaryStorage

struct BackupScreen: View {
    @Environment(AppModel.self) private var model

    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var isExporting = false

    @State private var showImporter = false
    @State private var pendingImportURL: URL?
    @State private var showPassphrasePrompt = false
    @State private var passphrase = ""
    @State private var isImporting = false
    @State private var importError: String?
    @State private var importReport: DiaryStore.ImportReport?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                intro

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: localized("backup.section.export", "导出"))
                    Text(localized("backup.export.body", "生成一个加密的 .udiary 文件。它包含全部日记本、日记和标签，用你的日记密码加密，可以放网盘、U 盘或发给自己。"))
                        .font(Theme.ui(13))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.secondaryInk)

                    Button {
                        export()
                    } label: {
                        if isExporting {
                            ProgressView().tint(Theme.paper)
                        } else {
                            Text(localized("backup.export.button", "导出加密备份"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isExporting)

                    if let exportURL {
                        ShareLink(item: exportURL) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                Text(localized("backup.export.share", "保存或分享备份文件"))
                            }
                            .font(Theme.ui(14, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.accent.opacity(0.45), lineWidth: 1)
                            )
                        }
                    }

                    if let exportError {
                        Text(exportError)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.danger)
                    }
                }

                Divider().overlay(Theme.separator)

                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(text: localized("backup.section.import", "导入"))
                    Text(localized("backup.import.body", "从 .udiary 文件恢复。导入只合并不覆盖：同一条日记保留较新的版本，标签按名字合并，不会删除你现在的任何内容。"))
                        .font(Theme.ui(13))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.secondaryInk)

                    Button {
                        showImporter = true
                    } label: {
                        if isImporting {
                            ProgressView().tint(Theme.accent)
                        } else {
                            Text(localized("backup.import.button", "选择备份文件导入"))
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(filled: false))
                    .disabled(isImporting)

                    if let importError {
                        Text(importError)
                            .font(Theme.ui(12))
                            .foregroundStyle(Theme.danger)
                    }

                    if let report = importReport {
                        reportCard(report)
                    }
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 18)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.backup", "备份与恢复"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [UTType(filenameExtension: "udiary") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                pendingImportURL = url
                passphrase = ""
                importError = nil
                importReport = nil
                showPassphrasePrompt = true
            case let .failure(error):
                importError = error.localizedDescription
            }
        }
        .alert(localized("backup.passphrase.title", "输入备份密码"), isPresented: $showPassphrasePrompt) {
            SecureField(localized("backup.passphrase.placeholder", "日记密码"), text: $passphrase)
            Button(localized("backup.import.confirm", "导入")) { performImport() }
            Button(localized("common.cancel", "取消"), role: .cancel) {
                pendingImportURL = nil
            }
        } message: {
            Text(localized("backup.passphrase.message", "这个备份是用导出时的日记密码加密的。"))
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(localized("backup.intro.title", "一份你真正拥有的副本"))
                .font(Theme.bodyMedium(17))
                .foregroundStyle(Theme.ink)
            Text(localized("backup.intro.body", "本地备份不依赖任何服务器。文件是单层加密载荷，密码错了打不开，也不会泄露日记本名。"))
                .font(Theme.ui(13))
                .lineSpacing(4)
                .foregroundStyle(Theme.secondaryInk)
        }
    }

    private func reportCard(_ report: DiaryStore.ImportReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localized("backup.import.done", "导入完成"))
                .font(Theme.ui(13, weight: .semibold))
                .foregroundStyle(Theme.accent)
            Text(String(
                format: localized("backup.import.report", "新增日记 %d 篇，更新 %d 篇，跳过 %d 篇；新增日记本 %d 个，合并标签 %d 个。"),
                report.entriesAdded,
                report.entriesUpdated,
                report.entriesSkipped,
                report.notebooksAdded,
                report.tagsMerged
            ))
            .font(Theme.ui(12))
            .lineSpacing(3)
            .foregroundStyle(Theme.secondaryInk)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.accent.opacity(0.08))
        )
    }

    private func export() {
        isExporting = true
        exportError = nil
        exportURL = nil
        do {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(model.backupFileName())
            _ = try model.exportBackup(to: url)
            exportURL = url
        } catch {
            exportError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isExporting = false
    }

    private func performImport() {
        guard let url = pendingImportURL else { return }
        isImporting = true
        importError = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
            isImporting = false
            pendingImportURL = nil
        }
        do {
            importReport = try model.importBackup(from: url, passphrase: passphrase)
        } catch {
            importError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
