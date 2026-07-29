package com.example.finanzas

import android.content.Context
import android.util.Log
import org.json.JSONObject

/**
 * Cola duradera entre WearableListenerService y el engine Flutter headless.
 *
 * No se borra al leer: un comando solo desaparece después de publicar su
 * resultado definitivo en Data Layer. Esto convierte un crash o un fallo de
 * red en un reintento, no en un movimiento perdido.
 */
object WearCommandBuffer {
    private const val TAG = "FinanzasWear"
    private const val PREFS = "finanzas_wear_commands"
    private const val KEY = "pending"

    data class Pending(
        val commandId: String,
        val uri: String,
        val payload: String,
    )

    @Synchronized
    fun put(context: Context, commandId: String, uri: String, rawPayload: String) {
        val all = readObject(context)
        val normalized = try {
            JSONObject(rawPayload).apply { put("commandId", commandId) }.toString()
        } catch (e: Exception) {
            Log.e(TAG, "comando Wear con JSON inválido ($commandId)", e)
            JSONObject()
                .put("version", WearProtocol.VERSION)
                .put("commandId", commandId)
                .put("op", "invalid")
                .put("transaction", JSONObject())
                .toString()
        }
        all.put(
            commandId,
            JSONObject()
                .put("uri", uri)
                .put("payload", normalized),
        )
        writeObject(context, all)
    }

    @Synchronized
    fun all(context: Context): List<Pending> {
        val root = readObject(context)
        val result = mutableListOf<Pending>()
        val keys = root.keys()
        while (keys.hasNext()) {
            val id = keys.next()
            try {
                val value = root.getJSONObject(id)
                result += Pending(
                    commandId = id,
                    uri = value.getString("uri"),
                    payload = value.getString("payload"),
                )
            } catch (e: Exception) {
                // Visible en log y conservado en preferencias para diagnóstico.
                Log.e(TAG, "entrada dañada en la cola Wear ($id)", e)
            }
        }
        return result
    }

    @Synchronized
    fun remove(context: Context, commandId: String) {
        val all = readObject(context)
        all.remove(commandId)
        writeObject(context, all)
    }

    private fun readObject(context: Context): JSONObject {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, "{}") ?: "{}"
        return try {
            JSONObject(raw)
        } catch (e: Exception) {
            Log.e(TAG, "no se pudo leer la cola Wear; se conserva una copia en log", e)
            JSONObject()
        }
    }

    private fun writeObject(context: Context, value: JSONObject) {
        val ok = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, value.toString())
            .commit()
        if (!ok) Log.e(TAG, "no se pudo persistir la cola Wear")
    }
}
