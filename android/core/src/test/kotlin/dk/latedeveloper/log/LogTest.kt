package dk.latedeveloper.log

import java.io.File
import java.nio.file.Files
import java.time.ZoneOffset
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest

private const val START = 1_800_000_000_000   // 2027-01-15T08:00:00Z
private const val SECOND = 1000L
private const val MINUTE = 60 * SECOND
private const val DAY = 24 * 60 * MINUTE

private fun state(onPower: Boolean = true, inCar: Boolean = false) = PhoneState(
    batteryLevel = 0.5, onPower = onPower, locked = true, screenOn = false, thermal = "none",
    lowPowerMode = false, audioOutput = "", inCar = inCar, standbyBucket = "active", system = "16 (test)")

private fun entry(start: Long = START, state: PhoneState = state()) =
    WakeEntry(id = "run-$start", source = WakeSource.CHARGING, start = start, startState = state)

private fun finished(start: Long, millis: Long, inCar: Boolean = false) =
    entry(start, state(inCar = inCar)).beat(start + millis, state(), interval = millis)
        .copy(outcome = WakeOutcome.FINISHED)

private fun check(at: Long, onPower: Boolean) = WakeEntry(id = "check-$at", source = WakeSource.CHECK,
    start = at, outcome = WakeOutcome.MARKER, startState = state(onPower))

private fun tempFolder(): File = Files.createTempDirectory("wake-log").toFile().apply { deleteOnExit() }

class EntryTest {
    @Test fun frozenTimeIsNotCountedAsRunning() {
        val entry = entry()
            .beat(START + 10 * SECOND, state(), 10 * SECOND)
            .beat(START + 610 * SECOND, state(), 10 * SECOND)
            .beat(START + 620 * SECOND, state(), 10 * SECOND)
        assertEquals(20 * SECOND, entry.activeMillis)
        assertEquals(600 * SECOND, entry.longestFreezeMillis)
    }

    @Test fun lateBatteryStateIsNotARemovedCharger() {
        val late = entry(state = state(onPower = false))
        assertFalse(late.chargerWasRemoved)
        val plugged = late.beat(START + SECOND, state(onPower = true), SECOND)
        assertFalse(plugged.chargerWasRemoved)
        assertTrue(plugged.beat(START + 2 * SECOND, state(onPower = false), SECOND).chargerWasRemoved)
    }

    @Test fun aRunNotesWhatTheDarkroomDid() = kotlinx.coroutines.runBlocking {
        val log = WakeLog(tempFolder())
        val run = WakeRun(log, WakeSource.CHARGING, limit = MINUTE, state = { state() })
        run.note { it.copy(looked = it.looked + 1) }
        run.note { it.copy(developed = it.developed + 1) }
        run.beat()
        assertEquals(PhotoTally(looked = 1, developed = 1), log.entries.value.single().photos)
        assertTrue(Csv.export(log.entries.value, "Phone X").lines()[1].endsWith(",1,1,"))
    }

    @Test fun gpuTallyKeepsTheChipAndTheLastError() {
        val tally = GpuTally() + GpuResult(12, "Chip") + GpuResult(3, null, "no context")
        assertEquals(GpuTally(tests = 2, failures = 1, slowestMillis = 12, chip = "Chip", lastError = "no context"), tally)
    }
}

class SummaryTest {
    @Test fun anEmptyLogHasNoDays() = assertEquals(Summary(), Summary.of(emptyList(), START))

    @Test fun splitsCarFromDeskAndCountsGoodDays() {
        val summary = Summary.of(listOf(
            finished(START, 400 * SECOND, inCar = true),
            finished(START + 60 * MINUTE, 300 * SECOND),
            finished(START + DAY, 30 * SECOND),
        ), now = START + 2 * DAY, zone = ZoneOffset.UTC)
        assertEquals(3, summary.days)
        assertEquals(1, summary.goodDays)
        assertEquals(400 * SECOND, summary.longestMillis)
        assertEquals(400 * SECOND, summary.inCarMillis)
        assertEquals(330 * SECOND, summary.elsewhereMillis)
    }

    @Test fun countsPowerThatWasNotUsed() {
        val summary = Summary.of(listOf(
            finished(START, 10 * MINUTE),
            check(START + 5 * MINUTE, onPower = true),    // during the run
            check(START + 20 * MINUTE, onPower = true),   // nothing was running
            check(START + 40 * MINUTE, onPower = false),
        ), now = START, zone = ZoneOffset.UTC)
        assertEquals(2, summary.checksOnPower)
        assertEquals(1, summary.checksOnPowerWithoutRun)
    }
}

