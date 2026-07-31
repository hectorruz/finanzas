package com.example.finanzas

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import com.example.finanzas.update.ActivoRelease
import com.example.finanzas.update.AlmacenActualizaciones
import com.example.finanzas.update.ClienteReleasesGithub
import com.example.finanzas.update.CadenciaActualizaciones
import com.example.finanzas.update.EstadoDescarga
import com.example.finanzas.update.InstalarActualizacionActivity
import com.example.finanzas.update.MotorEstadoActualizacion
import com.example.finanzas.update.SelectorRelease
import com.example.finanzas.update.VersionSemantica
import java.io.File
import java.util.concurrent.Executors

object GestorActualizaciones {
    private val executor = Executors.newSingleThreadExecutor()

    fun comprobar(
        context: Context,
        forzar: Boolean,
        terminado: ((Map<String, Any?>) -> Unit)? = null,
    ) {
        val app = context.applicationContext
        if (!debeComprobar(app, forzar)) {
            terminado?.invoke(estado(app))
            return
        }
        executor.execute {
            try {
                val release = SelectorRelease.seleccionar(ClienteReleasesGithub.obtener())
                    ?: throw IllegalStateException(
                        "No hay una release estable con los dos APK y digest SHA-256",
                    )
                val actual = VersionSemantica.parse(versionInstalada(app))
                    ?: throw IllegalStateException("La versión instalada no es SemVer")
                if (release.version <= actual) {
                    AlmacenActualizaciones.guardarEstado(
                        app,
                        fase = "actualizada",
                        mensaje = "No hay actualizaciones disponibles",
                        comprobadoAhora = true,
                    )
                    terminado?.invoke(estado(app))
                    return@execute
                }
                prepararDescargas(app, release.version, release.movil, release.wear)
                terminado?.invoke(estado(app))
            } catch (error: Exception) {
                val mensaje = error.message ?: "Fallo desconocido al consultar GitHub"
                AlmacenActualizaciones.guardarEstado(
                    app,
                    fase = "error",
                    mensaje = mensaje,
                    comprobadoAhora = true,
                )
                ActualizacionesNotificaciones.error(app, mensaje)
                ProgramadorActualizaciones.programarReintento(
                    app,
                    CadenciaActualizaciones.ERROR_MS,
                )
                terminado?.invoke(estado(app))
            }
        }
    }

    fun estado(context: Context): Map<String, Any?> {
        actualizarFaseDescargas(context)
        return AlmacenActualizaciones.estado(context) + mapOf(
            "versionInstalada" to versionInstalada(context),
        )
    }

