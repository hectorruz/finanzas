import 'package:intl/intl.dart';

/// Value object que representa una cantidad monetaria como un número entero de
/// **céntimos** (o, en general, la unidad menor de la divisa).
///
/// Almacenar y operar con enteros evita por completo los errores de coma
/// flotante típicos de `double` (p. ej. `0.1 + 0.2 != 0.3`).
class Money implements Comparable<Money> {
  /// Cantidad en céntimos. 1234 == 12,34 €.
  final int cents;

  /// Código ISO de la divisa (por defecto EUR).
  final String currency;

  const Money(this.cents, {this.currency = 'EUR'});

  const Money.zero({this.currency = 'EUR'}) : cents = 0;

  /// Crea [Money] a partir de un valor decimal (p. ej. `12.34`).
  ///
  /// Se redondea al céntimo más cercano. Útil para resultados de cálculos
  /// externos (cotizaciones, conversiones de divisa) que llegan como `double`.
  factory Money.fromDouble(double amount, {String currency = 'EUR'}) {
    return Money((amount * 100).round(), currency: currency);
  }

  /// El mayor entero exacto común a Dart nativo, JavaScript y Wear.
  static const maxCents = 9007199254740991;
  static const ayudaImporte = 'Usa 1234 o 12,34. Máximo dos decimales.';

  // Si hay miles se exige el separador decimal opuesto. Así "1.234"
  // no cambia de significado según el idioma del dispositivo.
  static final _importe = RegExp(
    r'^(?:[0-9]+(?:[.,][0-9]{1,2})?|[0-9]{1,3}(?: [0-9]{3})+[.,][0-9]{1,2}|[0-9]{1,3}(?:\.[0-9]{3})+,[0-9]{1,2}|[0-9]{1,3}(?:,[0-9]{3})+\.[0-9]{1,2})$',
  );

  static int? parseToCents(String input) {
    var texto = input.trim();
    final negativo = texto.startsWith('-');
    if (negativo) texto = texto.substring(1).trimLeft();
    if (texto.startsWith('€')) {
      texto = texto.substring(1).trimLeft();
    } else if (texto.endsWith('€')) {
      texto = texto.substring(0, texto.length - 1).trimRight();
    }
    if (!_importe.hasMatch(texto)) return null;
    final coma = texto.lastIndexOf(RegExp('[.,]'));
    final unidades = coma < 0
        ? texto
        : texto.substring(0, coma).replaceAll(RegExp('[., ]'), '');
    final fraccion =
        coma < 0 ? '00' : texto.substring(coma + 1).padRight(2, '0');
    final digitos = '$unidades$fraccion'.replaceFirst(RegExp('^0+'), '');
    if (digitos.isEmpty) return 0;
    if (digitos.length > 16) return null;
    final valor = int.tryParse(digitos);
    if (valor == null || valor > maxCents) return null;
    return negativo ? -valor : valor;
  }

  /// Texto editable sin conversión intermedia a coma flotante.
  static String paraEditar(int centimos) {
    final digitos = centimos.toString().replaceFirst('-', '').padLeft(3, '0');
    final corte = digitos.length - 2;
    return '${centimos < 0 ? '-' : ''}${digitos.substring(0, corte)},${digitos.substring(corte)}';
  }

  static String? validarEntrada(String? texto,
      {bool opcional = false, bool negativos = false}) {
    if (opcional && (texto ?? '').trim().isEmpty) return null;
    final valor = parseToCents(texto ?? '');
    if (valor == null) return ayudaImporte;
    if (!negativos && valor < 0) return 'El importe no admite negativos.';
    if (!opcional && valor == 0) return 'Introduce un importe mayor que cero.';
    return null;
  }

  double get asDouble => cents / 100.0;

  bool get isNegative => cents < 0;
  bool get isZero => cents == 0;

  Money operator +(Money other) =>
      Money(cents + other.cents, currency: currency);
  Money operator -(Money other) =>
      Money(cents - other.cents, currency: currency);
  Money operator -() => Money(-cents, currency: currency);

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  /// Formatea con símbolo de divisa según el [locale] indicado.
  String format({String locale = 'es_ES'}) {
    final format = NumberFormat.currency(
      locale: locale,
      name: currency,
      symbol: _symbolFor(currency),
    );
    return format.format(asDouble);
  }

  /// Formatea con signo explícito (`+`/`-`), útil para listas de movimientos.
  String formatSigned({String locale = 'es_ES'}) {
    final base = Money(cents.abs(), currency: currency).format(locale: locale);
    if (cents > 0) return '+$base';
    if (cents < 0) return '-$base';
    return base;
  }

  static String _symbolFor(String currency) {
    switch (currency.toUpperCase()) {
      case 'EUR':
        return '€';
      case 'USD':
        return r'$';
      case 'GBP':
        return '£';
      case 'JPY':
        return '¥';
      default:
        return currency;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.cents == cents && other.currency == currency;

  @override
  int get hashCode => Object.hash(cents, currency);

  @override
  String toString() => format();
}
