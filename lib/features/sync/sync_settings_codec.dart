import 'dart:convert';

import '../../data/models/app_settings.dart';
import '../../data/report_config.dart';
import '../backup/backup_planner.dart';
import '../payments/card_account_rule.dart';
import 'seleccion_sync.dart';

/// Preferencias de las que el principal es autoritativo. Las referencias
/// salen por UUID y se convierten a ids locales al terminar la reconciliación.
class SyncSettingsCodec {
  const SyncSettingsCodec();

  Map<String, dynamic> encode(
    AppSettings s,
    Map<int, String> cuentas,
    Map<int, String> categorias, {
    SeleccionSync seleccion = const SeleccionSync(),
  }) {
    final datos = <String, dynamic>{
      'dynamicColor': s.dynamicColor,
      'amoled': s.amoled,
      'seedColorValue': s.seedColorValue,
      'enabledModules': s.enabledModules,
      'dashboardCards': s.dashboardCards,
      'webDashboardCards': s.webDashboardCards,
      'totalBalanceAccounts': _referencias(s.totalBalanceAccountIds, cuentas),
      'accountsCard': _referencias(s.accountsCardIds, cuentas),
      'balanceSubtotals': [
        for (final subtotal in s.subtotals)
          {
            'name': subtotal.name,
            'accounts': _referencias(subtotal.accountIds, cuentas),
          },
      ],
      'alwaysShowNavLabels': s.alwaysShowNavLabels,
      'hideAmounts': s.hideAmounts,
      'navSections': s.navSections,
      'appLockEnabled': s.appLockEnabled,
      'secureScreenEnabled': s.secureScreenEnabled,
      'reportConfig': _encodeReport(
          s.reportConfig.isEmpty && seleccion.informeParcial
              ? const ReportConfig().encode()
              : s.reportConfig,
          cuentas,
          categorias),
      'paymentReaderEnabled': s.paymentReaderEnabled,
      'paymentDefaultAccount': cuentas[s.paymentDefaultAccountId],
      'notificationAppRules': s.notificationAppRules,
      'cardAccountRules': [
        for (final raw in s.cardAccountRules)
          if (CardAccountRule.tryDecode(raw) case final regla?)
            if (cuentas[regla.accountId] case final uuid?)
              {'card': regla.card, 'account': uuid},
      ],
      'backupEnabled': s.backupEnabled,
      'backupProvider': s.backupProvider,
      'backupFrequency': s.backupFrequency,
      'backupEvery': s.backupEvery,
      'backupHour': s.backupHour,
      'backupMinute': s.backupMinute,
      'backupKeepLast': s.backupKeepLast,
      'backupWifiOnly': s.backupWifiOnly,
      'syncReminderEnabled': s.syncReminderEnabled,
      'syncReminderHour': s.syncReminderHour,
      'syncReminderMinute': s.syncReminderMinute,
      'syncReminderWeekdays': s.syncReminderWeekdays,
    };

    datos.removeWhere((clave, _) => !seleccion.permite(clave));
    final informe = datos['reportConfig'] as Map<String, dynamic>?;
    if (informe != null) {
      informe.removeWhere((clave, _) => !seleccion.permite('report.$clave'));
      if (informe.isEmpty) datos.remove('reportConfig');
    }
    return datos;
  }

