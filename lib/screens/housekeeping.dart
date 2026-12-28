import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../hotel.dart';
import '../models.dart';
import '../widgets.dart';
import 'rooms.dart';
import 'staff.dart';

const hkIcons = {
  'checkout': Icons.logout_rounded,
  'stayover': Icons.bed_rounded,
  'turndown': Icons.nightlight_round,
  'inspect': Icons.fact_check_rounded,
  'deep': Icons.cleaning_services_rounded,
  'maintenance': Icons.build_rounded,
};

/// Housekeeping: every room's status at a glance, and the day's jobs
/// (cleaning after check-out, daily service, inspections, repairs) with who
/// does each.
class HousekeepingScreen extends StatefulWidget {
  const HousekeepingScreen({super.key});

  @override
  State<HousekeepingScreen> createState() => _HousekeepingScreenState();
}

class _HousekeepingScreenState extends State<HousekeepingScreen> with SingleTickerProviderStateMixin {
  late final _tc = TabController(length: 2, vsync: this);
  List<HkTask> _tasks = [];
  List<Room> _rooms = [];
  Staff? _who;

  @override
  void initState() {
    super.initState();
    Db.hotelChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.hotelChanged.removeListener(_load);
    _tc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final t = await Db.hkTasks(staffId: _who?.id);
    final r = await Db.rooms();
    if (mounted) {
      setState(() {
        _tasks = t;
        _rooms = r;
      });
    }
  }

  Future<void> _add() async {
    final room = await showModalBottomSheet<Room>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.7,
        child: ListView(children: [
          ListTile(title: Text(tr('choose_room'), style: const TextStyle(fontWeight: FontWeight.bold))),
          for (final r in _rooms)
            ListTile(
              leading: RoomChip(r.number, status: r.status),
              title: Text(r.typeName ?? ''),
              subtitle: Text(tr('rs_${r.status}')),
              onTap: () => Navigator.pop(ctx, r),
            ),
        ]),
      ),
    );
    if (room == null || !mounted) return;
    await _edit(HkTask(roomId: room.id!, roomNo: room.number, kind: room.occupied ? 'stayover' : 'checkout'));
  }

  Future<void> _edit(HkTask h) async {
    final note = TextEditingController(text: h.note ?? '');
    var kind = h.kind;
    Staff? who = h.staffId == null ? null : Staff(id: h.staffId, name: h.staffName ?? '');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${tr('room')} ${h.roomNo ?? ''}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final k in HkTask.kinds)
                  ChoiceChip(
                    avatar: Icon(hkIcons[k], size: 16),
                    label: Text(tr('hk_$k')),
                    selected: kind == k,
                    onSelected: (_) => setD(() => kind = k),
                  ),
              ]),
              const SizedBox(height: 12),
              TextField(controller: note, decoration: InputDecoration(labelText: tr('note'), hintText: tr('hk_note_hint'))),
              if (app.multiStaff)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cleaning_services_rounded),
                  title: Text(tr('assigned_to')),
                  subtitle: Text(who?.name ?? tr('no_staff')),
                  onTap: () async {
                    final s = await pickStaff(ctx, housekeepers: true);
                    if (s != null) setD(() => who = s.id == null ? null : s);
                  },
                ),
            ]),
          ),
          actions: [
            if (h.id != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(tr('delete'))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(tr('save'))),
          ],
        ),
      ),
    );
    if (res == 'delete') {
      await Db.deleteHkTask(h.id!);
    } else if (res == 'ok') {
      h
        ..kind = kind
        ..note = note.text.trim()
        ..staffId = who?.id;
      await Db.saveHkTask(h);
      if (kind == 'maintenance') await Db.setRoomStatus(h.roomId, 'out_of_order', note: h.note ?? '');
    }
    _load();
  }

  Widget _tasksTab() {
    final cs = Theme.of(context).colorScheme;
    if (_tasks.isEmpty) return Empty(icon: Icons.cleaning_services_rounded, message: tr('no_hk_tasks'));
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: _tasks.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final h = _tasks[i];
        final next = switch (h.status) { 'open' => 'in_progress', 'in_progress' => 'done', _ => null };
        return ListTile(
          leading: RoomChip(h.roomNo ?? ''),
          title: Row(children: [
            Icon(hkIcons[h.kind], size: 18, color: h.open ? cs.primary : cs.outline),
            const SizedBox(width: 6),
            Flexible(
              child: Text(tr('hk_${h.kind}'),
                  style: TextStyle(decoration: h.open ? null : TextDecoration.lineThrough, color: h.open ? null : cs.outline)),
            ),
          ]),
          subtitle: Text([
            tr('hs_${h.status}'),
            if (h.staffName != null) h.staffName!,
            if ((h.note ?? '').isNotEmpty) h.note!,
            if (h.doneAt != null) app.dateTime(h.doneAt!),
          ].join('  ·  ')),
          trailing: next == null
              ? const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32))
              : FilledButton.tonal(
                  onPressed: () async {
                    await Db.setHkStatus(h, next);
                    _load();
                  },
                  child: Text(tr('hk_next_$next')),
                ),
          onTap: () => _edit(h),
        );
      },
    );
  }

  Widget _boardTab() {
    final counts = <String, int>{for (final s in Room.statuses) s: _rooms.where((r) => r.status == s).length};
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in Room.statuses)
          Chip(
            avatar: Icon(roomIcons[s], size: 18, color: roomColors[s]),
            label: Text('${tr('rs_$s')}: ${counts[s]}'),
          ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final r in _rooms)
          InkWell(
            onTap: () async {
              await showRoomSheet(context, r);
              _load();
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 92,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: roomColors[r.status]!.withValues(alpha: 0.12),
                border: Border.all(color: roomColors[r.status]!, width: 1.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(children: [
                Text(r.number, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: roomColors[r.status])),
                Icon(roomIcons[r.status], size: 18, color: roomColors[r.status]),
                Text(r.occupied ? tr('occupied') : tr('vacant'), style: const TextStyle(fontSize: 11)),
              ]),
            ),
          ),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final open = _tasks.where((t) => t.open).length;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('housekeeping')),
        actions: [
          IconButton(
            tooltip: tr('add_stayovers'),
            icon: const Icon(Icons.playlist_add_check_rounded),
            onPressed: () async {
              final n = await Db.addStayoverTasks();
              if (mounted) toast(context, tr('stayovers_added').replaceAll('{n}', '$n'));
              _load();
            },
          ),
          if (app.multiStaff)
            IconButton(
              tooltip: tr('assigned_to'),
              icon: Icon(_who == null ? Icons.person_search_rounded : Icons.person_rounded),
              onPressed: () async {
                final s = await pickStaff(context, housekeepers: true);
                if (s == null) return;
                setState(() => _who = s.id == null ? null : s);
                _load();
              },
            ),
        ],
        bottom: TabBar(
          controller: _tc,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [Tab(text: '${tr('hk_tasks')} ($open)'), Tab(text: tr('room_board'))],
        ),
      ),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add_rounded)),
      body: TabBarView(controller: _tc, children: [_tasksTab(), _boardTab()]),
    );
  }
}
