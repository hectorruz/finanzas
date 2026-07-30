package com.example.finanzas.wear

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ReceptorPaqueteActualizadoWear : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            ActualizacionesWear.limpiarSiInstalada(context)
        }
    }
}
