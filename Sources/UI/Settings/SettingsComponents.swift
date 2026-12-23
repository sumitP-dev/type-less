import SwiftUI

/// Building blocks shared by the Settings sections, all in the type-less paper style.
enum SettingsUI {
    static func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.tlSerif(22, weight: .medium))
            content()
        }
        .padding(.top, 2)
        .overlay(alignment: .top) {
            Rectangle().fill(TLColor.line).frame(height: 1).offset(y: -12)
        }
    }

    static func field<Content: View>(
        _ label: String, hint: String? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.tlSans(12, .semibold)).foregroundStyle(TLColor.muted)
            content()
                .textFieldStyle(.plain)
                .font(.tlSans(14))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(TLColor.line))
            if let hint {
                Text(hint)
                    .font(.tlSans(11))
                    .foregroundStyle(TLColor.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func toggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.tlSans(14, .medium))
                Text(detail)
                    .font(.tlSans(12))
                    .foregroundStyle(TLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
    }

    /// A pill-shaped choice, filled green when selected.
    static func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.tlSans(12.5, selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : TLColor.ink)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(selected ? TLColor.accent : TLColor.card))
                .overlay(Capsule().stroke(selected ? Color.clear : TLColor.line))
        }
        .buttonStyle(.plain)
    }

    static func outlineButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.tlSans(12, .semibold))
                .foregroundStyle(TLColor.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .overlay(Capsule().stroke(TLColor.accent))
        }
        .buttonStyle(.plain)
    }

    static func permissionRow(
        title: String, detail: String, status: PermissionsService.Status, action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: status == .granted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundStyle(status == .granted ? TLColor.accent : TLColor.faint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.tlSans(14, .medium))
                Text(detail).font(.tlSans(12)).foregroundStyle(TLColor.muted)
            }
            Spacer()
            if status != .granted {
                outlineButton(status == .notDetermined ? "Allow" : "Open Settings", action: action)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(status == .granted ? TLColor.card : TLColor.cardActive))
    }
}

/// "Test key": checks the key against the provider (a free model-list request) and shows the result.
/// The key itself is never displayed or logged.
struct KeyTestButton: View {
    let baseURL: String
    let apiKey: String
    let requiresKey: Bool

    @State private var testing = false
    @State private var result: KeyTester.Result?

    var body: some View {
        HStack(spacing: 10) {
            SettingsUI.outlineButton(testing ? "Testing…" : "Test key") { run() }
                .disabled(testing || (requiresKey && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            if let result {
                Label(result.message, systemImage: result.isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.tlSans(12))
                    .foregroundStyle(result.isSuccess ? TLColor.accent : TLColor.plum)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: apiKey) { _ in result = nil }
        .onChange(of: baseURL) { _ in result = nil }
    }

    private func run() {
        testing = true
        result = nil
        Task {
            let outcome = await KeyTester.test(baseURL: baseURL, apiKey: apiKey, requiresKey: requiresKey)
            await MainActor.run {
                result = outcome
                testing = false
            }
        }
    }
}
