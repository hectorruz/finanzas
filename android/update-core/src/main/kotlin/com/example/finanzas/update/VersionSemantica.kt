package com.example.finanzas.update

/**
 * Versión estable SemVer que usa la aplicación. No acepta sufijos de
 * pre-release: las actualizaciones automáticas solo consumen releases finales.
 */
data class VersionSemantica(
    val mayor: Int,
    val menor: Int,
    val parche: Int,
) : Comparable<VersionSemantica> {
    override fun compareTo(other: VersionSemantica): Int =
        compareValuesBy(this, other, VersionSemantica::mayor,
            VersionSemantica::menor, VersionSemantica::parche)

    override fun toString(): String = "$mayor.$menor.$parche"

    companion object {
        private val patron =
            Regex("""^(?:v)?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$""")

        fun parse(raw: String?): VersionSemantica? {
            val match = patron.matchEntire(raw?.trim().orEmpty()) ?: return null
            return VersionSemantica(
                match.groupValues[1].toIntOrNull() ?: return null,
                match.groupValues[2].toIntOrNull() ?: return null,
                match.groupValues[3].toIntOrNull() ?: return null,
            )
        }
    }
}
