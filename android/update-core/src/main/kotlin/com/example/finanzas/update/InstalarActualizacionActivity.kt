package com.example.finanzas.update

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import androidx.core.content.FileProvider
import android.app.Activity
import java.io.File

/**
 * Puente visible hacia el instalador del sistema. Android siempre conserva la
 * última palabra y muestra su propia confirmación.
 */
class InstalarActualizacionActivity : Activity() {
    private var abrioAjustes = false
    private var lanzoInstalador = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        abrioAjustes = savedInstanceState?.getBoolean("abrio_ajustes") ?: false
        lanzoInstalador = savedInstanceState?.getBoolean("lanzo_instalador") ?: false
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("abrio_ajustes", abrioAjustes)
        outState.putBoolean("lanzo_instalador", lanzoInstalador)
        super.onSaveInstanceState(outState)
    }

    override fun onResume() {
        super.onResume()
        if (!lanzoInstalador) intentarInstalar()
    }

    private fun intentarInstalar() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            if (abrioAjustes) {
                fallarVisible(
                    "Autoriza Finanzas en Ajustes > Apps > Acceso especial > " +
                        "Instalar apps desconocidas.",
                )
                finish()
                return
            }
            abrioAjustes = true
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            )
            if (settingsIntent.resolveActivity(packageManager) == null) {
                fallarVisible(
                    "Este dispositivo no abre el permiso automáticamente. " +
                        "Autoriza Finanzas para instalar apps desconocidas desde Ajustes.",
                )
                finish()
                return
            }
            startActivity(settingsIntent)
            return
        }

        val path = intent.getStringExtra(EXTRA_RUTA)
        val file = path?.let(::File)
        if (file == null || !file.isFile) {
            fallarVisible("No se encuentra el APK verificado; vuelve a buscar la actualización")
            finish()
            return
        }
        if (!ValidadorApk.coincideConDispositivo(this, file)) {
            AlmacenActualizaciones.preferencias(this).edit().remove("movil_verificado").apply()
            fallarVisible("El APK no corresponde a este dispositivo")
            finish()
            return
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
        val install = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (install.resolveActivity(packageManager) == null) {
            fallarVisible(
                "Este dispositivo no ofrece un instalador compatible. " +
                    "Abre el APK desde Ajustes o el gestor de archivos del dispositivo.",
            )
            finish()
            return
        }
        lanzoInstalador = true
        startActivity(install)
        finish()
    }

    private fun fallarVisible(mensaje: String) {
        val version = AlmacenActualizaciones.preferencias(this)
            .getString("version", null)
        AlmacenActualizaciones.guardarEstado(
            this,
            fase = "error",
            version = version,
            mensaje = mensaje,
        )
        Toast.makeText(this, mensaje, Toast.LENGTH_LONG).show()
    }

    companion object {
        const val EXTRA_RUTA = "ruta_apk"
    }
}
