package com.example.finanzas

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.example.finanzas.update.AlmacenActualizaciones
import com.example.finanzas.update.ValidadorApk
import com.example.finanzas.update.VersionSemantica
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import java.io.File

class ReceptorDescargaActualizacion : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
        if (id < 0) return
        val pending = goAsync()
        GestorActualizaciones.executor.execute {
            val prefs = AlmacenActualizaciones.preferencias(context)
            val wear = id == prefs.getLong("descarga_wear_id", -1)
            try {
                if (wear || id == prefs.getLong("descarga_movil_id", -1)) {
                    procesar(context.applicationContext, id, wear)
                }
            } catch (error: Exception) {
                fallo(context, error.message ?: "No se pudo preparar la actualización", wear)
            } finally {
                pending.finish()
            }
        }
    }

    private fun procesar(context: Context, id: Long, wear: Boolean) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) {
                fallo(context, "No se encuentra la descarga", wear)
                return
            }
            val status = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            if (status != DownloadManager.STATUS_SUCCESSFUL) {
                fallo(context, "La descarga ${if (wear) "Wear" else "móvil"} falló", wear)
                return
            }
        }
        val version = VersionSemantica.parse(prefs.getString("version", null))
            ?: return fallo(context, "La versión descargada no es válida", wear)
        val pathKey = if (wear) "ruta_wear" else "ruta_movil"
        val digestKey = if (wear) "digest_wear" else "digest_movil"
        val file = File(prefs.getString(pathKey, null).orEmpty())
        val digestDescarga = if (wear) "digest_descarga_wear" else "digest_descarga_movil"
        val digest = prefs.getString(digestDescarga, null) ?: prefs.getString(digestKey, null)
            ?: return fallo(context, "GitHub no publicó el digest del APK", wear)
        val result = ValidadorApk.validar(context, file, version, digest, wear)
        if (!result.valido) {
            file.delete()
            fallo(context, result.mensaje, wear)
            return
        }
        if (wear) {
            enviarAlReloj(context, file, version, digest, id)
        } else {
            prefs.edit()
                .putBoolean("movil_verificado", true)
                .putString("fase", "lista")
                .putString("mensaje", "Lista para instalar")
                .apply()
            ActualizacionesNotificaciones.lista(context, version.toString())
        }
    }

    private fun enviarAlReloj(
        context: Context,
        file: File,
        version: VersionSemantica,
        digest: String,
        id: Long,
    ) {
        val request = PutDataMapRequest.create(
            "/finanzas/wear/v1/updates/$version",
        ).apply {
            dataMap.putString("version", version.toString())
            dataMap.putString("digest", digest)
            dataMap.putString("nombre", file.name)
            dataMap.putAsset("apk", Asset.createFromBytes(file.readBytes()))
        }.asPutDataRequest().setUrgent()
        Wearable.getDataClient(context).putDataItem(request)
            .addOnSuccessListener {
                GestorActualizaciones.executor.execute {
                    val prefs = AlmacenActualizaciones.preferencias(context)
                    if (id == prefs.getLong("descarga_wear_id", -1)) file.delete()
                }
            }
            .addOnFailureListener { error ->
                GestorActualizaciones.executor.execute {
                    val prefs = AlmacenActualizaciones.preferencias(context)
                    if (id == prefs.getLong("descarga_wear_id", -1)) {
                        fallo(context, "No se pudo enviar el APK al reloj: ${error.message}", wear = true)
                    }
                }
            }
    }

    private fun fallo(context: Context, mensaje: String, wear: Boolean = false) {
        if (wear) {
            AlmacenActualizaciones.preferencias(context).edit()
                .putString("error_wear", mensaje)
                .apply()
        } else {
            AlmacenActualizaciones.guardarEstado(
                context,
                fase = "error",
                version = AlmacenActualizaciones.preferencias(context).getString("version", null),
                mensaje = mensaje,
            )
        }
        ActualizacionesNotificaciones.error(context, mensaje)
    }
}
