package com.example.finanzas.wear

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.DatePicker
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.AppScaffold
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.TimeText
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import java.time.Instant
import java.time.LocalDate

class MainActivity : ComponentActivity() {
    private var notificationAccessGranted by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ActualizacionesWear.limpiarSiInstalada(this)
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 820)
        }
        setContent {
            val viewModel: WearViewModel = viewModel()
            FinanzasWearApp(
                viewModel = viewModel,
                notificationAccessGranted = notificationAccessGranted,
                onRequestNotificationAccess = {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                },
            )
        }
    }

    override fun onResume() {
        super.onResume()
        notificationAccessGranted = WearNotificationAccess.isGranted(this)
    }
}

@Composable
fun FinanzasWearApp(
    viewModel: WearViewModel,
    notificationAccessGranted: Boolean,
    onRequestNotificationAccess: () -> Unit,
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    var editing by remember { mutableStateOf<WearMovement?>(null) }
    var creating by remember { mutableStateOf(false) }

    FinanzasWearTheme(state.snapshot.appearance) {
        AppScaffold {
        when {
            creating || editing != null -> MovementEditor(
                snapshot = state.snapshot,
                existing = editing,
                onBack = {
                    creating = false
                    editing = null
                },
                onSubmit = { operation, draft ->
                    viewModel.submit(operation, draft)
                    creating = false
                    editing = null
                },
            )

            else -> MovementListScreen(
                state = state,
                onAdd = { creating = true },
                onEdit = { editing = it },
                onRefresh = viewModel::refresh,
                onTogglePrivacy = { viewModel.setHideAmounts(!state.hideAmounts) },
                notificationAccessGranted = notificationAccessGranted,
                onRequestNotificationAccess = onRequestNotificationAccess,
                onDismissMessage = viewModel::clearMessage,
            )
        }
        }
    }
}

private data class DisplayMovement(
    val movement: WearMovement,
    val pendingOperation: CommandOperation? = null,
)

