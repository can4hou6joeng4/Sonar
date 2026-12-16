import SwiftUI

struct SourceSetupView: View {
    let onReady: () -> Void

    @State private var missingFields: Set<FirstLaunchCredentialStore.Field>?
    @State private var chkszKey = ""
    @State private var netEaseCookie = ""
    @State private var message: String?
    @FocusState private var focusedField: FirstLaunchCredentialStore.Field?

    private let store = FirstLaunchCredentialStore()
    private let scheme = M3Scheme.spotlight(dark: true)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("SONAR")
                    .font(.title.bold())
                    .foregroundStyle(scheme.primary)

                if let missingFields {
                    Text("首次使用 · 配置音源")
                        .font(.title2.bold())
                        .accessibilityIdentifier("credential-setup-title")
                        .accessibilityAddTraits(.isHeader)

                    Text("只需补齐缺少的凭据，其余功能使用默认配置。请输入你本人有权使用的凭据；Sonar 不提供账号或会员权益。")
                        .font(.subheadline)
                        .foregroundStyle(scheme.onSurfaceVariant)

                    if missingFields.contains(.chkszKey) {
                        credentialField("ChKSz Key", placeholder: "用于歌曲搜索与备用解析", text: $chkszKey, field: .chkszKey)
                    }
                    if missingFields.contains(.netEaseCookie) {
                        credentialField("网易云登录 Cookie", placeholder: "粘贴 MUSIC_U 或完整 Cookie", text: $netEaseCookie, field: .netEaseCookie)
                    }

                    Text("凭据只保存在本机钥匙串。保存仅检查输入格式，不会发起联网验证；查询和播放时才发送给对应服务，实际可用性取决于凭据有效期、额度与账号权限。")
                        .font(.footnote)
                        .foregroundStyle(scheme.onSurfaceVariant)

                    if let message {
                        errorText(message)
                    }

                    Button("保存并开始使用", action: save)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("credential-setup-submit")
                } else if let message {
                    Text("暂时无法读取音源凭据")
                        .font(.title2.bold())
                    errorText(message)
                    Button("重试", action: load)
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("credential-setup-retry")
                } else {
                    ProgressView("正在读取音源凭据…")
                        .tint(scheme.primary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(NCMDesignTokens.Layout.horizontalPadding)
            .padding(.vertical, 24)
        }
        .background(scheme.appSurface.ignoresSafeArea())
        .foregroundStyle(scheme.onSurface)
        .tint(scheme.primary)
        .preferredColorScheme(.dark)
        .scrollDismissesKeyboard(.interactively)
        .task { load() }
    }

    private func credentialField(
        _ title: String,
        placeholder: String,
        text: Binding<String>,
        field: FirstLaunchCredentialStore.Field
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
            SecureField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .privacySensitive()
                .focused($focusedField, equals: field)
                .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                .frame(minHeight: NCMDesignTokens.Layout.minimumTouchTarget)
                .background(scheme.appInputFill, in: RoundedRectangle(cornerRadius: NCMDesignTokens.Layout.shortcutCornerRadius))
                .accessibilityLabel(title)
                .accessibilityIdentifier(field == .chkszKey ? "credential-chksz-key" : "credential-netease-cookie")
        }
    }

    private func errorText(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(scheme.error)
            .accessibilityIdentifier("credential-setup-error")
    }

    private func load() {
        do {
            let missing = try store.missingFields()
            if missing.isEmpty {
                chkszKey = ""
                netEaseCookie = ""
                focusedField = nil
                onReady()
            } else {
                missingFields = missing
                if !missing.contains(.chkszKey) { chkszKey = "" }
                if !missing.contains(.netEaseCookie) { netEaseCookie = "" }
                message = nil
            }
        } catch {
            missingFields = nil
            message = "凭据仍保留在本机。请解锁设备后重试；读取失败不会覆盖已有凭据。"
        }
    }

    private func save() {
        focusedField = nil
        do {
            try store.save(chkszKey: chkszKey, netEaseCookie: netEaseCookie)
            load()
        } catch {
            let failure = error as? FirstLaunchCredentialStore.Failure
            load()
            message = failure?.errorDescription ?? "无法保存凭据，请重试。"
        }
    }
}
