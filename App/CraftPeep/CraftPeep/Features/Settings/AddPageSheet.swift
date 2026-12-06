import Domain
import Ingestion
import SwiftUI

/// Adds a page that has no feed as a source (ADR-015): check the address and robots.txt, offer a feed if the
/// page has one, otherwise ask AI once where the page's list is, preview what that finds, then save.
struct AddPageSheet: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var feedMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text("Add a Page")
                .font(.title2.weight(.semibold))
            Text("For a site with no feed: a public page that lists posts, releases or news. CraftPeep looks for a feed first, follows the site's robots.txt, and reads the page at most once every 15 minutes.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("https://example.com/blog", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(check)
                Button(model.pageSetup == .checking ? "Checking…" : "Check Page", action: check)
                    .disabled(model.pageSetup == .checking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            content
            Spacer(minLength: 0)
            Text("Page sources are for your own reading. You are responsible for following the site's terms. If AI is used, the page's outline (its structure and the first words of its text) is sent to your AI provider once, to work out where the list is; refreshes use no AI.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") {
                    model.cancelPageSetup()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                if case .preview = model.pageSetup {
                    Button("Add Page") {
                        Task {
                            await model.savePageSource(name: name)
                            if model.pageSetup == .idle { dismiss() }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(Spacing.xxl)
        .frame(width: 560, height: 520)
        .onDisappear { if model.pageSetup != .checking { model.cancelPageSetup() } }
    }

    @ViewBuilder private var content: some View {
        switch model.pageSetup {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: Spacing.m) {
                ProgressView().controlSize(.small)
                Text("Reading the page and working out where its list is…")
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .foundFeeds(_, let feeds):
            VStack(alignment: .leading, spacing: Spacing.m) {
                Label("This page has a feed. Feeds are more reliable than reading the page, so CraftPeep uses the feed instead.", systemImage: "dot.radiowaves.up.forward")
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(feeds, id: \.self) { feed in
                    HStack {
                        Text(feed.absoluteString)
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Add Feed") {
                            Task {
                                feedMessage = await model.addDiscoveredFeed(feed, name: name)
                                if feedMessage == nil { dismiss() }
                            }
                        }
                    }
                }
                if let feedMessage {
                    Text(feedMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .preview(let preview):
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack {
                    Text("Name")
                    TextField(preview.name, text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                Text("Found \(preview.sample.count) item\(preview.sample.count == 1 ? "" : "s"). Check these are the page's articles before adding it:")
                    .font(.callout)
                List(Array(preview.sample.prefix(20).enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(item.title)
                            .lineLimit(2)
                        HStack(spacing: Spacing.s) {
                            Text(item.url)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let date = item.publishedAt {
                                Text("· \(date.formatted(date: .abbreviated, time: .omitted))")
                            } else {
                                Text("· no date on the page")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 180)
                Text("Reads each \(preview.rule.item)\(preview.rule.date == nil ? "" : ", with dates from \(preview.rule.date!)").")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
    }

    private func check() {
        let text = address
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        feedMessage = nil
        Task { await model.checkPage(text) }
    }
}
