import Rules
import SwiftUI

/// Where the user chooses how far Dodge may go. Each step goes further than the one before,
/// and the last one can be seen, but not chosen.
struct HowFarView: View {
    let model: DarkroomModel
    private let room = Room(wall: .sunny, floor: Room.kept.floor)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("How far may he go?").asHeadline()
                Text("This is for the next photos. He never touches the original.").font(.reading).padding(.bottom, 8)
                ForEach(Freedom.allCases, id: \.self) { step in
                    if step.isReady {
                        Button { model.choose(step) } label: { StepCard(step: step, isChosen: step == model.freedom) }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(step == model.freedom ? .isSelected : [])
                    } else {
                        StepCard(step: step, isChosen: false).accessibilityElement(children: .combine)
                    }
                }
                Dodge(mood: .shrug).frame(height: 125).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.top, 60)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            // It goes on below the last of the content, for when there is more room than that.
            .background(alignment: .bottom) { room.floor.frame(height: 860).offset(y: 800) }
        }
        .overlay(alignment: .topTrailing) {
            CornerButton(title: "Done", symbol: "xmark") { dismiss() }.keyboardShortcut(.cancelAction).padding([.top, .trailing], 8)
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(.light)
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
    }
}

private struct StepCard: View {
    let step: Freedom
    let isChosen: Bool
    private let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: isChosen ? "largecircle.fill.circle" : "circle")
                .font(.title2.weight(.semibold))
                .opacity(step.isReady ? 1 : 0)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.label)
                Text(line).font(.small)
                if !step.isReady { Text("Not developed yet.").font(.small).bold() }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .background { if step.isReady { shape.fill(.white) } }
        .overlay { shape.strokeBorder(Color.ink, style: StrokeStyle(lineWidth: 3, dash: step.isReady ? [] : [8, 6])) }
        .contentShape(shape)
    }

    private var title: LocalizedStringResource {
        switch step {
        case .classic: "Classic developing"
        case .steady: "Hold the camera still"
        case .wild: "AI Balalaika"
        }
    }

    private var line: LocalizedStringResource {
        switch step {
        case .classic: "Dodge gets going with the cropping scissors, perks up the colours and keeps the focus on your subject."
        case .steady: "All of that. If a Live Photo is shaken, Dodge finds a sharper moment in its video. It has fewer pixels than the original, but nothing is guesswork."
        case .wild: "Full creativity. Santa hats, sunshine on a grey day, and whatever else we come up with."
        }
    }
}
