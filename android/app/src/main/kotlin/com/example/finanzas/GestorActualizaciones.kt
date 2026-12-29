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
import com.example.finanzas.update.ArchivosActualizacion
import com.example.finanzas.update.CadenciaActualizaciones
import com.example.finanzas.update.ClienteReleasesGithub
import com.example.finanzas.update.InstalarActualizacionActivity
import com.example.finanzas.update.MotorEstadoActualizacion
import com.example.finanzas.update.SelectorRelease
import com.example.finanzas.update.VersionSemantica
import com.example.finanzas.update.VinculoWear
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.Wearable
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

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
        val actual = VersionSemantica.instalada(versionInstalada(context))
            ?: error("La versión instalada no es SemVer")
        if (release.version > actual) {
            guardarRelease(context, release)
        } else {
            limpiarTrasInstalar(context)
        }
        if (prefs.contains("error_wear")) descargarWearSiVinculado(context)
        if (release.version > actual) ProcesadorDescargasActualizacion.revisarMovil(context)
        ProcesadorDescargasActualizacion.revisarWear(context)
        prefs.edit()
            .remove("error_comprobacion")
            .putLong("ultima_comprobacion", System.currentTimeMillis())
            .apply()
    }

    fun estado(context: Context): Map<String, Any?> {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val instalada = versionInstalada(context)
        val actual = VersionSemantica.instalada(instalada)
        val pendienteVersion = VersionSemantica.parse(prefs.getString("version", null))
        val hayVersionNueva = pendienteVersion != null && actual != null && pendienteVersion > actual
        // DownloadManager conserva el resultado aunque no llegue el aviso de fin.
        val faseEnCurso = if (hayVersionNueva) {
            ProcesadorDescargasActualizacion.revisarMovil(context)
        } else {
            null
        }
        if (pendienteVersion != null && actual != null && pendienteVersion >= actual) {
            ProcesadorDescargasActualizacion.revisarWear(context)
        }
        val base = AlmacenActualizaciones.estado(context)
        val pendiente = archivoVerificado(context)
        val faseGuardada = base["fase"] as String
        val fase = when {
            !hayVersionNueva -> "actualizada"
            pendiente != null -> "lista"
            faseGuardada == "lista" -> "error"
            MotorEstadoActualizacion.movilEnDescarga(faseGuardada) -> faseEnCurso ?: "error"
            else -> faseGuardada
        }
        val mensaje = when (fase) {
            "en_espera" -> "Descarga en espera"
            "descargando" -> "Descargando la actualización"
            "lista" -> "Lista para instalar"
            "error" -> when {
                faseGuardada == "lista" -> "El APK verificado ya no está disponible"
                MotorEstadoActualizacion.movilEnDescarga(faseGuardada) ->
                    "No se pudo completar la descarga"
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
        if (MotorEstadoActualizacion.movilEnDescarga(estado["fase"] as String?) ||
            estado["rutaPendiente"] != null
        ) return
        val urlMovil = prefs.getString("url_movil", null)
        check(urlMovil != null) { "Vuelve a buscar la actualización" }

        eliminarDescargasAnteriores(context)
        val manager = context.getSystemService(DownloadManager::class.java)
        val movil = rutaDestino(context, version, wear = false)
        var movilId: Long? = null
        try {
            movilId = encolar(manager, context, version, urlMovil, wear = false)
            prefs.edit()
                .putString("fase", "en_espera")
                .putString("mensaje", null)
                .putLong("descarga_movil_id", movilId)
                .putString("ruta_movil", movil.absolutePath)
                .putString("digest_descarga_movil", prefs.getString("digest_movil", null))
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
            return
        }
        // Un fallo de Play Services nunca debe cancelar la actualización del teléfono.
        descargarWearSiVinculado(context)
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

    fun recuperarAlArrancar(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val actual = VersionSemantica.instalada(versionInstalada(context)) ?: return
        // Puede haberse perdido la ruta al reiniciar el proceso o instalar manualmente.
        context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)?.let { base ->
            val envio = prefs.getString("ruta_wear", null)?.takeIf {
                prefs.contains("descarga_wear_id") && prefs.getString("version", null) == actual.toString()
            }
            for (nombre in listOf("actualizaciones", "actualizaciones_wear")) {
                ArchivosActualizacion.limpiar(File(base, nombre), actual, enReloj = false, conservar = envio)
            }
        }
        val version = VersionSemantica.parse(prefs.getString("version", null)) ?: return
        if (actual < version) ProcesadorDescargasActualizacion.revisarMovil(context)
        val rutaWear = prefs.getString("ruta_wear", null)
        if (actual <= version && rutaWear?.endsWith(".apk") == true) {
            try {
                if (actual < version &&
                    MotorEstadoActualizacion.movilEnDescarga(prefs.getString("fase", null)) &&
                    archivoVerificado(context) == null
                ) {
                    // DownloadManager conserva las restricciones de las solicitudes antiguas.
                    prefs.edit().putString("fase", "disponible").apply()
                    descargar(context, version.toString())
                } else {
                    val id = prefs.getLong("descarga_wear_id", -1)
                    val manager = context.getSystemService(DownloadManager::class.java)
                    if (manager.getUriForDownloadedFile(id) != null && !File(rutaWear).exists()) {
                        // Las versiones anteriores borraban el archivo tras enviarlo.
                        manager.remove(id)
                        prefs.edit().remove("descarga_wear_id").remove("ruta_wear").apply()
                    } else {
                        descargarWearSiVinculado(context)
                    }
                }
            } catch (error: Exception) {
                val mensaje = error.message ?: "No se pudo recuperar la descarga"
                prefs.edit().putString("error_wear", mensaje).apply()
                ActualizacionesNotificaciones.error(context, mensaje)
            }
        }
        limpiarTrasInstalar(context)
        if (actual <= version) ProcesadorDescargasActualizacion.revisarWear(context)
    }

    private fun limpiarTrasInstalar(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val pendiente = VersionSemantica.parse(prefs.getString("version", null))
        val actual = VersionSemantica.instalada(versionInstalada(context))
        if (pendiente != null && actual != null && actual >= pendiente) {
            val editor = prefs.edit()
            if (actual == pendiente && prefs.contains("descarga_wear_id")) {
                // La instalación del móvil puede terminar antes del envío al reloj.
                val idMovil = prefs.getLong("descarga_movil_id", -1)
                if (idMovil < 0 && !prefs.contains("ruta_movil")) return
                if (idMovil >= 0) context.getSystemService(DownloadManager::class.java).remove(idMovil)
                prefs.getString("ruta_movil", null)?.let { ArchivosActualizacion.borrar(File(it)) }
                editor.remove("descarga_movil_id").remove("ruta_movil")
                    .remove("movil_verificado").remove("digest_descarga_movil")
                    .putString("fase", "actualizada").remove("mensaje")
            } else {
                eliminarDescargasAnteriores(context)
                editor.clear()
            }
            editor.apply()
            ActualizacionesNotificaciones.limpiar(context)
        }
    }

    private fun descargarWearSiVinculado(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        try {
            // Solo se ejecuta en el executor de actualizaciones, nunca en el hilo de UI.
            val nodos = Tasks.await(Wearable.getNodeClient(context).connectedNodes, 3, TimeUnit.SECONDS)
            val vinculado = VinculoWear.hayReloj(nodos.isNotEmpty()) {
                val consulta = Wearable.getCapabilityClient(context).getCapability(
                    "finanzas_actualizaciones_wear", CapabilityClient.FILTER_ALL,
                )
                Tasks.await(consulta, 3, TimeUnit.SECONDS).nodes.isNotEmpty()
            }
            eliminarWear(context)
            if (vinculado) encolarWear(context)
        } catch (error: Exception) {
            Log.w("GestorActualizaciones", "No se pudo preparar la descarga Wear", error)
            prefs.edit().putString(
                "error_wear",
                "No se pudo preparar la actualización del reloj.",
            ).apply()
        }
    }

    internal fun eliminarWear(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val anterior = prefs.getLong("descarga_wear_id", -1)
        if (anterior >= 0) context.getSystemService(DownloadManager::class.java).remove(anterior)
        prefs.getString("ruta_wear", null)?.let { ArchivosActualizacion.borrar(File(it)) }
        prefs.edit().remove("descarga_wear_id").remove("ruta_wear")
            .remove("digest_descarga_wear").remove("error_wear").apply()
    }

    private fun encolarWear(context: Context) {
        val prefs = AlmacenActualizaciones.preferencias(context)
        val version = prefs.getString("version", null) ?: return
        val url = prefs.getString("url_wear", null) ?: error("Falta la URL de la actualización Wear")
        val manager = context.getSystemService(DownloadManager::class.java)
        val ruta = rutaDestino(context, version, wear = true)
        ArchivosActualizacion.borrar(ruta)
        val id = encolar(manager, context, version, url, wear = true)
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
        val instalada = VersionSemantica.instalada(versionInstalada(context)) ?: return null
        if (version <= instalada) return null
        // Las versiones anteriores solo indicaban la verificación con la fase.
        if (!prefs.getBoolean("movil_verificado", false) &&
            prefs.getString("fase", null) != "lista"
        ) return null
        return prefs.getString("ruta_movil", null)?.let(::File)?.takeIf { it.isFile }
    }

    @Suppress("DEPRECATION") // Android 9 y anteriores aún consultan la visibilidad en Descargas.
    private fun encolar(
        manager: DownloadManager,
        context: Context,
        version: String,
        url: String,
        wear: Boolean,
    ): Long {
        val solicitud = DownloadManager.Request(Uri.parse(url))
            .setTitle(if (wear) "Actualización para el reloj" else "Finanzas v$version")
            .setAllowedOverMetered(true)
            .setDestinationInExternalFilesDir(
                context,
                Environment.DIRECTORY_DOWNLOADS,
                rutaRelativa(version, wear),
            )
        if (wear) {
            // El teléfono solo transporta el APK Wear. Descargas no debe ofrecer abrirlo.
            solicitud.setMimeType("application/octet-stream")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_HIDDEN)
                .setVisibleInDownloadsUi(false)
        } else {
            solicitud.setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
        }
        return manager.enqueue(solicitud)
    }

    private fun eliminarDescargasAnteriores(context: Context) {
        val p = AlmacenActualizaciones.preferencias(context)
        eliminarWear(context)
        val id = p.getLong("descarga_movil_id", -1)
        if (id >= 0) context.getSystemService(DownloadManager::class.java).remove(id)
        p.getString("ruta_movil", null)?.let { ArchivosActualizacion.borrar(File(it)) }
    }

    private fun rutaDestino(context: Context, version: String, wear: Boolean): File =
        File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), rutaRelativa(version, wear))

    private fun rutaRelativa(version: String, wear: Boolean): String =
        if (wear) "actualizaciones_wear/finanzas-wear-v$version.bin"
        else "actualizaciones/finanzas-v$version.apk"

    @Suppress("DEPRECATION")
    private fun versionInstalada(context: Context): String =
        context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: "0.0.0"
}
