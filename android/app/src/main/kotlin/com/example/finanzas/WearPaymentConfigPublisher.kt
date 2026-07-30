package com.example.finanzas

import android.content.Context
import android.util.Log
import com.google.android.gms.wearable.PutDataRequest
import com.google.android.gms.wearable.Wearable
import org.json.JSONArray
import org.json.JSONObject

/**
 * Publica en Data Layer la parte del lector que necesita el reloj.
 *
 * El reloj solo recibe el gate y los paquetes permitidos. Las regex y el resto
 * de reglas siguen viviendo exclusivamente en Isar: cuando llega una captura
 * Wear, el móvil la procesa con el mismo parser y la misma configuración que
 * una notificación local.
 */
object WearPaymentConfigPublisher {
    private const val TAG = "PaymentIngest"

    fun publish(context: Context) {
        val app = context.applicationContext
        val prefs = app.getSharedPreferences(
            PaymentNotificationListenerService.PREFS,
            Context.MODE_PRIVATE,
        )
        val enabled = prefs.getBoolean(
            PaymentNotificationListenerService.KEY_ENABLED,
            false,
        )
        val sources = prefs.getStringSet(
            PaymentNotificationListenerService.KEY_SOURCES,
            PaymentNotificationListenerService.DEFAULT_SOURCES,
        ) ?: PaymentNotificationListenerService.DEFAULT_SOURCES
        val payload = JSONObject()
            .put("version", WearProtocol.VERSION)
            .put("enabled", enabled)
            .put("sourcePackages", JSONArray(sources.sorted()))
            .toString()
            .toByteArray(Charsets.UTF_8)
        val request = PutDataRequest
            .create(WearProtocol.PAYMENT_READER_CONFIG_PATH)
            .setData(payload)
            .setUrgent()
        Wearable.getDataClient(app).putDataItem(request)
            .addOnFailureListener { error ->
                Log.e(TAG, "no se pudo enviar la configuración de pagos a Wear", error)
            }
    }
}
