package com.example.finanzas

import java.util.UUID
import org.json.JSONArray

/** Asigna una identidad persistente también a las capturas de versiones anteriores. */
internal fun pendientesTrasAcuse(datos: String, confirmar: String?): String {
    val cola = JSONArray(datos)
    val pendientes = JSONArray()
    for (i in 0 until cola.length()) {
        val aviso = cola.getJSONObject(i)
        if (aviso.optString("id").isBlank()) aviso.put("id", UUID.randomUUID().toString())
        if (aviso.getString("id") != confirmar) pendientes.put(aviso)
    }
    return pendientes.toString()
}
