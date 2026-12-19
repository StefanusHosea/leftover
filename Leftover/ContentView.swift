import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: LeftoverModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)

            VStack(spacing: 12) {
                LogoMark(locked: locked)
                    .frame(height: 80)
                .foregroundStyle(tint)
                .scaleEffect(markScale)
                .animation(.spring(response: 0.5, dampingFraction: 0.6), value: model.state)
                // Repeats only while alarming; any other state swaps in a one-shot animation, which stops the loop.
                .animation(model.state == .alarming && !reduceMotion
                           ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true)
                           : .easeOut(duration: 0.2), value: pulse)
                .task(id: model.state) { pulse = (model.state == .alarming) }
                .accessibilityHidden(true)
                Text(title)
                    .font(.largeTitle.weight(.semibold))
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 12)

            VStack(spacing: 8) {
                statusRow(model.onAC ? "bolt.fill" : "bolt.slash",
                          "Power adapter", model.onAC ? "Connected" : "Disconnected")
                if model.state != .disarmed {
                    statusRow(model.sleepProtected ? "moon.zzz.fill" : "moon.zzz",
                              "Lid-closed protection", model.sleepProtected ? "On" : "Off")
                }
            }
            .padding(.bottom, 12)

            if model.needsApproval {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "gearshape")
                    Text("One quick handover: Open System Settings \(Image(systemName: "chevron.right")) General \(Image(systemName: "chevron.right")) Login Items & Extensions, switch on Leftover, then press Activate again.")
                }
                .hint()
            } else if let notice = model.notice {
                Text(notice).hint()
            }
            
            Button(action: model.toggle) {
                Text(model.state == .disarmed ? "Activate" : "Deactivate")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(model.state == .disarmed ? Color.accentColor : Color.red)
            .keyboardShortcut(.defaultAction)
            .disabled(model.state == .disarmed && !model.onAC)
            .help(model.state == .disarmed ? "Arm the alarm" : "Authenticate to stop the alarm")

            HStack {
                Link("© stefanus@hosea.id", destination: URL(string: "https://stefanus.hosea.id")!)
                    .foregroundStyle(.secondary)
                    .help("Open stefanus.hosea.id")
                Spacer()
                Text("v\(version)")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.top, 12)
        }
        .padding(20)
        .frame(minWidth: 300, maxWidth: 300, minHeight: 460)
        .background { GlassBackground(mood: mood).ignoresSafeArea() }
    }

    private func statusRow(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack {
            Label(label, systemImage: icon)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var locked: Bool { model.state != .disarmed }

    private var mood: GlassMood {
        switch model.state {
        case .alarming: return .alarm
        case .armed: return .armed
        case .disarmed: return model.onAC ? .idle : .offline
        }
    }

    private var markScale: CGFloat {
        model.state == .alarming && pulse ? 1.15 : 1
    }

    private var tint: Color {
        switch model.state {
        case .disarmed: return .primary
        case .armed: return .accentColor
        case .alarming: return colorScheme == .dark ? .white : .black
        }
    }

    private var title: String {
        switch model.state {
        case .disarmed: return "Ready"
        case .armed: return "Armed"
        case .alarming: return "Alarm"
        }
    }

    private var subtitle: String {
        switch model.state {
        case .disarmed: return "Connect the charger before you take off. I'll watch over your Mac while it's left."
        case .armed: return "Your Mac is being watched over. Unplug it and it's game over."
        case .alarming: return "Someone pulled the plug while you left. Authenticate to shut it up."
        }
    }
}

#Preview {
    ContentView().environmentObject(LeftoverModel())
}

private extension View {
    func hint() -> some View {
        self.font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(.bottom, 16)
    }
}
