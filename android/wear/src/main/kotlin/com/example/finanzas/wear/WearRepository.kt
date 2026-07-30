package com.example.finanzas.wear

import android.content.Context
import android.net.Uri
import android.util.Log
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.PutDataRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await

private val Context.wearDataStore by preferencesDataStore(name = "finanzas_wear")

data class WearUiState(
    val snapshot: WearSnapshot = WearSnapshot.EMPTY,
    val pending: List<PendingCommand> = emptyList(),
    val hideAmounts: Boolean = false,
    val phoneConnected: Boolean = false,
    val paymentReaderEnabled: Boolean = false,
    val loading: Boolean = true,
    val message: String? = null,
)

/**
 * Fuente de verdad local del reloj: snapshot, cola optimista y privacidad.
 *
 * DataStore hace que la lista siga disponible sin conexión; Data Layer conserva
 * además cada comando hasta que el teléfono lo confirma.
 */
class WearRepository(private val context: Context) : DataClient.OnDataChangedListener {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val dataClient = Wearable.getDataClient(context)
    private val messageClient = Wearable.getMessageClient(context)
    private val capabilityClient = Wearable.getCapabilityClient(context)
    private val nodeClient = Wearable.getNodeClient(context)

    private val _state = MutableStateFlow(WearUiState())
    val state: StateFlow<WearUiState> = _state

    suspend fun start() {
        try {
            val preferences = context.wearDataStore.data.first()
            val snapshotRaw = preferences[SNAPSHOT_KEY]
            val pendingRaw = preferences[PENDING_KEY]
            _state.value = _state.value.copy(
                snapshot = snapshotRaw?.let(WearJson::parseSnapshot) ?: WearSnapshot.EMPTY,
                pending = pendingRaw?.let(WearJson::parsePendingList) ?: emptyList(),
                hideAmounts = preferences[HIDE_AMOUNTS_KEY] ?: false,
                paymentReaderEnabled =
                    WearPaymentReaderConfigStore.read(context).enabled,
                message = ActualizacionesWear.mensajePendiente(context),
            )
            dataClient.addListener(this).await()
            loadExistingItems()
            retryPending()
            requestSync(showDisconnectedMessage = false)
        } catch (error: Exception) {
            Log.e(TAG, "no se pudo iniciar la integración Wear", error)
            _state.value = _state.value.copy(
                message = "No se pudo iniciar la sincronización",
            )
        } finally {
            _state.value = _state.value.copy(loading = false)
        }
    }

    fun close() {
        dataClient.removeListener(this)
    }

    suspend fun setHideAmounts(hidden: Boolean) {
        context.wearDataStore.edit { it[HIDE_AMOUNTS_KEY] = hidden }
        _state.value = _state.value.copy(hideAmounts = hidden)
    }

    suspend fun enqueue(operation: CommandOperation, draft: WearDraft) {
        val error = draft.validationError(_state.value.snapshot)
        if (error != null) {
            _state.value = _state.value.copy(message = error)
            return
        }
        val command = WearJson.createCommand(operation, draft)
        val pending = _state.value.pending + command
        persistPending(pending)
        _state.value = _state.value.copy(
            pending = pending,
            message = "Movimiento pendiente de sincronizar",
        )
        putCommand(command)
        requestSync(showDisconnectedMessage = false)
    }

    suspend fun refresh() {
        retryPending()
        requestSync(showDisconnectedMessage = true)
    }

    fun clearMessage() {
        _state.value = _state.value.copy(message = null)
    }

    override fun onDataChanged(events: DataEventBuffer) {
        events.forEach { event ->
            if (event.type != DataEvent.TYPE_CHANGED) return@forEach
            val item = event.dataItem
            val path = item.uri.path ?: return@forEach
            val data = item.data
            if (data == null) {
                Log.e(TAG, "DataItem sin contenido en $path")
                return@forEach
            }
            val raw = data.toString(Charsets.UTF_8)
            when {
                path == SNAPSHOT_PATH -> scope.launch { acceptSnapshot(raw) }
                path == PAYMENT_READER_CONFIG_PATH ->
                    scope.launch { acceptPaymentReaderConfig(raw) }
                path.startsWith(RESULT_PREFIX) ->
                    scope.launch { acceptResult(raw, item.uri) }
            }
        }
    }

    private suspend fun loadExistingItems() {
        val buffer = dataClient.dataItems.await()
        try {
            val items = buildList {
                repeat(buffer.count) { index -> add(buffer[index]) }
            }
            // El snapshot primero evita que al retirar un pendiente confirmado
            // la lista vuelva brevemente a una versión anterior.
            items.filter { it.uri.path == SNAPSHOT_PATH }.forEach {
                val data = it.data
                if (data == null) {
                    Log.e(TAG, "snapshot persistido sin contenido")
                } else {
                    acceptSnapshot(data.toString(Charsets.UTF_8))
                }
            }
            items.filter { it.uri.path == PAYMENT_READER_CONFIG_PATH }.forEach {
                val data = it.data
                if (data == null) {
                    Log.e(TAG, "configuración de pagos persistida sin contenido")
                } else {
                    acceptPaymentReaderConfig(data.toString(Charsets.UTF_8))
                }
            }
            items.filter { it.uri.path?.startsWith(RESULT_PREFIX) == true }.forEach {
                val data = it.data
                if (data == null) {
                    Log.e(TAG, "resultado persistido sin contenido")
                } else {
                    acceptResult(data.toString(Charsets.UTF_8), it.uri)
                }
            }
        } finally {
            buffer.release()
        }
    }

