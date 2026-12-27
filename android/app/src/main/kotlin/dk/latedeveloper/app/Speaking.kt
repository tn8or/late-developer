package dk.latedeveloper.app

import android.content.Context
import android.content.res.Configuration
import dk.latedeveloper.rules.Language
import java.util.Locale

/** Android picks the texts, and the sentences from :rules follow them, so a page never mixes two languages. */
fun Context.language(): Language = languageOf(getString(R.string.language))

/** From the text "language". */
fun languageOf(name: String): Language = if (name == "da") Language.DANISH else Language.ENGLISH

/** For the log, which is in English on every phone so that logs can be compared. */
fun Context.inEnglish(): Context =
    createConfigurationContext(Configuration(resources.configuration).apply { setLocale(Locale.ENGLISH) })
