package com.example.finanzas.wear

import android.content.ComponentName
import android.content.Context
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.PutDataRequest
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import java.util.UUID

/**
 * Espejo mínimo y local del lector del móvil.
 *
 * No contiene regex ni decisiones contables: solo el gate y los paquetes que
 * merece la pena capturar. El móvil conserva la única copia de las reglas.
 */
object WearPaymentReaderConfigStore {
    private const val PREFS = "finanzas_wear_payment_reader"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_SOURCES = "sources"

    fun read(context: Context): WearPaymentReaderConfig {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return WearPaymentReaderConfig(
            enabled = prefs.getBoolean(KEY_ENABLED, false),
            sourcePackages = prefs.getStringSet(KEY_SOURCES, emptySet())?.toSet()
                ?: emptySet(),
        )
    }

    fun accept(context: Context, raw: String): WearPaymentReaderConfig {
        val config = WearJson.parsePaymentReaderConfig(raw)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_ENABLED, config.enabled)
            .putStringSet(KEY_SOURCES, config.sourcePackages)
            .apply()
        return config
    }
}

/** Recibe cambios del lector aunque la interfaz del reloj esté cerrada. */
class WearPaymentConfigService : WearableListenerService() {
    override fun onDataChanged(events: DataEventBuffer) {
        events.forEach { event ->
            if (event.type != DataEvent.TYPE_CHANGED ||
                event.dataItem.uri.path != PAYMENT_READER_CONFIG_PATH
            ) {
                return@forEach
            }
            val data = event.dataItem.data
            if (data == null) {
                Log.e(TAG, "configuración de pagos Wear sin contenido")
                return@forEach
            }
            try {
                WearPaymentReaderConfigStore.accept(
                    applicationContext,
                    data.toString(Charsets.UTF_8),
                )
            } catch (error: Exception) {
                Log.e(TAG, "configuración de pagos Wear inválida", error)
            }
        }
    }

    companion object {
        private const val TAG = "PaymentIngestWear"
    }
}

/**
 * Captura en el reloj y entrega al móvil el contenido sin interpretar.
 *
 * DataItem hace que la entrega sea persistente incluso si el teléfono no está
 * conectado en ese momento. La ruta es única por publicación; la deduplicación
 * final sigue ocurriendo en el móvil con las reglas habituales.
 */
class WearPaymentNotificationListenerService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val notification = sbn ?: return
        val packageName = notification.packageName ?: return
        val config = WearPaymentReaderConfigStore.read(applicationContext)
        if (!config.enabled || packageName !in config.sourcePackages) return

        val extras = notification.notification?.extras ?: return
        val title = extras.getCharSequence("android.title")?.toString().orEmpty()
        val text = extras.getCharSequence("android.text")?.toString().orEmpty()
        val bigText = extras.getCharSequence("android.bigText")?.toString().orEmpty()
        val body = bigText.ifEmpty { text }
        if (title.isEmpty() && body.isEmpty()) return

        val id = UUID.randomUUID().toString()
        val payload = WearJson.paymentNotification(
            packageName = packageName,
            title = title,
            text = body,
            postedAt = notification.postTime,
        )
        val request = PutDataRequest
            .create(PAYMENT_NOTIFICATION_PREFIX + id)
            .setData(payload.toByteArray(Charsets.UTF_8))
            .setUrgent()
        Wearable.getDataClient(applicationContext).putDataItem(request)
            .addOnSuccessListener {
                Log.d(TAG, "captura de $packageName encolada para el móvil")
            }
            .addOnFailureListener { error ->
                Log.e(TAG, "no se pudo encolar la captura para el móvil", error)
            }
    }

    companion object {
        private const val TAG = "PaymentIngestWear"
    }
}

object WearNotificationAccess {
    fun isGranted(context: Context): Boolean {
        val enabled = Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners",
        ) ?: return false
        val expected = ComponentName(
            context,
            WearPaymentNotificationListenerService::class.java,
        )
        return enabled.split(":").any {
            ComponentName.unflattenFromString(it) == expected
        }
    }
}
