import SwiftUI

/// Asks about one setting. What a yes means is all in the text, so it scrolls if it has to, and the answers stay
/// where they are. They look the same on purpose.
struct QuestionScreen: View {
    let setting: Setting
    let model: DarkroomModel
    private let room = Room.quiet
    /// A second tap on the question before must not answer this one.
    @State private var isReady = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.questionCount > 1 {
                        Text("\(model.questionCount - model.questions.count + 1) of \(model.questionCount)").font(.small)
                    }
                    Text(title).asHeadline()
                    Text(line)
                    Text(more)
                    if setting == .statistics { PolicyLink().underline() }
                    Dodge(mood: .idle).frame(height: 125).frame(maxWidth: .infinity)
                }
                .font(.reading)
                .padding(.horizontal, 24)
                .padding(.top, 52)
                .padding(.bottom, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 12) {
                Button("No thanks") { answer(false) }
                Button { answer(true) } label: { Text(yes) }
            }
            .buttonStyle(BigButton(fill: .white, text: .ink))
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background { room.floor.ignoresSafeArea() }
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(.light)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isReady = true
        }
    }

    private func answer(_ yes: Bool) {
        if isReady { Task { await model.answer(setting, yes) } }
    }

    private var title: LocalizedStringResource {
        switch setting {
        case .original: "May he edit the original?"
        case .people: "May he learn who’s who?"
        case .moment: "May he save a shaken photo?"
        case .login: "Open when you log in?"
        case .statistics: "Help Dodge get better?"
        case .mobileData: "May he use mobile data?"
        }
    }

    private var line: LocalizedStringResource {
        switch setting {
        case .original: "Then the photo itself gets better, instead of a copy next to it."
        case .people: "He compares the faces and animals in your photos, and asks what they are called. If there is someone you’d rather not see, he leaves their photos alone."
        case .moment: "If a Live Photo is shaken, he looks for a sharper moment in its own video. He makes nothing up."
        case .login: "Then he can get to work without you opening the app first."
        case .statistics: Here.whatIsSent
        case .mobileData: "Every day he fetches some of the photos that are only in iCloud, so the old ones get their turn. He only does it on power, and waits for Wi-Fi unless you say yes."
        }
    }

    private var more: LocalizedStringResource {
        switch setting {
        case .original: "No duplicates, and the photo stays in its albums. You’ll also find it in the album “Late Developer”. With iCloud Photos, the photo changes on your other devices too. You can always revert to the original in Photos. Photos may ask you first. If you’ve edited a photo yourself, that edit goes, and he warns you first. If you say no, or it’s one he can’t edit, he saves a copy and tells you."
        case .people: Here.facesStay
        case .moment, .login: "You can always change it under More."
        case .statistics: neverSent
        case .mobileData: "It counts towards your data plan. In Low Data Mode he never does it. You can always change it under More."
        }
    }

    private var yes: LocalizedStringResource {
        switch setting {
        case .original: "Yes, edit the original"
        case .people: "Yes, let him learn"
        case .moment: "Yes, let him look"
        case .login: "Yes, open it"
        case .statistics: "Yes, send them"
        case .mobileData: "Yes, use mobile data"
        }
    }
}
