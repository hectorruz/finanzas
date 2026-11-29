package com.example.finanzas

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class ReceptorArranqueActualizaciones : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val pendiente = goAsync()
            GestorActualizaciones.executor.execute {
                try {
                    GestorActualizaciones.recuperarAlArrancar(context)
                } finally {
                    pendiente.finish()
                }
            }
        }
        ProgramadorActualizaciones.programar(context)
    }
}
