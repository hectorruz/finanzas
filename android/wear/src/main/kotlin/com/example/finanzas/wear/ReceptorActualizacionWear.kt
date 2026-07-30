package com.example.finanzas.wear

import android.util.Log
import com.example.finanzas.update.ValidadorApk
import com.example.finanzas.update.VersionSemantica
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.tasks.await
import java.io.File

/**
 * Copia el Asset a almacenamiento privado antes de borrar el DataItem. Así el
 * instalador sigue disponible aunque el reloj o el teléfono se desconecten.
 */
class ReceptorActualizacionWear : WearableListenerService() {
    override fun onDataChanged(events: DataEventBuffer) {
        val frozen = events
            .filter {
                it.type == DataEvent.TYPE_CHANGED &&
                    it.dataItem.uri.path?.startsWith(PATH_PREFIX) == true
            }
            .map { it.dataItem.freeze() }
        if (frozen.isEmpty()) return
        runBlocking(Dispatchers.IO) {
            for (item in frozen) {
                try {
                    val map = DataMapItem.fromDataItem(item).dataMap
                    val version = VersionSemantica.parse(map.getString("version"))
                        ?: throw IllegalArgumentException("Versión Wear inválida")
                    val digest = map.getString("digest")
                        ?: throw IllegalArgumentException("Falta el digest del APK Wear")
                    val name = map.getString("nombre")
                        ?: throw IllegalArgumentException("Falta el nombre del APK Wear")
                    if (name != "finanzas-wear-v$version.apk") {
                        throw IllegalArgumentException("Nombre del APK Wear incoherente")
                    }
                    val asset = map.getAsset("apk")
                        ?: throw IllegalArgumentException("Falta el APK Wear")
                    val result = Wearable.getDataClient(this@ReceptorActualizacionWear)
                        .getFdForAsset(asset)
                        .await()
                        ?: throw IllegalStateException("No se pudo abrir el Asset Wear")
                    val dir = File(filesDir, "actualizaciones").apply { mkdirs() }
                    val file = File(dir, name)
                    result.inputStream.use { input ->
                        file.outputStream().use { output -> input.copyTo(output) }
                    }
                    val validation = ValidadorApk.validar(
                        this@ReceptorActualizacionWear,
                        file,
                        version,
                        digest,
                        paraWear = true,
                    )
                    if (!validation.valido) {
                        file.delete()
                        throw IllegalStateException(validation.mensaje)
                    }
                    ActualizacionesWear.lista(
                        this@ReceptorActualizacionWear,
                        version.toString(),
                        file,
                    )
                } catch (error: Exception) {
                    Log.e(TAG, "falló la actualización Wear", error)
                    ActualizacionesWear.error(
                        this@ReceptorActualizacionWear,
                        error.message ?: "Fallo desconocido en el reloj",
                    )
                } finally {
                    Wearable.getDataClient(this@ReceptorActualizacionWear)
                        .deleteDataItems(item.uri)
                        .await()
                }
            }
        }
    }

    companion object {
        private const val TAG = "FinanzasWearUpdate"
        private const val PATH_PREFIX = "/finanzas/wear/v1/updates/"
    }
}
