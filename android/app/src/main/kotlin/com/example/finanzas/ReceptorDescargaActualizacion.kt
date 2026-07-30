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
import java.util.concurrent.Executors

class ReceptorDescargaActualizacion : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != DownloadManager.ACTION_DOWNLOAD_COMPLETE) return
        val id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1)
        val pending = goAsync()
        EXECUTOR.execute {
            try {
                procesar(context.applicationContext, id)
            } finally {
                pending.finish()
            }
        }
    }

    private fun procesar(context: Context, id: Long) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val movil = id == prefs.getLong("descarga_movil_id", -2)
        val wear = id == prefs.getLong("descarga_wear_id", -3)
        if (!movil && !wear) return
        val manager = context.getSystemService(DownloadManager::class.java)
        manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) return
            val status = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            if (status != DownloadManager.STATUS_SUCCESSFUL) {
                fallo(context, "La descarga ${if (wear) "Wear" else "móvil"} falló")
                return
            }
        }
        val version = VersionSemantica.parse(prefs.getString("version", null))
            ?: return fallo(context, "La versión descargada no es válida")
        val pathKey = if (wear) "ruta_wear" else "ruta_movil"
        val digestKey = if (wear) "digest_wear" else "digest_movil"
        val file = File(prefs.getString(pathKey, null).orEmpty())
        val digest = prefs.getString(digestKey, null)
            ?: return fallo(context, "GitHub no publicó el digest del APK")
        val result = ValidadorApk.validar(context, file, version, digest, wear)
        if (!result.valido) {
            file.delete()
            fallo(context, result.mensaje)
            return
        }
        if (wear) {
            enviarAlReloj(context, file, version, digest)
        } else {
            AlmacenActualizaciones.guardarEstado(
                context,
                fase = "lista",
                version = version.toString(),
                mensaje = "Lista para instalar",
            )
            ActualizacionesNotificaciones.lista(context, version.toString(), file.absolutePath)
        }
    }

    private fun enviarAlReloj(
        context: Context,
        file: File,
        version: VersionSemantica,
        digest: String,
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
            .addOnSuccessListener { file.delete() }
            .addOnFailureListener { error ->
                fallo(context, "El APK móvil está listo, pero no se pudo enviar al reloj: ${error.message}")
            }
    }

    private fun fallo(context: Context, mensaje: String) {
        AlmacenActualizaciones.guardarEstado(
            context,
            fase = "error",
            version = AlmacenActualizaciones.preferencias(context)
                .getString("version", null),
            mensaje = mensaje,
        )
        ActualizacionesNotificaciones.error(context, mensaje)
    }

    companion object {
        private val EXECUTOR = Executors.newSingleThreadExecutor()
    }
}
