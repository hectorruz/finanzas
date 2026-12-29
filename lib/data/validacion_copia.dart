import 'dart:convert';

import 'models/enums.dart';

typedef Registro = Map<String, dynamic>;

const coleccionesCopia = {
  'accounts': 'Cuentas',
  'transactions': 'Movimientos',
  'categories': 'Categorías',
  'recurringRules': 'Recurrentes',
  'receipts': 'Tickets',
  'goals': 'Objetivos',
};

Never _error(String causa) => throw FormatException('Copia no válida. $causa');

DateTime fechaCopia(Object? valor) {
  if (valor is! String ||
      !RegExp(r'^\d{4}-\d\d-\d\d(T\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)?)?$')
          .hasMatch(valor)) {
    _error('Fecha no válida.');
  }
  // DateTime.parse acepta, por ejemplo, el 31 de febrero y lo desplaza a marzo.
  final dia = valor.substring(0, 10);
  if (DateTime.tryParse(dia)?.toIso8601String().substring(0, 10) != dia ||
      (valor.length > 10 &&
          (int.parse(valor.substring(11, 13)) > 23 ||
              int.parse(valor.substring(14, 16)) > 59 ||
              int.parse(valor.substring(17, 19)) > 59))) {
    _error('Fecha fuera de rango.');
  }
  return DateTime.tryParse(valor) ?? _error('Fecha no válida.');
}

void _enumerado(Registro fila, String clave, List<Enum> opciones) {
  if (!opciones.any((e) => e.name == fila[clave])) {
    _error('Valor desconocido de $clave.');
  }
}

/// Incluso los exportadores v1 incluían listas vacías. Distinguirlas de una
/// sección ausente evita que una descarga parcial se interprete como borrado.
Registro validarCopia(String contenido) {
  final Object? valor;
  try {
    valor = jsonDecode(contenido);
  } on FormatException {
    _error('No se pudo leer el JSON.');
  }
  if (valor is! Registro) _error('Se esperaba un objeto.');
  final version = valor['version'];
  if (version is! int || version < 1 || version > 3) {
    _error('Versión ausente o incompatible.');
  }
  if (valor['exportedAt'] != null) fechaCopia(valor['exportedAt']);
  if (valor['settings'] != null && valor['settings'] is! Registro) {
    _error('Ajustes dañados.');
  }
  final indices = <String, Map<int, Registro>>{};
  final uuids = <String>{};
  for (final entrada in coleccionesCopia.entries) {
    final lista = valor[entrada.key];
    if (lista is! List) _error('Falta la lista de ${entrada.value}.');
    final indice = indices[entrada.key] = {};
    for (final fila in lista) {
      if (fila is! Registro) _error('Registro inválido en ${entrada.value}.');
      final id = fila['id'];
      if (id is! int || id <= 0 || indice.containsKey(id)) {
        _error('Identificador inválido o repetido en ${entrada.value}.');
      }
      indice[id] = fila;
      final uuid = fila['uuid'];
      if (version >= 2 || uuid != null) {
        if (uuid is! String || uuid.trim().isEmpty || !uuids.add(uuid)) {
          _error('UUID inválido o repetido en ${entrada.value}.');
        }
      }
      if (version >= 2) fechaCopia(fila['updatedAt']);
      for (final campo in [
        'deletedAt',
        'chargeDate',
        'depositStartDate',
        'depositEndDate',
        'deadline',
        'endDate'
      ]) {
        if (fila[campo] != null) fechaCopia(fila[campo]);
      }
      switch (entrada.key) {
        case 'accounts':
          _enumerado(fila, 'type', AccountType.values);
          if (fila['depositPayout'] != null) {
            _enumerado(fila, 'depositPayout', DepositPayout.values);
          }
        case 'categories':
          _enumerado(fila, 'kind', CategoryKind.values);
        case 'transactions':
        case 'recurringRules':
          _enumerado(fila, 'type', TransactionType.values);
          if (fila['amountCents'] is! int) _error('Importe inválido.');
          if (entrada.key == 'transactions') {
            fechaCopia(fila['date']);
          } else {
            fechaCopia(fila['nextDate']);
            _enumerado(fila, 'frequency', RecurringFrequency.values);
            final dia = fila['diaPreferido'];
            if (dia != null && (dia is! int || dia < 1 || dia > 31)) {
              _error('Día de recurrencia inválido.');
            }
            final intervalo = fila['interval'];
            if (intervalo is! int || intervalo < 1) {
              _error('Intervalo inválido.');
            }
          }
        case 'receipts':
          fechaCopia(fila['date']);
          if (fila['totalCents'] is! int) _error('Total de ticket inválido.');
        case 'goals':
          if (fila['targetCents'] is! int) _error('Meta inválida.');
      }
    }
  }
  final cuentas = indices['accounts']!;
  final porUuid = {for (final a in cuentas.values) a['uuid']};
  for (final tipo in ['transactions', 'recurringRules']) {
    for (final fila in indices[tipo]!.values) {
      if (!cuentas.containsKey(fila['accountId'])) {
        _error('Falta la cuenta de origen.');
      }
      if (fila['type'] == 'transfer') {
        if (tipo == 'transactions'
            ? !cuentas.containsKey(fila['toAccountId'])
            : fila['destinationUuid'] == null ||
                !porUuid.contains(fila['destinationUuid'])) {
          _error('Falta la cuenta de destino.');
        }
      }
    }
  }
  for (final tipo in ['accounts', 'categories']) {
    final filas = indices[tipo]!;
    final vistos = <int>{};
    for (final id in filas.keys) {
      final camino = <int>{};
      int? actual = id;
      while (actual != null && !vistos.contains(actual)) {
        if (!camino.add(actual)) _error('Jerarquía circular.');
        final padre = filas[actual]?['parentId'];
        if (padre != null && padre is! int) _error('Referencia inválida.');
        actual = padre as int?;
      }
      vistos.addAll(camino);
    }
  }
  for (final fila in indices['receipts']!.values) {
    if (!fila.containsKey('accountId')) {
      fila['accountId'] =
          indices['transactions']![fila['transactionId']]?['accountId'];
    }
  }
  return valor;
}
