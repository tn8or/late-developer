import SwiftUI

/// Shows the one thing that matters right now.
struct RootView: View {
    @State var model: DarkroomModel
    @State private var showsMore = false
    @Environment(\.scenePhase) private var scenePhase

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
            }
        }
        .overlay(alignment: .topTrailing) {
            if hasMore {
                CornerButton(title: "More", symbol: "ellipsis") { showsMore = true }
                    .foregroundStyle(model.screen == .working ? Room.darkroom.text : .ink)
                    .padding(.trailing, 12)
            }
        }
        .sheet(isPresented: $showsMore) { MoreView(model: model) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            Task {
                switch phase {
                case .active: await model.start()
                case .background:
                    await model.settle()
                    await Teller.shared.tell(from: Darkroom.shared)
                default: break
                }
            }
        }
    }

    private var hasMore: Bool {
        switch model.screen {
        case .look, .done: false
        default: true
        }
    }
}
