package com.example.finanzas.wear

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.LocalDate

class WearModelsTest {
    private val account = WearAccount("account", "Banco", "EUR", false, 0)
    private val destination = WearAccount("cash", "Efectivo", "EUR", false, 1)
    private val category =
        WearCategory("food", "Alimentación", MovementType.EXPENSE, 0)
    private val snapshot = WearSnapshot(
        generatedAt = Instant.parse("2026-07-29T10:00:00Z"),
        accounts = listOf(account, destination),
        categories = listOf(category),
        movements = emptyList(),
    )

    @Test
    fun `parsea importes sin usar coma flotante`() {
        assertEquals(1234L, parseAmountToCents("12,34"))
        assertEquals(123450L, parseAmountToCents("1.234,50 €"))
        assertEquals(500L, parseAmountToCents("5"))
        assertNull(parseAmountToCents("1,234"))
        assertNull(parseAmountToCents(""))
    }

    @Test
    fun `serializa y recupera un comando completo`() {
        val draft = WearDraft(
            uuid = "transaction",
            type = MovementType.EXPENSE,
            amountCents = 2599,
            concept = "Cena",
            date = LocalDate.of(2026, 7, 29),
            note = "Con amigos",
            accountUuid = account.uuid,
            categoryUuid = category.uuid,
        )
        val command = WearJson.createCommand(
            CommandOperation.CREATE,
            draft,
            commandId = "command",
        )
        val parsed = WearJson.parsePending(command.rawJson)

        assertEquals("command", parsed.commandId)
        assertEquals(CommandOperation.CREATE, parsed.operation)
        assertEquals(draft, parsed.draft)
    }

    @Test
    fun `la lista pendiente mantiene los comandos al reiniciar`() {
        val commands = listOf(
            WearJson.createCommand(
                CommandOperation.CREATE,
                WearDraft(amountCents = 100, accountUuid = account.uuid),
                commandId = "one",
            ),
            WearJson.createCommand(
                CommandOperation.CREATE,
                WearDraft(amountCents = 200, accountUuid = account.uuid),
                commandId = "two",
            ),
        )

        val parsed = WearJson.parsePendingList(WearJson.pendingListJson(commands))
        assertEquals(listOf("one", "two"), parsed.map(PendingCommand::commandId))
    }

    @Test
    fun `valida transferencias y categorías`() {
        assertEquals(
            "Origen y destino deben ser distintos",
            WearDraft(
                type = MovementType.TRANSFER,
                amountCents = 100,
                accountUuid = account.uuid,
                toAccountUuid = account.uuid,
            ).validationError(snapshot),
        )
        assertNull(
            WearDraft(
                type = MovementType.TRANSFER,
                amountCents = 100,
                accountUuid = account.uuid,
                toAccountUuid = destination.uuid,
            ).validationError(snapshot),
        )
    }

    @Test
    fun `parsea el snapshot del móvil`() {
        val raw = JSONObject()
            .put("version", 1)
            .put("generatedAt", "2026-07-29T10:00:00Z")
            .put(
                "appearance",
                JSONObject()
                    .put("seedColorValue", 0xFF6750A4L)
                    .put("dynamicColor", false)
                    .put("amoled", true)
                    .put("themeMode", "dark"),
            )
            .put(
                "accounts",
                JSONArray().put(
                    JSONObject()
                        .put("uuid", "account")
                        .put("name", "Banco")
                        .put("currency", "EUR")
                        .put("archived", false)
                        .put("sortOrder", 0),
                ),
            )
            .put(
                "categories",
                JSONArray().put(
                    JSONObject()
                        .put("uuid", "food")
                        .put("name", "Alimentación")
                        .put("kind", "expense")
                        .put("sortOrder", 0),
                ),
            )
            .put(
                "transactions",
                JSONArray().put(
                    JSONObject()
                        .put("uuid", "tx")
                        .put("updatedAt", "2026-07-29T10:00:00Z")
                        .put("type", "expense")
                        .put("amountCents", 1234)
                        .put("concept", "Compra")
                        .put("date", "2026-07-29T00:00:00Z")
                        .put("chargeDate", "2026-07-30T00:00:00Z")
                        .put("note", "")
                        .put("accountUuid", "account")
                        .put("accountName", "Banco")
                        .put("currency", "EUR")
                        .put("toAccountUuid", JSONObject.NULL)
                        .put("categoryUuid", "food")
                        .put("categoryName", "Alimentación"),
                ),
            )
            .toString()

        val parsed = WearJson.parseSnapshot(raw)
        assertEquals("tx", parsed.movements.single().uuid)
        assertEquals(1234L, parsed.movements.single().amountCents)
        assertEquals(
            Instant.parse("2026-07-30T00:00:00Z"),
            parsed.movements.single().chargeDate,
        )
        assertEquals(0xFF6750A4L, parsed.appearance.seedColorValue)
        assertEquals(false, parsed.appearance.dynamicColor)
        assertEquals(true, parsed.appearance.amoled)
    }

