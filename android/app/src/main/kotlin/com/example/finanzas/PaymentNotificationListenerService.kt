package com.example.finanzas

import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/**
 * Escucha las notificaciones del sistema y guarda las de las apps de pago
 * configuradas (por defecto Google Wallet) en un buffer **persistente**
 * (SharedPreferences, como lista JSON). Vive independiente del engine de
 * Flutter, así que captura los pagos **aunque la app esté cerrada**, y acto
 * seguido lanza el engine de ingesta ([PaymentIngestEngine]) para que el gasto
 * se cree en el momento, sin esperar a que alguien abra la app.
 *
 * Solo almacena título + texto + timestamp + paquete: no interpreta nada aquí
 * (el parseo y la creación del gasto ocurren en Dart, `notification_parser.dart`).
 *
 * ⚠️ Este servicio debe seguir corriendo en el proceso principal: **nunca** le
 * añadas `android:process` en el manifest. La ingesta abre la misma instancia de
 * Isar que la interfaz, e Isar admite varios isolates pero **no** varios
 * procesos: se corrompería la base de datos.
 */
class PaymentNotificationListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        val notification = sbn ?: return
        val pkg = notification.packageName ?: return

        val extras = notification.notification?.extras ?: return
        val title = extras.getCharSequence("android.title")?.toString().orEmpty()
        val text = extras.getCharSequence("android.text")?.toString().orEmpty()
        val bigText = extras.getCharSequence("android.bigText")?.toString().orEmpty()
        val body = if (bigText.isNotEmpty()) bigText else text
        capture(applicationContext, pkg, title, body, notification.postTime)
    }

    companion object {
        private const val TAG = "PaymentIngest"
        const val PREFS = "payment_reader"

        /** Pendientes de procesar: se vacía en cada drenaje. */
        const val KEY_BUFFER = "buffer"

        /**
         * Historial reciente para el probador de reglas de los ajustes. Va
         * aparte del pendiente **a propósito**: el engine de ingesta drena el
         * pendiente un segundo después de cada pago, así que si el probador
         * leyera de ahí saldría siempre vacío y no habría forma de depurar una
         * regla. Solo lo recorta el tope.
         */
        const val KEY_RECENT = "recent"
        const val KEY_SOURCES = "sources"
        const val KEY_ENABLED = "enabled"
        const val MAX_RECENT = 50
        val DEFAULT_SOURCES: Set<String> = setOf("com.google.android.apps.walletnfcrel")
        private val LOCK = Any()

        /**
         * Añade una captura local o procedente de Wear al mismo buffer.
         *
         * Se vuelve a validar el paquete en el móvil aunque el reloj ya lo haya
         * filtrado: una configuración Wear atrasada nunca debe saltarse las
         * reglas actuales. Devuelve `false` únicamente si no se pudo persistir;
         * los descartes definitivos cuentan como atendidos.
         */
        fun capture(
            context: Context,
            pkg: String,
            title: String,
            text: String,
            postedAt: Long,
        ): Boolean {
            val app = context.applicationContext
            val prefs = app.getSharedPreferences(PREFS, MODE_PRIVATE)
            val sources = prefs.getStringSet(KEY_SOURCES, DEFAULT_SOURCES) ?: DEFAULT_SOURCES
            if (!sources.contains(pkg)) return true

            // Espejo de `AppSettings.paymentReaderEnabled` (vive en Isar: Kotlin no
            // lo ve con la app cerrada). Ausente = versión recién actualizada:
            // conserva la captura para drenarla al abrir, pero no arranca Dart.
            val enabled =
                if (prefs.contains(KEY_ENABLED)) prefs.getBoolean(KEY_ENABLED, false) else null
            if (enabled == false || (title.isEmpty() && text.isEmpty())) return true

            val item = JSONObject().apply {
                put("id", java.util.UUID.randomUUID().toString())
                put("package", pkg)
                put("title", title)
                put("text", text)
                put("postedAt", postedAt)
            }
            val persisted = synchronized(LOCK) {
                val pending = JSONArray(prefs.getString(KEY_BUFFER, "[]")).put(item)
                val recent = append(prefs.getString(KEY_RECENT, "[]"), item, MAX_RECENT)
                val ok = prefs.edit()
                    .putString(KEY_BUFFER, pending.toString())
                    .putString(KEY_RECENT, recent.toString())
                    .commit()
                if (!ok) {
                    Log.e(TAG, "no se pudo persistir la captura de $pkg")
                    return@synchronized false
                }
                // Solo recuentos: nunca el contenido (importes, comercios).
                Log.d(
                    TAG,
                    "capturada de $pkg (pendientes=${pending.length()}, lector=$enabled)",
                )
                true
            }
            if (!persisted) return false
            if (enabled == true) PaymentIngestEngine.trigger(app)
            return true
        }

        /** Valida y bufferiza el JSON que mandó el lector del reloj. */
        fun captureFromWear(context: Context, raw: String): Boolean {
            return try {
                val item = JSONObject(raw)
                if (item.optInt("version", -1) != WearProtocol.VERSION) {
                    throw IllegalArgumentException("versión de captura Wear incompatible")
                }
                val pkg = item.optString("package")
                val title = item.optString("title")
                val text = item.optString("text")
                val postedAt = item.optLong("postedAt", 0L)
                if (pkg.isBlank() || postedAt <= 0L) {
                    throw IllegalArgumentException("captura Wear incompleta")
                }
                capture(context, pkg, title, text, postedAt)
            } catch (error: Exception) {
                Log.e(TAG, "captura Wear inválida", error)
                true
            }
        }

        /** Añade [item] al JSON [raw] recortando por la cola a [max] elementos. */
        private fun append(raw: String?, item: JSONObject, max: Int): JSONArray {
            val arr = try {
                JSONArray(raw ?: "[]")
            } catch (e: Exception) {
                JSONArray()
            }
            arr.put(item)
            if (arr.length() <= max) return arr
            return JSONArray().also { trimmed ->
                for (i in (arr.length() - max) until arr.length()) trimmed.put(arr.get(i))
            }
        }

        // Lectura y acuse separados. Entre ambos pueden entrar más capturas.
        fun pendientes(context: Context, confirmar: String? = null): String = synchronized(LOCK) {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            val previo = prefs.getString(KEY_BUFFER, "[]") ?: "[]"
            val actual = pendientesTrasAcuse(previo, confirmar)
            if (actual != previo) {
                check(prefs.edit().putString(KEY_BUFFER, actual).commit()) {
                    "No se pudo guardar la cola de pagos"
                }
            }
            actual
        }

        /** Historial reciente para el probador de reglas (no se vacía al drenar). */
        fun readRecent(context: Context): String {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            synchronized(LOCK) {
                return prefs.getString(KEY_RECENT, "[]") ?: "[]"
            }
        }

        /** Fija las apps de origen cuyas notificaciones se capturan. */
        fun setSources(context: Context, packages: List<String>) {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            val set = if (packages.isEmpty()) DEFAULT_SOURCES else packages.toSet()
            prefs.edit().putStringSet(KEY_SOURCES, set).apply()
        }

        /**
         * Espeja el ajuste de Isar que decide si se captura y se procesa.
         * Al desactivar tira el buffer: si no, seguiría llenándose sin límite y
         * al reactivar entrarían de golpe pagos viejos ya caducados.
         */
        fun setEnabled(context: Context, enabled: Boolean) {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            synchronized(LOCK) {
                val editor = prefs.edit().putBoolean(KEY_ENABLED, enabled)
                if (!enabled) {
                    editor.putString(KEY_BUFFER, "[]")
                    // Al apagar el lector no dejamos rastro de notificaciones ajenas.
                    editor.putString(KEY_RECENT, "[]")
                }
                editor.apply()
            }
            // `syncPaymentReaderToNative` escribe los paquetes antes del gate:
            // una única publicación aquí evita que dos DataItem sobre la misma
            // ruta puedan completarse fuera de orden y dejar datos antiguos.
            WearPaymentConfigPublisher.publish(context)
        }

        /** ¿Queda algo sin drenar? Resuelve la carrera drenado/apagado del engine. */
        fun hasBuffered(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREFS, MODE_PRIVATE)
            synchronized(LOCK) {
                return try {
                    JSONArray(prefs.getString(KEY_BUFFER, "[]")).length() > 0
                } catch (e: Exception) {
                    false
                }
            }
        }
    }
}
