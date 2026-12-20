import 'package:flutter/material.dart';
import '../../shared/widgets/goal_account.dart';
import '../../data/repositories/goal_repository.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/db/isar_provider.dart';
import '../../data/models/enums.dart';
import '../../data/models/recurring_rule.dart';
import '../../data/repositories/account_repository.dart';
import '../../data/repositories/category_repository.dart';
import '../../data/repositories/recurring_repository.dart';
import '../notifications/notification_service.dart';
import '../../shared/widgets/amount_field.dart';
import '../../shared/widgets/revisar_reactivacion.dart';
import '../../shared/widgets/entity_picker_field.dart';

class RecurringEditorScreen extends ConsumerStatefulWidget {
  const RecurringEditorScreen({super.key, this.ruleId});
  final int? ruleId;

  @override
  ConsumerState<RecurringEditorScreen> createState() =>
      _RecurringEditorScreenState();
}

class _RecurringEditorScreenState extends ConsumerState<RecurringEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();

  TransactionType _type = TransactionType.expense;
  RecurringFrequency _frequency = RecurringFrequency.monthly;
  int _interval = 1;
  int? _cents;
  DateTime _nextDate = DateTime.now();
  DateTime? _endDate;
  String? _destino;
  int? _accountId;
  int? _categoryId;
  bool _active = true;
  bool _notifyEnabled = false;
  int _notifyDaysBefore = 0;
  TimeOfDay _notifyTime = const TimeOfDay(hour: 9, minute: 0);
  bool _loading = true;
  RecurringRule? _existing;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.ruleId != null) {
      final isar = ref.read(isarProvider);
      final rule = await isar.recurringRules.get(widget.ruleId!);
      if (rule != null) {
        _existing = rule;
        _type = rule.type;
        _frequency = rule.frequency;
        _interval = rule.interval;
        _cents = rule.amountCents;
        _nextDate = rule.nextDate;
        _endDate = rule.endDate;
        _accountId = rule.accountId;
        _destino = rule.destinationUuid;
        _categoryId = rule.categoryId;
        _active = rule.active;
        _notifyEnabled = rule.notifyEnabled;
        _notifyDaysBefore = rule.notifyDaysBefore;
        _notifyTime =
            TimeOfDay(hour: rule.notifyHour, minute: rule.notifyMinute);
        _nameController.text = rule.name;
      }
    }
    final accounts = await ref.read(accountRepositoryProvider).all();
    if (_existing == null) {
      _accountId = accounts.firstOrNull?.id;
    } else if (!accounts.any((a) => a.id == _accountId)) {
      _accountId = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Elige una cuenta activa.')));
      return;
    }
    final motivo = _existing?.motivoPausa;
    final reactivar = _active && motivo != null;
    if (reactivar && !await revisarReactivacion(context, motivo, _nextDate)) {
      return;
    }
    if (!mounted) return;
    final rule = _existing ?? RecurringRule();
    rule
      ..name = _nameController.text.trim()
      ..type = _type
      ..amountCents = _cents ?? 0
      ..concept = _nameController.text.trim()
      ..frequency = _frequency
      ..interval = _interval
      ..nextDate = _nextDate
      ..endDate = _endDate
      ..accountId = _accountId!
      ..destinationUuid = _type == TransactionType.transfer ? _destino : null
      ..categoryId = _type == TransactionType.transfer ? null : _categoryId
      ..active = _active
      ..notifyEnabled = _notifyEnabled
      ..notifyDaysBefore = _notifyDaysBefore
      ..notifyHour = _notifyTime.hour
      ..notifyMinute = _notifyTime.minute;
    try {
      await ref
          .read(recurringRepositoryProvider)
          .save(rule, fechaRevisada: reactivar);
    } on StateError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    }
    // Generar de inmediato cualquier ocurrencia ya vencida.
    await ref.read(recurringRepositoryProvider).materializeDue();
    // Reprogramar los avisos con la configuración nueva.
    await ref.read(recurringNotificationServiceProvider).rescheduleAll();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    if (_existing == null) return;
    await ref.read(recurringRepositoryProvider).delete(_existing!.id);
    await ref.read(recurringNotificationServiceProvider).rescheduleAll();
    if (mounted) Navigator.of(context).pop();
  }

  Map<String, String> get _destinos {
    final cuentas = ref.watch(accountsProvider).valueOrNull ?? const [];
    final metas = ref.watch(goalsProvider).valueOrNull ?? const [];
    final disponibles = {
      for (final a in cuentas)
        if (a.id != _accountId && !a.archived) a.uuid
    };
    return {
      for (final g in metas)
        if (disponibles.contains(g.savingsAccountUuid))
          g.savingsAccountUuid!: g.name
    };
  }

  @override
  Widget build(BuildContext context) {
    final destinos = _type == TransactionType.transfer
        ? _destinos
        : const <String, String>{};
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const [];
    final categories = (ref.watch(categoriesProvider).valueOrNull ?? const [])
        .where((c) =>
            c.kind ==
            (_type == TransactionType.income
                ? CategoryKind.income
                : CategoryKind.expense))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title:
            Text(_existing == null ? 'Nueva recurrente' : 'Editar recurrente'),
        actions: [
          if (_existing != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                    16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
                children: [
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Nombre (p. ej. Netflix, Nómina)',
                      prefixIcon: Icon(Icons.label_outline),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Requerido' : null,
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<TransactionType>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                          value: TransactionType.transfer,
                          label: Text('Objetivo')),
                      ButtonSegment(
                          value: TransactionType.expense, label: Text('Gasto')),
                      ButtonSegment(
                          value: TransactionType.income,
                          label: Text('Ingreso')),
                    ],
                    selected: {_type},
                    onSelectionChanged: (s) => setState(() => _type = s.first),
                  ),
                  const SizedBox(height: 16),
                  AmountField(
                    initialCents: _cents,
                    onChangedCents: (c) => _cents = c,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<RecurringFrequency>(
                          initialValue: _frequency,
                          decoration:
                              const InputDecoration(labelText: 'Frecuencia'),
                          items: const [
                            DropdownMenuItem(
                                value: RecurringFrequency.daily,
                                child: Text('Diaria')),
                            DropdownMenuItem(
                                value: RecurringFrequency.weekly,
                                child: Text('Semanal')),
                            DropdownMenuItem(
                                value: RecurringFrequency.monthly,
                                child: Text('Mensual')),
                            DropdownMenuItem(
                                value: RecurringFrequency.yearly,
                                child: Text('Anual')),
                          ],
                          onChanged: (v) =>
                              setState(() => _frequency = v ?? _frequency),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 90,
                        child: TextFormField(
                          initialValue: '$_interval',
                          validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                              ? 'Mín. 1'
                              : null,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Cada'),
                          onChanged: (v) => _interval = int.tryParse(v) ?? 1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_type != TransactionType.transfer) ...[
                    EntityPickerField(
                      items: PickerItem.fromCategories(categories),
                      value: _categoryId,
                      onChanged: (v) => setState(() => _categoryId = v),
                      labelText: 'Categoría',
                      sheetTitle: 'Selecciona categoría',
                      prefixIcon: Icons.category,
                      allowNone: true,
                    ),
                    const SizedBox(height: 16),
                  ],
                  EntityPickerField(
                    items: PickerItem.fromAccounts(accounts),
                    value: _accountId,
                    onChanged: (v) => setState(() => _accountId = v),
                    labelText: _type == TransactionType.transfer
                        ? 'Cuenta de origen'
                        : 'Cuenta',
                    sheetTitle: 'Selecciona cuenta',
                    prefixIcon: Icons.account_balance_wallet,
                    validator: (v) =>
                        v == null ? 'Selecciona una cuenta' : null,
                  ),
                  const SizedBox(height: 16),
                  if (_type == TransactionType.transfer)
                    DestinoObjetivo(
                        destinos: destinos,
                        valor: _destino,
                        onChanged: (v) => setState(() => _destino = v)),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                          color: Theme.of(context).colorScheme.outline),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const Icon(Icons.event_repeat),
                    title: const Text('Próxima fecha'),
                    trailing:
                        Text(DateFormat('d MMM yyyy', 'es').format(_nextDate)),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _nextDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) setState(() => _nextDate = picked);
                    },
                  ),
                  SwitchListTile(
                    value: _active,
                    title: const Text('Activa'),
                    subtitle: _existing?.motivoPausa == null
                        ? null
                        : Text(_existing!.motivoPausa!),
                    onChanged: (v) => setState(() => _active = v),
                  ),
                  SwitchListTile(
                    value: _notifyEnabled,
                    title: const Text('Avisarme'),
                    subtitle: const Text(
                        'Notificación informativa; el cargo se anota solo'),
                    onChanged: (v) => setState(() => _notifyEnabled = v),
                  ),
                  if (_notifyEnabled) ...[
                    DropdownButtonFormField<int>(
                      initialValue:
                          _notifyDaysBefore <= 1 ? _notifyDaysBefore : 2,
                      decoration: const InputDecoration(
                        labelText: 'Antelación',
                        prefixIcon: Icon(Icons.notifications_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('El mismo día')),
                        DropdownMenuItem(value: 1, child: Text('El día antes')),
                        DropdownMenuItem(
                            value: 2, child: Text('Personalizada')),
                      ],
                      onChanged: (v) => setState(() => _notifyDaysBefore =
                          v == 2
                              ? (_notifyDaysBefore > 1 ? _notifyDaysBefore : 3)
                              : (v ?? 0)),
                    ),
                    if (_notifyDaysBefore > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: TextFormField(
                          initialValue: '$_notifyDaysBefore',
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Días de antelación'),
                          onChanged: (v) => _notifyDaysBefore =
                              (int.tryParse(v) ?? 3).clamp(2, 60),
                        ),
                      ),
                    const SizedBox(height: 8),
                    ListTile(
                      shape: RoundedRectangleBorder(
                        side: BorderSide(
                            color: Theme.of(context).colorScheme.outline),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: const Icon(Icons.schedule),
                      title: const Text('Hora del aviso'),
                      trailing: Text(_notifyTime.format(context)),
                      onTap: () async {
                        final picked = await showTimePicker(
                            context: context, initialTime: _notifyTime);
                        if (picked != null) {
                          setState(() => _notifyTime = picked);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check),
                    label: const Text('Guardar'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
