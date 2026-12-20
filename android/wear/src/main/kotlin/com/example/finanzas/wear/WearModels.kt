package com.example.finanzas.wear

import org.json.JSONArray
import org.json.JSONObject
import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID

const val WEAR_PROTOCOL_VERSION = 1
const val COMMAND_PREFIX = "/finanzas/wear/v1/commands/"
const val RESULT_PREFIX = "/finanzas/wear/v1/results/"
const val SNAPSHOT_PATH = "/finanzas/wear/v1/snapshot"
const val REQUEST_SYNC_PATH = "/finanzas/wear/v1/request-sync"
const val PAYMENT_READER_CONFIG_PATH = "/finanzas/wear/v1/payment-reader-config"
const val PAYMENT_NOTIFICATION_PREFIX = "/finanzas/wear/v1/payment-notifications/"
const val PHONE_CAPABILITY = "finanzas_phone"

enum class MovementType(val wireName: String) {
    EXPENSE("expense"),
    INCOME("income"),
    TRANSFER("transfer");

    companion object {
        fun fromWire(value: String): MovementType =
            entries.firstOrNull { it.wireName == value }
                ?: throw IllegalArgumentException("Tipo de movimiento desconocido")
    }
}

enum class CommandOperation(val wireName: String) {
    CREATE("create"),
    UPDATE("update"),
    DELETE("delete");

    companion object {
        fun fromWire(value: String): CommandOperation =
            entries.firstOrNull { it.wireName == value }
                ?: throw IllegalArgumentException("Operación desconocida")
    }
}

data class WearAccount(
    val uuid: String,
    val name: String,
    val currency: String,
    val archived: Boolean,
    val sortOrder: Int,
)

data class WearCategory(
    val uuid: String,
    val name: String,
    val kind: MovementType,
    val sortOrder: Int,
)

data class WearMovement(
    val uuid: String,
    val updatedAt: Instant,
    val type: MovementType,
    val amountCents: Long,
    val concept: String,
    val date: Instant,
    val chargeDate: Instant? = null,
    val note: String,
    val accountUuid: String,
    val accountName: String,
    val currency: String,
    val toAccountUuid: String?,
    val toAccountName: String?,
    val categoryUuid: String?,
    val categoryName: String?,
)

data class WearAppearance(
    val seedColorValue: Long = 0xFF2196F3L,
    val dynamicColor: Boolean = true,
    val amoled: Boolean = true,
    val themeMode: String = "system",
)

data class WearPaymentReaderConfig(
    val enabled: Boolean = false,
    val sourcePackages: Set<String> = emptySet(),
)

data class WearSnapshot(
    val generatedAt: Instant?,
    val accounts: List<WearAccount>,
    val categories: List<WearCategory>,
    val movements: List<WearMovement>,
    val appearance: WearAppearance = WearAppearance(),
) {
    companion object {
        val EMPTY = WearSnapshot(null, emptyList(), emptyList(), emptyList())
    }
}

