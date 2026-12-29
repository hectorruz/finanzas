package com.example.finanzas.update

/** Solo la versión instalada puede ser una beta. Las descargas son estables. */
data class VersionSemantica(
    val mayor: Int,
    val menor: Int,
    val parche: Int,
    val beta: Int? = null,
) : Comparable<VersionSemantica> {
    override fun compareTo(other: VersionSemantica): Int =
        compareValuesBy(this, other, VersionSemantica::mayor,
            VersionSemantica::menor, VersionSemantica::parche,
            { it.beta == null }, VersionSemantica::beta)

    override fun toString(): String =
        "$mayor.$menor.$parche" + (beta?.let { "-beta.$it" } ?: "")

    companion object {
        private val patronBeta = Regex("""^(\d+\.\d+\.\d+)-beta\.([1-9]\d*)$""")

        fun instalada(raw: String?): VersionSemantica? {
            val partes = patronBeta.matchEntire(raw?.trim().orEmpty()) ?: return parse(raw)
            val numero = partes.groupValues[2].toIntOrNull() ?: return null
            return parse(partes.groupValues[1])?.copy(beta = numero)
        }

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
