import 'dart:convert';

import 'model/entity_change.dart';

const seccionesSync = {
  'Datos': {
    'account': 'Cuentas',
    'category': 'Categorías',
    'transaction': 'Movimientos',
    'recurringRule': 'Reglas recurrentes',
    'receipt': 'Tickets (sin imágenes)',
    'goal': 'Objetivos',
  },
  'Apariencia y navegación': {
    'dynamicColor': 'Color dinámico',
    'amoled': 'Negro AMOLED',
    'seedColorValue': 'Color principal',
    'enabledModules': 'Módulos activos',
    'navSections': 'Secciones de navegación',
    'alwaysShowNavLabels': 'Mostrar etiquetas de navegación',
  },
  'Panel': {
    'dashboardCards': 'Tarjetas del móvil',
    'webDashboardCards': 'Tarjetas de la web',
    'totalBalanceAccounts': 'Cuentas del saldo total',
    'accountsCard': 'Cuentas de la tarjeta de cuentas',
    'balanceSubtotals': 'Subtotales',
  },
  'Privacidad y seguridad': {
    'hideAmounts': 'Ocultar importes',
    'appLockEnabled': 'Bloqueo de la aplicación',
    'secureScreenEnabled': 'Protección de pantalla',
  },
  'Informes': {
    'report.flow': 'Ingresos y gastos',
    'report.granularity': 'Intervalo de evolución',
    'report.amountSort': 'Orden de importes',
    'report.categoryView': 'Detalle de categorías',
    'report.movementSort': 'Orden de movimientos',
    'report.accountUuids': 'Filtro de cuentas',
    'report.categoryUuids': 'Filtro de categorías',
    'report.includeArchived': 'Incluir archivadas',
    'report.showPercentages': 'Mostrar porcentajes',
    'report.dashboardPage': 'Portada',
    'report.coverCards': 'Tarjetas de portada',
    'report.balance': 'Balance',
    'report.evolution': 'Evolución',
    'report.movements': 'Listado de movimientos',
    'report.expenseByCategory': 'Gastos por categoría',
    'report.incomeByCategory': 'Ingresos por categoría',
    'report.expenseByAccount': 'Gastos por cuenta',
    'report.incomeByAccount': 'Ingresos por cuenta',
    'report.accountUsage': 'Uso de cuentas',
    'report.topConcepts': 'Conceptos principales',
    'report.comparison': 'Comparativa',
    'report.averages': 'Promedios',
    'report.pieChart': 'Gráfico circular',
    'report.barChart': 'Gráfico de barras',
  },
  'Detección de pagos': {
    'paymentReaderEnabled': 'Activación del lector',
    'paymentDefaultAccount': 'Cuenta predeterminada',
    'notificationAppRules': 'Reglas de notificaciones',
    'cardAccountRules': 'Asignación de tarjetas a cuentas',
  },
  'Copias de seguridad': {
    'backupEnabled': 'Activación de copias',
    'backupProvider': 'Proveedor',
    'backupFrequency': 'Frecuencia',
    'backupEvery': 'Intervalo',
    'backupHour': 'Hora',
    'backupMinute': 'Minuto',
    'backupKeepLast': 'Número de copias',
    'backupWifiOnly': 'Solo por Wi-Fi',
  },
  'Recordatorios de sincronización': {
    'syncReminderEnabled': 'Activación del recordatorio',
    'syncReminderHour': 'Hora',
    'syncReminderMinute': 'Minuto',
    'syncReminderWeekdays': 'Días de la semana',
  },
};

const _referencias = {
  'transaction': ['account', 'category'],
  'receipt': ['account', 'category'],
  'recurringRule': ['account', 'category'],
  'totalBalanceAccounts': ['account'],
  'accountsCard': ['account'],
  'balanceSubtotals': ['account'],
  'paymentDefaultAccount': ['account'],
  'cardAccountRules': ['account'],
  'report.accountUuids': ['account'],
  'report.categoryUuids': ['category'],
};

class SeleccionSync {
  const SeleccionSync([this.excluidas = const {}]);
  final Set<String> excluidas;

  String? requisito(String clave) {
    final faltan = _referencias[clave]?.where(excluidas.contains).toList();
    if (faltan == null || faltan.isEmpty) return null;
    return faltan.map((k) => seccionesSync['Datos']![k]!).join(' y ');
  }

  bool bloqueada(String clave) =>
      _referencias[clave]?.any(excluidas.contains) ?? false;

  bool permite(String clave) => !excluidas.contains(clave) && !bloqueada(clave);

  bool get informeParcial =>
      seccionesSync['Informes']!.keys.any((k) => !permite(k));

  // Al pausar un vínculo opcional se conserva el del receptor. No se envía
  // un null, que significaría desvincular explícitamente.
  EntityChange proyectar(EntityChange cambio) {
    if (excluidas.isEmpty) return cambio;
    final datos = {...cambio.data};
    if (cambio.collection == SyncCollection.goal && !permite('account')) {
      datos.remove('savingsAccountUuid');
    }
    if (cambio.collection == SyncCollection.transaction) {
      if (!permite('receipt')) datos.remove('receiptUuid');
      if (!permite('recurringRule')) datos.remove('recurringRuleUuid');
    }
    if (cambio.collection == SyncCollection.receipt &&
        !permite('transaction')) {
      datos.remove('transactionUuid');
    }
    return cambio.copyWith(data: datos);
  }
}

/// Cada móvil conserva el último corte de las colecciones que dejó en pausa.
class CortesSync {
  CortesSync(this.marca, String? pausas, this.seleccion)
      : _pausas = pausas == null
            ? {}
            : (jsonDecode(pausas) as Map).cast<String, String>();

  final DateTime marca;
  final SeleccionSync seleccion;
  final Map<String, String> _pausas;

  DateTime desde(SyncCollection coleccion) {
    var corte = marca;
    // Al reactivar una relación, reenviar también el extremo que pudo
    // viajar sin su vínculo mientras el otro estaba en pausa.
    for (final clave in [
      coleccion.name,
      if (coleccion == SyncCollection.transaction) ...[
        'receipt',
        'recurringRule'
      ],
      if (coleccion == SyncCollection.receipt) 'transaction',
      if (coleccion == SyncCollection.goal) 'account',
      if (coleccion == SyncCollection.recurringRule) 'goal',
    ]) {
      if (!seleccion.permite(clave)) continue;
      final pausa = _pausas[clave];
      if (pausa != null && DateTime.parse(pausa).isBefore(corte)) {
        corte = DateTime.parse(pausa);
      }
    }
    return corte;
  }

  String? siguientesPausas() {
    final pendientes = {
      for (final c in SyncCollection.values)
        if (!seleccion.permite(c.name))
          c.name: _pausas[c.name] ?? marca.toIso8601String(),
    };
    return pendientes.isEmpty ? null : jsonEncode(pendientes);
  }
}
