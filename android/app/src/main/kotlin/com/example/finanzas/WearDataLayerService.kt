package com.example.finanzas

import android.util.Log
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService

/**
 * Receptor del Data Layer en el teléfono.
 *
 * El callback puede despertar el proceso con Flutter cerrado. Primero deja el
 * comando en disco y solo después dispara el engine, para que una terminación
 * entre ambos pasos siga siendo recuperable.
 */
class WearDataLayerService : WearableListenerService() {
    override fun onDataChanged(events: DataEventBuffer) {
        var added = false
        events.forEach { event ->
            val item = event.dataItem
            val path = item.uri.path ?: return@forEach
            if (event.type != DataEvent.TYPE_CHANGED) return@forEach
            when {
                path.startsWith(WearProtocol.COMMAND_PREFIX) -> {
                    val commandId = path.removePrefix(WearProtocol.COMMAND_PREFIX)
                    if (commandId.isBlank()) {
                        Log.e(TAG, "comando Wear sin id en la ruta $path")
                        return@forEach
                    }
                    val data = item.data
                    if (data == null) {
                        Log.e(TAG, "comando Wear sin contenido ($commandId)")
                        return@forEach
                    }
                    WearCommandBuffer.put(
                        applicationContext,
                        commandId,
                        item.uri.toString(),
                        data.toString(Charsets.UTF_8),
                    )
                    added = true
                }

                path.startsWith(WearProtocol.PAYMENT_NOTIFICATION_PREFIX) -> {
                    val data = item.data
                    val handled = if (data == null) {
                        Log.e(TAG, "captura de pago Wear sin contenido")
                        true
                    } else {
                        PaymentNotificationListenerService.captureFromWear(
                            applicationContext,
                            data.toString(Charsets.UTF_8),
                        )
                    }
                    if (handled) {
                        // La captura ya quedó persistida o se descartó de forma
                        // definitiva. Retirar el DataItem evita reentregas.
                        Wearable.getDataClient(applicationContext)
                            .deleteDataItems(item.uri)
                            .addOnFailureListener { error ->
                                Log.e(TAG, "no se pudo confirmar la captura Wear", error)
                            }
                    }
                }
            }
        }
        if (added) WearIngestEngine.trigger(applicationContext)
    }

    override fun onMessageReceived(event: MessageEvent) {
        if (event.path == WearProtocol.REQUEST_SYNC_PATH) {
            WearIngestEngine.trigger(applicationContext)
        }
    }

    companion object {
        private const val TAG = "FinanzasWear"
    }
}
