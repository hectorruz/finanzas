package com.example.finanzas

import android.app.DownloadManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.example.finanzas.update.AlmacenActualizaciones
import com.example.finanzas.update.EstadoDescarga
import com.example.finanzas.update.MotorEstadoActualizacion
import com.example.finanzas.update.PasoDescarga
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
            try {
                ProcesadorDescargasActualizacion.revisarMovil(context.applicationContext, id)
                ProcesadorDescargasActualizacion.revisarWear(context.applicationContext, id)
            } finally {
                pending.finish()
            }
        }
    }
}

/** El aviso del sistema y las consultas de estado pasan por el mismo executor. */
internal object ProcesadorDescargasActualizacion {
    private var envioWearEnCurso: Long? = null

    fun revisarMovil(context: Context, idNotificado: Long? = null): String? {
        val prefs = AlmacenActualizaciones.preferencias(context)
        if (!MotorEstadoActualizacion.movilEnDescarga(prefs.getString("fase", null)) ||
            prefs.getBoolean("movil_verificado", false)
        ) return null
        val id = prefs.getLong("descarga_movil_id", -1)
        if (idNotificado != null && id != idNotificado) return null
        return revisar(context, id, wear = false)
    }

    fun revisarWear(context: Context, idNotificado: Long? = null) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val id = prefs.getLong("descarga_wear_id", -1)
        if (id < 0 || (idNotificado != null && id != idNotificado) ||
            id == envioWearEnCurso || prefs.contains("error_wear")
        ) return
        revisar(context, id, wear = true)
    }

    private fun revisar(context: Context, id: Long, wear: Boolean): String? {
        try {
            val estado = consultarDescarga(context, id)
            when (MotorEstadoActualizacion.siguientePaso(estado)) {
                PasoDescarga.ESPERAR_RED -> return "en_espera"
                PasoDescarga.SEGUIR_DESCARGANDO -> return "descargando"
                PasoDescarga.VERIFICAR -> procesar(context, id, wear)
                PasoDescarga.INFORMAR_FALLO -> {
                    val destino = if (wear) "del reloj" else "del móvil"
                    val mensaje = if (estado == EstadoDescarga.AUSENTE) {
                        "La descarga $destino ya no está disponible"
                    } else {
                        "No se pudo completar la descarga $destino"
                    }
                    fallo(context, mensaje, wear)
                }
            }
        } catch (error: Exception) {
            Log.w("GestorActualizaciones", "No se pudo preparar la actualización", error)
            fallo(context, error.message ?: "No se pudo preparar la actualización", wear)
        }
        return null
    }

    private fun consultarDescarga(context: Context, id: Long): EstadoDescarga {
        if (id < 0) return EstadoDescarga.AUSENTE
        val manager = context.getSystemService(DownloadManager::class.java)
        return manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) return@use EstadoDescarga.AUSENTE
            when (cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))) {
                DownloadManager.STATUS_PENDING, DownloadManager.STATUS_PAUSED ->
                    EstadoDescarga.PENDIENTE
                DownloadManager.STATUS_RUNNING -> EstadoDescarga.EN_CURSO
                DownloadManager.STATUS_SUCCESSFUL -> EstadoDescarga.COMPLETA
                else -> EstadoDescarga.ERROR
            }
        }
    }

    private fun procesar(context: Context, id: Long, wear: Boolean) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val version = VersionSemantica.parse(prefs.getString("version", null))
            ?: return fallo(context, "La versión descargada no es válida", wear)
        val pathKey = if (wear) "ruta_wear" else "ruta_movil"
        val digestKey = if (wear) "digest_wear" else "digest_movil"
        val file = File(prefs.getString(pathKey, null).orEmpty())
        val digestDescarga = if (wear) "digest_descarga_wear" else "digest_descarga_movil"
        val digest = prefs.getString(digestDescarga, null) ?: prefs.getString(digestKey, null)
            ?: return fallo(context, "GitHub no publicó el digest del APK", wear)
        if (wear) {
            enviarAlReloj(context, file, version, digest, id)
            return
        }
        val result = ValidadorApk.validar(context, file, version, digest, paraWear = false)
        if (!result.valido) {
            file.delete()
            fallo(context, result.mensaje)
            return
        }
        prefs.edit()
            .putBoolean("movil_verificado", true)
            .putString("fase", "lista")
            .putString("mensaje", "Lista para instalar")
            .apply()
        ActualizacionesNotificaciones.lista(context, version.toString())
    }

    private fun enviarAlReloj(
        context: Context,
        file: File,
        version: VersionSemantica,
        digest: String,
        id: Long,
    ) {
        // PackageManager inspecciona una copia con extensión APK en la caché privada.
        val temporal = File.createTempFile("finanzas-wear-", ".apk", context.cacheDir)
        val contenido = try {
            file.copyTo(temporal, overwrite = true)
            val resultado = ValidadorApk.validar(context, temporal, version, digest, paraWear = true)
            check(resultado.valido) { resultado.mensaje }
            temporal.readBytes()
        } finally {
            temporal.delete()
        }
        val request = PutDataMapRequest.create(
            "/finanzas/wear/v1/updates/$version",
        ).apply {
            dataMap.putString("version", version.toString())
            dataMap.putString("digest", digest)
            dataMap.putString("nombre", "finanzas-wear-v$version.apk")
            dataMap.putAsset("apk", Asset.createFromBytes(contenido))
        }.asPutDataRequest().setUrgent()
        val envio = Wearable.getDataClient(context).putDataItem(request)
        envioWearEnCurso = id
        envio.addOnCompleteListener { tarea ->
            GestorActualizaciones.executor.execute {
                if (envioWearEnCurso == id) envioWearEnCurso = null
                val prefs = AlmacenActualizaciones.preferencias(context)
                if (id != prefs.getLong("descarga_wear_id", -1)) return@execute
                try {
                    if (tarea.isSuccessful) {
                        context.getSystemService(DownloadManager::class.java).remove(id)
                        prefs.edit().remove("descarga_wear_id").remove("ruta_wear")
                            .remove("digest_descarga_wear").remove("error_wear").apply()
                    } else {
                        val mensaje = tarea.exception?.message ?: "Envío cancelado"
                        fallo(context, "No se pudo enviar el APK al reloj: $mensaje", wear = true)
                    }
                } catch (error: Exception) {
                    Log.w("GestorActualizaciones", "No se pudo cerrar el envío Wear", error)
                    fallo(context, "No se pudo preparar la descarga para el reloj", wear = true)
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
