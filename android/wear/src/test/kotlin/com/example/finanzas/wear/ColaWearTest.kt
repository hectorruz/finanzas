package com.example.finanzas.wear

import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test

class ColaWearTest {
    @Test fun confirmacionesSimultaneas() = runBlocking {
        fun orden(id: String) = WearJson.createCommand(CommandOperation.CREATE, WearDraft(), id)
        var lista = listOf(orden("a"), orden("b"), orden("c"))
        var disco = lista
        val cola = ColaWear({ lista }, { yield(); disco = it }) { lista = it }
        coroutineScope {
            launch { cola.confirmar("a", "applied") }
            launch { cola.confirmar("b", "invalid") }
            launch { cola.confirmar("c", "retryable_error") }
            launch { cola.agregar(orden("d")) }
        }
        assertEquals(listOf("c", "d"), lista.map { it.commandId })
        assertEquals(lista, disco)
        assertFalse(cola.confirmar("a", "applied"))
    }
}
