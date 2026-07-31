package com.example.finanzas

import android.app.job.JobParameters
import android.app.job.JobService

class ServicioComprobacionActualizaciones : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        // JobScheduler ya impone la periodicidad o el backoff. Forzamos la
        // consulta para que su ejecución inexacta no pueda saltarse un día por
        // adelantarse unos minutos respecto a ultima_comprobacion.
        GestorActualizaciones.comprobar(this, forzar = true) {
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true
}
