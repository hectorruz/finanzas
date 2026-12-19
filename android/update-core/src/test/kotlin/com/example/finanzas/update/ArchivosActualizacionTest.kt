package com.example.finanzas.update

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ArchivosActualizacionTest {
    @get:Rule val carpeta = TemporaryFolder()
    private val instalada = VersionSemantica(1, 10, 0)

    @Test
    fun `sin nodos ni capacidad no hay descarga Wear`() {
        assertFalse(VinculoWear.hayReloj(false) { false })
        assertTrue(VinculoWear.hayReloj(false) { true })
        assertTrue(VinculoWear.hayReloj(true) { error("Ya hay un reloj conectado") })
    }

    @Test
    fun `el móvil borra instaladores antiguos y conserva el envío actual y la siguiente versión`() {
        val borrar = listOf("finanzas-v1.9.9.apk", "finanzas-v1.10.0.apk",
            "finanzas-wear-v1.9.9.bin", "finanzas-wear-v1.9.9.apk")
        val conservar = listOf("finanzas-v1.11.0.apk", "finanzas-wear-v1.10.0.bin",
            "otra.apk", "finanzas-v1.9.9.apk.bak", "finanzas-v01.0.0.apk")
        val antiguos = borrar.map { carpeta.newFile(it) }
        val otros = conservar.map { carpeta.newFile(it) }
        val envio = otros.single { it.extension == "bin" }
        ArchivosActualizacion.limpiar(carpeta.root, instalada, enReloj = false, conservar = envio.absolutePath)
        assertTrue(antiguos.none { it.exists() })
        assertTrue(otros.all { it.exists() })
        ArchivosActualizacion.limpiar(carpeta.root, instalada, enReloj = false)
        assertFalse(envio.exists())
    }

    @Test
    fun `el reloj solo borra sus propios APK hasta la versión instalada`() {
        fun caducado(nombre: String) = ArchivosActualizacion.caducado(nombre, instalada, enReloj = true)
        assertTrue(caducado("finanzas-wear-v1.10.0.apk"))
        assertTrue(caducado("finanzas-wear-v1.9.0.apk"))
        assertFalse(caducado("finanzas-wear-v1.11.0.apk"))
        assertFalse(caducado("finanzas-v1.9.0.apk"))
    }
}
