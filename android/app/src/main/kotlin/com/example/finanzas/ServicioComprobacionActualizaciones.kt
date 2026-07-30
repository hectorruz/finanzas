package com.example.finanzas

import android.app.job.JobParameters
import android.app.job.JobService

class ServicioComprobacionActualizaciones : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        GestorActualizaciones.comprobar(this, manual = false) {
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true
}