data class WearDraft(
    val uuid: String = UUID.randomUUID().toString(),
    val type: MovementType = MovementType.EXPENSE,
    val amountCents: Long? = null,
    val concept: String = "",
    val date: LocalDate = LocalDate.now(),
    val instanteOriginal: Instant? = null,
    val note: String = "",
    val accountUuid: String? = null,
    val toAccountUuid: String? = null,
    val categoryUuid: String? = null,
    val baseUpdatedAt: Instant? = null,
) {
    fun instante(): Instant {
        val zona = ZoneId.systemDefault()
        val previo = instanteOriginal?.atZone(zona)
        if (previo == null) return date.atStartOfDay(zona).toInstant()
        if (previo.toLocalDate() == date) return previo.toInstant()
        return date.atTime(previo.toLocalTime()).atZone(zona).toInstant()
    }

    fun validationError(snapshot: WearSnapshot): String? {
        if (amountCents == null || amountCents <= 0) return "Usa 1234 o 12,34. Máximo dos decimales y mayor que cero."
        val account = snapshot.accounts.firstOrNull {
            it.uuid == accountUuid && !it.archived
        } ?: return "Selecciona una cuenta"
        if (type == MovementType.TRANSFER) {
            val destination = snapshot.accounts.firstOrNull {
                it.uuid == toAccountUuid && !it.archived
            } ?: return "Selecciona una cuenta destino"
            if (destination.uuid == account.uuid) {
                return "Origen y destino deben ser distintos"
            }
        }
        if (type != MovementType.TRANSFER && categoryUuid != null) {
            val category = snapshot.categories.firstOrNull { it.uuid == categoryUuid }
                ?: return "La categoría ya no existe"
            val expected = if (type == MovementType.INCOME) {
                MovementType.INCOME
            } else {
                MovementType.EXPENSE
            }
            if (category.kind != expected) return "La categoría no corresponde"
        }
        return null
    }

    companion object {
        fun fromMovement(movement: WearMovement): WearDraft = WearDraft(
            uuid = movement.uuid,
            type = movement.type,
            amountCents = movement.amountCents,
            concept = movement.concept,
            instanteOriginal = movement.date,
            date = movement.date.atZone(ZoneId.systemDefault()).toLocalDate(),
            note = movement.note,
            accountUuid = movement.accountUuid,
            toAccountUuid = movement.toAccountUuid,
            categoryUuid = movement.categoryUuid,
            baseUpdatedAt = movement.updatedAt,
        )
    }
}

data class PendingCommand(
    val commandId: String,
    val operation: CommandOperation,
    val draft: WearDraft,
    val rawJson: String,
)

data class CommandResult(
    val commandId: String,
    val status: String,
    val message: String,
)

object WearJson {
    fun parsePaymentReaderConfig(raw: String): WearPaymentReaderConfig {
        val root = JSONObject(raw)
        require(root.getInt("version") == WEAR_PROTOCOL_VERSION) {
            "Versión de configuración de pagos incompatible"
        }
        val sources = root.getJSONArray("sourcePackages")
        return WearPaymentReaderConfig(
            enabled = root.optBoolean("enabled", false),
            sourcePackages = buildSet {
                repeat(sources.length()) { index ->
                    sources.optString(index).takeIf(String::isNotBlank)?.let(::add)
                }
            },
        )
    }

    fun paymentNotification(
        packageName: String,
        title: String,
        text: String,
        postedAt: Long,
    ): String = JSONObject()
        .put("version", WEAR_PROTOCOL_VERSION)
        .put("package", packageName)
        .put("title", title)
        .put("text", text)
        .put("postedAt", postedAt)
        .toString()

    fun parseSnapshot(raw: String): WearSnapshot {
        val root = JSONObject(raw)
        require(root.getInt("version") == WEAR_PROTOCOL_VERSION) {
            "Versión de snapshot incompatible"
        }
        val accounts = root.getJSONArray("accounts").mapObjects { value ->
            WearAccount(
                uuid = value.getString("uuid"),
                name = value.getString("name"),
                currency = value.optString("currency", "EUR"),
                archived = value.optBoolean("archived", false),
                sortOrder = value.optInt("sortOrder", 0),
            )
        }
        val categories = root.getJSONArray("categories").mapObjects { value ->
            WearCategory(
                uuid = value.getString("uuid"),
                name = value.getString("name"),
                kind = when (value.getString("kind")) {
                    "income" -> MovementType.INCOME
                    else -> MovementType.EXPENSE
                },
                sortOrder = value.optInt("sortOrder", 0),
            )
        }
        val movements = root.getJSONArray("transactions").mapObjects(::parseMovement)
        val appearanceJson = root.optJSONObject("appearance")
        val appearance = if (appearanceJson == null) {
            WearAppearance()
        } else {
            WearAppearance(
                seedColorValue = appearanceJson.optLong(
                    "seedColorValue",
                    WearAppearance().seedColorValue,
                ),
                dynamicColor = appearanceJson.optBoolean("dynamicColor", true),
                amoled = appearanceJson.optBoolean("amoled", true),
                themeMode = appearanceJson.optString("themeMode", "system"),
            )
        }
        return WearSnapshot(
            generatedAt = root.optString("generatedAt")
                .takeIf(String::isNotBlank)
                ?.let(Instant::parse),
            accounts = accounts.sortedBy(WearAccount::sortOrder),
            categories = categories.sortedBy(WearCategory::sortOrder),
            movements = movements,
            appearance = appearance,
        )
    }

