import DesktopLayout
import Domain
import SwiftUI
import WidgetBuilder
import WidgetRuntime
import WidgetSpec

/// Widgets on the desktop, and the gallery to add more from. Each widget's controls are generated
/// from the settings its definition declares, so a new widget needs no settings code.
struct WidgetSettingsView: View {
    let model: AppModel
    @State private var previewing: String?
    @State private var request = ""
    @State private var editing: String?
    @State private var search = ""
    @State private var deleting: WidgetDefinition?

    var body: some View {
        Form {
            Section("Describe a widget") {
                if model.isAIEnabled {
                    HStack {
                        TextField(editing == nil ? "For example: the top AI stories, small" : "What should change?", text: $request)
                            .onSubmit(build)
                        Button(model.isBuildingWidget ? "Thinking…" : (editing == nil ? "Suggest" : "Suggest Change"), action: build)
                            .disabled(model.isBuildingWidget || request.trimmingCharacters(in: .whitespaces).isEmpty)
                            .help(editingUserWidget ? "Rewrite your widget to match what you describe" : "Choose a widget from the gallery and its settings")
                        if editing == nil {
                            Button(action: write) { NewLabel(title: "Write New", feature: .writeWidget, model: model) }
                                .disabled(model.isBuildingWidget || request.trimmingCharacters(in: .whitespaces).isEmpty)
                                .help("Have AI write a new widget from your description")
                        }
                        if editing != nil {
                            Button("Cancel") {
                                editing = nil
                                request = ""
                            }
                        }
                    }
                    if let editing, let item = model.widgets.first(where: { $0.id == editing }) {
                        Text("Changing your \(item.definition.name) widget.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let message = model.widgetBuilderMessage {
                        Text(message)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if let suggestion = model.widgetSuggestion {
                        SuggestionView(suggestion: suggestion, model: model) {
                            editing = nil
                            request = ""
                        }
                    }
                    if let written = model.writtenWidget {
                        WrittenWidgetView(suggestion: written, model: model) {
                            editing = nil
                            request = ""
                        }
                    }
                    Text("Your words and the gallery's widgets are sent to your AI provider. Suggest chooses a widget and its settings. Write New has it write a new widget file, which CraftPeep checks before showing: it can only read stories, repositories and topics already stored, makes no network requests and runs nothing. Nothing is added until you say so.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Switch on AI in the AI tab to set up a widget by describing it. You can always add one from the gallery below without AI.")
                        .foregroundStyle(.secondary)
                }
            }

            if model.hasNotch {
                Section {
                    Toggle("Open a shelf of widgets from the notch", isOn: Binding(
                        get: { model.notchShelfEnabled },
                        set: { model.setNotchShelfEnabled($0) }
                    ))
                    Text("Rest the pointer on the notch, or click it, to see the widgets you chose with Show in Notch. Move away and it closes. Up to \(WidgetSurfaces.notchLimit) widgets.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    NewLabel(title: "Notch", feature: .notchShelf, model: model)
                }
            }

            Section("Desktop icons") {
                LabeledContent {
                    Slider(value: Binding(get: { model.iconClearance }, set: { model.setIconClearance($0) }),
                           in: AppModel.iconClearanceRange, step: 10) { editing in
                        if editing { model.showIconClearance() }
                    }
                    .frame(maxWidth: 260)
                    Text(model.iconClearance == 0 ? "Off" : "\(Int(model.iconClearance)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 48, alignment: .trailing)
                } label: {
                    Text("Space kept clear on the right")
                }
                Text("Finder puts desktop icons in columns from the top-right corner of the main display. Tidy Up, new widgets and widgets you drop stay out of this space; widgets already in it stay until you move them or tidy up. The space is outlined on your desktop while you change it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("On your desktop") {
                if model.widgets.isEmpty {
                    Text("No widgets yet. Add one from the gallery below.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.widgets) { item in
                    WidgetInstanceRow(item: item, model: model, onChangeWithWords: model.isAIEnabled ? {
                        editing = item.id
                        request = ""
                        model.discardWidgetSuggestion()
                    } : nil)
                }
            }

            Section("Gallery") {
                HStack {
                    TextField("Search widgets", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("Search the gallery")
                        .onChange(of: search) { _, text in
                            if !text.trimmingCharacters(in: .whitespaces).isEmpty { model.markSeen(.widgetSearch) }
                        }
                    NewBadge(feature: .widgetSearch, model: model)
                }
                let available = WidgetSearch.rank(search, in: availableWidgets)
                if available.isEmpty {
                    Text(search.trimmingCharacters(in: .whitespaces).isEmpty
                         ? "Every widget is on your desktop. Widgets with settings can be added again from their row above."
                         : "No widget matches \u{201C}\(search)\u{201D}. Describe it above and choose Write New to make one.")
                        .foregroundStyle(.secondary)
                }
                ForEach(available, id: \.id) { definition in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            HStack(spacing: Spacing.s) {
                                Text(definition.name)
                                if model.userWidgetIDs.contains(definition.id) {
                                    Badge("Yours")
                                }
                            }
                            if let description = definition.description {
                                Text(description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Preview") { previewing = definition.id }
                            .popover(isPresented: Binding(
                                get: { previewing == definition.id },
                                set: { if !$0 { previewing = nil } }
                            )) {
                                DesktopWidgetContent(
                                    state: model.galleryPreviews[definition.id] ?? .loading, name: definition.name,
                                    header: WidgetHeader(title: definition.name, symbol: definition.symbol ?? "square.grid.2x2.fill"),
                                    perform: { _ in }
                                )
                                .frame(width: WidgetSize.medium.contentSize.width, height: WidgetSize.medium.contentSize.height)
                                .padding(Spacing.l)
                            }
                        Button("Add to Desktop") { Task { await model.addWidget(definition) } }
                        if model.userWidgetIDs.contains(definition.id) {
                            Button(role: .destructive) { deleting = definition } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .help("Delete this widget you made")
                                .accessibilityLabel("Delete \(definition.name)")
                        }
                    }
                }
            }

            Section {
                Text("Widgets sit on the desktop, behind your windows, on every Space. Drag one to move it; right-click it for its size, text size and to remove it. Widgets read what CraftPeep has already stored. They make no network requests of their own, use no AI, and cannot run anything.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { await model.loadGalleryPreviews() }
        .confirmationDialog("Delete \(deleting?.name ?? "this widget")?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete Widget", role: .destructive) {
                if let id = deleting?.id { Task { await model.deleteUserWidget(id) } }
                deleting = nil
            }
        } message: {
            Text("The widget file and every copy of it on your desktop are removed. This cannot be undone.")
        }
    }

    /// True when the widget being changed is one the user made, which is rewritten rather than re-chosen.
    private var editingUserWidget: Bool {
        guard let editing, let item = model.widgets.first(where: { $0.id == editing }) else { return false }
        return model.userWidgetIDs.contains(item.definition.id)
    }

    /// The gallery without widgets already on the desktop; those are managed from their row instead.
    private var availableWidgets: [WidgetDefinition] {
        let placed = Set(model.widgets.map(\.definition.id))
        return model.gallery.filter { !placed.contains($0.id) }
    }

    private func build() {
        let words = request
        guard !words.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if editingUserWidget, let editing, let item = model.widgets.first(where: { $0.id == editing }) {
            Task { await model.writeWidget(for: words, editing: item.definition.id) }
        } else {
            Task { await model.suggestWidget(for: words, editing: editing) }
        }
    }

    private func write() {
        let words = request
        guard !words.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task { await model.writeWidget(for: words) }
    }
}

/// A widget file the model wrote: what it is, what it could not do, a live preview, and the decision.
private struct WrittenWidgetView: View {
    let suggestion: WrittenWidgetSuggestion
    let model: AppModel
    let onDone: () -> Void

    var body: some View {
        let definition = suggestion.written.definition
        let size: WidgetSize = (definition.sizes ?? [.medium]).contains(.medium) ? .medium : definition.sizes?.first ?? .medium
        VStack(alignment: .leading, spacing: Spacing.m) {
            Label(suggestion.isEdit ? "\(definition.name), rewritten" : "New widget: \(definition.name)", systemImage: "wand.and.stars")
                .font(.headline)
            Text(suggestion.written.explanation)
            if let unmet = suggestion.written.unmet {
                Label(unmet, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            }
            DesktopWidgetContent(
                state: suggestion.preview, name: definition.name,
                header: WidgetHeader(title: definition.name, symbol: definition.symbol ?? "square.grid.2x2.fill"),
                perform: { _ in }
            )
                .frame(width: size.contentSize.width, height: min(size.contentSize.height, 400))
                .accessibilityLabel("Preview of the new widget")
            HStack {
                Button(suggestion.isEdit ? "Keep Changes" : "Keep and Add to Desktop") {
                    Task { await model.keepWrittenWidget() }
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                Button("Discard") { model.discardWrittenWidget() }
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

/// A suggestion from the builder: what it chose, what it could not do, a live preview, and the decision.
private struct SuggestionView: View {
    let suggestion: WidgetSuggestion
    let model: AppModel
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Label("\(suggestion.definition.name), \(suggestion.proposal.size.label.lowercased())", systemImage: "sparkles")
                .font(.headline)
            Text(suggestion.proposal.explanation)
            if let unmet = suggestion.proposal.unmet {
                Label(unmet, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(suggestion.proposal.ignored, id: \.self) { note in
                Text("Left out: \(note).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            DesktopWidgetContent(
                state: suggestion.preview, name: suggestion.definition.name,
                header: WidgetHeader(title: suggestion.definition.name, symbol: suggestion.definition.symbol ?? "square.grid.2x2.fill"),
                perform: { _ in }
            )
                .frame(width: suggestion.proposal.size.contentSize.width, height: min(suggestion.proposal.size.contentSize.height, 400))
                .accessibilityLabel("Preview of the suggested widget")
            HStack {
                Button(suggestion.replacing == nil ? "Add to Desktop" : "Apply Change") {
                    Task { await model.acceptWidgetSuggestion() }
                    onDone()
                }
                .buttonStyle(.borderedProminent)
                Button("Discard") {
                    model.discardWidgetSuggestion()
                }
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

private struct WidgetInstanceRow: View {
    let item: DesktopWidgetItem
    let model: AppModel
    var onChangeWithWords: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xl) {
            controls
            preview
        }
        .padding(.vertical, Spacing.xs)
    }

    /// The widget as it looks on the desktop now, at a smaller scale, so a change of style shows at once.
    private var preview: some View {
        let full = item.size.contentSize
        let scale = 0.42
        return DesktopWidgetContent(
            state: item.state, name: item.definition.name, appearance: item.appearance,
            header: WidgetHeader(title: item.definition.hasViewSetting ? WidgetViews.label(for: item.currentView) : item.definition.name,
                                 symbol: item.definition.symbol ?? "square.grid.2x2.fill"),
            perform: { _ in }
        )
            .frame(width: full.width, height: full.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: full.width * scale, height: full.height * scale, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityLabel("Preview of \(item.definition.name) as it looks on the desktop")
            .overlay(alignment: .topLeading) {
                IconButton(symbol: "xmark", help: "Remove from Desktop", size: .compact, fill: .floating,
                           label: "Remove \(item.definition.name) from the desktop") {
                    Task { await model.removeWidget(item.id) }
                }
                .offset(x: -10, y: -10)
            }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                Text(item.definition.name)
                    .font(.headline)
                Spacer()
                if let onChangeWithWords {
                    Button("Change with Words…", action: onChangeWithWords)
                }
                // A widget with settings can sensibly be on the desktop twice, for example two folders.
                if !(item.definition.settings ?? []).isEmpty {
                    Button("Add Another") { Task { await model.addWidget(item.definition) } }
                        .help("Add a second \(item.definition.name) widget, to set up differently")
                }
            }
            Picker("Size", selection: Binding(
                get: { item.size },
                set: { size in Task { await model.setWidgetSize(item.id, size) } }
            )) {
                ForEach(item.definition.sizes ?? [.small, .medium, .large], id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Text Size", selection: Binding(
                get: { item.appearance.textSize },
                set: { textSize in Task { await model.setWidgetTextSize(item.id, textSize) } }
            )) {
                ForEach(WidgetTextScale.allCases) { Text($0.label).tag($0) }
            }
            Picker("Appearance", selection: Binding(
                get: { item.appearance.style },
                set: { style in Task { await model.setWidgetAppearance(item.id, style: style) } }
            )) {
                ForEach(WidgetStyle.allCases) { Text($0.label).tag($0) }
            }
            Toggle(isOn: Binding(
                get: { item.instance.inMenuBar },
                set: { on in Task { await model.setWidgetInMenuBar(item.id, on) } }
            )) { NewLabel(title: "Show in Menu Bar", feature: .menuBarWidgets, model: model) }
            .disabled(!model.canShowWidget(item.id, inMenuBar: true))
            .help("The menu bar holds \(WidgetSurfaces.menuBarLimit) widgets. macOS hides items that do not fit, behind the notch on Macs that have one.")
            if model.hasNotch {
                Toggle(isOn: Binding(
                    get: { item.instance.inNotch },
                    set: { on in Task { await model.setWidgetInNotch(item.id, on) } }
                )) { NewLabel(title: "Show in Notch", feature: .notchShelf, model: model) }
                .disabled(!model.canShowWidget(item.id, inMenuBar: false) || !model.notchShelfEnabled)
                .help("The shelf under the notch holds \(WidgetSurfaces.notchLimit) widgets.")
            }
            Toggle("Keep on Top", isOn: Binding(
                get: { item.keepsOnTop },
                set: { on in Task { await model.setWidgetKeepsOnTop(item.id, on) } }
            ))
            Toggle("Click Through", isOn: Binding(
                get: { item.clicksThrough },
                set: { on in Task { await model.setWidgetClicksThrough(item.id, on) } }
            ))
            .disabled(!item.keepsOnTop)
            .help("Clicks reach the window behind, and the widget fades as the pointer comes near.")
            LabeledContent("Colour") {
                TintPicker(selection: item.appearance.tint) { tint in
                    Task { await model.setWidgetAppearance(item.id, tint: tint) }
                }
            }
            ForEach(item.definition.settings ?? [], id: \.key) { setting in
                SettingControl(setting: setting, value: value(for: setting)) { newValue in
                    Task { await model.setWidgetSetting(item.id, key: setting.key, value: newValue) }
                }
            }
        }
    }

    private func value(for setting: WidgetSetting) -> WidgetSettingValue? {
        item.instance.settings[setting.key] ?? setting.defaultValue.flatMap(WidgetSettingValue.init)
    }
}

/// A row of colour swatches, like the accent colour choice in System Settings.
private struct TintPicker: View {
    let selection: WidgetTint
    let onSelect: (WidgetTint) -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            ForEach(WidgetTint.allCases) { tint in
                Button {
                    onSelect(tint)
                } label: {
                    Circle()
                        .fill(tint.color)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                        .padding(Spacing.xxs)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(selection == tint ? 0.8 : 0), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .help(tint.label)
                .accessibilityLabel(tint.label)
                .accessibilityAddTraits(selection == tint ? .isSelected : [])
            }
        }
    }
}

/// One control for one declared setting. Types this version does not draw are left out.
private struct SettingControl: View {
    let setting: WidgetSetting
    let value: WidgetSettingValue?
    let onChange: (WidgetSettingValue) -> Void
    @State private var text = ""

    var body: some View {
        switch setting.type {
        case .boolean:
            Toggle(setting.label, isOn: Binding(
                get: { value == .bool(true) },
                set: { onChange(.bool($0)) }
            ))
        case .select:
            Picker(setting.label, selection: Binding(
                get: { value ?? .string("") },
                set: { onChange($0) }
            )) {
                ForEach(setting.options ?? [], id: \.label) { option in
                    if let optionValue = WidgetSettingValue(option.value) {
                        Text(option.label).tag(optionValue)
                    }
                }
            }
        case .string:
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                TextField(setting.label, text: $text)
                    .onSubmit { onChange(.string(String(text.trimmingCharacters(in: .whitespaces).prefix(80)))) }
                    .onAppear { if case .string(let current)? = value { text = current } }
                if let help = setting.help {
                    Text(help + " Press Return to apply.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case .number:
            Stepper(value: Binding(
                get: { if case .number(let number)? = value { number } else { setting.min ?? 0 } },
                set: { onChange(.number($0)) }
            ), in: (setting.min ?? 0)...(setting.max ?? 100)) {
                Text(setting.label)
            }
        case .color, .stringList, .secret:
            EmptyView()
        }
    }
}

extension WidgetSettingValue: @retroactive Hashable {
    nonisolated public func hash(into hasher: inout Hasher) {
        switch self {
        case .bool(let value): hasher.combine(value)
        case .number(let value): hasher.combine(value)
        case .string(let value): hasher.combine(value)
        }
    }

    /// A setting's default or option value, when it is a plain value.
    nonisolated init?(_ json: JSONValue) {
        switch json {
        case .bool(let value): self = .bool(value)
        case .number(let value): self = .number(value)
        case .string(let value): self = .string(value)
        default: return nil
        }
    }
}
