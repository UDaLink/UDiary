import SwiftUI

struct AboutScreen: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Theme.accent)
                        .frame(width: 84, height: 84)
                    Text("予")
                        .font(.system(size: 42, weight: .light, design: .serif))
                        .foregroundStyle(Theme.paper)
                }
                .padding(.top, 20)

                VStack(spacing: 5) {
                    Text("予记")
                        .font(.system(size: 26, weight: .medium, design: .serif))
                        .foregroundStyle(Theme.ink)
                    Text("UDiary")
                        .font(.system(size: 12, weight: .regular, design: .serif))
                        .tracking(3)
                        .foregroundStyle(Theme.secondaryInk)
                    Text(AppInfo.version)
                        .font(Theme.ui(11))
                        .foregroundStyle(Theme.secondaryInk.opacity(0.7))
                }

                Text(localized("about.tagline", "写给自己的，留在自己手里。"))
                    .font(Theme.body(15))
                    .foregroundStyle(Theme.secondaryInk)

                VStack(alignment: .leading, spacing: 16) {
                    aboutSection(
                        title: localized("about.privacy.title", "隐私"),
                        body: localized("about.privacy.body", "予记没有账号系统，没有服务器，也不做任何统计。日记只保存在这台设备和你的 WebDAV 网盘里，上传前已加密。开发者看不到你的任何内容。")
                    )

                    aboutSection(
                        title: localized("about.openSource.title", "开源"),
                        body: localized("about.openSource.body", "予记以 MIT 许可证开源。你可以查看、修改、自行构建，也可以参与改进。名称与图标保留商标权利。")
                    )

                    Link(destination: URL(string: "https://github.com/UDaLink/UDiary")!) {
                        HStack {
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.accent)
                            Text("github.com/UDaLink/UDiary")
                                .font(Theme.ui(13))
                                .foregroundStyle(Theme.accent)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondaryInk)
                        }
                        .padding(14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.card)
                        )
                    }
                }
                .padding(.top, 8)

                Text(localized("about.footer", "Made for people who keep diaries."))
                    .font(Theme.ui(10))
                    .foregroundStyle(Theme.secondaryInk.opacity(0.6))
                    .padding(.top, 12)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 30)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.about", "关于予记"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func aboutSection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Theme.ui(12, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(body)
                .font(Theme.ui(12))
                .lineSpacing(4)
                .foregroundStyle(Theme.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LicensesScreen: View {
    private let items: [(String, String)] = [
        ("Argon2", "CC0 1.0 / Apache 2.0 — 密码派生"),
        ("SQLite", "Public Domain — 本地数据库"),
        ("Swift & SwiftUI", "Apache 2.0 — Apple"),
        ("SF Symbols", "Apple 系统符号，按 Apple 许可使用"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { pair in
                    let index = pair.offset
                    let item = pair.element
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.0)
                            .font(Theme.ui(14, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        Text(item.1)
                            .font(Theme.ui(11))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 13)

                    if index < items.count - 1 {
                        Divider().overlay(Theme.separator)
                    }
                }

                Text(localized("licenses.note", "完整的许可证文本随仓库一起分发，见 THIRD_PARTY_NOTICES.md。"))
                    .font(Theme.ui(11))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.secondaryInk)
                    .padding(.top, 18)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.vertical, 18)
        }
        .background(Theme.paper)
        .navigationTitle(localized("management.licenses", "开源许可"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
