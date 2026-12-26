package dk.latedeveloper.darkroom

import kotlin.math.abs
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class HorizonTest {
    @Test fun `finds how much the sea leans`() {
        for (lean in listOf(-6.0, -2.3, 0.0, 1.5, 4.0)) {
            assertEquals(lean, assertNotNull(Horizon.of(sea(lean)), "$lean"), 0.3, "$lean")
        }
    }

    @Test fun `sees nothing in noise, a plain wall or hills`() {
        val random = Random(1)
        assertNull(Horizon.of(drawn(640, 480) { _, _ -> grey(random.nextInt(256)) }))
        assertNull(Horizon.of(drawn(640, 480) { _, _ -> grey(180) }))
        assertNull(Horizon.of(drawn(640, 480) { x, y -> grey(if (y > 240 + 60 * Math.sin(x / 80.0)) 80 else 210) }))
    }

    @Test fun `the edge of a table is not a horizon`() {
        // Dark and busy above, bright below.
        assertNull(Horizon.of(drawn(640, 480) { x, y -> grey(if (y > 230 + x / 20) 220 else 60 + (x / 9 + y / 7) % 2 * 50) }))
    }

    @Test fun `a busy background above the line is not a sky`() {
        assertNull(Horizon.of(drawn(640, 480) { x, y -> grey(if (y > 230 + x / 20) 40 else 150 + (x / 12 + y / 12) % 2 * 90) }))
    }
}
