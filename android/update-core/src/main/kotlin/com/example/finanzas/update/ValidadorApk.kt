package com.example.finanzas.update

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

data class ResultadoValidacion(val valido: Boolean, val mensaje: String)

internal data class MetadatosApk(
    val paquete: String,
    val version: String,
    val versionCode: Long,
    val requiereWatch: Boolean,
    val firmas: Set<String>,
)

/**
 * Verifica el binario antes de delegar en PackageInstaller. El instalador del
 * sistema vuelve a comprobar la firma, pero hacerlo aquí evita ofrecer un APK
 * equivocado, corrupto o reproducido desde una release anterior.
 */
object ValidadorApk {
    private const val FEATURE_WATCH = "android.hardware.type.watch"

    fun coincideConDispositivo(context: Context, archivo: File): Boolean {
        val gestor = context.packageManager
        val apk = gestor.getPackageArchiveInfo(archivo.absolutePath, PackageManager.GET_CONFIGURATIONS)
            ?: return false
        return apk.packageName == context.packageName &&
            requiereWatch(apk) == gestor.hasSystemFeature(FEATURE_WATCH)
    }

    @Suppress("DEPRECATION")
    fun validar(
        context: Context,
        archivo: File,
        versionEsperada: VersionSemantica,
        digestEsperado: String,
        paraWear: Boolean,
    ): ResultadoValidacion {
        if (!archivo.isFile) return error("El APK descargado no existe")
        val digestReal = sha256(archivo)
        val esperado = digestEsperado.removePrefix("sha256:").lowercase()
        if (digestReal != esperado) return error("El hash SHA-256 no coincide")

        val signatureFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val flags = signatureFlag or
            PackageManager.GET_CONFIGURATIONS
        val archive = context.packageManager.getPackageArchiveInfo(
            archivo.absolutePath,
            flags,
        ) ?: return error("Android no reconoce el archivo como APK")
        val instalada = context.packageManager.getPackageInfo(context.packageName, flags)
        return validarMetadatos(
            instalada = metadatos(instalada),
            descargada = metadatos(archive),
            versionEsperada = versionEsperada,
            paraWear = paraWear,
        )
    }

    internal fun validarMetadatos(
        instalada: MetadatosApk,
        descargada: MetadatosApk,
        versionEsperada: VersionSemantica,
        paraWear: Boolean,
    ): ResultadoValidacion {
        if (descargada.paquete != instalada.paquete) {
            return error("El APK pertenece a otro paquete")
        }
        if (descargada.version != versionEsperada.toString()) {
            return error("La versión interna del APK no coincide")
        }
        if (descargada.requiereWatch != paraWear) {
            return error(
                if (paraWear) "El APK no está dirigido a Wear OS"
                else "Se recibió el APK del reloj en el móvil",
            )
        }
        if (instalada.firmas.isEmpty() || descargada.firmas != instalada.firmas) {
            return error("La firma del APK no coincide con la instalación")
        }
        // En el móvil se valida el envío Wear aunque ya se haya instalado la
        // misma release. El receptor del reloj compara su propio versionCode.
        val envioAlReloj = paraWear && !instalada.requiereWatch
        if (!envioAlReloj && descargada.versionCode <= instalada.versionCode) {
            return error("El versionCode del APK no es posterior al instalado")
        }
        val actual = VersionSemantica.instalada(instalada.version)
            ?: return error("La versión instalada no es válida")
        if (versionEsperada < actual || (versionEsperada == actual && !envioAlReloj)) {
            return error("La actualización no es posterior a la instalada")
        }
        return ResultadoValidacion(true, "APK verificado")
    }

    internal fun sha256(file: File): String =
        file.inputStream().use { input ->
            val digest = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
            digest.digest().joinToString("") { "%02x".format(it) }
        }

    private fun sha256(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it) }

    private fun error(message: String) = ResultadoValidacion(false, message)

    @Suppress("DEPRECATION")
    private fun metadatos(info: PackageInfo): MetadatosApk =
        MetadatosApk(
            paquete = info.packageName,
            version = info.versionName.orEmpty(),
            versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                info.versionCode.toLong()
            },
            requiereWatch = requiereWatch(info),
            firmas = firmas(info),
        )

    private fun requiereWatch(info: PackageInfo): Boolean = info.reqFeatures.orEmpty().any {
        it.name == FEATURE_WATCH &&
            it.flags and android.content.pm.FeatureInfo.FLAG_REQUIRED != 0
    }

    @Suppress("DEPRECATION")
    private fun firmas(info: PackageInfo): Set<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners.orEmpty()
                .map { sha256(it.toByteArray()) }
                .toSet()
        } else {
            info.signatures.orEmpty()
                .map { sha256(it.toByteArray()) }
                .toSet()
        }
}
