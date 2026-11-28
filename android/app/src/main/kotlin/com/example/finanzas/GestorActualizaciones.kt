package com.example.finanzas

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Environment
import android.util.Log
import com.example.finanzas.update.ActivoRelease
import com.example.finanzas.update.ActualizacionRelease
import com.example.finanzas.update.AlmacenActualizaciones
import com.example.finanzas.update.CadenciaActualizaciones
import com.example.finanzas.update.ClienteReleasesGithub
import com.example.finanzas.update.EstadoDescarga
import com.example.finanzas.update.InstalarActualizacionActivity
import com.example.finanzas.update.MotorEstadoActualizacion
import com.example.finanzas.update.SelectorRelease
import com.example.finanzas.update.VersionSemantica
import java.io.File
import java.util.concurrent.Executors

object GestorActualizaciones {
    // GitHub se consulta aparte para no retrasar los eventos de DownloadManager.
    // Los cambios de estado sí se serializan con el receptor.
    private val consultas = Executors.newSingleThreadExecutor()
    internal val executor = Executors.newSingleThreadExecutor()

    fun comprobar(context: Context, forzar: Boolean, terminado: (() -> Unit)? = null) {
        val app = context.applicationContext
        consultas.execute {
            val prefs = AlmacenActualizaciones.preferencias(app)
            if (!CadenciaActualizaciones.debeComprobar(
                    forzar,
                    System.currentTimeMillis(),
                    prefs.getLong("ultima_comprobacion", 0),
                    if (prefs.contains("error_comprobacion")) "error"
                    else prefs.getString("fase", "actualizada"),
                )
            ) {
                terminado?.invoke()
                return@execute
            }
            try {
                val release = SelectorRelease.seleccionar(ClienteReleasesGithub.obtener())
                    ?: error("No hay una release estable con los dos APK y digest SHA-256")
                executor.submit {
                    registrarComprobacion(app, release)
                }.get()
            } catch (error: Exception) {
                val causa = error.cause ?: error
                Log.w("GestorActualizaciones", "No se pudo comprobar la actualización", causa)
                val mensaje = causa.message ?: "Fallo al consultar GitHub"
                prefs.edit()
                    .putString("error_comprobacion", mensaje)
                    .putLong("ultima_comprobacion", System.currentTimeMillis())
                    .apply()
                ActualizacionesNotificaciones.error(app, mensaje)
                ProgramadorActualizaciones.programarReintento(app, CadenciaActualizaciones.ERROR_MS)
            } finally {
                terminado?.invoke()
            }
        }
    }

