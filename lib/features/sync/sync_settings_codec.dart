import 'dart:convert';

import '../../data/models/app_settings.dart';
import '../../data/report_config.dart';
import '../backup/backup_planner.dart';
import '../payments/card_account_rule.dart';

/// Preferencias de las que el principal es autoritativo. Las referencias
/// salen por UUID y se convierten a ids locales al terminar la reconciliación.
class SyncSettingsCodec {
  const SyncSettingsCodec();

  Map<String, dynamic> encode(
    AppSettings s,
    Map<int, String> cuentas,
    Map<int, String> categorias,
  ) =>
      {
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
        'reportConfig': _encodeReport(s.reportConfig, cuentas, categorias),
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

  void apply(
    AppSettings s,
    Map<String, dynamic> m,
    Map<String, int> cuentas,
    Map<String, int> categorias, {
    required bool admiteBloqueo,
  }) {
    s
      ..dynamicColor = m['dynamicColor'] as bool
      ..amoled = m['amoled'] as bool
      ..seedColorValue = m['seedColorValue'] as int
      ..enabledModules = (m['enabledModules'] as List).cast<String>()
      ..dashboardCards = (m['dashboardCards'] as List).cast<String>()
      ..webDashboardCards = (m['webDashboardCards'] as List).cast<String>()
      ..totalBalanceAccountIds = _ids(m['totalBalanceAccounts'], cuentas)
      ..accountsCardIds = _ids(m['accountsCard'], cuentas)
      ..balanceSubtotals = [
        for (final subtotal in (m['balanceSubtotals'] as List).cast<Map>())
          BalanceSubtotal(
            name: subtotal['name'] as String,
            accountIds: _ids(subtotal['accounts'], cuentas),
          ).encode(),
      ]
      ..alwaysShowNavLabels = m['alwaysShowNavLabels'] as bool
      ..hideAmounts = m['hideAmounts'] as bool
      ..navSections = (m['navSections'] as List).cast<String>()
      ..appLockEnabled = (m['appLockEnabled'] as bool) && admiteBloqueo
      ..secureScreenEnabled = m['secureScreenEnabled'] as bool?
      ..reportConfig = _decodeReport(m['reportConfig'], cuentas, categorias)
      ..paymentReaderEnabled = m['paymentReaderEnabled'] as bool
      ..paymentDefaultAccountId = cuentas[m['paymentDefaultAccount']] ?? 0
      ..notificationAppRules =
          (m['notificationAppRules'] as List).cast<String>()
      ..cardAccountRules = [
        for (final regla in (m['cardAccountRules'] as List).cast<Map>())
          if (cuentas[regla['account']] case final id?)
            CardAccountRule(card: regla['card'] as String, accountId: id)
                .encode(),
      ]
      ..backupEnabled = m['backupEnabled'] as bool
      ..backupProvider = m['backupProvider'] as String
      ..backupFrequency = m['backupFrequency'] as String
      ..backupEvery = m['backupEvery'] as int
      ..backupKeepLast = m['backupKeepLast'] as int
      ..backupWifiOnly = m['backupWifiOnly'] as bool
      ..syncReminderEnabled = m['syncReminderEnabled'] as bool
      ..syncReminderHour = m['syncReminderHour'] as int
      ..syncReminderMinute = m['syncReminderMinute'] as int
      ..syncReminderWeekdays = (m['syncReminderWeekdays'] as List).cast<int>();

    final hora = m['backupHour'] as int;
    final minuto = m['backupMinute'] as int;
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
  ) {
    if (raw == null) return '';
    final json = Map<String, dynamic>.from(raw as Map);
    json['accountIds'] = _ids(json.remove('accountUuids'), cuentas);
    json['categoryIds'] = _ids(json.remove('categoryUuids'), categorias);
    return jsonEncode(json);
  }

  List<String> _referencias(List<int> ids, Map<int, String> uuids) =>
      ids.map((id) => uuids[id]).whereType<String>().toList();

  List<int> _ids(dynamic raw, Map<String, int> ids) =>
      (raw as List).map((uuid) => ids[uuid]).whereType<int>().toList();
}
