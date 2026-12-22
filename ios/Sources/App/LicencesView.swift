import SwiftUI

/// PSCAL's licence and those of the software built into it, from the bundle's
/// Docs/Licenses, which ios/Tools/bundle_licences.sh writes.
struct LicencesView: View {
    private struct Entry: Identifiable {
        let id: String
        let title: String
        let licence: String
    }

    private static let folder = Bundle.main.resourceURL?.appendingPathComponent("Docs/Licenses", isDirectory: true)

    /// index.tsv has a line for each file: its name, what it covers, and the licence.
    private static let entries: [Entry] = {
        guard let folder,
              let index = try? String(contentsOf: folder.appendingPathComponent("index.tsv"), encoding: .utf8) else {
            return []
        }
        return index.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 3 else { return nil }
            return Entry(id: fields[0], title: fields[1], licence: fields[2])
        }
    }()

    var body: some View {
        List {
            if Self.entries.isEmpty {
                Text("The licence texts are missing from this build.")
            }
            ForEach(Self.entries) { entry in
                NavigationLink {
                    LicenceTextView(text: Self.text(of: entry.id))
                        .navigationTitle(entry.title)
                        .inlineNavigationTitle()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                        Text(entry.licence)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Licences")
        .inlineNavigationTitle()
    }

    private static func text(of file: String) -> String {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else {
            return "This licence text is missing from this build."
        }
        // Lenient, so that one odd byte in someone's licence can't blank the page.
        return String(decoding: data, as: UTF8.self)
    }
}

private extension View {
    @ViewBuilder func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

/// A text view, because the longest of these is 67 KB and a SwiftUI Text lays
/// all of it out at once.
#if os(iOS)
private struct LicenceTextView: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.alwaysBounceVertical = true
        view.adjustsFontForContentSizeCategory = true
        view.font = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .monospacedSystemFont(ofSize: 12, weight: .regular))
        view.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text {
            view.text = text
        }
    }
}
#else
private struct LicenceTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            view.textContainerInset = NSSize(width: 8, height: 12)
            view.string = text
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let view = scroll.documentView as? NSTextView, view.string != text {
            view.string = text
        }
    }
}
#endif
