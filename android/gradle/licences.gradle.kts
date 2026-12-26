// Fails the build if a font, a model or a library is in the app without being on the licences page,
// or is on the page without being in the app.
val checkLicences = tasks.register("checkLicences") {
    group = "verification"
    description = "Checks that every font, model and library in the release build is on the licences page."
    val libraries = configurations.named("releaseRuntimeClasspath").flatMap { it.incoming.resolutionResult.rootComponent }.map { root ->
        val seen = LinkedHashSet<ResolvedComponentResult>()
        fun visit(component: ResolvedComponentResult) {
            if (seen.add(component)) component.dependencies.filterIsInstance<ResolvedDependencyResult>().forEach { visit(it.selected) }
        }
        visit(root)
        seen.map { it.id }.filterIsInstance<ModuleComponentIdentifier>().map { "library ${it.group}:${it.module}" }.sorted()
    }
    val fonts = layout.projectDirectory.dir("src/main/res/font")
    val models = layout.projectDirectory.file("../photos/build.gradle.kts")
    val page = layout.projectDirectory.dir("src/main/assets/licences")
    doLast {
        val listed = page.file("list.txt").asFile.readLines().filter { it.isNotBlank() && !it.startsWith("#") }.map { it.substringBefore(" |") }
        val checked = listed.filter { !it.startsWith("inside ") }
        val inApp = libraries.get() +
            fonts.asFile.list()!!.map { "font $it" } +
            Regex("\"models/([^\"]+)\"").findAll(models.asFile.readText()).map { "model ${it.groupValues[1]}" }
        val missing = inApp.filter { part -> checked.none { part.startsWith(it) } }
        val gone = checked.filter { line -> inApp.none { it.startsWith(line) } }
        if (missing.isNotEmpty() || gone.isNotEmpty()) throw GradleException(
            "The licences page doesn't match the app. Not on the page: ${missing.ifEmpty { "none" }}. Not in the app: ${gone.ifEmpty { "none" }}. See ${page.asFile}/list.txt")
        logger.lifecycle("${inApp.size} fonts, models and libraries, all on the licences page")
    }
}

tasks.matching { it.name == "preBuild" }.configureEach { dependsOn(checkLicences) }
