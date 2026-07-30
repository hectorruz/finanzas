package com.example.finanzas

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
import com.example.finanzas.update.InstalarActualizacionActivity

object ActualizacionesNotificaciones {
    const val ID_ESTADO = 820_000_000
    const val ID_LISTA = 820_000_001
    const val ID_ERROR = 820_000_002
    private const val CANAL = "actualizaciones"

    fun disponible(context: Context, version: String) {
        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra(MainActivity.EXTRA_ABRIR_ACTUALIZACIONES, true)
        }
        mostrar(
            context,
            ID_ESTADO,
            "Actualización v$version disponible",
            "Se descargará automáticamente cuando haya Wi-Fi.",
            PendingIntent.getActivity(
                context,
                ID_ESTADO,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    fun lista(context: Context, version: String, path: String) {
        cancelar(context, ID_ESTADO)
        val intent = Intent(context, InstalarActualizacionActivity::class.java).apply {
            putExtra(InstalarActualizacionActivity.EXTRA_RUTA, path)
        }
        mostrar(
            context,
            ID_LISTA,
            "Finanzas v$version lista para instalar",
            "Toca para revisar y confirmar la actualización.",
            PendingIntent.getActivity(
                context,
                ID_LISTA,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    fun error(context: Context, mensaje: String) {
        mostrar(
            context,
            ID_ERROR,
            "No se pudo actualizar Finanzas",
            mensaje,
            PendingIntent.getActivity(
                context,
                ID_ERROR,
                Intent(context, MainActivity::class.java).apply {
                    putExtra(MainActivity.EXTRA_ABRIR_ACTUALIZACIONES, true)
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        )
    }

    fun limpiar(context: Context) {
        cancelar(context, ID_ESTADO)
        cancelar(context, ID_LISTA)
        cancelar(context, ID_ERROR)
    }

    private fun mostrar(
        context: Context,
        id: Int,
        titulo: String,
        texto: String,
        pendingIntent: PendingIntent,
    ) {
        crearCanal(context)
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val notification = NotificationCompat.Builder(context, CANAL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(titulo)
            .setContentText(texto)
            .setStyle(NotificationCompat.BigTextStyle().bigText(texto))
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
        NotificationManagerCompat.from(context).notify(id, notification)
    }

    private fun crearCanal(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                CANAL,
                "Actualizaciones",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Nuevas versiones de Finanzas"
            },
        )
    }

    private fun cancelar(context: Context, id: Int) =
        NotificationManagerCompat.from(context).cancel(id)
}
