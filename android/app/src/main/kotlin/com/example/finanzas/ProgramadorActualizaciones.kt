package com.example.finanzas

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context

object ProgramadorActualizaciones {
    private const val JOB_PERIODICO = 820_001
    private const val JOB_REINTENTO = 820_002
    private const val DIA = 24L * 60 * 60 * 1000

    fun programar(context: Context) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        val job = JobInfo.Builder(
            JOB_PERIODICO,
            ComponentName(context, ServicioComprobacionActualizaciones::class.java),
        )
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPersisted(true)
            .setPeriodic(DIA)
            .build()
        scheduler.schedule(job)
    }

    fun programarReintento(context: Context, demoraMs: Long) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        scheduler.schedule(
            JobInfo.Builder(
                JOB_REINTENTO,
                ComponentName(context, ServicioComprobacionActualizaciones::class.java),
            )
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setMinimumLatency(demoraMs)
                .setOverrideDeadline(demoraMs + 60 * 60 * 1000)
                .build(),
        )
    }
}
