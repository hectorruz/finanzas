/// Usa los componentes de la fecha en su zona original.
DateTime inicioDia(DateTime fecha) => desplazarDias(fecha, 0);

DateTime desplazarDias(DateTime fecha, int dias) => fecha.isUtc
    ? DateTime.utc(fecha.year, fecha.month, fecha.day + dias)
    : DateTime(fecha.year, fecha.month, fecha.day + dias);

/// Compara fechas de calendario aunque entre ambas cambie el huso horario.
int diasEntre(DateTime desde, DateTime hasta) =>
    DateTime.utc(hasta.year, hasta.month, hasta.day)
        .difference(DateTime.utc(desde.year, desde.month, desde.day))
        .inDays;

DateTime finDia(DateTime fecha) =>
    desplazarDias(fecha, 1).subtract(const Duration(microseconds: 1));

({DateTime desde, DateTime hastaExclusivo}) periodoAnterior(
  DateTime desde,
  DateTime hasta,
) =>
    (
      desde: desplazarDias(desde, -(diasEntre(desde, hasta) + 1)),
      hastaExclusivo: inicioDia(desde),
    );
