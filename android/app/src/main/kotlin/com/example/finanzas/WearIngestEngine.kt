package com.example.finanzas

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.wearable.PutDataRequest
import com.google.android.gms.wearable.Wearable
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Engine Flutter sin interfaz para procesar la cola Wear contra Isar.
 *
 * Es deliberadamente independiente del engine de pagos: ambos pueden coincidir
 * y Isar soporta varios isolates dentro del mismo proceso.
 */
object WearIngestEngine {
    private const val TAG = "FinanzasWear"
    private const val DEBOUNCE_MS = 250L
    private const val TIMEOUT_MS = 60_000L

    private val handler = Handler(Looper.getMainLooper())
    private var appContext: Context? = null
    private var engine: FlutterEngine? = null
    private var running = false
    private var rerun = false

    private val startRunnable = Runnable { start() }
    private val timeoutRunnable = Runnable {
        Log.e(TAG, "timeout del engine Wear; la cola queda pendiente")
        finish()
    }

    fun trigger(context: Context) {
        handler.post {
            appContext = context.applicationContext
            if (running) {
                rerun = true
                return@post
            }
            handler.removeCallbacks(startRunnable)
            handler.postDelayed(startRunnable, DEBOUNCE_MS)
        }
    }

    private fun start() {
        if (running) return
        val context = appContext ?: return
        running = true
        rerun = false
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(context)
        loader.ensureInitializationCompleteAsync(context, null, handler) {
            if (!running) return@ensureInitializationCompleteAsync
            try {
                launch(context, loader.findAppBundlePath())
            } catch (e: Exception) {
                Log.e(TAG, "no se pudo arrancar el engine Wear", e)
                finish()
            }
        }
    }

    private fun launch(context: Context, bundlePath: String) {
        val flutterEngine = FlutterEngine(context)
        engine = flutterEngine
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WearProtocol.CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pendingCommands" -> result.success(
                    WearCommandBuffer.all(context).map { it.payload },
                )

                "finished" -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?>
                    result.success(null)
                    handleFinished(context, args)
                    finish()
                }

                else -> result.notImplemented()
            }
        }

        handler.postDelayed(timeoutRunnable, TIMEOUT_MS)
        flutterEngine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(bundlePath, WearProtocol.ENTRYPOINT),
        )
        Log.d(TAG, "engine headless arrancado (${WearProtocol.ENTRYPOINT})")
    }

    private fun handleFinished(context: Context, args: Map<String, Any?>?) {
        val fatal = args?.get("fatalError") as? String
        if (fatal != null) {
            Log.e(TAG, "el procesamiento Dart falló: $fatal")
            WearCommandBuffer.all(context).forEach { pending ->
                publishResult(
                    context,
                    pending,
                    mapOf(
                        "version" to WearProtocol.VERSION,
                        "commandId" to pending.commandId,
                        "transactionUuid" to "",
                        "status" to "retryable_error",
                        "message" to "No se pudo acceder a los datos; se reintentará",
                    ),
                    removeWhenPublished = false,
                )
            }
            return
        }

        @Suppress("UNCHECKED_CAST")
        val snapshot = args?.get("snapshot") as? Map<String, Any?>
        if (snapshot != null) {
            publishJson(context, WearProtocol.SNAPSHOT_PATH, snapshot)
        } else {
            Log.e(TAG, "Dart terminó sin snapshot Wear")
        }

        @Suppress("UNCHECKED_CAST")
        val results = args?.get("results") as? List<Map<String, Any?>> ?: emptyList()
        val pendingById = WearCommandBuffer.all(context).associateBy { it.commandId }
        results.forEach { commandResult ->
            val commandId = commandResult["commandId"] as? String ?: ""
            val pending = pendingById[commandId]
            if (pending == null) {
                Log.e(TAG, "resultado Wear sin comando pendiente: $commandId")
                return@forEach
            }
            val retryable = commandResult["status"] == "retryable_error"
            publishResult(
                context,
                pending,
                commandResult,
                removeWhenPublished = !retryable,
            )
        }
    }

    private fun publishResult(
        context: Context,
        pending: WearCommandBuffer.Pending,
        value: Map<String, Any?>,
        removeWhenPublished: Boolean,
    ) {
        val request = PutDataRequest
            .create(WearProtocol.RESULT_PREFIX + pending.commandId)
            .setData(JSONObject(value).toString().toByteArray(Charsets.UTF_8))
            .setUrgent()
        Wearable.getDataClient(context).putDataItem(request)
            .addOnSuccessListener {
                if (!removeWhenPublished) return@addOnSuccessListener
                Wearable.getDataClient(context)
                    .deleteDataItems(Uri.parse(pending.uri))
                    .addOnSuccessListener {
                        WearCommandBuffer.remove(context, pending.commandId)
                    }
                    .addOnFailureListener { error ->
                        Log.e(TAG, "resultado publicado pero no se borró el comando", error)
                    }
            }
            .addOnFailureListener { error ->
                Log.e(TAG, "no se pudo publicar el resultado ${pending.commandId}", error)
            }
    }

    private fun publishJson(
        context: Context,
        path: String,
        value: Map<String, Any?>,
    ) {
        val json = mapToJson(value).toString()
        val request = PutDataRequest
            .create(path)
            .setData(json.toByteArray(Charsets.UTF_8))
            .setUrgent()
        Wearable.getDataClient(context).putDataItem(request)
            .addOnFailureListener { error ->
                Log.e(TAG, "no se pudo publicar $path", error)
            }
    }

    private fun mapToJson(value: Map<String, Any?>): JSONObject {
        val result = JSONObject()
        value.forEach { (key, item) -> result.put(key, jsonValue(item)) }
        return result
    }

    private fun jsonValue(value: Any?): Any? = when (value) {
        null -> JSONObject.NULL
        is Map<*, *> -> {
            val mapped = value.entries.associate { it.key.toString() to it.value }
            mapToJson(mapped)
        }
        is List<*> -> JSONArray().apply { value.forEach { put(jsonValue(it)) } }
        else -> value
    }

    private fun finish() {
        handler.removeCallbacks(timeoutRunnable)
        engine?.destroy()
        engine = null
        running = false
        val runAgain = rerun
        rerun = false
        if (runAgain) handler.postDelayed(startRunnable, DEBOUNCE_MS)
    }
}
