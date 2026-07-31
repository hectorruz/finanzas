import '../../data/models/enums.dart';

/// Devuelve el día siguiente a [expenseDate] que sea laborable en toda España.
///
/// Se consideran no laborables los sábados, domingos y las fiestas nacionales
/// no sustituibles comunes a todo el territorio. No se aplican fiestas
/// autonómicas/locales ni descansos trasladados al lunes.
DateTime nextSpanishBusinessDay(DateTime expenseDate) {
  final localExpenseDate = expenseDate.toLocal();
  var candidate = DateTime(
    localExpenseDate.year,
    localExpenseDate.month,
    localExpenseDate.day + 1,
  );
  while (!_isSpanishBusinessDay(candidate)) {
    candidate = DateTime(candidate.year, candidate.month, candidate.day + 1);
  }
  return candidate;
}

/// Calcula la fecha de cobro de un movimiento nuevo, o `null` si no aplica.
DateTime? plannedChargeDate({
  required TransactionType type,
  required DateTime expenseDate,
  required AccountType accountType,
  required bool chargeExpensesNextBusinessDay,
}) {
  if (type != TransactionType.expense ||
      accountType != AccountType.bank ||
      !chargeExpensesNextBusinessDay) {
    return null;
  }
  return nextSpanishBusinessDay(expenseDate);
}

bool _isSpanishBusinessDay(DateTime date) {
  if (date.weekday == DateTime.saturday || date.weekday == DateTime.sunday) {
    return false;
  }
  return !_spanishNationalHolidays(date.year).contains(
    (month: date.month, day: date.day),
  );
}

/// Fiestas nacionales no sustituibles (Real Decreto 2001/1983). Viernes Santo
/// es móvil; el resto son fechas fijas. Si una fiesta cae en fin de semana no
/// se traslada aquí, porque ese descanso depende de cada comunidad autónoma.
Set<({int month, int day})> _spanishNationalHolidays(int year) {
  final easterSunday = _easterSunday(year);
  final goodFriday = easterSunday.subtract(const Duration(days: 2));
  return {
    (month: 1, day: 1),
    (month: goodFriday.month, day: goodFriday.day),
    (month: 5, day: 1),
    (month: 8, day: 15),
    (month: 10, day: 12),
    (month: 11, day: 1),
    (month: 12, day: 6),
    (month: 12, day: 8),
    (month: 12, day: 25),
  };
}

/// Domingo de Pascua gregoriano (algoritmo de Meeus/Jones/Butcher).
DateTime _easterSunday(int year) {
  final a = year % 19;
  final b = year ~/ 100;
  final c = year % 100;
  final d = b ~/ 4;
  final e = b % 4;
  final f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3;
  final h = (19 * a + b - d - g + 15) % 30;
  final i = c ~/ 4;
  final k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7;
  final m = (a + 11 * h + 22 * l) ~/ 451;
  final month = (h + l - 7 * m + 114) ~/ 31;
  final day = (h + l - 7 * m + 114) % 31 + 1;
  return DateTime(year, month, day);
}