    private suspend fun acceptSnapshot(raw: String) {
        try {
            val snapshot = WearJson.parseSnapshot(raw)
            context.wearDataStore.edit { it[SNAPSHOT_KEY] = raw }
            _state.value = _state.value.copy(
                snapshot = snapshot,
                phoneConnected = true,
            )
        } catch (error: Exception) {
            Log.e(TAG, "snapshot Wear inválido", error)
            _state.value = _state.value.copy(message = "El móvil envió datos inválidos")
        }
    }

    private fun acceptPaymentReaderConfig(raw: String) {
        try {
            val config = WearPaymentReaderConfigStore.accept(context, raw)
            _state.value = _state.value.copy(paymentReaderEnabled = config.enabled)
        } catch (error: Exception) {
            Log.e(TAG, "configuración de pagos Wear inválida", error)
            _state.value = _state.value.copy(
                message = "El móvil envió ajustes de pagos inválidos",
            )
        }
    }

    private suspend fun acceptResult(raw: String, uri: Uri) {
        try {
            val result = WearJson.parseResult(raw)
            val exists = _state.value.pending.any { it.commandId == result.commandId }
            if (!exists) return
            if (result.status != "retryable_error") {
                val remaining =
                    _state.value.pending.filterNot { it.commandId == result.commandId }
                persistPending(remaining)
                _state.value = _state.value.copy(pending = remaining)
            }
            _state.value = _state.value.copy(message = result.message)
            if (result.status != "retryable_error") {
                dataClient.deleteDataItems(uri).await()
            }
        } catch (error: Exception) {
            Log.e(TAG, "resultado Wear inválido", error)
            _state.value = _state.value.copy(message = "Resultado inválido del móvil")
        }
    }

    private suspend fun retryPending() {
        for (command in _state.value.pending) {
            putCommand(command)
        }
    }

    private suspend fun putCommand(command: PendingCommand) {
        try {
            val request = PutDataRequest
                .create(COMMAND_PREFIX + command.commandId)
                .setData(command.rawJson.toByteArray(Charsets.UTF_8))
                .setUrgent()
            dataClient.putDataItem(request).await()
        } catch (error: Exception) {
            Log.e(TAG, "no se pudo encolar ${command.commandId}", error)
            _state.value = _state.value.copy(
                message = "Sin conexión; el movimiento queda pendiente",
            )
        }
    }

    private suspend fun requestSync(showDisconnectedMessage: Boolean) {
        try {
            val capability = capabilityClient
                .getCapability(PHONE_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
                .await()
            // Algunos relojes tardan en refrescar las capacidades declaradas por
            // una app recién instalada. El nodo sigue siendo seguro: Data Layer
            // solo devuelve dispositivos Wear OS ya emparejados con este reloj.
            val connectedNodes = nodeClient.connectedNodes.await()
            val candidates = (capability.nodes + connectedNodes).distinctBy { it.id }
            val phone = candidates.sortedByDescending { it.isNearby }.firstOrNull()
            Log.d(
                TAG,
                "nodos Wear: capacidad=${capability.nodes.size}, " +
                    "conectados=${connectedNodes.size}, destino=${phone?.displayName}",
            )
            _state.value = _state.value.copy(phoneConnected = phone != null)
            if (phone == null) {
                if (showDisconnectedMessage) {
                    _state.value = _state.value.copy(
                        message = "Móvil no disponible; se usará la copia local",
                    )
                }
                return
            }
            messageClient.sendMessage(phone.id, REQUEST_SYNC_PATH, byteArrayOf()).await()
        } catch (error: Exception) {
            Log.e(TAG, "no se pudo pedir el snapshot", error)
            _state.value = _state.value.copy(
                phoneConnected = false,
                message = if (showDisconnectedMessage) {
                    "No se pudo contactar con el móvil"
                } else {
                    _state.value.message
                },
            )
        }
    }

    private suspend fun persistPending(commands: List<PendingCommand>) {
        context.wearDataStore.edit {
            it[PENDING_KEY] = WearJson.pendingListJson(commands)
        }
    }

    companion object {
        private const val TAG = "FinanzasWear"
        private val SNAPSHOT_KEY = stringPreferencesKey("snapshot_json")
        private val PENDING_KEY = stringPreferencesKey("pending_json")
        private val HIDE_AMOUNTS_KEY = booleanPreferencesKey("hide_amounts")
    }
}