    @Test
    fun `parsea la configuracion del lector enviada por el movil`() {
        val raw = JSONObject()
            .put("version", 1)
            .put("enabled", true)
            .put(
                "sourcePackages",
                JSONArray()
                    .put("com.google.android.apps.walletnfcrel")
                    .put("com.banco.app"),
            )
            .toString()

        val config = WearJson.parsePaymentReaderConfig(raw)

        assertTrue(config.enabled)
        assertEquals(
            setOf("com.google.android.apps.walletnfcrel", "com.banco.app"),
            config.sourcePackages,
        )
    }

    @Test
    fun `serializa una captura del reloj sin interpretar el pago`() {
        val raw = WearJson.paymentNotification(
            packageName = "com.banco.app",
            title = "Pago realizado",
            text = "12,34 € en Comercio",
            postedAt = 1_785_312_000_000,
        )
        val parsed = JSONObject(raw)

        assertEquals(1, parsed.getInt("version"))
        assertEquals("com.banco.app", parsed.getString("package"))
        assertEquals("Pago realizado", parsed.getString("title"))
        assertEquals("12,34 € en Comercio", parsed.getString("text"))
        assertEquals(1_785_312_000_000, parsed.getLong("postedAt"))
    }

    @Test
    fun `privacidad oculta por completo el importe`() {
        assertEquals(
            "••••",
            formatMovementAmount(
                1234,
                "EUR",
                MovementType.EXPENSE,
                hidden = true,
            ),
        )
        assertTrue(formatMoney(1234, "EUR").contains("12,34"))
    }

    @Test
    fun conservaInstanteDuranteEdicionYReintento() {
        val original = Instant.parse("2026-01-31T16:45:12.123Z")
        val fecha = original.atZone(java.time.ZoneId.systemDefault()).toLocalDate()
        val borrador = WearDraft(date = fecha, instanteOriginal = original,
            baseUpdatedAt = original, accountUuid = "banco", amountCents = 2345)
        val orden = WearJson.createCommand(CommandOperation.UPDATE, borrador.copy(concept = "Tienda"))
        assertEquals(original, WearJson.parsePending(orden.rawJson).draft.instante())
        assertEquals(fecha.plusDays(1), borrador.copy(date = fecha.plusDays(1)).instante()
            .atZone(java.time.ZoneId.systemDefault()).toLocalDate())
    }

    @Test
    fun formatoComunDeImportes() {
        for (texto in listOf("1.234", "1,005", "1.23,00", "12,34,56", "1.234.567", "1a2",
            "--5", "12,", "1.000,123", "90071992547409,92", "9999999999999999999999")) {
            assertNull(texto, parseAmountToCents(texto))
        }
        assertEquals(123400L, parseAmountToCents("1234"))
        assertEquals(123456L, parseAmountToCents("1 234,56"))
        assertEquals(1230L, parseAmountToCents("12,3"))
        assertEquals(1234L, parseAmountToCents("12.34"))
        assertEquals(123450L, parseAmountToCents("1,234.50"))
        assertEquals(9007199254740991L, parseAmountToCents("90071992547409,91"))
        assertEquals(-350L, parseAmountToCents("-3,50"))
        assertTrue(WearDraft(amountCents = -350, accountUuid = "account").validationError(snapshot) != null)
    }
}
