import 'dart:io';
import 'package:finanzas/data/almacen_local.dart';
import 'package:finanzas/data/backup_service.dart';
import 'package:finanzas/data/models/account.dart';
import 'package:finanzas/data/models/merchant_rule.dart';
import 'package:finanzas/data/repositories/account_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'support/test_isar.dart';

class _SinEspacio extends AlmacenLocal {
  _SinEspacio(super.db);
  @override
  Future<void> guardar(String clave, String contenido) async {
    await super.guardar(clave, contenido);
    throw const FileSystemException('Espacio insuficiente');
  }
}

void main() {
  setUpAll(initTestIsarCore);
  late Isar db;
  late BackupService copias;
  late String vacia;
  setUp(() async {
    db = await openTestIsar();
    copias = BackupService(db);
    vacia = await copias.exportJson();
    await AccountRepository(db).save(Account()..name = 'Cuenta');
    await db.writeTxn(
        () => db.merchantRules.put(MerchantRule()..merchant = 'tienda'));
  });
  tearDown(() async {
    await db.close(deleteFromDisk: true);
  });
  test('recupera datos y memoria de comercios y mantiene un único respaldo',
      () async {
    await copias.importJson(vacia);
    expect(await db.accounts.count(), 0);
    await db.writeTxn(() => db.merchantRules.clear());
    final anterior = (await copias.recuperar())!;
    expect(anterior.nueva.recuentos['accounts'], 1);
    await copias.restaurar(anterior);
    expect(await db.accounts.count(), 1);
    expect(await db.merchantRules.count(), 1);
    expect((await copias.recuperar())!.nueva.cuentas, isEmpty);
    await copias.borrarRespaldo();
    expect(await copias.recuperar(), isNull);
  });
  test('si falta espacio se conserva también el respaldo anterior', () async {
    await copias.importJson(vacia);
    await expectLater(
        BackupService(db, almacen: _SinEspacio(db)).importJson(vacia),
        throwsA(isA<FileSystemException>()));
    expect((await copias.recuperar())!.nueva.cuentas.single.name, 'Cuenta');
    expect(await db.accounts.count(), 0);
  });
  test('una edición posterior a la vista previa cancela la restauración',
      () async {
    final operacion = await copias.previsualizar(vacia);
    await AccountRepository(db).save(Account()..name = 'Otra');
    await expectLater(copias.restaurar(operacion), throwsStateError);
    expect(await db.accounts.count(), 2);
    expect(await copias.recuperar(), isNull);
  });
  test('un error al aplicar revierte el reemplazo y el respaldo', () async {
    final foto = await copias.capturar();
    await expectLater(
        copias.sustituir(foto, () async {
          await db.accounts.clear();
          throw StateError('Error de prueba');
        }),
        throwsStateError);
    expect(await db.accounts.count(), 1);
    expect(await copias.recuperar(), isNull);
  });
}
