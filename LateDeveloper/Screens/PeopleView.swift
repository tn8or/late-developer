import Rules
import SwiftUI

/// The people and animals he knows, and what he asks about them.
struct PeopleView: View {
    let people: PeopleModel
    let model: DarkroomModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch people.page {
            case .list: if people.all.isOn { KnownPage(people: people) } else { MayHeKnowPage(model: model) { dismiss() } }
            case .who(let who): WhoPage(who: who, people: people).id(who.group)
            case .whichOne(let who): WhichOnePage(who: who, people: people)
            case .met(let who, let id, let isNew): MetPage(who: who, id: id, isNew: isNew, people: people) { Task { if await !people.goOn() { dismiss() } } }
            case .someone(let id): SomeonePage(id: id, people: people).id(id)
            case .forget(let id): ForgetPage(id: id, people: people, model: model)
            }
        }
        .overlay(alignment: .topLeading) {
            CornerButton(title: isFirst ? "Done" : "Back", symbol: isFirst ? "xmark" : "chevron.backward") { if !people.back() { dismiss() } }
                .keyboardShortcut(.cancelAction)
                .foregroundStyle(Color.ink)
                .padding([.top, .leading], 8)
        }
        .preferredColorScheme(.light)
        // He may meet more of them while the page is open.
        .task {
            if !people.isAsking { await people.open() }
            while (try? await Task.sleep(for: .seconds(3))) != nil { await people.refresh() }
        }
        .onDisappear { people.close() }
        #if os(macOS)
        .frame(width: 460, height: 640)
        #endif
    }

    private var isFirst: Bool {
        switch people.page {
        case .list: true
        case .who(let who), .met(let who, _, _): who.isOnTheWay
        default: false
        }
    }
}

/// Yes and no look the same on purpose.
private struct MayHeKnowPage: View {
    let model: DarkroomModel
    let close: () -> Void

    var body: some View {
        PeoplePage(room: .quiet) {
            Text("May he learn who’s who?").asHeadline()
            Text("He compares the faces and animals in your photos, and asks what they are called. If there is someone you’d rather not see, he leaves their photos alone.")
            Text(Here.facesStay)
            Dodge(mood: .idle).frame(height: 125).frame(maxWidth: .infinity)
        } actions: {
            Button("No thanks") {
                model.settle(.people)
                close()
            }
            .buttonStyle(.white)
            Button("Yes, let him learn") { Task { await model.meetPeople() } }.buttonStyle(.white)
        }
    }
}

private struct KnownPage: View {
    let people: PeopleModel

    var body: some View {
        PeoplePage(room: .quiet) {
            if people.known.isEmpty {
                Text("He knows nobody yet.").asHeadline()
                Text(Here.whenHeLooks)
            } else {
                Text("The ones he knows.").asHeadline()
                Text("Because you told him.")
                Everyone(known: people.known, people: people) { people.show(.someone($0)) }
            }
        } actions: {
            if people.canAsk { Button("Who is this?") { people.ask() }.buttonStyle(BigButton()) }
            Button("Forget everyone") { people.show(.forget(nil)) }.buttonStyle(.white)
        }
    }
}

private struct WhoPage: View {
    let who: PeopleModel.Who
    let people: PeopleModel
    @State private var name = ""
    @State private var isSomeoneElse = false

    private var faces: [Sighting] { people.unnamed(in: who) }
    private var isAnimal: Bool { faces.first?.kind == .animal }
    private var likely: [Someone] { people.all.likely(for: who.group) }

