//! The sound of the call that runs: whether there is any, and where it comes out.

import PapoModel
import SwiftUI

struct CallSoundPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var output = SoundOutput()

    var body: some View {
        Panel(title: "Sound") {
            ScrollView {
                VStack(spacing: 0) {
                    Toggle(isOn: hasSound) {
                        words(
                            Text("Call sound"),
                            detail: Text("Off also turns your microphone off"))
                    }
                    .accessibilityIdentifier("call-sound-switch")
                    .padding(.horizontal, 14)
                    .frame(minHeight: 58)
                    .blockRow(isLast: false)
                    HStack(spacing: 12) {
                        words(Text("Sound output"), detail: output.name.map { Text(verbatim: $0) })
                            .accessibilityElement(children: .combine)
                        OutputPicker().frame(width: 44, height: 44)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 58)
                    .blockRow(isFirst: false)
                }
                .padding(.horizontal, 14)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .setsPanelHeight()
        }
        .onAppear { output.startFollowing() }
        .onDisappear { output.stopFollowing() }
        // It says nothing about the next call.
        .onChange(of: model.call.settings == nil) { _, isOver in
            if isOver { dismiss() }
        }
    }

    private var hasSound: Binding<Bool> {
        Binding(
            get: { model.call.settings?.hasSound ?? true },
            set: { model.call.setSound(on: $0) })
    }

    private func words(_ name: Text, detail: Text?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            name.fontWeight(.medium)
            if let detail {
                detail.font(.subheadline).foregroundStyle(Color.papoMuted)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
