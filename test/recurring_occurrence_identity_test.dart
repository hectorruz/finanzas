import 'package:finanzas/core/planning/recurring_occurrence_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('misma regla y día producen el mismo UUID en cualquier hora', () {
    final morning = recurringOccurrenceUuid(
      recurringRuleUuid: 'regla-1',
      occurrence: DateTime(2026, 8, 6, 8),
    );
    final evening = recurringOccurrenceUuid(
      recurringRuleUuid: 'regla-1',
      occurrence: DateTime(2026, 8, 6, 22),
    );

    expect(morning, evening);
  });

  test('otra regla u otro día producen UUID distintos', () {
    final base = recurringOccurrenceUuid(
      recurringRuleUuid: 'regla-1',
      occurrence: DateTime(2026, 8, 6),
    );

    expect(
      recurringOccurrenceUuid(
        recurringRuleUuid: 'regla-2',
        occurrence: DateTime(2026, 8, 6),
      ),
      isNot(base),
    );
    expect(
      recurringOccurrenceUuid(
        recurringRuleUuid: 'regla-1',
        occurrence: DateTime(2026, 8, 7),
      ),
      isNot(base),
    );
  });
}
