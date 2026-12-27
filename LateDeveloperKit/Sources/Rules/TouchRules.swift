extension Touch {
    /// An extra for about one photo in five, or nil. Never with people in it:
    /// fisheye would bend a face, and light on the subject would light it differently from the rest.
    public static func choose(for scene: SceneFacts, random: inout SeededRandom) -> Touch? {
        if random.nextDouble() >= Proposals.touchShare { return nil }
        if !scene.faces.isEmpty || !scene.people.isEmpty { return nil }
        guard let subject = scene.subject else { return Touch(kind: .fisheye, strength: 0.3) }
        return Touch(
            kind: .light, strength: 0.35,
            x: (subject.x + subject.width / 2).toFourDecimals, y: (subject.y + subject.height / 2).toFourDecimals,
            radius: (0.9 * max(subject.width, subject.height)).toFourDecimals
        )
    }
}
