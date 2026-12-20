package com.example.finanzas.wear

import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** El acuse y el alta comparten el bloqueo hasta publicar la lista persistida. */
internal class ColaWear(
    private val leer: () -> List<PendingCommand>,
    private val guardar: suspend (List<PendingCommand>) -> Unit,
    private val publicar: (List<PendingCommand>) -> Unit,
) {
    private val mutex = Mutex()

    suspend fun agregar(orden: PendingCommand) = mutex.withLock {
        actualizar(leer() + orden)
    }

    suspend fun confirmar(id: String, estado: String): Boolean = mutex.withLock {
        val pendientes = leer()
        if (pendientes.none { it.commandId == id }) return@withLock false
        if (estado != "retryable_error") actualizar(pendientes.filterNot { it.commandId == id })
        true
    }

    private suspend fun actualizar(lista: List<PendingCommand>) {
        guardar(lista)
        publicar(lista)
    }
}