class CsvTest {
    @Test fun quotesAwkwardFields() {
        val lines = Csv.export(listOf(finished(START, MINUTE).copy(detail = "Stopped, \"politely\"")), "Phone X", ZoneOffset.UTC)
            .trim().lines()
        assertEquals(2, lines.size)
        assertTrue(lines[1].startsWith("Phone X,16 (test),2027-01-15T08:00:00Z,2027-01-15T08:01:00Z,charging,finished,60,0,"), lines[1])
        assertTrue(",\"Stopped, \"\"politely\"\"\"," in lines[1], lines[1])
        assertEquals(lines[0].count { it == ',' }, lines[1].replace("Stopped, ", "").count { it == ',' })
    }
}

class LogTest {
    @Test fun unfinishedRunIsMarkedKilledOnNextLaunch() {
        val folder = tempFolder()
        WakeLog(folder).save(entry())
        val reopened = WakeLog(folder) { "low memory" }.entries.value.single()
        assertEquals(WakeOutcome.KILLED, reopened.outcome)
        assertEquals("low memory", reopened.detail)
        assertEquals(reopened, WakeLog(folder) { "asked twice" }.entries.value.single())
    }

    @Test fun aDamagedFileDoesNotCostTheRest() {
        val folder = tempFolder()
        WakeLog(folder).save(finished(START, MINUTE))
        File(folder, "broken.json").writeText("{\"id\":")
        assertEquals(1, WakeLog(folder).entries.value.size)
    }

    @Test fun aLogThatCannotBeWrittenSaysSo() {
        val log = WakeLog(File(Files.createTempFile("not-a", "folder").toString(), "log"))
        log.save(entry())
        assertNotNull(log.writeError.value)
    }
}

@OptIn(ExperimentalCoroutinesApi::class)   // the virtual clock
class RunTest {
    private fun TestScope.run(log: WakeLog, limit: Long, phone: () -> PhoneState = { state() }) =
        WakeRun(log, WakeSource.CHARGING, limit, clock = { START + currentTime }, state = phone)

    @Test fun runsToItsLimit() = runTest {
        val log = WakeLog(tempFolder())
        assertEquals(WakeOutcome.FINISHED, run(log, limit = 25 * SECOND).keepAlive())
        assertEquals(25 * SECOND, log.entries.value.single().activeMillis)
    }

    @Test fun removingTheChargerEndsTheRun() = runTest {
        val run = run(WakeLog(tempFolder()), 30 * MINUTE) { state(onPower = currentTime < MINUTE) }
        assertEquals(WakeOutcome.UNPLUGGED, run.keepAlive())
        assertEquals(MINUTE, run.entry.activeMillis)
    }

    @Test fun beingStoppedIsLoggedAtOnceAndEndsTheRun() = runTest {
        val log = WakeLog(tempFolder())
        val run = run(log, 30 * MINUTE)
        val outcome = async { run.keepAlive() }
        delay(15 * SECOND)
        run.stop("device state", noLongerCharging = false)
        assertEquals(WakeOutcome.EXPIRED, log.entries.value.single().outcome)
        assertEquals("device state", log.entries.value.single().detail)
        assertEquals(15 * SECOND, log.entries.value.single().activeMillis)
        assertEquals(WakeOutcome.EXPIRED, outcome.await())
    }

    @Test fun notChargingWithTheChargerInIsNotUnplugged() = runTest {
        val plugged = run(WakeLog(tempFolder()), MINUTE)
        plugged.stop("no longer charging", noLongerCharging = true)
        assertEquals(WakeOutcome.EXPIRED, plugged.entry.outcome)
        assertEquals("no longer charging", plugged.entry.detail)

        var power = true
        val unplugged = run(WakeLog(tempFolder()), MINUTE) { state(onPower = power) }
        power = false
        unplugged.stop("no longer charging", noLongerCharging = true)
        assertEquals(WakeOutcome.UNPLUGGED, unplugged.entry.outcome)
        assertNull(unplugged.entry.detail)
    }

    @Test fun aLateGpuResultDoesNotReviveTheRun() = runTest {
        val log = WakeLog(tempFolder())
        val run = run(log, MINUTE)
        run.stop("timeout", noLongerCharging = false)
        run.add(GpuResult(5, "Chip"))
        assertEquals(WakeOutcome.EXPIRED, log.entries.value.single().outcome)
        assertEquals(1, log.entries.value.single().gpu.tests)
    }
}