    fun createCommand(
        operation: CommandOperation,
        draft: WearDraft,
        commandId: String = UUID.randomUUID().toString(),
    ): PendingCommand {
        val transaction = JSONObject()
            .put("uuid", draft.uuid)
            .put("type", draft.type.wireName)
            .put("amountCents", draft.amountCents ?: 0L)
            .put("concept", draft.concept.trim())
            .put(
                "date",
                draft.instante().toString(),
            )
            .put("note", draft.note.trim())
            .put("accountUuid", draft.accountUuid ?: "")
            .putNullable("toAccountUuid", draft.toAccountUuid)
            .putNullable("categoryUuid", draft.categoryUuid)
        val root = JSONObject()
            .put("version", WEAR_PROTOCOL_VERSION)
            .put("commandId", commandId)
            .put("op", operation.wireName)
            .put("transaction", transaction)
        if (operation != CommandOperation.CREATE) {
            root.put("baseUpdatedAt", draft.baseUpdatedAt?.toString() ?: "")
        }
        return PendingCommand(commandId, operation, draft, root.toString())
    }

    fun parsePending(raw: String): PendingCommand {
        val root = JSONObject(raw)
        val tx = root.getJSONObject("transaction")
        val operation = CommandOperation.fromWire(root.getString("op"))
        val draft = WearDraft(
            uuid = tx.getString("uuid"),
            type = MovementType.fromWire(tx.getString("type")),
            amountCents = tx.getLong("amountCents"),
            concept = tx.optString("concept"),
            instanteOriginal = if (operation == CommandOperation.UPDATE) Instant.parse(tx.getString("date")) else null,
            date = Instant.parse(tx.getString("date"))
                .atZone(ZoneId.systemDefault())
                .toLocalDate(),
            note = tx.optString("note"),
            accountUuid = tx.optNullableString("accountUuid"),
            toAccountUuid = tx.optNullableString("toAccountUuid"),
            categoryUuid = tx.optNullableString("categoryUuid"),
            baseUpdatedAt = root.optNullableString("baseUpdatedAt")?.let(Instant::parse),
        )
        return PendingCommand(
            commandId = root.getString("commandId"),
            operation = operation,
            draft = draft,
            rawJson = raw,
        )
    }

    fun parseResult(raw: String): CommandResult {
        val root = JSONObject(raw)
        require(root.getInt("version") == WEAR_PROTOCOL_VERSION) {
            "Versión de resultado incompatible"
        }
        return CommandResult(
            commandId = root.getString("commandId"),
            status = root.getString("status"),
            message = root.optString("message", "Operación completada"),
        )
    }

    fun pendingListJson(commands: List<PendingCommand>): String =
        JSONArray().apply { commands.forEach { put(it.rawJson) } }.toString()

    fun parsePendingList(raw: String): List<PendingCommand> {
        if (raw.isBlank()) return emptyList()
        val array = JSONArray(raw)
        return buildList {
            repeat(array.length()) { index ->
                add(parsePending(array.getString(index)))
            }
        }
    }

