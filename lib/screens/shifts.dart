import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../models.dart';
import '../widgets.dart';
import 'staff.dart';

/// Cashier shifts (sessions): open with the cash in the drawer, close by
/// counting it against the cash taken during the shift.
class ShiftsScreen extends StatefulWidget {
  const ShiftsScreen({super.key});

  @override
  State<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends State<ShiftsScreen> {
  List<Shift> _items = [];
  Shift? _open;
  double _taken = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await Db.shifts();
    final open = await Db.openShift();
    final taken = open == null ? 0.0 : await Db.cashTaken(open.openedAt);
    if (mounted) {
      setState(() {
        _items = items;
        _open = open;
        _taken = taken;
      });
    }
  }

  Future<void> _start() async {
    final cash = TextEditingController();
    Staff? who = await defaultStaff();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('open_shift')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            NumField(controller: cash, label: tr('opening_cash'), autofocus: true),
            if (app.multiStaff)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.badge_rounded),
                title: Text(tr('staff_member')),
                subtitle: Text(who?.name ?? tr('no_staff')),
                onTap: () async {
                  final s = await pickStaff(ctx);
                  if (s != null) setD(() => who = s.id == null ? null : s);
                },
              ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('open_shift'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await Db.saveShift(Shift(staffId: who?.id, openingCash: parseNum(cash.text) ?? 0));
    _load();
  }

  Future<void> _close() async {
    final s = _open!;
    final counted = TextEditingController();
    final note = TextEditingController();
    final taken = await Db.cashTaken(s.openedAt);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('close_shift')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          KV(tr('opening_cash'), app.money(s.openingCash)),
          KV(tr('cash_taken'), app.money(taken)),
          KV(tr('expected_cash'), app.money(s.openingCash + taken), bold: true),
          const SizedBox(height: 12),
          NumField(controller: counted, label: tr('counted_cash'), autofocus: true),
          const SizedBox(height: 12),
          TextField(controller: note, decoration: InputDecoration(labelText: tr('note'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('close_shift'))),
        ],
      ),
    );
    if (ok != true) return;
    s
      ..closedAt = DateTime.now()
      ..cashIn = taken
      ..countedCash = parseNum(counted.text) ?? 0
      ..note = note.text.trim();
    await Db.saveShift(s);
    _load();
    if (!mounted) return;
    final d = s.difference ?? 0;
    toast(context, d.abs() < 0.005 ? tr('shift_balanced') : '${tr(d < 0 ? 'shortage' : 'overage')}: ${app.money(d.abs())}');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final o = _open;
    return Scaffold(
      appBar: BlueBar(title: Text(tr('shifts'))),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          color: o == null ? null : cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: o == null
                ? Column(children: [
                    Text(tr('no_open_shift')),
                    const SizedBox(height: 12),
                    FilledButton.icon(onPressed: _start, icon: const Icon(Icons.play_arrow_rounded), label: Text(tr('open_shift'))),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${tr('shift_open_since')} ${app.dateTime(o.openedAt)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    if (o.staffName != null) Text(o.staffName!),
                    const SizedBox(height: 8),
                    KV(tr('opening_cash'), app.money(o.openingCash)),
                    KV(tr('cash_taken'), app.money(_taken)),
                    KV(tr('expected_cash'), app.money(o.openingCash + _taken), bold: true),
                    const SizedBox(height: 8),
                    FilledButton.icon(onPressed: _close, icon: const Icon(Icons.lock_clock_rounded), label: Text(tr('close_shift'))),
                  ]),
          ),
        ),
        SectionTitle(tr('past_shifts')),
        for (final s in _items.where((s) => !s.open))
          Card(
            child: ListTile(
              leading: Icon(
                (s.difference ?? 0).abs() < 0.005 ? Icons.check_circle_rounded : Icons.error_rounded,
                color: (s.difference ?? 0).abs() < 0.005 ? Colors.green.shade700 : cs.error,
              ),
              title: Text('${app.dateTime(s.openedAt)} - ${s.closedAt == null ? '' : app.dateTime(s.closedAt!)}'),
              subtitle: Text([
                if (s.staffName != null) s.staffName!,
                '${tr('expected_cash')} ${app.money(s.expected)}',
                '${tr('counted_cash')} ${app.money(s.countedCash ?? 0)}',
                if ((s.note ?? '').isNotEmpty) s.note!,
              ].join('  ·  ')),
              trailing: Text(app.money(s.difference ?? 0),
                  style: TextStyle(fontWeight: FontWeight.bold, color: (s.difference ?? 0) < -0.004 ? cs.error : null)),
            ),
          ),
      ]),
    );
  }
}
