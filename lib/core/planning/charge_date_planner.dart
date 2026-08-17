import '../../data/models/enums.dart';

/// Devuelve el día natural siguiente a [expenseDate].
DateTime nextCalendarDay(DateTime expenseDate) {
  final localExpenseDate = expenseDate.toLocal();
  return DateTime(
    localExpenseDate.year,
    localExpenseDate.month,
    localExpenseDate.day + 1,
  );
}

/// Calcula la fecha de cobro de un movimiento nuevo, o `null` si no aplica.
DateTime? plannedChargeDate({
  required TransactionType type,
  required DateTime expenseDate,
  required AccountType accountType,
  required bool chargeExpensesNextCalendarDay,
}) {
  if (type != TransactionType.expense ||
      accountType != AccountType.bank ||
      !chargeExpensesNextCalendarDay) {
    return null;
  }
  return nextCalendarDay(expenseDate);
}
