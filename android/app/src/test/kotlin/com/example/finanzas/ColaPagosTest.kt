package com.example.finanzas

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

class ColaPagosTest {
    @Test fun acuseRepetidoConservaAltasPosteriores() {
        val inicial = pendientesTrasAcuse("[{}]", null)
        val cola = JSONArray(inicial)
        val id = cola.getJSONObject(0).getString("id")
        assertEquals(inicial, pendientesTrasAcuse(inicial, null))
        cola.put(JSONObject().put("id", "nueva"))
        val resto = pendientesTrasAcuse(cola.toString(), id)
        assertEquals(resto, pendientesTrasAcuse(resto, id))
        assertEquals("nueva", JSONArray(resto).getJSONObject(0).getString("id"))
        assertEquals(1, JSONArray(resto).length())
    }
}