    private fun registrarComprobacion(context: Context, release: ActualizacionRelease) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val actual = VersionSemantica.parse(versionInstalada(context))
            ?: error("La versión instalada no es SemVer")
        if (release.version > actual) {
            guardarRelease(context, release)
        } else {
            limpiarTrasInstalar(context)
        }
        if (prefs.contains("error_wear")) reintentarWear(context)
        prefs.edit()
            .remove("error_comprobacion")
            .putLong("ultima_comprobacion", System.currentTimeMillis())
            .apply()
    }

    fun estado(context: Context): Map<String, Any?> {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val base = AlmacenActualizaciones.estado(context)
        val instalada = versionInstalada(context)
        val actual = VersionSemantica.parse(instalada)
        val pendienteVersion = VersionSemantica.parse(base["versionDisponible"] as? String)
        val hayVersionNueva = pendienteVersion != null && actual != null && pendienteVersion > actual
        val pendiente = archivoVerificado(context)
        val faseGuardada = base["fase"] as String
        val fase = when {
            !hayVersionNueva -> "actualizada"
            pendiente != null -> "lista"
            faseGuardada == "lista" -> "error"
            faseGuardada in fasesDeDescarga -> faseDescargaMovil(context)
            else -> faseGuardada
        }
        val mensaje = when (fase) {
            "esperando_wifi" -> "Esperando Wi-Fi para descargar"
            "descargando" -> "Descargando la actualización"
            "lista" -> "Lista para instalar"
            "error" -> when {
                faseGuardada == "lista" -> "El APK verificado ya no está disponible"
                faseGuardada in fasesDeDescarga -> "No se pudo completar la descarga"
                else -> base["mensaje"]
            }
            else -> base["mensaje"]
        }
        return base + mapOf(
            "fase" to fase,
            "mensaje" to mensaje,
            "rutaPendiente" to pendiente?.absolutePath,
            "versionDisponible" to if (hayVersionNueva) pendienteVersion.toString() else null,
            "versionInstalada" to instalada,
            "notas" to prefs.getString("notas", null),
            "pospuestaHasta" to prefs.getLong("pospuesta_hasta", 0L).takeIf { it > 0 },
            "errorComprobacion" to prefs.getString("error_comprobacion", null),
            "errorWear" to prefs.getString("error_wear", null),
            "puedeDescargar" to (
                fase in setOf("disponible", "error") && prefs.contains("url_movil")
            ),
        )
    }

    fun descargar(context: Context, version: String) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val estado = estado(context)
        check(estado["versionDisponible"] == version) { "La versión disponible ha cambiado" }
        if (estado["fase"] in fasesDeDescarga || estado["rutaPendiente"] != null) return
        val urlMovil = prefs.getString("url_movil", null)
        val urlWear = prefs.getString("url_wear", null)
        check(urlMovil != null && urlWear != null) { "Vuelve a buscar la actualización" }

        eliminarDescargasAnteriores(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        val movil = rutaDestino(context, "finanzas-v$version.apk")
        val wear = rutaDestino(context, "finanzas-wear-v$version.apk")
        var movilId: Long? = null
        try {
            movilId = encolar(manager, context, movil.name, urlMovil, version)
            val wearId = encolar(manager, context, wear.name, urlWear, version)
            prefs.edit()
                .putString("fase", "esperando_wifi")
                .putString("mensaje", null)
                .putLong("descarga_movil_id", movilId)
                .putLong("descarga_wear_id", wearId)
                .putString("ruta_movil", movil.absolutePath)
                .putString("ruta_wear", wear.absolutePath)
                .putString("digest_descarga_movil", prefs.getString("digest_movil", null))
                .putString("digest_descarga_wear", prefs.getString("digest_wear", null))
                .remove("movil_verificado")
                .remove("pospuesta_hasta")
                .remove("error_wear")
                .apply()
            ActualizacionesNotificaciones.limpiar(context)
        } catch (error: Exception) {
            movilId?.let { manager.remove(it) }
            AlmacenActualizaciones.guardarEstado(
                context, "error", version, error.message ?: "No se pudo iniciar la descarga",
            )
        }
    }

    fun posponer(context: Context, version: String) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        if (prefs.getString("version", null) != version) return
        prefs.edit()
            .putLong("pospuesta_hasta", System.currentTimeMillis() + CadenciaActualizaciones.EXITO_MS)
            .apply()
        ActualizacionesNotificaciones.limpiar(context)
    }

    fun abrirPendiente(context: Context, version: String): Boolean {
        val prefs = AlmacenActualizaciones.preferencias(context)
        if (prefs.getString("version", null) != version) return false
        val archivo = archivoVerificado(context) ?: return false
        context.startActivity(
            Intent(context, InstalarActualizacionActivity::class.java).apply {
                putExtra(InstalarActualizacionActivity.EXTRA_RUTA, archivo.absolutePath)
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
            ActualizacionesNotificaciones.limpiar(context)
        }
    }

    private fun reintentarWear(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val version = prefs.getString("version", null) ?: return
        val url = prefs.getString("url_wear", null) ?: return
        val manager = context.getSystemService(DownloadManager::class.java)
        val anterior = prefs.getLong("descarga_wear_id", -1)
        if (anterior >= 0) manager.remove(anterior)
        val ruta = rutaDestino(context, "finanzas-wear-v$version.apk")
        ruta.delete()
        val id = encolar(manager, context, ruta.name, url, version)
        prefs.edit()
            .putLong("descarga_wear_id", id)
            .putString("ruta_wear", ruta.absolutePath)
            .putString("digest_descarga_wear", prefs.getString("digest_wear", null))
            .remove("error_wear")
            .apply()
    }

    private fun guardarRelease(context: Context, release: ActualizacionRelease) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val version = release.version.toString()
        val nueva = prefs.getString("version", null) != version
        val editor = prefs.edit()
        if (nueva) {
            eliminarDescargasAnteriores(context)
            editor.clear().putString("fase", "disponible").putString("version", version)
        }
        editor
            .putString("notas", release.notas)
            .guardarActivo("movil", release.movil)
            .guardarActivo("wear", release.wear)
            .apply()
        if (nueva) {
            ActualizacionesNotificaciones.limpiar(context)
            ActualizacionesNotificaciones.disponible(context, version)
        }
    }

    private fun SharedPreferences.Editor.guardarActivo(
        clave: String,
        activo: ActivoRelease,
    ) = putString("url_$clave", activo.urlDescarga).putString("digest_$clave", activo.digest)

    private fun archivoVerificado(context: Context): File? {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val version = VersionSemantica.parse(prefs.getString("version", null)) ?: return null
        val instalada = VersionSemantica.parse(versionInstalada(context)) ?: return null
        if (version <= instalada) return null
        // Las versiones anteriores solo indicaban la verificación con la fase.
        if (!prefs.getBoolean("movil_verificado", false) &&
            prefs.getString("fase", null) != "lista"
        ) return null
        return prefs.getString("ruta_movil", null)?.let(::File)?.takeIf { it.isFile }
    }

    private fun encolar(
        manager: DownloadManager,
        context: Context,
        nombre: String,
        url: String,
        version: String,
    ): Long = manager.enqueue(
        DownloadManager.Request(Uri.parse(url))
            .setTitle(nombre)
            .setDescription("Finanzas v$version")
            .setMimeType("application/vnd.android.package-archive")
            .setAllowedNetworkTypes(DownloadManager.Request.NETWORK_WIFI)
            .setAllowedOverMetered(false)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setDestinationInExternalFilesDir(
                context,
                Environment.DIRECTORY_DOWNLOADS,
                "actualizaciones/$nombre",
            ),
    )

    private fun eliminarDescargasAnteriores(context: Context) {
        val p = AlmacenActualizaciones.preferencias(context)
        val ids = listOf(
            p.getLong("descarga_movil_id", -1),
            p.getLong("descarga_wear_id", -1),
        ).filter { it >= 0 }
        if (ids.isNotEmpty()) {
            context.getSystemService(DownloadManager::class.java).remove(*ids.toLongArray())
        }
        p.getString("ruta_movil", null)?.let { File(it).delete() }
        p.getString("ruta_wear", null)?.let { File(it).delete() }
    }

    private fun rutaDestino(context: Context, nombre: String): File =
        File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "actualizaciones/$nombre")

    private fun faseDescargaMovil(context: Context): String {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        val id = prefs.getLong("descarga_movil_id", -1)
        val estado = manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) return@use EstadoDescarga.AUSENTE
            when (cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))) {
                DownloadManager.STATUS_PENDING, DownloadManager.STATUS_PAUSED ->
                    EstadoDescarga.PENDIENTE
                DownloadManager.STATUS_RUNNING -> EstadoDescarga.EN_CURSO
                DownloadManager.STATUS_SUCCESSFUL -> EstadoDescarga.COMPLETA
                else -> EstadoDescarga.ERROR
            }
        }
        return MotorEstadoActualizacion.faseDescargaMovil(estado)
    }

    private val fasesDeDescarga = setOf("esperando_wifi", "descargando")

    @Suppress("DEPRECATION")
    private fun versionInstalada(context: Context): String =
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "0.0.0"
}