    private fun parseMovement(value: JSONObject): WearMovement = WearMovement(
        uuid = value.getString("uuid"),
        updatedAt = Instant.parse(value.getString("updatedAt")),
        type = MovementType.fromWire(value.getString("type")),
        amountCents = value.getLong("amountCents"),
        concept = value.optString("concept"),
        date = Instant.parse(value.getString("date")),
        chargeDate = value.optNullableString("chargeDate")?.let(Instant::parse),
        note = value.optString("note"),
        accountUuid = value.optString("accountUuid"),
        accountName = value.optString("accountName", "Cuenta no disponible"),
        currency = value.optString("currency", "EUR"),
        toAccountUuid = value.optNullableString("toAccountUuid"),
        toAccountName = value.optNullableString("toAccountName"),
        categoryUuid = value.optNullableString("categoryUuid"),
        categoryName = value.optNullableString("categoryName"),
    )
}

// El límite es también exacto en el cliente web. Mantener la misma gramática
// de Money.parseToCents, incluidos los miles con decimales explícitos.
private val formatoImporte = Regex(
    """(?:[0-9]+(?:[.,][0-9]{1,2})?|[0-9]{1,3}(?: [0-9]{3})+[.,][0-9]{1,2}|[0-9]{1,3}(?:\.[0-9]{3})+,[0-9]{1,2}|[0-9]{1,3}(?:,[0-9]{3})+\.[0-9]{1,2})"""
)

fun parseAmountToCents(input: String): Long? {
    var texto = input.trim()
    val negativo = texto.startsWith("-")
    if (negativo) texto = texto.drop(1).trimStart()
    texto = when {
        texto.startsWith("€") -> texto.drop(1).trimStart()
        texto.endsWith("€") -> texto.dropLast(1).trimEnd()
        else -> texto
    }
    if (!formatoImporte.matches(texto)) return null
    val coma = maxOf(texto.lastIndexOf(','), texto.lastIndexOf('.'))
    val unidades = if (coma < 0) texto else texto.take(coma).filter(Char::isDigit)
    val fraccion = if (coma < 0) "00" else texto.substring(coma + 1).padEnd(2, '0')
    val valor = (unidades + fraccion).toLongOrNull() ?: return null
    if (valor > 9007199254740991L) return null
    return if (negativo) -valor else valor
}

fun formatMovementAmount(
    cents: Long,
    currency: String,
    type: MovementType,
    hidden: Boolean,
): String {
    if (hidden) return "••••"
    val sign = when (type) {
        MovementType.INCOME -> "+"
        MovementType.EXPENSE -> "−"
        MovementType.TRANSFER -> "⇄ "
    }
    return "$sign${formatMoney(cents, currency)}"
}

fun formatMoney(cents: Long, currency: String): String {
    val absolute = kotlin.math.abs(cents)
    val units = absolute / 100
    val decimals = (absolute % 100).toString().padStart(2, '0')
    val grouped = NumberFormat.getIntegerInstance(Locale.forLanguageTag("es-ES")).format(units)
    val symbol = when (currency.uppercase()) {
        "EUR" -> "€"
        "USD" -> "$"
        "GBP" -> "£"
        "JPY" -> "¥"
        else -> currency.uppercase()
    }
    return "$grouped,$decimals $symbol"
}

fun WearMovement.displayTitle(): String = concept.ifBlank {
    categoryName ?: when (type) {
        MovementType.EXPENSE -> "Gasto"
        MovementType.INCOME -> "Ingreso"
        MovementType.TRANSFER -> "Transferencia"
    }
}

private fun Instant.shortSpanishDate(): String =
    atZone(ZoneId.systemDefault())
        .format(DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag("es-ES")))

fun WearMovement.displayDate(): String = chargeDate?.let {
    "Gasto ${date.shortSpanishDate()} · Cobro ${it.shortSpanishDate()}"
} ?: date.shortSpanishDate()

private inline fun <T> JSONArray.mapObjects(block: (JSONObject) -> T): List<T> =
    buildList {
        repeat(length()) { index -> add(block(getJSONObject(index))) }
    }

private fun JSONObject.putNullable(key: String, value: String?): JSONObject =
    put(key, value ?: JSONObject.NULL)

private fun JSONObject.optNullableString(key: String): String? =
    if (isNull(key)) null else optString(key).takeIf(String::isNotBlank)
