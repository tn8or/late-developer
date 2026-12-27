import SwiftUI

/// Shows the one thing that matters right now.
struct RootView: View {
    @State var model: DarkroomModel
    @State private var showsMore = false

    var body: some View {
        Group {
            switch model.screen {
            case .welcome: WelcomeScreen(model: model)
            case .refused: RefusedScreen()
            case .working: WorkingScreen(model: model)
            case .nothing: NothingScreen(model: model)
            case .found(let suggestion): FoundScreen(suggestion: suggestion, model: model).id(suggestion.id)
            case .look(let suggestion): LookScreen(suggestion: suggestion, model: model)
            case .done(let suggestion): DoneScreen(suggestion: suggestion, model: model)
            case .question: QuestionScreen(model: model)
            }
        }
        .overlay(alignment: .topLeading) { OneMoreRoundButton(model: model) }
        .overlay(alignment: .topTrailing) {
            if hasMore {
                CornerButton(title: "More", symbol: "ellipsis") { showsMore = true }
                    .foregroundStyle(model.screen == .working ? Room.darkroom.text : .ink)
                    .padding(.trailing, 12)
            }
        }
        .sheet(isPresented: $showsMore) { MoreView(model: model) }
        .onVisit {
            await model.start()
        } leave: {
            await model.settle()
            await Teller.shared.tell(from: Darkroom.shared)
        }
    }

    private var hasMore: Bool {
        switch model.screen {
        case .look, .done, .question: false
        default: true
        }
    }
}
