import SkyREACore
import SwiftUI

struct OverlayView: View {
    @Bindable var model: AppModel
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !model.entries.isEmpty { transcript }
            if let count = model.testedPictures {
                Text(model.testNote(count)).font(.callout).foregroundStyle(.secondary)
            } else if let problem = model.testProblem, model.entries.last?.text != problem {
                Text(problem).font(.callout).foregroundStyle(.orange)
            }
            if model.isConversing { conversationNote }
            if model.isMCPPaused { pausedNote } else if let step = model.mcpStep { mcpNote(step) }
            input
        }
        .padding(14)
        .frame(width: 400)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding(12)
        .onExitCommand { if model.listening != .off { model.cancelListening() } }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(Provider.allCases) { provider in
                    let name = model.preferences[provider].model
                    if !name.isEmpty {
                        Button("\(provider.title): \(name)") { model.preferences.provider = provider }
                    }
                }
                Divider()
                Button("Modelle einrichten …") { model.showSettings() }
            } label: {
                Text(model.modelTitle).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.secondary)
            .help("Modell wechseln")

            Spacer()
            if !model.entries.isEmpty {
                Button("Neue Unterhaltung", systemImage: "square.and.pencil") { model.newConversation() }
                    .help("Neue Unterhaltung")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.callout)
    }

    private var transcript: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.entries) { entry in EntryView(entry: entry) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 340)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var conversationNote: some View {
        HStack {
            Label("Gespräch läuft", systemImage: "waveform").foregroundStyle(.secondary)
            Spacer()
            Button("Beenden") { model.toggleConversation() }
        }
        .font(.callout)
    }

    private var pausedNote: some View {
        HStack {
            Text("MCP-Zugriff angehalten").foregroundStyle(.secondary)
            Spacer()
            Button("Wieder erlauben") { model.resumeMCP() }
        }
        .font(.callout)
    }

    private func mcpNote(_ step: String) -> some View {
        Text("MCP: \(step)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if model.listening == .off {
                TextField(model.isWorking ? "Hinweis ergänzen" : "Was soll ich tun?", text: $model.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...6)
                    .focused($isInputFocused)
                    .onSubmit(submit)
                    .onAppear { isInputFocused = true }
            } else {
                Text(model.heard.isEmpty ? listeningHint : model.heard)
                    .foregroundStyle(model.heard.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(
                model.listening == .off ? "Sprechen" : "Fertig",
                systemImage: model.listening == .off ? "mic" : "mic.fill"
            ) {
                if model.listening == .off { model.startListening(held: false) } else { model.finishListening() }
            }
            .foregroundStyle(model.listening == .off ? MicStyle.normal : MicStyle.active)
            .help(model.listening == .off ? "Sprechen" : "Aufnahme beenden")

            if model.isWorking {
                Button("Anhalten", systemImage: "stop.fill") { model.stop() }
                    .help("Anhalten (zweimal Escape)")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
    }

    private var listeningHint: String {
        switch model.listening {
        case .starting: "Einen Moment …"
        case .finishing: "Wird erkannt …"
        default: "Ich höre zu …"
        }
    }

    private func submit() {
        let text = model.draft
        model.draft = ""
        model.send(text)
    }
}

private enum MicStyle {
    static let normal = AnyShapeStyle(.secondary)
    static let active = AnyShapeStyle(.red)
}

private struct EntryView: View {
    let entry: AppModel.Entry

    var body: some View {
        switch entry.kind {
        case .user:
            Text(entry.text)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.tint.opacity(0.18), in: .rect(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .textSelection(.enabled)
        case .assistant:
            Text(formatted).textSelection(.enabled)
        case .step:
            Text(entry.text).font(.callout).foregroundStyle(.secondary)
        case .problem:
            Text(entry.text).font(.callout).foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    private var formatted: AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: entry.text, options: options)) ?? AttributedString(entry.text)
    }
}