  void apply(
    AppSettings s,
    Map<String, dynamic> m,
    Map<String, int> cuentas,
    Map<String, int> categorias, {
    required bool admiteBloqueo,
  }) {
    if (m.containsKey('dynamicColor')) {
      s.dynamicColor = m['dynamicColor'] as bool;
    }
    if (m.containsKey('amoled')) {
      s.amoled = m['amoled'] as bool;
    }
    if (m.containsKey('seedColorValue')) {
      s.seedColorValue = m['seedColorValue'] as int;
    }
    if (m.containsKey('enabledModules')) {
      s.enabledModules = (m['enabledModules'] as List).cast<String>();
    }
    if (m.containsKey('dashboardCards')) {
      s.dashboardCards = (m['dashboardCards'] as List).cast<String>();
    }
    if (m.containsKey('webDashboardCards')) {
      s.webDashboardCards = (m['webDashboardCards'] as List).cast<String>();
    }
    if (m.containsKey('totalBalanceAccounts')) {
      s.totalBalanceAccountIds = _ids(m['totalBalanceAccounts'], cuentas);
    }
    if (m.containsKey('accountsCard')) {
      s.accountsCardIds = _ids(m['accountsCard'], cuentas);
    }
    if (m.containsKey('balanceSubtotals')) {
      s.balanceSubtotals = [
        for (final subtotal in (m['balanceSubtotals'] as List).cast<Map>())
          BalanceSubtotal(
            name: subtotal['name'] as String,
            accountIds: _ids(subtotal['accounts'], cuentas),
          ).encode(),
      ];
    }
    if (m.containsKey('alwaysShowNavLabels')) {
      s.alwaysShowNavLabels = m['alwaysShowNavLabels'] as bool;
    }
    if (m.containsKey('hideAmounts')) {
      s.hideAmounts = m['hideAmounts'] as bool;
    }
    if (m.containsKey('navSections')) {
      s.navSections = (m['navSections'] as List).cast<String>();
    }
    if (m.containsKey('appLockEnabled')) {
      s.appLockEnabled = (m['appLockEnabled'] as bool) && admiteBloqueo;
    }
    if (m.containsKey('secureScreenEnabled')) {
      s.secureScreenEnabled = m['secureScreenEnabled'] as bool?;
    }
    if (m.containsKey('reportConfig')) {
      s.reportConfig =
          _decodeReport(m['reportConfig'], cuentas, categorias, s.reportConfig);
    }
    if (m.containsKey('paymentReaderEnabled')) {
      s.paymentReaderEnabled = m['paymentReaderEnabled'] as bool;
    }
    if (m.containsKey('paymentDefaultAccount')) {
      s.paymentDefaultAccountId = cuentas[m['paymentDefaultAccount']] ?? 0;
    }
    if (m.containsKey('notificationAppRules')) {
      s.notificationAppRules =
          (m['notificationAppRules'] as List).cast<String>();
    }
    if (m.containsKey('cardAccountRules')) {
      s.cardAccountRules = [
        for (final regla in (m['cardAccountRules'] as List).cast<Map>())
          if (cuentas[regla['account']] case final id?)
            CardAccountRule(card: regla['card'] as String, accountId: id)
                .encode(),
      ];
    }
    if (m.containsKey('backupEnabled')) {
      s.backupEnabled = m['backupEnabled'] as bool;
    }
    if (m.containsKey('backupProvider')) {
      s.backupProvider = m['backupProvider'] as String;
    }
    if (m.containsKey('backupFrequency')) {
      s.backupFrequency = m['backupFrequency'] as String;
    }
    if (m.containsKey('backupEvery')) {
      s.backupEvery = m['backupEvery'] as int;
    }
    if (m.containsKey('backupKeepLast')) {
      s.backupKeepLast = m['backupKeepLast'] as int;
    }
    if (m.containsKey('backupWifiOnly')) {
      s.backupWifiOnly = m['backupWifiOnly'] as bool;
    }
    if (m.containsKey('syncReminderEnabled')) {
      s.syncReminderEnabled = m['syncReminderEnabled'] as bool;
    }
    if (m.containsKey('syncReminderHour')) {
      s.syncReminderHour = m['syncReminderHour'] as int;
    }
    if (m.containsKey('syncReminderMinute')) {
      s.syncReminderMinute = m['syncReminderMinute'] as int;
    }
    if (m.containsKey('syncReminderWeekdays')) {
      s.syncReminderWeekdays = (m['syncReminderWeekdays'] as List).cast<int>();
    }
    final hora = m['backupHour'] as int? ?? s.backupHour;
    final minuto = m['backupMinute'] as int? ?? s.backupMinute;
    if ((hora != s.backupHour || minuto != s.backupMinute) &&
        s.backupAnchorAt != null) {
      s.backupAnchorAt = reanchor(s.backupAnchorAt!, hora, minuto);
    }
    s
      ..backupHour = hora
      ..backupMinute = minuto;
  }

  Map<String, dynamic>? _encodeReport(
    String raw,
    Map<int, String> cuentas,
    Map<int, String> categorias,
  ) {
    if (raw.isEmpty) return null;
    final config = ReportConfig.decode(raw);
    final json = jsonDecode(config.encode()) as Map<String, dynamic>;
    return json
      ..remove('accountIds')
      ..remove('categoryIds')
      ..['accountUuids'] = _referencias(config.accountIds, cuentas)
      ..['categoryUuids'] = _referencias(config.categoryIds, categorias);
  }

  String _decodeReport(
    dynamic raw,
    Map<String, int> cuentas,
    Map<String, int> categorias,
    String actual,
  ) {
    if (raw == null) return '';
    final json = Map<String, dynamic>.from(raw as Map);
    if (json.containsKey('accountUuids')) {
      json['accountIds'] = _ids(json.remove('accountUuids'), cuentas);
    }
    if (json.containsKey('categoryUuids')) {
      json['categoryIds'] = _ids(json.remove('categoryUuids'), categorias);
    }
    return jsonEncode(
        {...jsonDecode(ReportConfig.decode(actual).encode()) as Map, ...json});
  }

  List<String> _referencias(List<int> ids, Map<int, String> uuids) =>
      ids.map((id) => uuids[id]).whereType<String>().toList();

  List<int> _ids(dynamic raw, Map<String, int> ids) =>
      (raw as List).map((uuid) => ids[uuid]).whereType<int>().toList();
}
