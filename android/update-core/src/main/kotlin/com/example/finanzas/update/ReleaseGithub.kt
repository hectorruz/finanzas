package com.example.finanzas.update

import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL

data class ActivoRelease(
    val nombre: String,
    val urlDescarga: String,
    val digest: String?,
    val tamano: Long,
)

data class ReleaseGithub(
    val tag: String,
    val borrador: Boolean,
    val preliminar: Boolean,
    val activos: List<ActivoRelease>,
    val notas: String = "",
)

data class ActualizacionRelease(
    val version: VersionSemantica,
    val movil: ActivoRelease,
    val wear: ActivoRelease,
    val notas: String,
)

/** Selección pura y determinista del contrato publicado por CI. */
object SelectorRelease {
    fun seleccionar(releases: List<ReleaseGithub>): ActualizacionRelease? =
        releases.asSequence()
            .filterNot { it.borrador || it.preliminar }
            .mapNotNull { release ->
                val version = VersionSemantica.parse(release.tag) ?: return@mapNotNull null
                val movil = release.activos.singleOrNull {
                    it.nombre == "finanzas-v$version.apk" && digestValido(it.digest)
                } ?: return@mapNotNull null
                val wear = release.activos.singleOrNull {
                    it.nombre == "finanzas-wear-v$version.apk" && digestValido(it.digest)
                } ?: return@mapNotNull null
                ActualizacionRelease(version, movil, wear, release.notas)
            }
            .maxByOrNull { it.version }

    private fun digestValido(raw: String?): Boolean =
        raw?.matches(Regex("""sha256:[0-9a-fA-F]{64}""")) == true
}

/**
 * Cliente mínimo de la API pública de GitHub. No lleva token dentro de la APK:
 * el repositorio y sus releases son públicos.
 */
object ClienteReleasesGithub {
    private const val ENDPOINT =
        "https://api.github.com/repos/hectorruz/finanzas/releases?per_page=100"

    fun obtener(): List<ReleaseGithub> {
        val connection = URL(ENDPOINT).openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 20_000
        connection.setRequestProperty("Accept", "application/vnd.github+json")
        connection.setRequestProperty("X-GitHub-Api-Version", "2022-11-28")
        connection.setRequestProperty("User-Agent", "finanzas-android-updater")
        try {
            val code = connection.responseCode
            if (code !in 200..299) {
                throw IllegalStateException("GitHub respondió HTTP $code")
            }
            val body = connection.inputStream.bufferedReader().use { it.readText() }
            return parsear(body)
        } finally {
            connection.disconnect()
        }
    }

    internal fun parsear(body: String): List<ReleaseGithub> {
        val root = JSONArray(body)
        return buildList {
            for (index in 0 until root.length()) {
                val item = root.getJSONObject(index)
                val assets = item.optJSONArray("assets") ?: JSONArray()
                add(
                    ReleaseGithub(
                        tag = item.optString("tag_name"),
                        borrador = item.optBoolean("draft"),
                        preliminar = item.optBoolean("prerelease"),
                        notas = if (item.isNull("body")) "" else item.optString("body").trim(),
                        activos = buildList {
                            for (assetIndex in 0 until assets.length()) {
                                val asset = assets.getJSONObject(assetIndex)
                                add(
                                    ActivoRelease(
                                        nombre = asset.optString("name"),
                                        urlDescarga = asset.optString("browser_download_url"),
                                        digest = asset.optString("digest")
                                            .takeIf { it.isNotBlank() && it != "null" },
                                        tamano = asset.optLong("size"),
                                    ),
                                )
                            }
                        },
                    ),
                )
            }
        }
    }
}
