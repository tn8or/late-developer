// Fails the build if a library gets in that isn't on this list. Libraries that report usage, such as
// ML Kit, Firebase and Play services, arrive quietly as dependencies of something else.
val allowed = listOf(
    "androidx.", "org.jetbrains", "org.jspecify",
    "com.google.ai.edge.litert",   // runs the bundled models; the plain library, not the one in Play services
    "com.google.guava:", "com.google.errorprone:", "com.google.j2objc:",   // plain Java helpers that LiteRT uses
)

val checkNothingReportsBack = tasks.register("checkNothingReportsBack") {
    group = "verification"
    description = "Checks every library in the release build against the list of those that report nothing."
    val libraries = configurations.named("releaseRuntimeClasspath").flatMap { it.incoming.resolutionResult.rootComponent }.map { root ->
        val seen = LinkedHashSet<ResolvedComponentResult>()
        fun visit(component: ResolvedComponentResult) {
            if (seen.add(component)) component.dependencies.filterIsInstance<ResolvedDependencyResult>().forEach { visit(it.selected) }
        }
        visit(root)
        seen.map { it.id }.filterIsInstance<ModuleComponentIdentifier>().map { "${it.group}:${it.module}" }.sorted()
    }
    val list = allowed
    doLast {
        val strangers = libraries.get().filter { library -> list.none { library.startsWith(it) } }
        if (strangers.isNotEmpty()) throw GradleException(
            "Not known to be silent: ${strangers.joinToString()}. If a library reports nothing to anyone, add it to nothing-reports-back.gradle.kts.")
        logger.lifecycle("${libraries.get().size} libraries, none that report back")
    }
}

tasks.matching { it.name == "check" }.configureEach { dependsOn(checkNothingReportsBack) }
