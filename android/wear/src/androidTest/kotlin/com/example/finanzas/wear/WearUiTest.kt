package com.example.finanzas.wear

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.wear.compose.material3.MaterialTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.time.Instant

class WearUiTest {
    @get:Rule
    val compose = createComposeRule()

    private val account = WearAccount("account", "Banco", "EUR", false, 0)
    private val snapshot = WearSnapshot(
        generatedAt = Instant.parse("2026-07-29T10:00:00Z"),
        accounts = listOf(account),
        categories = emptyList(),
        movements = listOf(
            WearMovement(
                uuid = "movement",
                updatedAt = Instant.parse("2026-07-29T10:00:00Z"),
                type = MovementType.EXPENSE,
                amountCents = 1234,
                concept = "Compra",
                date = Instant.parse("2026-07-29T00:00:00Z"),
                note = "",
                accountUuid = account.uuid,
                accountName = account.name,
                currency = account.currency,
                toAccountUuid = null,
                toAccountName = null,
                categoryUuid = null,
                categoryName = null,
            ),
        ),
    )

    @Test
    fun muestraListaCircularConImportesOcultos() {
        compose.setContent {
            MaterialTheme {
                MovementListScreen(
                    state = WearUiState(snapshot = snapshot, hideAmounts = true),
                    onAdd = {},
                    onEdit = {},
                    onRefresh = {},
                    onTogglePrivacy = {},
                    notificationAccessGranted = true,
                    onRequestNotificationAccess = {},
                    onDismissMessage = {},
                )
            }
        }

        compose.onNodeWithTag("movement_list").assertIsDisplayed()
        compose.onNodeWithTag("add_movement").assertIsDisplayed()
        compose.onNodeWithText("Compra").assertIsDisplayed()
        compose.onNodeWithText("••••").assertIsDisplayed()
        assertTrue(
            compose.onNodeWithTag("add_movement")
                .fetchSemanticsNode().boundsInRoot.top <
                compose.onNodeWithText("Compra")
                    .fetchSemanticsNode().boundsInRoot.top,
        )
    }

    @Test
    fun pideAccesoALasNotificacionesSiLosPagosEstanActivos() {
        compose.setContent {
            MaterialTheme {
                MovementListScreen(
                    state = WearUiState(
                        snapshot = snapshot,
                        paymentReaderEnabled = true,
                    ),
                    onAdd = {},
                    onEdit = {},
                    onRefresh = {},
                    onTogglePrivacy = {},
                    notificationAccessGranted = false,
                    onRequestNotificationAccess = {},
                    onDismissMessage = {},
                )
            }
        }

        compose.onNodeWithTag("grant_notification_access").assertIsDisplayed()
        compose.onNodeWithTag("add_movement").assertIsDisplayed()
    }

    @Test
    fun altaRapidaEnviaUnGasto() {
        var operation: CommandOperation? = null
        var amount: Long? = null
        compose.setContent {
            MaterialTheme {
                MovementEditor(
                    snapshot = snapshot.copy(movements = emptyList()),
                    existing = null,
                    onBack = {},
                    onSubmit = { op, draft ->
                        operation = op
                        amount = draft.amountCents
                    },
                )
            }
        }

        compose.onNodeWithTag("amount_input").performTextInput("12,34")
        compose.onNodeWithTag("quick_save").performClick()
        compose.runOnIdle {
            assertEquals(CommandOperation.CREATE, operation)
            assertEquals(1234L, amount)
        }
    }

    @Test
    fun borrarExigeConfirmacion() {
        var operation: CommandOperation? = null
        compose.setContent {
            MaterialTheme {
                MovementEditor(
                    snapshot = snapshot,
                    existing = snapshot.movements.single(),
                    onBack = {},
                    onSubmit = { op, _ -> operation = op },
                )
            }
        }

        compose.onNodeWithTag("delete_movement").performClick()
        compose.onNodeWithText("¿Borrar movimiento?").assertIsDisplayed()
        compose.onNodeWithTag("confirm_delete").performClick()
        compose.runOnIdle {
            assertEquals(CommandOperation.DELETE, operation)
        }
    }
}