@Composable
internal fun MovementListScreen(
    state: WearUiState,
    onAdd: () -> Unit,
    onEdit: (WearMovement) -> Unit,
    onRefresh: () -> Unit,
    onTogglePrivacy: () -> Unit,
    notificationAccessGranted: Boolean,
    onRequestNotificationAccess: () -> Unit,
    onDismissMessage: () -> Unit,
) {
    val rows = displayMovements(state)
    val listState = rememberScalingLazyListState()
    val roundPadding = roundHorizontalPadding()
    ScreenScaffold(
        scrollState = listState,
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background),
        timeText = { TimeText() },
    ) {
        contentPadding ->
        ScalingLazyColumn(
            state = listState,
            modifier = Modifier
                .fillMaxSize()
                .testTag("movement_list"),
            contentPadding = contentPadding,
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            item {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = roundPadding),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("Movimientos", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.height(2.dp))
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceAround,
                    ) {
                        RoundAction("Actualizar", onRefresh) {
                            Icon(Icons.Default.Refresh, contentDescription = null)
                        }
                        RoundAction(
                            if (state.hideAmounts) {
                                "Mostrar importes"
                            } else {
                                "Ocultar importes"
                            },
                            onTogglePrivacy,
                        ) {
                            Icon(
                                if (state.hideAmounts) {
                                    Icons.Default.VisibilityOff
                                } else {
                                    Icons.Default.Visibility
                                },
                                contentDescription = null,
                            )
                        }
                    }
                    Spacer(Modifier.height(2.dp))
                    Text(
                        if (state.phoneConnected) "Móvil conectado" else "Copia local",
                        fontSize = 9.sp,
                        color = if (state.phoneConnected) {
                            MaterialTheme.colorScheme.primary
                        } else {
                            MaterialTheme.colorScheme.onSurfaceVariant
                        },
                    )
                }
            }

            if (state.message != null) {
                item {
                    Text(
                        state.message,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = roundPadding, vertical = 4.dp)
                            .clickable(onClick = onDismissMessage),
                        color = MaterialTheme.colorScheme.primary,
                        fontSize = 10.sp,
                        textAlign = TextAlign.Center,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }

            if (state.paymentReaderEnabled && !notificationAccessGranted) {
                item {
                    Button(
                        onClick = onRequestNotificationAccess,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = roundPadding)
                            .testTag("grant_notification_access"),
                    ) {
                        Text(
                            "Permitir pagos del reloj",
                            fontSize = 10.sp,
                            textAlign = TextAlign.Center,
                        )
                    }
                }
            }

            item {
                Button(
                    onClick = onAdd,
                    enabled = state.snapshot.accounts.any { !it.archived },
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = roundPadding)
                        .testTag("add_movement"),
                ) {
                    Icon(Icons.Default.Add, contentDescription = null)
                    Spacer(Modifier.size(4.dp))
                    Text("Añadir movimiento")
                }
            }

            when {
                state.loading -> item { CenteredHint("Cargando…") }
                state.snapshot.generatedAt == null && state.pending.isEmpty() -> {
                    item {
                        CenteredHint(
                            "Abre Finanzas en el móvil para completar la primera sincronización",
                        )
                    }
                }
                rows.isEmpty() -> item { CenteredHint("Aún no hay movimientos") }
                else -> items(
                    count = rows.size,
                    key = { index -> rows[index].movement.uuid },
                ) { index ->
                    val row = rows[index]
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = roundPadding),
                    ) {
                        MovementRow(
                            row = row,
                            hidden = state.hideAmounts,
                            onClick = {
                                if (row.pendingOperation == null) onEdit(row.movement)
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun MovementRow(
    row: DisplayMovement,
    hidden: Boolean,
    onClick: () -> Unit,
) {
    val movement = row.movement
    val typeColor = when (movement.type) {
        // Misma semántica de color que TransactionTile en la app móvil.
        MovementType.INCOME -> Color(0xFF43A047)
        MovementType.EXPENSE -> MaterialTheme.colorScheme.error
        MovementType.TRANSFER -> MaterialTheme.colorScheme.tertiary
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .alpha(if (row.pendingOperation == null) 1f else 0.62f)
            .background(
                MaterialTheme.colorScheme.surfaceContainer,
                RoundedCornerShape(18.dp),
            )
            .clickable(enabled = row.pendingOperation == null, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            when (movement.type) {
                MovementType.INCOME -> "+"
                MovementType.EXPENSE -> "−"
                MovementType.TRANSFER -> "⇄"
            },
            color = typeColor,
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
        )
        Spacer(Modifier.size(8.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                movement.displayTitle(),
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                buildString {
                    append(movement.displayDate())
                    append(" · ")
                    append(movement.accountName)
                    row.pendingOperation?.let {
                        append(
                            when (it) {
                                CommandOperation.CREATE -> " · pendiente"
                                CommandOperation.UPDATE -> " · editando…"
                                CommandOperation.DELETE -> " · borrando…"
                            },
                        )
                    }
                },
                fontSize = 9.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            formatMovementAmount(
                movement.amountCents,
                movement.currency,
                movement.type,
                hidden,
            ),
            color = typeColor,
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
        )
    }
}

private fun displayMovements(state: WearUiState): List<DisplayMovement> {
    val pendingByUuid = state.pending.associateBy { it.draft.uuid }
    val created = state.pending
        .filter { it.operation == CommandOperation.CREATE }
        .map { DisplayMovement(it.draft.toMovement(state.snapshot), it.operation) }
    val existing = state.snapshot.movements.map { movement ->
        val pending = pendingByUuid[movement.uuid]
        when (pending?.operation) {
            CommandOperation.UPDATE ->
                DisplayMovement(pending.draft.toMovement(state.snapshot, movement), pending.operation)
            CommandOperation.DELETE -> DisplayMovement(movement, pending.operation)
            else -> DisplayMovement(movement)
        }
    }
    return created + existing
}

private fun WearDraft.toMovement(
    snapshot: WearSnapshot,
    previous: WearMovement? = null,
): WearMovement {
    val account = snapshot.accounts.firstOrNull { it.uuid == accountUuid }
    val destination = snapshot.accounts.firstOrNull { it.uuid == toAccountUuid }
    val category = snapshot.categories.firstOrNull { it.uuid == categoryUuid }
    return WearMovement(
        uuid = uuid,
        updatedAt = previous?.updatedAt ?: Instant.now(),
        type = type,
        amountCents = amountCents ?: 0,
        concept = concept,
        date = instante(),
        chargeDate = previous?.takeIf {
            it.accountUuid == accountUuid && it.type == type && it.date == instante()
        }?.chargeDate,
        note = note,
        accountUuid = accountUuid ?: "",
        accountName = account?.name ?: "Sin cuenta",
        currency = account?.currency ?: previous?.currency ?: "EUR",
        toAccountUuid = toAccountUuid,
        toAccountName = destination?.name,
        categoryUuid = categoryUuid,
        categoryName = category?.name,
    )
}

private enum class PickerKind { ACCOUNT, DESTINATION, CATEGORY }

@Composable
internal fun MovementEditor(
    snapshot: WearSnapshot,
    existing: WearMovement?,
    onBack: () -> Unit,
    onSubmit: (CommandOperation, WearDraft) -> Unit,
) {
    val activeAccounts = snapshot.accounts.filterNot(WearAccount::archived)
    var draft by remember(existing?.uuid) {
        mutableStateOf(
            existing?.let(WearDraft::fromMovement)
                ?: WearDraft(accountUuid = activeAccounts.firstOrNull()?.uuid),
        )
    }
    var amountText by remember(existing?.uuid) {
        mutableStateOf(
            draft.amountCents?.let {
                "${it / 100},${(it % 100).toString().padStart(2, '0')}"
            } ?: "",
        )
    }
    var showDetails by remember(existing?.uuid) { mutableStateOf(existing != null) }
    var picker by remember { mutableStateOf<PickerKind?>(null) }
    var showDatePicker by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var localError by remember { mutableStateOf<String?>(null) }

    BackHandler {
        when {
            picker != null -> picker = null
            showDatePicker -> showDatePicker = false
            confirmDelete -> confirmDelete = false
            else -> onBack()
        }
    }

    when {
        picker != null -> {
            val options: List<Pair<String?, String>> = when (picker) {
                PickerKind.ACCOUNT -> activeAccounts.map { it.uuid to it.name }
                PickerKind.DESTINATION -> activeAccounts
                    .filterNot { it.uuid == draft.accountUuid }
                    .map { it.uuid to it.name }
                PickerKind.CATEGORY -> listOf(null to "Sin categoría") +
                    snapshot.categories
                        .filter {
                            it.kind == if (draft.type == MovementType.INCOME) {
                                MovementType.INCOME
                            } else {
                                MovementType.EXPENSE
                            }
                        }
                        .map { it.uuid to it.name }
                null -> emptyList()
            }
            OptionPicker(
                title = when (picker) {
                    PickerKind.ACCOUNT -> "Cuenta"
                    PickerKind.DESTINATION -> "Destino"
                    PickerKind.CATEGORY -> "Categoría"
                    null -> ""
                },
                options = options,
                onBack = { picker = null },
                onPicked = { value ->
                    draft = when (picker) {
                        PickerKind.ACCOUNT -> draft.copy(
                            accountUuid = value,
                            toAccountUuid = if (value == draft.toAccountUuid) {
                                null
                            } else {
                                draft.toAccountUuid
                            },
                        )
                        PickerKind.DESTINATION -> draft.copy(toAccountUuid = value)
                        PickerKind.CATEGORY -> draft.copy(categoryUuid = value)
                        null -> draft
                    }
                    picker = null
                },
            )
            return
        }

        showDatePicker -> {
            DatePicker(
                initialDate = draft.date,
                minValidDate = LocalDate.of(2000, 1, 1),
                maxValidDate = LocalDate.of(2100, 12, 31),
                onDatePicked = {
                    draft = draft.copy(date = it)
                    showDatePicker = false
                },
            )
            return
        }

        confirmDelete -> {
            ConfirmDeleteScreen(
                onCancel = { confirmDelete = false },
                onConfirm = {
                    onSubmit(CommandOperation.DELETE, draft)
                },
            )
            return
        }
    }

    val save = {
        val complete = draft.copy(amountCents = parseAmountToCents(amountText))
        val error = complete.validationError(snapshot)
        if (error == null) {
            onSubmit(
                if (existing == null) CommandOperation.CREATE else CommandOperation.UPDATE,
                complete,
            )
        } else {
            localError = error
        }
    }
    val editorHorizontalPadding = roundHorizontalPadding()

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .testTag("movement_editor"),
        contentPadding = PaddingValues(
            horizontal = editorHorizontalPadding,
            vertical = 18.dp,
        ),
        verticalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        item {
            Text(
                if (existing == null) "Nuevo movimiento" else "Editar movimiento",
                modifier = Modifier.fillMaxWidth(),
                textAlign = TextAlign.Center,
                fontWeight = FontWeight.Bold,
            )
        }
        item {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                MovementType.entries.forEach { type ->
                    Choice(
                        text = when (type) {
                            MovementType.EXPENSE -> "Gasto"
                            MovementType.INCOME -> "Ingreso"
                            MovementType.TRANSFER -> "Transf."
                        },
                        selected = draft.type == type,
                        modifier = Modifier.weight(1f),
                    ) {
                        draft = draft.copy(
                            type = type,
                            categoryUuid = null,
                            toAccountUuid = null,
                        )
                    }
                }
            }
        }
        item {
            LabeledInput(
                label = "Importe",
                value = amountText,
                keyboardType = KeyboardType.Decimal,
                onValueChange = {
                    if (it.length <= 18) amountText = it
                },
                tag = "amount_input",
            )
        }
        item {
            SelectField(
                label = if (draft.type == MovementType.TRANSFER) {
                    "Cuenta origen"
                } else {
                    "Cuenta"
                },
                value = activeAccounts.firstOrNull { it.uuid == draft.accountUuid }?.name
                    ?: "Seleccionar",
            ) { picker = PickerKind.ACCOUNT }
        }
        if (draft.type == MovementType.TRANSFER) {
            item {
                SelectField(
                    label = "Cuenta destino",
                    value = activeAccounts.firstOrNull {
                        it.uuid == draft.toAccountUuid
                    }?.name ?: "Seleccionar",
                ) { picker = PickerKind.DESTINATION }
            }
        }
        if (existing == null && !showDetails) {
            item {
                Button(
                    onClick = save,
                    modifier = Modifier.fillMaxWidth().testTag("quick_save"),
                ) {
                    Text("Guardar")
                }
            }
            item {
                SelectField("Opcional", "Añadir más detalles") { showDetails = true }
            }
        }
        if (showDetails) {
            item {
                LabeledInput(
                    label = "Concepto",
                    value = draft.concept,
                    onValueChange = { draft = draft.copy(concept = it) },
                )
            }
            if (draft.type != MovementType.TRANSFER) {
                item {
                    SelectField(
                        label = "Categoría",
                        value = snapshot.categories.firstOrNull {
                            it.uuid == draft.categoryUuid
                        }?.name ?: "Sin categoría",
                    ) { picker = PickerKind.CATEGORY }
                }
            }
            item {
                SelectField("Fecha", draft.date.toString()) {
                    showDatePicker = true
                }
            }
            item {
                LabeledInput(
                    label = "Nota",
                    value = draft.note,
                    onValueChange = { draft = draft.copy(note = it) },
                )
            }
            item {
                Button(
                    onClick = save,
                    modifier = Modifier.fillMaxWidth().testTag("save_movement"),
                ) {
                    Icon(Icons.Default.Check, contentDescription = null)
                    Spacer(Modifier.size(4.dp))
                    Text("Guardar")
                }
            }
        }
        if (localError != null) {
            item {
                Text(
                    localError!!,
                    modifier = Modifier.fillMaxWidth(),
                    color = MaterialTheme.colorScheme.error,
                    textAlign = TextAlign.Center,
                    fontSize = 11.sp,
                )
            }
        }
        if (existing != null) {
            item {
                Button(
                    onClick = { confirmDelete = true },
                    modifier = Modifier.fillMaxWidth().testTag("delete_movement"),
                ) {
                    Icon(Icons.Default.Delete, contentDescription = null)
                    Spacer(Modifier.size(4.dp))
                    Text("Borrar")
                }
            }
        }
        item {
            Text(
                "Desliza a la derecha para volver",
                modifier = Modifier.fillMaxWidth(),
                textAlign = TextAlign.Center,
                fontSize = 9.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun OptionPicker(
    title: String,
    options: List<Pair<String?, String>>,
    onBack: () -> Unit,
    onPicked: (String?) -> Unit,
) {
    BackHandler(onBack = onBack)
    val pickerHorizontalPadding = roundHorizontalPadding()
    LazyColumn(
        modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background),
        contentPadding = PaddingValues(
            horizontal = pickerHorizontalPadding,
            vertical = 20.dp,
        ),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item {
            Text(
                title,
                modifier = Modifier.fillMaxWidth(),
                textAlign = TextAlign.Center,
                fontWeight = FontWeight.Bold,
            )
        }
        items(options) { option ->
            SelectField("", option.second) { onPicked(option.first) }
        }
    }
}

@Composable
private fun ConfirmDeleteScreen(
    onCancel: () -> Unit,
    onConfirm: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = roundHorizontalPadding(), vertical = 24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text("¿Borrar movimiento?", fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = onCancel) { Text("No") }
            Button(onClick = onConfirm, modifier = Modifier.testTag("confirm_delete")) {
                Text("Sí")
            }
        }
    }
}

@Composable
private fun Choice(
    text: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Box(
        modifier = modifier
            .background(
                if (selected) {
                    MaterialTheme.colorScheme.primaryContainer
                } else {
                    MaterialTheme.colorScheme.surfaceContainer
                },
                RoundedCornerShape(16.dp),
            )
            .clickable(onClick = onClick)
            .padding(vertical = 9.dp, horizontal = 3.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, fontSize = 10.sp, textAlign = TextAlign.Center)
    }
}

@Composable
private fun SelectField(
    label: String,
    value: String,
    onClick: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.surfaceContainer, RoundedCornerShape(16.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 9.dp),
    ) {
        if (label.isNotBlank()) {
            Text(label, fontSize = 9.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(value, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun LabeledInput(
    label: String,
    value: String,
    onValueChange: (String) -> Unit,
    keyboardType: KeyboardType = KeyboardType.Text,
    tag: String? = null,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.surfaceContainer, RoundedCornerShape(16.dp))
            .padding(horizontal = 12.dp, vertical = 8.dp),
    ) {
        Text(label, fontSize = 9.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        BasicTextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier
                .fillMaxWidth()
                .then(if (tag == null) Modifier else Modifier.testTag(tag)),
            textStyle = MaterialTheme.typography.bodyMedium.copy(
                color = MaterialTheme.colorScheme.onSurface,
            ),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            keyboardOptions = KeyboardOptions(keyboardType = keyboardType),
            singleLine = false,
        )
    }
}

@Composable
private fun RoundAction(
    description: String,
    onClick: () -> Unit,
    enabled: Boolean = true,
    emphasized: Boolean = false,
    tag: String? = null,
    content: @Composable () -> Unit,
) {
    Box(
        modifier = Modifier
            .size(36.dp)
            .then(if (tag == null) Modifier else Modifier.testTag(tag))
            .alpha(if (enabled) 1f else 0.38f)
            .background(
                if (emphasized) {
                    MaterialTheme.colorScheme.primary
                } else {
                    MaterialTheme.colorScheme.surfaceContainer
                },
                CircleShape,
            )
            .clickable(
                enabled = enabled,
                onClickLabel = description,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        content()
    }
}

@Composable
private fun CenteredHint(text: String) {
    Text(
        text,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = roundHorizontalPadding(), vertical = 14.dp),
        textAlign = TextAlign.Center,
        fontSize = 11.sp,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
private fun roundHorizontalPadding() =
    if (LocalConfiguration.current.isScreenRound) 24.dp else 12.dp
