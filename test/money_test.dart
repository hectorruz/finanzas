import 'package:finanzas/core/money/calculadora.dart';
import 'package:finanzas/features/web/widgets/web_amount_field.dart';
import 'package:finanzas/shared/widgets/amount_field.dart';
import 'package:flutter/material.dart';
import 'package:finanzas/core/money/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money.parseToCents', () {
    test('coma decimal', () {
      expect(Money.parseToCents('12,34'), 1234);
    });

    test('punto decimal', () {
      expect(Money.parseToCents('12.34'), 1234);
    });

    test('miles con punto y decimal con coma', () {
      expect(Money.parseToCents('1.234,50'), 123450);
    });

    test('miles con coma y decimal con punto', () {
      expect(Money.parseToCents('1,234.50'), 123450);
    });

    test('entero sin decimales', () {
      expect(Money.parseToCents('5'), 500);
    });

    test('con símbolo de divisa', () {
      expect(Money.parseToCents('€ 9,99'), 999);
    });

    test('negativo', () {
      expect(Money.parseToCents('-3,50'), -350);
    });

    test('texto inválido devuelve null', () {
      expect(Money.parseToCents('abc'), isNull);
      expect(Money.parseToCents(''), isNull);
    });
  });

  test('formato de entrada común y límite exacto de JavaScript', () {
    for (final texto in [
      '1.234',
      '1,005',
      '1.23,00',
      '12,34,56',
      '1.234.567',
      '1a2',
      '--5',
      '12,',
      '1.000,123',
      '90071992547409,92',
      '9999999999999999999999'
    ]) {
      expect(Money.parseToCents(texto), isNull, reason: texto);
    }
    expect(Money.parseToCents('1234'), 123400);
    expect(Money.parseToCents('1 234,56'), 123456);
    expect(Money.parseToCents('12,3'), 1230);
    expect(Money.parseToCents('1.234.567,8'), 123456780);
    for (final valor in [-Money.maxCents, -1, 0, 9, 10, 101, Money.maxCents]) {
      expect(Money.parseToCents(Money.paraEditar(valor)), valor);
    }
  });

  test('calculadora sin redondeo intermedio ni decimales ambiguos', () {
    expect(evaluarCentimos('1,005'), isNull);
    expect(evaluarCentimos('1÷0'), isNull);
    expect(evaluarCentimos('1÷3×3'), 100);
    expect(evaluarCentimos('0,01÷2'), 1);
    expect(evaluarCentimos('−(0,01÷2)'), -1);
    expect(evaluarCentimos('12,34+2×3'), 1834);
    expect(evaluarCentimos('90071992547409,91+1'), isNull);
  });

  for (final web in [false, true]) {
    testWidgets('el campo opcional impide guardar texto ambiguo, web=$web',
        (tester) async {
      int? importe;
      final clave = GlobalKey<FormState>();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Form(
                  key: clave,
                  child: web
                      ? WebAmountField(
                          opcional: true, onChangedCents: (c) => importe = c)
                      : AmountField(
                          allowZero: true,
                          onChangedCents: (c) => importe = c)))));
      for (final texto in ['1.234', '1,005', '1a2', '-3,50']) {
        await tester.enterText(find.byType(TextField), texto);
        await tester.pump();
        expect(clave.currentState!.validate(), isFalse);
        expect(importe, isNull);
      }
      await tester.enterText(find.byType(TextField), '1.234,50');
      await tester.pump();
      expect(clave.currentState!.validate(), isTrue);
      expect(importe, 123450);
    });
  }

  group('Money aritmética', () {
    test('suma y resta sin errores de coma flotante', () {
      final a = const Money(10) + const Money(20);
      expect(a.cents, 30); // 0,10 + 0,20 = 0,30 exacto
    });

    test('fromDouble redondea al céntimo', () {
      expect(Money.fromDouble(12.345).cents, 1235);
      expect(Money.fromDouble(12.344).cents, 1234);
    });

    test('formatSigned', () {
      expect(const Money(1234).formatSigned().startsWith('+'), isTrue);
      expect(const Money(-1234).formatSigned().startsWith('-'), isTrue);
    });
  });
}