    fun abrirPendiente(context: Context): Boolean {
        val path = AlmacenActualizaciones.preferencias(context)
            .getString("ruta_movil", null)
        if (path.isNullOrBlank() || !File(path).isFile) return false
        context.startActivity(
            Intent(context, InstalarActualizacionActivity::class.java).apply {
                putExtra(InstalarActualizacionActivity.EXTRA_RUTA, path)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
        )
        return true
    }

    fun limpiarTrasInstalar(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val pendiente = VersionSemantica.parse(prefs.getString("version", null))
        val actual = VersionSemantica.parse(versionInstalada(context))
        if (pendiente != null && actual != null && actual >= pendiente) {
            prefs.getString("ruta_movil", null)?.let { File(it).delete() }
            prefs.edit().clear().apply()
            AlmacenActualizaciones.guardarEstado(
                context,
                fase = "actualizada",
                mensaje = "Finanzas está actualizada",
                comprobadoAhora = true,
            )
            ActualizacionesNotificaciones.limpiar(context)
        }
    }

    private fun debeComprobar(context: Context, forzar: Boolean): Boolean {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val last = prefs.getLong("ultima_comprobacion", 0)
        val fase = prefs.getString("fase", "actualizada")
        return CadenciaActualizaciones.debeComprobar(
            forzar,
            System.currentTimeMillis(),
            last,
            fase,
        )
    }

    private fun prepararDescargas(
        context: Context,
        version: VersionSemantica,
        movil: ActivoRelease,
        wear: ActivoRelease,
    ) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        if (!MotorEstadoActualizacion.debeEncolar(
                prefs.getString("version", null),
                version,
                prefs.getString("fase", null),
            )
        ) return

        eliminarDescargasAnteriores(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        val movilPath = rutaDestino(context, movil.nombre)
        val wearPath = rutaDestino(context, wear.nombre)
        movilPath.delete()
        wearPath.delete()
        val movilId = encolar(manager, context, movil, version)
        val wearId = encolar(manager, context, wear, version)
        prefs.edit()
            .putString("fase", "esperando_wifi")
            .putString("version", version.toString())
            .putString("mensaje", "Esperando Wi-Fi para descargar")
            .putLong("ultima_comprobacion", System.currentTimeMillis())
            .putLong("descarga_movil_id", movilId)
            .putLong("descarga_wear_id", wearId)
            .putString("ruta_movil", movilPath.absolutePath)
            .putString("ruta_wear", wearPath.absolutePath)
            .putString("digest_movil", movil.digest)
            .putString("digest_wear", wear.digest)
            .apply()
        ActualizacionesNotificaciones.disponible(context, version.toString())
    }

    private fun encolar(
        manager: DownloadManager,
        context: Context,
        asset: ActivoRelease,
        version: VersionSemantica,
    ): Long {
        val request = DownloadManager.Request(Uri.parse(asset.urlDescarga))
            .setTitle(asset.nombre)
            .setDescription("Finanzas v$version")
            .setMimeType("application/vnd.android.package-archive")
            .setAllowedNetworkTypes(DownloadManager.Request.NETWORK_WIFI)
            .setAllowedOverMetered(false)
            .setNotificationVisibility(
                DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED,
            )
            .setDestinationInExternalFilesDir(
                context,
                Environment.DIRECTORY_DOWNLOADS,
                "actualizaciones/${asset.nombre}",
            )
        return manager.enqueue(request)
    }

    private fun eliminarDescargasAnteriores(context: Context) {
        val p = AlmacenActualizaciones.preferencias(context)
        val ids = listOf(
            p.getLong("descarga_movil_id", -1),
            p.getLong("descarga_wear_id", -1),
        ).filter { it >= 0 }
        if (ids.isNotEmpty()) {
            context.getSystemService(DownloadManager::class.java)
                .remove(*ids.toLongArray())
        }
        p.getString("ruta_movil", null)?.let { File(it).delete() }
        p.getString("ruta_wear", null)?.let { File(it).delete() }
    }

    private fun rutaDestino(context: Context, nombre: String): File =
        File(
            context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
            "actualizaciones/$nombre",
        )

    private fun actualizarFaseDescargas(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        if (prefs.getString("fase", null) !in
            setOf("esperando_wifi", "descargando")
        ) return
        val manager = context.getSystemService(DownloadManager::class.java)
        val estados = listOf(
            prefs.getLong("descarga_movil_id", -1),
            prefs.getLong("descarga_wear_id", -1),
        ).map { id ->
            if (id < 0) {
                EstadoDescarga.AUSENTE
            } else {
                manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
                    if (!cursor.moveToFirst()) {
                        EstadoDescarga.AUSENTE
                    } else {
                        when (cursor.getInt(
                            cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS),
                        )) {
                            DownloadManager.STATUS_PENDING,
                            DownloadManager.STATUS_PAUSED,
                            -> EstadoDescarga.PENDIENTE
                            DownloadManager.STATUS_RUNNING -> EstadoDescarga.EN_CURSO
                            DownloadManager.STATUS_SUCCESSFUL -> EstadoDescarga.COMPLETA
                            DownloadManager.STATUS_FAILED -> EstadoDescarga.ERROR
                            else -> EstadoDescarga.AUSENTE
                        }
                    }
                }
            }
        }
        when (MotorEstadoActualizacion.faseDescargas(estados)) {
            "esperando_wifi" -> AlmacenActualizaciones.guardarEstado(
                context,
                "esperando_wifi",
                prefs.getString("version", null),
                "Esperando Wi-Fi para descargar",
            )
            "descargando" -> AlmacenActualizaciones.guardarEstado(
                context,
                "descargando",
                prefs.getString("version", null),
                "Descargando la actualización",
            )
            "error" -> {
                val mensaje = "DownloadManager no pudo completar la descarga"
                AlmacenActualizaciones.guardarEstado(
                    context,
                    "error",
                    prefs.getString("version", null),
                    mensaje,
                )
                ActualizacionesNotificaciones.error(context, mensaje)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun versionInstalada(context: Context): String =
        context.packageManager.getPackageInfo(context.packageName, 0).versionName
            ?: "0.0.0"
}
