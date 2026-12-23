import AppKit
import SwiftUI

/// The History window: past dictations, newest first, with search and copy.
@MainActor
final class HistoryWindowController {
    private let store: HistoryStore
    private var window: NSWindow?

    init(store: HistoryStore) {
        self.store = store
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: HistoryView(store: store))
            let window = NSWindow(contentViewController: hosting)
            window.title = "type-less History"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.backgroundColor = TLColor.nsPaper
            window.appearance = NSAppearance(named: .aqua)
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 560, height: 640))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct HistoryView: View {
    @ObservedObject var store: HistoryStore
    @State private var query = ""
    @State private var copiedID: HistoryEntry.ID?
    @State private var confirmingClear = false

    private var visible: [HistoryEntry] { HistoryStore.search(store.entries, query: query) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            searchField
            if visible.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(visible) { entry in row(entry) }
                    }
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
        .padding(.bottom, 16)
        .frame(minWidth: 460, minHeight: 420)
        .background(TLColor.paper)
        .foregroundStyle(TLColor.ink)
        .confirmationDialog("Delete all history?", isPresented: $confirmingClear) {
            Button("Delete All", role: .destructive) { store.clear() }
        } message: {
            Text("This removes every saved dictation from this Mac.")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("History").font(.tlRetroTitle(32))
                Text("Kept only on this Mac.").font(.tlSerif(16, italic: true)).foregroundStyle(TLColor.muted)
            }
            Spacer()
            if !store.entries.isEmpty {
                Button { confirmingClear = true } label: {
                    Text("Clear All")
                        .font(.tlSans(12, .semibold))
                        .foregroundStyle(TLColor.muted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .overlay(Capsule().stroke(TLColor.line))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(TLColor.faint)
            TextField("Search what you said or typed", text: $query)
                .textFieldStyle(.plain)
                .font(.tlSans(14))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(TLColor.line))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            MascotView(mood: .resting, level: 0, size: 54)
            Text(store.entries.isEmpty ? "Nothing yet. Hold Fn and say something." : "No matches.")
                .font(.tlSans(14))
                .foregroundStyle(TLColor.muted)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if entry.kind == .edit {
                    Text("EDIT")
                        .font(.tlSans(10, .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(TLColor.plum))
                }
                Text(Self.dateFormatter.string(from: entry.date))
                    .font(.tlRetro(12))
                    .foregroundStyle(TLColor.muted)
                if let app = entry.appName {
                    Text("· \(app)").font(.tlSans(12)).foregroundStyle(TLColor.muted)
                }
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.result, forType: .string)
                    copiedID = entry.id
                } label: {
                    Label(copiedID == entry.id ? "Copied" : "Copy",
                          systemImage: copiedID == entry.id ? "checkmark" : "doc.on.doc")
                        .font(.tlSans(11.5, .semibold))
                        .foregroundStyle(TLColor.accent)
                }
                .buttonStyle(.plain)
                Button { store.delete(entry.id) } label: {
                    Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(TLColor.faint)
                }
                .buttonStyle(.plain)
                .help("Delete")
            }
            Text(entry.result)
                .font(.tlSans(14))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if entry.kind == .edit {
                Text("You said: \u{201C}\(entry.spoken)\u{201D}")
                    .font(.tlSans(12))
                    .foregroundStyle(TLColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(TLColor.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(TLColor.line))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.doesRelativeDateFormatting = true
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
}
