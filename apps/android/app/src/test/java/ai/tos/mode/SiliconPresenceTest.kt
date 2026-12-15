package ai.tos.mode

import ai.tos.mode.data.AgentSession
import ai.tos.mode.data.ModeJson
import ai.tos.mode.ui.components.AgentUiState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SiliconPresenceTest {
    @Test fun connectionIsIndependentOfWork() {
        val row = ModeJson.decodeFromString<AgentSession>(
            """{"id":"a","device_id":"m","provider":"silicon","state":"idle","meta":{"presence":"connected"}}""",
        )
        assertEquals(AgentUiState.Connected, AgentUiState.of(row))
        assertEquals(AgentUiState.Idle, AgentUiState.of(row.copy(meta = null)))
        val ended = row.copy(endedAt = "2026-12-15T12:00:00Z")
        assertTrue(ended.disconnectedSilicon && !ended.connectedSilicon)
    }
}