    var body: some View {
        PeoplePage(room: .found) {
            if who.count > 1 { Text("\(who.number) of \(who.count)").font(.small) }
            hint
            title.asHeadline()
            if isAnimal {
                Text("These look alike to him. Tap any that aren’t the same one.")
                Alike(who: who, people: people)
            } else {
                let photos = people.photos(faces)
                photos == 1 ? Text("He found the same one in 1 photo.") : Text("He found the same one in \(photos) photos.")
                Portrait(face: faces.first?.id, side: 190, people: people).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            Text(Here.nameStays).font(.small)
        } actions: {
            if !likely.isEmpty, !isSomeoneElse {
                ForEach(likely, id: \.id) { someone in
                    Button { Task { await people.join(someone.id) } } label: { Text(verbatim: someone.name) }.buttonStyle(BigButton())
                }
                Button("Someone else") { isSomeoneElse = true }.buttonStyle(.white)
            } else {
                NameField(name: $name) { Task { await people.name(name) } }
                Button("Remember the name") { Task { await people.name(name) } }
                    .buttonStyle(BigButton())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                if !people.all.choices(for: who.group).isEmpty {
                    Button("You know them already") { people.show(.whichOne(who)) }.buttonStyle(.white)
                }
            }
            HStack {
                Button("Not now") { Task { await people.notNow() } }
                Button("No need to remember them") { Task { await people.neverAsk() } }
            }
            .buttonStyle(TextButton())
        }
    }

    /// Not the same words each time.
    private var hint: Text? {
        switch who.hint {
        case nil: nil
        case .several: Text("I found a photo with some I don’t know. What are they called?")
        case .last: Text("Tell me, and I’ll show you the photo.")
        case .one where isAnimal: Text("There’s an animal in a photo I found.")
        case .one: who.number % 2 == 1 ? Text("I found a photo with someone I don’t know yet.") : Text("I have a photo ready with this one in it, too.")
        }
    }

    private var title: Text {
        let names = likely.map(\.name)
        return switch names.count {
        case 0: Text("Who is this?")
        case 1: Text("Is it \(names[0])?")
        case 2: Text("Is it \(names[0]) or \(names[1])?")
        default: Text("Is it \(names[0]), \(names[1]) or \(names[2])?")
        }
    }
}

/// Animals that look the same to him. A tap leaves one out, and another takes it back.
private struct Alike: View {
    let who: PeopleModel.Who
    let people: PeopleModel

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) {
            ForEach(Array(who.faces.enumerated()), id: \.element) { index, face in
                let isIn = !who.leftOut.contains(face)
                Button { people.leaveOut(face) } label: { Portrait(face: face, side: 88, people: people).opacity(isIn ? 1 : 0.3) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Picture \(index + 1)")
                    .accessibilityAddTraits(isIn ? .isSelected : [])
            }
        }
        .padding(.vertical, 8)
    }
}

private struct WhichOnePage: View {
    let who: PeopleModel.Who
    let people: PeopleModel

    var body: some View {
        PeoplePage(room: .hello) {
            Portrait(face: who.faces.first { who.agreed.contains($0) }, side: 92, people: people).frame(maxWidth: .infinity)
            Text("Well. Which one?").asHeadline()
            Everyone(known: people.all.choices(for: who.group), people: people) { id in Task { await people.join(id) } }
        } actions: {
            Button("None of them") { people.show(.who(who)) }.buttonStyle(.white)
        }
    }
}

private struct MetPage: View {
    let who: PeopleModel.Who
    let id: String
    let isNew: Bool
    let people: PeopleModel
    let close: () -> Void

    var body: some View {
        let name = people.someone(id)?.name ?? ""
        let faces = people.faces(of: id)
        let before = faces.first { $0.group != who.group || $0.kind == .animal && !who.agreed.contains($0.id) }
        PeoplePage(room: .kept) {
            (isNew ? Text("Right. \(name).") : Text("Oh, right. \(name).")).asHeadline()
            isNew ? Text("One more he knows.") : Text("He puts the photos together.")
            HStack(spacing: 0) {
                if let before { Portrait(face: before.id, side: 130, people: people) }
                Portrait(face: who.faces.first { who.agreed.contains($0) }, side: 130, people: people)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            Dodge(mood: .pleased).frame(height: 150).frame(maxWidth: .infinity)
        } actions: {
            Button("Undo") { Task { await people.undoMeeting() } }.buttonStyle(.white)
            Button(who.rest.isEmpty ? "Done" : "Next", action: close).buttonStyle(BigButton())
        }
    }
}

private struct SomeonePage: View {
    let id: String
    let people: PeopleModel
    @State private var name = ""
    @State private var chosen: String?
    /// More than this are hard to look through. When one is taken away, the next takes its place.
    private static let mostFaces = 24

