package com.example.finanzas

import android.content.Intent
import android.content.SharedPreferences
import android.view.WindowManager
import com.example.finanzas.update.AlmacenActualizaciones
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth requiere FlutterFragmentActivity para mostrar el diálogo biométrico.
class MainActivity : FlutterFragmentActivity() {

    /** Acción pendiente entregada por un Quick Settings Tile (arranque en frío). */
    private var pendingAction: String? = null
    private var channel: MethodChannel? = null
    private var abrirActualizacionesPendiente = false
    private var updatesChannel: MethodChannel? = null
    private val notificarEstadoActualizacion = Runnable {
        updatesChannel?.invokeMethod("estadoCambiado", null)
    }
    private val cambiosActualizaciones = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        // SharedPreferences notifica cada clave por separado incluso si el
        // estado cambió en una sola escritura.
        window.decorView.removeCallbacks(notificarEstadoActualizacion)
        window.decorView.post(notificarEstadoActualizacion)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Capturar la acción del intent que arrancó la actividad.
        pendingAction = intent?.getStringExtra(EXTRA_QUICK_ACTION)
        abrirActualizacionesPendiente =
            intent?.getBooleanExtra(EXTRA_ABRIR_ACTUALIZACIONES, false) == true

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialAction" -> {
                        result.success(pendingAction)
                        pendingAction = null
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Puente con el lector de notificaciones de pago (Google Wallet y apps
        // personalizadas). El servicio nativo bufferiza; aquí solo se drena y se
        // consulta el permiso de acceso a notificaciones. El mismo canal lo monta
        // el engine headless que procesa los pagos con la app cerrada (ver
        // `PaymentsChannel` y `PaymentIngestEngine`).
        PaymentsChannel.register(flutterEngine.dartExecutor.binaryMessenger, this)

        // Pantalla segura (FLAG_SECURE): oculta la miniatura en recientes y
        // bloquea capturas. Debe operar sobre la ventana de ESTA actividad, por
        // eso vive aquí y no en PaymentsChannel (solo contexto) ni en el engine
        // headless. Las llamadas se ejecutan en el hilo principal (UI).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        val enabled = call.arguments as? Boolean ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        val canalActualizaciones =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATES_CHANNEL)
        canalActualizaciones.setMethodCallHandler { call, result ->
            val version = call.arguments as? String ?: ""
            when (call.method) {
                "getStatus" -> {
                    val abrir = abrirActualizacionesPendiente
                    abrirActualizacionesPendiente = false
                    responderActualizacion(result) {
                        GestorActualizaciones.estado(this) + mapOf("abrirActualizaciones" to abrir)
                    }
                }
                "checkNow" -> GestorActualizaciones.comprobar(
                    this,
                    forzar = true,
                ) { responderActualizacion(result) { GestorActualizaciones.estado(this) } }
                "download" -> responderActualizacion(result) {
                    GestorActualizaciones.descargar(this, version)
                    GestorActualizaciones.estado(this)
                }
                "remindLater" -> responderActualizacion(result) {
                    GestorActualizaciones.posponer(this, version)
                    GestorActualizaciones.estado(this)
                }
                "installPending" -> responderActualizacion(result) {
                    GestorActualizaciones.abrirPendiente(this, version)
                }
                else -> result.notImplemented()
            }
        }
        updatesChannel = canalActualizaciones

        AlmacenActualizaciones.preferencias(this)
            .registerOnSharedPreferenceChangeListener(cambiosActualizaciones)
        ProgramadorActualizaciones.programar(this)
        GestorActualizaciones.executor.execute { GestorActualizaciones.limpiarTrasInstalar(this) }
    }

    private fun responderActualizacion(result: MethodChannel.Result, accion: () -> Any?) {
        GestorActualizaciones.executor.execute {
            try {
                val valor = accion()
                runOnUiThread { result.success(valor) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("actualizacion", error.message ?: "No se pudo actualizar", null)
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        AlmacenActualizaciones.preferencias(this)
            .unregisterOnSharedPreferenceChangeListener(cambiosActualizaciones)
        window.decorView.removeCallbacks(notificarEstadoActualizacion)
        updatesChannel?.setMethodCallHandler(null)
        updatesChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onResume() {
        super.onResume()
        // Complementa el trabajo diario del sistema: si Android lo retrasó por
        // ahorro de batería, volver a la app consulta en cuanto vence la
        // cadencia sin repetir peticiones durante el mismo día.
        GestorActualizaciones.comprobar(this, forzar = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = intent.getStringExtra(EXTRA_QUICK_ACTION)
        if (action != null) {
            // La app ya corre: entregar la acción directamente a Flutter.
            val ch = channel
            if (ch != null) {
                ch.invokeMethod("onQuickAction", action)
            } else {
                pendingAction = action
            }
        }
        if (intent.getBooleanExtra(EXTRA_ABRIR_ACTUALIZACIONES, false)) {
            abrirActualizacionesPendiente = true
            notificarEstadoActualizacion.run()
        }
    }

    companion object {
        const val CHANNEL = "com.example.finanzas/quick_tile"
        const val SECURE_CHANNEL = "com.example.finanzas/secure_screen"
        const val UPDATES_CHANNEL = "com.example.finanzas/updates"
        const val EXTRA_QUICK_ACTION = "quick_action"
        const val EXTRA_ABRIR_ACTUALIZACIONES = "abrir_actualizaciones"
    }
}
