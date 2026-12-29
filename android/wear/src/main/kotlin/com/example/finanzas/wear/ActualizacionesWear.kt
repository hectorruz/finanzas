package com.example.finanzas.wear

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.example.finanzas.update.AlmacenActualizaciones
import com.example.finanzas.update.ArchivosActualizacion
import com.example.finanzas.update.InstalarActualizacionActivity
import com.example.finanzas.update.VersionSemantica
import java.io.File

object ActualizacionesWear {
    private const val CANAL = "actualizaciones_wear"
    private const val ID_LISTA = 820_000_001
    private const val ID_ERROR = 820_000_002

    fun lista(context: Context, version: String, file: File) {
        AlmacenActualizaciones.preferencias(context).edit()
            .putString("fase", "lista")
            .putString("version", version)
            .putString("mensaje", "Actualización v$version lista para instalar")
            .putString("ruta_movil", file.absolutePath)
            .apply()
        val intent = Intent(context, InstalarActualizacionActivity::class.java).apply {
            putExtra(InstalarActualizacionActivity.EXTRA_RUTA, file.absolutePath)
        }
        mostrar(
            context,
            ID_LISTA,
            "Finanzas v$version para el reloj",
            "Toca para confirmar la actualización.",
            PendingIntent.getActivity(
                context,
                ID_LISTA,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    fun error(context: Context, mensaje: String) {
        AlmacenActualizaciones.guardarEstado(context, "error", mensaje = mensaje)
        mostrar(
            context,
            ID_ERROR,
            "No se pudo actualizar Finanzas",
            mensaje,
            PendingIntent.getActivity(
                context,
                ID_ERROR,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    fun mensajePendiente(context: Context): String? {
        val p = AlmacenActualizaciones.preferencias(context)
        return if (p.getString("fase", null) == "lista") {
            p.getString("mensaje", null)
        } else {
            p.getString("mensaje", null).takeIf {
                p.getString("fase", null) == "error"
            }
        }
    }

    fun limpiarSiInstalada(context: Context) {
        val p = AlmacenActualizaciones.preferencias(context)
        @Suppress("DEPRECATION")
        val actual = VersionSemantica.instalada(
            context.packageManager.getPackageInfo(context.packageName, 0).versionName,
        ) ?: return
        ArchivosActualizacion.limpiar(File(context.filesDir, "actualizaciones"), actual, enReloj = true)
        val pendiente = VersionSemantica.parse(p.getString("version", null)) ?: return
        if (actual >= pendiente) {
            p.edit().clear().apply()
            NotificationManagerCompat.from(context).cancel(ID_LISTA)
            NotificationManagerCompat.from(context).cancel(ID_ERROR)
        }
    }

    private fun mostrar(
        context: Context,
        id: Int,
        titulo: String,
        texto: String,
        intent: PendingIntent,
    ) {
        crearCanal(context)
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        NotificationManagerCompat.from(context).notify(
            id,
            NotificationCompat.Builder(context, CANAL)
                .setSmallIcon(R.drawable.ic_launcher_wear)
                .setContentTitle(titulo)
                .setContentText(texto)
                .setStyle(NotificationCompat.BigTextStyle().bigText(texto))
                .setContentIntent(intent)
                .setAutoCancel(true)
                .build(),
        )
    }

    private fun crearCanal(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        context.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(
                NotificationChannel(
                    CANAL,
                    "Actualizaciones",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
    }
}
