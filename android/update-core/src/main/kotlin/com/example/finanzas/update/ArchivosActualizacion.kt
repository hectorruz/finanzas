package com.example.finanzas.update

import android.util.Log
import java.io.File

/** Solo reconoce los nombres del actualizador dentro de sus directorios propios. */
object ArchivosActualizacion {
    private val patron = Regex("""finanzas(-wear)?-v(\d+\.\d+\.\d+)\.(apk|bin)""")

    fun caducado(nombre: String, instalada: VersionSemantica, enReloj: Boolean): Boolean {
        val (wear, numero, extension) = patron.matchEntire(nombre)?.destructured ?: return false
        val version = VersionSemantica.parse(numero) ?: return false
        if (enReloj) return wear.isNotEmpty() && extension == "apk" && version <= instalada
        return (wear.isNotEmpty() || extension == "apk") && version <= instalada
    }

    fun limpiar(
        directorio: File,
        instalada: VersionSemantica,
        enReloj: Boolean,
        conservar: String? = null,
    ) {
        if (!directorio.exists()) return
        val archivos = directorio.listFiles()
        if (archivos == null) {
            Log.w("Actualizaciones", "No se pudo revisar el directorio de actualizaciones")
            return
        }
        for (archivo in archivos) {
            // La instalación del móvil puede terminar antes de publicar el Asset del reloj.
            if (archivo.absolutePath == conservar) continue
            if (archivo.isFile && caducado(archivo.name, instalada, enReloj)) borrar(archivo)
        }
    }

    fun borrar(archivo: File) {
        if (!archivo.delete() && archivo.exists()) {
            Log.w("Actualizaciones", "No se pudo eliminar ${archivo.name}. Se reintentará al iniciar.")
        }
    }
}
