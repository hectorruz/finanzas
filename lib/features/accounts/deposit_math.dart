/// Cálculos puros de un depósito a plazo (sin Flutter ni Isar), para poder
/// testearlos aparte. Las TAE se manejan en **puntos básicos** (1 % = 100 bps)
/// y los importes en **céntimos enteros**, coherente con el resto de la app
/// (nunca `double` para dinero).
library;

import '../../core/planning/fechas_civiles.dart';
import '../../data/models/enums.dart';

/// Retención de IRPF sobre rendimientos del capital mobiliario aplicada a la
/// estimación de intereses de un depósito, en puntos básicos (19 % = tramo
/// estatal hasta 6.000 €; no se modelan los tramos superiores porque esto es
/// solo una estimación orientativa, no una liquidación fiscal).
const depositIrpfRateBps = 1900;

/// Calcula capital × TAE × días / 365 y aplica la retención antes del
/// único redondeo, al céntimo. BigInt evita desbordar el producto intermedio.
int _interesCents({
  required int principalCents,
  required int? rateBps,
  required DateTime? start,
  required DateTime? end,
  required int retencionBps,
}) {
  if (rateBps == null || rateBps <= 0 || start == null || end == null) return 0;
  final dias = diasEntre(start, end);
  if (dias <= 0 || principalCents <= 0) return 0;
  final numerador = BigInt.from(principalCents) *
      BigInt.from(rateBps) *
      BigInt.from(dias) *
      BigInt.from(10000 - retencionBps);
  final denominador = BigInt.from(10000 * 10000 * 365);
  return ((numerador + (denominador >> 1)) ~/ denominador).toInt();
}

/// Interés bruto simple estimado, en céntimos.
int estimatedGrossInterestCents({
  required int principalCents,
  required int? rateBps,
  required DateTime? start,
  required DateTime? end,
}) =>
    _interesCents(
      principalCents: principalCents,
      rateBps: rateBps,
      start: start,
      end: end,
      retencionBps: 0,
    );

/// Interés neto estimado tras retener el 19 % de IRPF, en céntimos.
int estimatedNetInterestCents({
  required int principalCents,
  required int? rateBps,
  required DateTime? start,
  required DateTime? end,
}) =>
    _interesCents(
      principalCents: principalCents,
      rateBps: rateBps,
      start: start,
      end: end,
      retencionBps: depositIrpfRateBps,
    );

/// Ganancia **bruta** de una Letra del Tesoro: nominal − precio de compra, en
/// céntimos. Las letras van a descuento (se compran por menos del nominal) y
/// **no** tienen retención de IRPF en origen, así que la ganancia se muestra en
/// bruto. Nunca negativa (0 si el nominal no supera al precio de compra o faltan
/// datos).
int treasuryBillGainCents({
  required int nominalCents,
  required int purchaseCents,
}) {
  final gain = nominalCents - purchaseCents;
  return gain < 0 ? 0 : gain;
}

/// Crédito proyectado que un depósito o letra aporta al saldo de su banco
/// asociado, en céntimos ("proyección total al vencimiento", importe fijo):
/// depósito → interés **neto** (tras 19 % IRPF); letra → ganancia **bruta**;
/// cualquier otro tipo → 0.
int projectedBankCreditCents({
  required AccountType type,
  required int principalOrPurchaseCents,
  required int? rateBps,
  required int? nominalCents,
  required DateTime? start,
  required DateTime? end,
}) {
  switch (type) {
    case AccountType.deposit:
      return estimatedNetInterestCents(
        principalCents: principalOrPurchaseCents,
        rateBps: rateBps,
        start: start,
        end: end,
      );
    case AccountType.treasuryBill:
      return treasuryBillGainCents(
        nominalCents: nominalCents ?? 0,
        purchaseCents: principalOrPurchaseCents,
      );
    case AccountType.bank:
    case AccountType.cash:
    case AccountType.investment:
      return 0;
  }
}

/// Formatea una TAE en puntos básicos como porcentaje español ("3,75 %").
/// Recorta los decimales finales innecesarios (350 → "3,5 %", 300 → "3 %").
String formatRateBps(int? rateBps) {
  if (rateBps == null) return '—';
  final pct = rateBps / 100; // bps → porcentaje
  var s = pct.toStringAsFixed(2);
  // Quita ceros finales y el punto si sobra.
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return '${s.replaceAll('.', ',')} %';
}

/// Días que faltan hasta el vencimiento contados desde [now] (por defecto, la
/// fecha actual). Negativo si ya venció; `null` si no hay fecha de vencimiento.
int? daysUntilMaturity(DateTime? end, {DateTime? now}) {
  if (end == null) return null;
  final ref = now ?? DateTime.now();
  return diasEntre(ref, end);
}