    var body: some View {
        if let someone = people.someone(id) {
            let faces = people.faces(of: id), photos = people.photos(faces)
            PeoplePage(room: .quiet) {
                Text(verbatim: someone.name).asHeadline()
                PhotoCount(photos: photos)
                if !faces.isEmpty {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 10) {
                            ForEach(Array(faces.prefix(Self.mostFaces).enumerated()), id: \.element.id) { index, face in
                                Button { chosen = chosen == face.id ? nil : face.id } label: {
                                    Portrait(face: face.id, side: 96, edge: chosen == face.id ? 8 : 3, people: people)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Picture \(index + 1)")
                                .accessibilityAddTraits(chosen == face.id ? .isSelected : [])
                            }
                        }
                    }
                    .scrollClipDisabled()
                    .frame(height: 100)
                    Text("Tap one that isn’t \(someone.name).").font(.small)
                }
            } actions: {
                if let chosen {
                    Button("That isn’t \(someone.name)") {
                        self.chosen = nil
                        Task { await people.notThem(chosen, id) }
                    }
                    .buttonStyle(BigButton())
                }
                NameField(name: $name, onDone: rename)
                if !cleaned.isEmpty, cleaned != someone.name { Button("Remember the name", action: rename).buttonStyle(BigButton()) }
                Button { Task { await people.hide(id, !someone.isHidden) } } label: {
                    someone.isHidden ? Text("Show photos with \(someone.name) again") : Text("Don’t show photos with \(someone.name)")
                }
                .buttonStyle(.white)
                Button("Forget \(someone.name)") { people.show(.forget(id)) }.buttonStyle(TextButton())
            }
            .onAppear { name = someone.name }
        }
    }

    private var cleaned: String { name.trimmingCharacters(in: .whitespaces) }
    private func rename() { Task { await people.rename(id, to: name) } }
}

private struct ForgetPage: View {
    let id: String?
    let people: PeopleModel
    let model: DarkroomModel

    var body: some View {
        PeoplePage(room: .binned) {
            if let id {
                Text("Forget \(people.someone(id)?.name ?? "")?").asHeadline()
                Text("The name is deleted. The photos stay as they are.")
            } else {
                Text("Forget everyone?").asHeadline()
                Text("Every face and name is deleted at once, and he stops looking. The photos stay as they are.")
            }
            Dodge(mood: .shrug).frame(height: 220).frame(maxWidth: .infinity)
        } actions: {
            Button("No, don’t") { _ = people.back() }.buttonStyle(.white)
            Button("Forget") {
                if id == nil { model.settle(.people) }   // or he would ask to begin again
                Task { await people.forget() }
            }
            .buttonStyle(BigButton())
        }
    }
}

// MARK: The parts

/// Content that scrolls if it has to, and answers that stay where they are.
private struct PeoplePage<Content: View, Actions: View>: View {
    let room: Room
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { content }
                    .font(.reading)
                    .padding(.horizontal, 24)
                    .padding(.top, 60)
                    .padding(.bottom, 12)
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 12) { actions }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .background { room.floor.ignoresSafeArea() }
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
    }
}

private extension ButtonStyle where Self == BigButton {
    static var white: BigButton { BigButton(fill: .white, text: .ink) }
}

private struct PhotoCount: View {
    let photos: Int
    var body: some View { photos == 1 ? Text("1 photo") : Text("\(photos) photos") }
}

private struct Everyone: View {
    let known: [Someone]
    let people: PeopleModel
    let onChoose: (String) -> Void
    private let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        LazyVStack(spacing: 12) {
            ForEach(known, id: \.id) { someone in
                let faces = people.faces(of: someone.id)
                Button { onChoose(someone.id) } label: {
                    HStack(spacing: 14) {
                        Portrait(face: faces.first?.id, side: 52, people: people)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: someone.name).font(.label)
                            if someone.isHidden { Text("Not shown").font(.small) } else { PhotoCount(photos: people.photos(faces)).font(.small) }
                        }
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .background { shape.fill(.white) }
                    .overlay { shape.strokeBorder(Color.ink, lineWidth: 3) }
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }
}

/// A round picture of a face or an animal.
struct Portrait: View {
    let face: String?
    let side: CGFloat
    var edge: CGFloat = 3
    let people: PeopleModel
    @State private var image: CGImage?

    var body: some View {
        Circle().fill(.white)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() } }
            .clipShape(.circle)
            .overlay { Circle().strokeBorder(Color.ink, lineWidth: edge) }
            .frame(width: side, height: side)
            .contentShape(.circle)
            .task(id: face) { image = if let face { await people.portrait(of: face) } else { nil } }
    }
}

/// The keyboard doesn't correct a name, so it stays as it was typed.
private struct NameField: View {
    @Binding var name: String
    let onDone: () -> Void
    private let shape = RoundedRectangle(cornerRadius: 20)

    var body: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .font(.reading)
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.words)
            #endif
            .submitLabel(.done)
            .onSubmit(onDone)
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background { shape.fill(.white) }
            .overlay { shape.strokeBorder(Color.ink, lineWidth: 3) }
    }
}
