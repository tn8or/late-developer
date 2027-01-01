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
            case .taking: TakingScreen()
            case .unreadable: UnreadableScreen(model: model)
            case .working: WorkingScreen(model: model)
            case .nothing: NothingScreen(model: model)
            case .drying: DryingScreen(model: model)
            case .found(let suggestion): FoundScreen(suggestion: suggestion, model: model).id(suggestion.id)
            case .look(let suggestion): LookScreen(suggestion: suggestion, model: model)
            case .done(let suggestion): DoneScreen(suggestion: suggestion, model: model)
            case .question(let setting): QuestionScreen(setting: setting, model: model).id(setting)
            }
        }
        .overlay(alignment: .topLeading) { OneMoreRoundButton(model: model).besideWindowControls() }
        .overlay(alignment: .topTrailing) {
            if hasMore {
                CornerButton(title: "More", symbol: "ellipsis") { showsMore = true }
                    .foregroundStyle([.working, .taking].contains(model.screen) ? Room.darkroom.text : .ink)
                    .padding(.trailing, 12)
            }
        }
        .onOpenURL { file in
            showsMore = false
            Task { await model.take(file) }
        }
        .sheet(isPresented: $showsMore) { MoreView(model: model) }
        .sheet(isPresented: Binding { model.people?.isAsking == true } set: { if !$0 { model.people?.isAsking = false } }) {
            if let people = model.people { PeopleView(people: people, model: model) }
        }
        .tellsWhatsNew(on: model.screen)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in model.checkDay() }
        .onVisit {
            await model.start()
        } leave: {
            await model.leave()
            await Teller.shared.tell(from: Darkroom.shared)
        }
    }

    private var hasMore: Bool {
        switch model.screen {
        case .look, .done, .taking, .unreadable, .question: false
        default: true
        }
    }
}
