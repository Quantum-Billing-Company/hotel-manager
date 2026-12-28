import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../hotel.dart';
import '../models.dart';
import '../widgets.dart';
import 'reservations.dart';

/// Colours offered for a room type on the tape chart.
const typeColors = [
  0xFF1E88E5,
  0xFF00897B,
  0xFF8E24AA,
  0xFFF4511E,
  0xFF6D4C41,
  0xFF3949AB,
  0xFFC0CA33,
  0xFFD81B60,
];

/// A coloured box with the room number, its status colour as a border.
class RoomChip extends StatelessWidget {
  const RoomChip(this.number, {super.key, this.status, this.big = false});
  final String number;
  final String? status;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final c = roomColors[status] ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: big ? 14 : 8, vertical: big ? 6 : 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        border: Border.all(color: c, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(number,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: big ? 20 : 13, color: c, letterSpacing: 0.5)),
    );
  }
}

/// Rooms, room types with their rates, seasons and promotion codes.
class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key, this.tab = 0});
  final int tab;

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> with SingleTickerProviderStateMixin {
  late final _tc = TabController(length: 3, vsync: this, initialIndex: widget.tab);
  List<Room> _rooms = [];
  List<RoomType> _types = [];
  List<Season> _seasons = [];
  List<Promo> _promos = [];
  String? _status;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() => setState(() {}));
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
    final rooms = await Db.rooms(status: _status);
    final types = await Db.roomTypes();
    final seasons = await Db.seasons();
    final promos = await Db.promos();
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _types = types;
      _seasons = seasons;
      _promos = promos;
    });
  }

  Future<void> _add() async {
    switch (_tc.index) {
      case 0:
        if (_types.isEmpty) {
          toast(context, tr('add_type_first'));
          _tc.animateTo(1);
          return;
        }
        await Navigator.push(context, MaterialPageRoute(builder: (_) => RoomForm(room: Room(number: '', typeId: _types.first.id))));
      case 1:
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const RoomTypeForm()));
      default:
        await _addRateRule();
    }
    _load();
  }

  Future<void> _addRateRule() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.wb_sunny_rounded),
            title: Text(tr('new_season')),
            subtitle: Text(tr('season_hint')),
            onTap: () => Navigator.pop(ctx, 'season'),
          ),
          ListTile(
            leading: const Icon(Icons.local_offer_rounded),
            title: Text(tr('new_promo')),
            subtitle: Text(tr('promo_hint')),
            onTap: () => Navigator.pop(ctx, 'promo'),
          ),
        ]),
      ),
    );
    if (!mounted) return;
    if (v == 'season') await editSeason(context, null, _types);
    if (v == 'promo') await editPromo(context, null);
  }

  Future<void> _roomActions(Room r) async {
    await showRoomSheet(context, r);
    _load();
  }

  Widget _roomsTab() {
    final cs = Theme.of(context).colorScheme;
    final floors = <String, List<Room>>{};
    for (final r in _rooms) {
      floors.putIfAbsent(r.floor ?? '', () => []).add(r);
    }
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
        child: Row(children: [
          for (final s in [null, ...Room.statuses])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                avatar: s == null ? null : Icon(roomIcons[s], size: 16, color: roomColors[s]),
                label: Text(s == null ? tr('all') : tr('rs_$s')),
                selected: _status == s,
                onSelected: (_) {
                  setState(() => _status = s);
                  _load();
                },
              ),
            ),
        ]),
      ),
      Expanded(
        child: _rooms.isEmpty
            ? Empty(icon: Icons.meeting_room_rounded, message: tr('no_rooms'))
            : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 88), children: [
                for (final f in floors.entries) ...[
                  if (f.key.isNotEmpty) SectionTitle('${tr('floor')} ${f.key}'),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final r in f.value)
                      SizedBox(
                        width: 150,
                        child: Card(
                          margin: EdgeInsets.zero,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _roomActions(r),
                            child: Container(
                              decoration: BoxDecoration(
                                  border: BorderDirectional(start: BorderSide(color: roomColors[r.status]!, width: 5))),
                              padding: const EdgeInsets.all(10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Text(r.number, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                                  const Spacer(),
                                  Icon(r.occupied ? Icons.person_rounded : Icons.person_outline_rounded,
                                      size: 20, color: r.occupied ? cs.primary : cs.outline),
                                ]),
                                Text(r.typeName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                                const SizedBox(height: 4),
                                Pill(tr('rs_${r.status}'), roomColors[r.status]!, icon: roomIcons[r.status]),
                                if (r.occupied) ...[
                                  const SizedBox(height: 4),
                                  Text(r.guest ?? '', maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w600)),
                                  if (r.departure != null)
                                    Text('${tr('departs')} ${app.date(r.departure!)}', style: TextStyle(fontSize: 11, color: cs.outline)),
                                ],
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ],
              ]),
      ),
    ]);
  }

  Widget _typesTab() => _types.isEmpty
      ? Empty(icon: Icons.king_bed_rounded, message: tr('no_types'))
      : ListView.separated(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: _types.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final t = _types[i];
            return ListTile(
              leading: CircleAvatar(backgroundColor: Color(t.color), child: const Icon(Icons.king_bed_rounded, color: Colors.white)),
              title: Text(t.label),
              subtitle: Text([
                '${t.rooms} ${tr('rooms_count')}',
                if ((t.beds ?? '').isNotEmpty) t.beds!,
                '${tr('max_guests')}: ${t.maxAdults}+${t.maxChildren}',
                if (t.weekendRate > 0) '${tr('weekend')}: ${app.money(t.weekendRate)}',
                if (t.hourRate > 0) '${tr('day_use')}: ${app.money(t.hourRate)}/${tr('hours')}',
              ].join(' • ')),
              trailing: Text(app.money(t.rate), style: const TextStyle(fontWeight: FontWeight.bold)),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => RoomTypeForm(type: t)));
                _load();
              },
            );
          },
        );

  Widget _ratesTab() {
    final cs = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.fromLTRB(8, 4, 8, 88), children: [
      SectionTitle(tr('seasons')),
      if (_seasons.isEmpty)
        Padding(padding: const EdgeInsets.all(12), child: Text(tr('season_hint'), style: TextStyle(color: cs.outline))),
      for (final s in _seasons)
        Card(
          child: ListTile(
            leading: const Icon(Icons.wb_sunny_rounded),
            title: Text(s.name),
            subtitle: Text([
              '${app.date(s.start)} - ${app.date(s.end)}',
              s.typeName ?? tr('all_types'),
              if (s.minNights > 0) '${tr('min_nights')}: ${s.minNights}',
            ].join(' • ')),
            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(app.money(s.rate), style: const TextStyle(fontWeight: FontWeight.bold)),
              if (s.weekendRate > 0) Text('${tr('weekend')} ${app.money(s.weekendRate)}', style: const TextStyle(fontSize: 11)),
            ]),
            onTap: () async {
              await editSeason(context, s, _types);
              _load();
            },
          ),
        ),
      SectionTitle(tr('promos')),
      if (_promos.isEmpty)
        Padding(padding: const EdgeInsets.all(12), child: Text(tr('promo_hint'), style: TextStyle(color: cs.outline))),
      for (final p in _promos)
        Card(
          child: ListTile(
            leading: Icon(Icons.local_offer_rounded, color: p.active ? cs.primary : cs.outline),
            title: Text(p.code, style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1)),
            subtitle: Text([
              if ((p.name ?? '').isNotEmpty) p.name!,
              if (p.start != null || p.end != null) '${p.start == null ? '…' : app.date(p.start!)} - ${p.end == null ? '…' : app.date(p.end!)}',
              if (p.minNights > 0) '${tr('min_nights')}: ${p.minNights}',
              if (!p.active) tr('inactive'),
            ].join(' • ')),
            trailing: Text(p.kind == 'pct' ? '${app.number(p.value)}%' : app.money(p.value),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            onTap: () async {
              await editPromo(context, p);
              _load();
            },
          ),
        ),
      SectionTitle(tr('long_stay')),
      Card(
        child: ListTile(
          leading: const Icon(Icons.date_range_rounded),
          title: Text(tr('long_stay_hint')),
          subtitle: Text(
              '7+ ${tr('nights')}: ${app.get('weekly_pct', '0')}%  •  28+ ${tr('nights')}: ${app.get('monthly_pct', '0')}%'),
          trailing: const Icon(Icons.edit_rounded),
          onTap: () async {
            final w = TextEditingController(text: app.get('weekly_pct'));
            final m = TextEditingController(text: app.get('monthly_pct'));
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(tr('long_stay')),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  NumField(controller: w, label: '7+ ${tr('nights')} %'),
                  const SizedBox(height: 12),
                  NumField(controller: m, label: '28+ ${tr('nights')} %'),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('save'))),
                ],
              ),
            );
            if (ok != true) return;
            await app.set('weekly_pct', app.number(parseNum(w.text) ?? 0));
            await app.set('monthly_pct', app.number(parseNum(m.text) ?? 0));
            setState(() {});
          },
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('rooms')),
        bottom: TabBar(
          controller: _tc,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: '${tr('rooms')} (${_rooms.length})'),
            Tab(text: tr('room_types')),
            Tab(text: tr('rates_offers')),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add_rounded)),
      body: TabBarView(controller: _tc, children: [_roomsTab(), _typesTab(), _ratesTab()]),
    );
  }
}

/// What to do with a room: its guest now, a new reservation, its status.
Future<void> showRoomSheet(BuildContext context, Room r) async {
  final v = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        ListTile(
          leading: RoomChip(r.number, status: r.status),
          title: Text(r.label),
          subtitle: Text([tr('rs_${r.status}'), if ((r.note ?? '').isNotEmpty) r.note!].join(' • ')),
        ),
        const Divider(height: 1),
        if (r.resId != null)
          ListTile(
            leading: const Icon(Icons.person_rounded),
            title: Text(r.guest ?? tr('reservation')),
            subtitle: Text(tr('open_stay')),
            onTap: () => Navigator.pop(ctx, 'stay'),
          )
        else
          ListTile(
            leading: const Icon(Icons.add_circle_outline_rounded),
            title: Text(tr('walk_in_here')),
            onTap: () => Navigator.pop(ctx, 'new'),
          ),
        for (final s in Room.statuses)
          if (s != r.status)
            ListTile(
              dense: true,
              leading: Icon(roomIcons[s], color: roomColors[s]),
              title: Text('${tr('mark_as')} ${tr('rs_$s')}'),
              onTap: () => Navigator.pop(ctx, 'st:$s'),
            ),
        ListTile(
          leading: const Icon(Icons.edit_rounded),
          title: Text(tr('edit_room')),
          onTap: () => Navigator.pop(ctx, 'edit'),
        ),
      ]),
    ),
  );
  if (v == null || !context.mounted) return;
  if (v == 'stay') {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationScreen(id: r.resId!)));
  } else if (v == 'new') {
    final today = dayOf(DateTime.now());
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ReservationForm(
                room: r, arrival: today, departure: today.add(const Duration(days: 1)), source: 'walk_in')));
  } else if (v == 'edit') {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => RoomForm(room: r)));
  } else if (v.startsWith('st:')) {
    final s = v.substring(3);
    String? note;
    if (s == 'out_of_order') {
      final c = TextEditingController(text: r.note ?? '');
      note = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('rs_out_of_order')),
          content: TextField(controller: c, autofocus: true, decoration: InputDecoration(labelText: tr('ooo_reason'))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('ok'))),
          ],
        ),
      );
      if (note == null) return;
      if (r.id != null) await Db.saveHkTask(HkTask(roomId: r.id!, kind: 'maintenance', note: note));
    }
    await Db.setRoomStatus(r.id!, s, note: s == 'out_of_order' ? note : '');
  }
}

/// Chooses a room free for [arrival]..[departure], of [typeId] first.
Future<Room?> pickRoom(BuildContext context,
    {required DateTime arrival, required DateTime departure, int? typeId, int? except}) {
  return showModalBottomSheet<Room>(
    context: context,
    isScrollControlled: true,
    builder: (_) => FractionallySizedBox(
        heightFactor: 0.8, child: _RoomPicker(arrival: arrival, departure: departure, typeId: typeId, except: except)),
  );
}

class _RoomPicker extends StatefulWidget {
  const _RoomPicker({required this.arrival, required this.departure, this.typeId, this.except});
  final DateTime arrival, departure;
  final int? typeId, except;

  @override
  State<_RoomPicker> createState() => _RoomPickerState();
}

class _RoomPickerState extends State<_RoomPicker> {
  List<Room>? _rooms;
  late bool _sameType = widget.typeId != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.freeRooms(widget.arrival, widget.departure,
        typeId: _sameType ? widget.typeId : null, except: widget.except);
    if (mounted) setState(() => _rooms = r);
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _rooms;
    return Column(children: [
      ListTile(
        title: Text(tr('free_rooms'), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${app.date(widget.arrival)} - ${app.date(widget.departure)}'),
        trailing: widget.typeId == null
            ? null
            : FilterChip(
                label: Text(tr('same_type')),
                selected: _sameType,
                onSelected: (v) {
                  setState(() => _sameType = v);
                  _load();
                },
              ),
      ),
      const Divider(height: 1),
      Expanded(
        child: rooms == null
            ? const Center(child: CircularProgressIndicator())
            : rooms.isEmpty
                ? Empty(icon: Icons.no_meeting_room_rounded, message: tr('no_free_rooms'))
                : ListView.separated(
                    itemCount: rooms.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = rooms[i];
                      return ListTile(
                        leading: RoomChip(r.number, status: r.status),
                        title: Text(r.typeName ?? ''),
                        subtitle: Text([
                          tr('rs_${r.status}'),
                          if ((r.floor ?? '').isNotEmpty) '${tr('floor')} ${r.floor}',
                          if (r.occupied) '${tr('occupied_now')}: ${r.guest ?? ''}',
                        ].join(' • ')),
                        onTap: () => Navigator.pop(context, r),
                      );
                    },
                  ),
      ),
    ]);
  }
}

class RoomForm extends StatefulWidget {
  const RoomForm({super.key, required this.room});
  final Room room;

  @override
  State<RoomForm> createState() => _RoomFormState();
}

class _RoomFormState extends State<RoomForm> {
  final _form = GlobalKey<FormState>();
  Room get r => widget.room;
  late final _number = TextEditingController(text: r.number);
  late final _floor = TextEditingController(text: r.floor ?? '');
  late final _lock = TextEditingController(text: r.lockRef ?? '');
  late final _note = TextEditingController(text: r.note ?? '');
  late final _count = TextEditingController(text: '1');
  late int? _type = r.typeId;
  List<RoomType> _types = [];

  @override
  void initState() {
    super.initState();
    Db.roomTypes().then((t) {
      if (mounted) setState(() => _types = t);
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final count = r.id == null ? (parseNum(_count.text) ?? 1).round().clamp(1, 200) : 1;
    final first = int.tryParse(_number.text.trim());
    if (count > 1 && first == null) {
      toast(context, tr('number_for_many'));
      return;
    }
    for (var i = 0; i < count; i++) {
      final number = count == 1 ? _number.text.trim() : '${first! + i}';
      final dup = await Db.roomByNumber(number, except: r.id);
      if (dup != null) {
        if (mounted) toast(context, tr('room_exists').replaceAll('{room}', number));
        return;
      }
    }
    for (var i = 0; i < count; i++) {
      final room = i == 0 ? r : Room(number: '');
      room
        ..number = count == 1 ? _number.text.trim() : '${first! + i}'
        ..typeId = _type
        ..floor = _floor.text.trim()
        ..lockRef = count == 1 ? _lock.text.trim() : null
        ..note = _note.text.trim();
      await Db.saveRoom(room);
    }
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final busy = await Db.reservations(roomId: r.id, statuses: Reservation.holding, limit: 1);
    if (!mounted) return;
    if (busy.isNotEmpty) {
      toast(context, tr('room_has_stays'));
      return;
    }
    if (!await confirm(context, tr('confirm_delete'))) return;
    await Db.deleteRoom(r.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12, width: 12);
    return Scaffold(
      appBar: BlueBar(
        title: Text(r.id == null ? tr('new_room') : '${tr('room')} ${r.number}'),
        actions: [
          if (r.id != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
          IconButton(onPressed: _save, icon: const Icon(Icons.check_rounded)),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(
              child: TextFormField(
                controller: _number,
                autofocus: r.number.isEmpty,
                decoration: InputDecoration(labelText: tr(r.id == null ? 'room_no_first' : 'room_no')),
                validator: (v) => (v ?? '').trim().isEmpty ? tr('required') : null,
              ),
            ),
            if (r.id == null) ...[gap, SizedBox(width: 110, child: NumField(controller: _count, label: tr('how_many')))],
          ]),
          gap,
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _types.any((t) => t.id == _type) ? _type : null,
            decoration: InputDecoration(labelText: tr('room_type'), prefixIcon: const Icon(Icons.king_bed_rounded)),
            items: [
              for (final t in _types) DropdownMenuItem(value: t.id, child: Text(t.label, maxLines: 1, overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) => setState(() => _type = v),
            validator: (v) => v == null ? tr('required') : null,
          ),
          gap,
          TextFormField(controller: _floor, decoration: InputDecoration(labelText: tr('floor'), prefixIcon: const Icon(Icons.stairs_rounded))),
          gap,
          TextFormField(
            controller: _lock,
            decoration: InputDecoration(
                labelText: tr('lock_ref'), helperText: tr('lock_ref_hint'), prefixIcon: const Icon(Icons.lock_rounded)),
          ),
          gap,
          TextFormField(controller: _note, decoration: InputDecoration(labelText: tr('note'))),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: Text(tr('save'))),
        ]),
      ),
    );
  }
}

class RoomTypeForm extends StatefulWidget {
  const RoomTypeForm({super.key, this.type});
  final RoomType? type;

  @override
  State<RoomTypeForm> createState() => _RoomTypeFormState();
}

class _RoomTypeFormState extends State<RoomTypeForm> {
  final _form = GlobalKey<FormState>();
  late final RoomType t = widget.type ?? RoomType(name: '');
  late final _name = TextEditingController(text: t.name);
  late final _code = TextEditingController(text: t.code ?? '');
  late final _rate = TextEditingController(text: numText(t.rate));
  late final _weekend = TextEditingController(text: numText(t.weekendRate));
  late final _hour = TextEditingController(text: numText(t.hourRate));
  late final _base = TextEditingController(text: '${t.baseAdults}');
  late final _maxA = TextEditingController(text: '${t.maxAdults}');
  late final _maxC = TextEditingController(text: '${t.maxChildren}');
  late final _extraA = TextEditingController(text: numText(t.extraAdult));
  late final _extraC = TextEditingController(text: numText(t.extraChild));
  late final _beds = TextEditingController(text: t.beds ?? '');
  late final _desc = TextEditingController(text: t.description ?? '');
  late int _color = t.color;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    int n(TextEditingController c, int d) => (parseNum(c.text) ?? d).round().clamp(0, 50);
    t
      ..name = _name.text.trim()
      ..code = _code.text.trim()
      ..rate = parseNum(_rate.text) ?? 0
      ..weekendRate = parseNum(_weekend.text) ?? 0
      ..hourRate = parseNum(_hour.text) ?? 0
      ..baseAdults = n(_base, 2)
      ..maxAdults = n(_maxA, 2)
      ..maxChildren = n(_maxC, 1)
      ..extraAdult = parseNum(_extraA.text) ?? 0
      ..extraChild = parseNum(_extraC.text) ?? 0
      ..beds = _beds.text.trim()
      ..description = _desc.text.trim()
      ..color = _color;
    if (t.maxAdults < t.baseAdults) t.maxAdults = t.baseAdults;
    await Db.saveRoomType(t);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    if (t.rooms > 0) {
      toast(context, tr('type_has_rooms'));
      return;
    }
    if (!await confirm(context, tr('confirm_delete'))) return;
    await Db.deleteRoomType(t.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12, width: 12);
    return Scaffold(
      appBar: BlueBar(
        title: Text(t.id == null ? tr('new_room_type') : t.name),
        actions: [
          if (t.id != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
          IconButton(onPressed: _save, icon: const Icon(Icons.check_rounded)),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Expanded(
              flex: 3,
              child: TextFormField(
                controller: _name,
                autofocus: t.name.isEmpty,
                decoration: InputDecoration(labelText: tr('name'), hintText: tr('type_name_hint')),
                validator: (v) => (v ?? '').trim().isEmpty ? tr('required') : null,
              ),
            ),
            gap,
            Expanded(child: TextFormField(controller: _code, decoration: InputDecoration(labelText: tr('code')))),
          ]),
          gap,
          Row(children: [
            Expanded(child: NumField(controller: _rate, label: tr('night_rate'), required: true)),
            gap,
            Expanded(child: NumField(controller: _weekend, label: tr('weekend_rate'))),
          ]),
          gap,
          NumField(controller: _hour, label: tr('hour_rate')),
          gap,
          SectionTitle(tr('guests_in_room')),
          Row(children: [
            Expanded(child: NumField(controller: _base, label: tr('base_adults'))),
            gap,
            Expanded(child: NumField(controller: _maxA, label: tr('max_adults'))),
            gap,
            Expanded(child: NumField(controller: _maxC, label: tr('max_children'))),
          ]),
          gap,
          Row(children: [
            Expanded(child: NumField(controller: _extraA, label: tr('extra_adult'))),
            gap,
            Expanded(child: NumField(controller: _extraC, label: tr('extra_child'))),
          ]),
          gap,
          TextFormField(controller: _beds, decoration: InputDecoration(labelText: tr('beds'), hintText: tr('beds_hint'))),
          gap,
          TextFormField(controller: _desc, maxLines: 2, decoration: InputDecoration(labelText: tr('description'))),
          gap,
          Wrap(spacing: 8, children: [
            for (final c in typeColors)
              InkWell(
                onTap: () => setState(() => _color = c),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(c),
                  child: _color == c ? const Icon(Icons.check_rounded, color: Colors.white, size: 18) : null,
                ),
              ),
          ]),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: Text(tr('save'))),
        ]),
      ),
    );
  }
}

Future<DateTime?> _pickDay(BuildContext context, DateTime? initial) => showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3 * 365)),
    );

/// Adds or edits a season: dates, room type (or all) and its rates.
Future<void> editSeason(BuildContext context, Season? s, List<RoomType> types) async {
  final now = dayOf(DateTime.now());
  final x = s ?? Season(name: '', start: now, end: now.add(const Duration(days: 30)));
  final name = TextEditingController(text: x.name);
  final rate = TextEditingController(text: numText(x.rate));
  final weekend = TextEditingController(text: numText(x.weekendRate));
  final min = TextEditingController(text: numText(x.minNights));
  var start = x.start, end = x.end;
  var type = x.typeId;
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(s == null ? tr('new_season') : s.name),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: s == null, decoration: InputDecoration(labelText: tr('season_name'), hintText: tr('season_name_hint'))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final d = await _pickDay(ctx, start);
                    if (d != null) setD(() => start = d);
                  },
                  child: Text('${tr('from')} ${app.date(start)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final d = await _pickDay(ctx, end);
                    if (d != null) setD(() => end = d);
                  },
                  child: Text('${tr('to')} ${app.date(end)}'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: type,
              decoration: InputDecoration(labelText: tr('room_type')),
              items: [
                DropdownMenuItem(value: null, child: Text(tr('all_types'))),
                for (final t in types) DropdownMenuItem(value: t.id, child: Text(t.label)),
              ],
              onChanged: (v) => setD(() => type = v),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: NumField(controller: rate, label: tr('night_rate'))),
              const SizedBox(width: 8),
              Expanded(child: NumField(controller: weekend, label: tr('weekend_rate'))),
            ]),
            const SizedBox(height: 12),
            NumField(controller: min, label: tr('min_nights')),
          ]),
        ),
        actions: [
          if (s != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(tr('delete'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(tr('save'))),
        ],
      ),
    ),
  );
  if (res == 'delete' && s?.id != null) {
    await Db.deleteSeason(s!.id!);
    return;
  }
  if (res != 'ok' || name.text.trim().isEmpty) return;
  x
    ..name = name.text.trim()
    ..start = start.isAfter(end) ? end : start
    ..end = start.isAfter(end) ? start : end
    ..typeId = type
    ..rate = parseNum(rate.text) ?? 0
    ..weekendRate = parseNum(weekend.text) ?? 0
    ..minNights = (parseNum(min.text) ?? 0).round();
  await Db.saveSeason(x);
}

/// Adds or edits a promotion code.
Future<void> editPromo(BuildContext context, Promo? p) async {
  final x = p ?? Promo(code: '');
  final code = TextEditingController(text: x.code);
  final name = TextEditingController(text: x.name ?? '');
  final value = TextEditingController(text: numText(x.value));
  final min = TextEditingController(text: numText(x.minNights));
  var kind = x.kind;
  DateTime? start = x.start, end = x.end;
  var active = x.active;
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(p == null ? tr('new_promo') : p.code),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: code,
              autofocus: p == null,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: tr('promo_code'), hintText: 'SUMMER25'),
            ),
            const SizedBox(height: 12),
            TextField(controller: name, decoration: InputDecoration(labelText: tr('description'))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: NumField(controller: value, label: tr('discount'))),
              const SizedBox(width: 8),
              SegmentedButton<String>(
                segments: [
                  const ButtonSegment(value: 'pct', label: Text('%')),
                  ButtonSegment(value: 'amount', label: Text(app.currency)),
                ],
                selected: {kind},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setD(() => kind = v.first),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final d = await _pickDay(ctx, start);
                    setD(() => start = d);
                  },
                  child: Text('${tr('from')} ${start == null ? '…' : app.date(start!)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    final d = await _pickDay(ctx, end);
                    setD(() => end = d);
                  },
                  child: Text('${tr('to')} ${end == null ? '…' : app.date(end!)}'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            NumField(controller: min, label: tr('min_nights')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('active')),
              value: active,
              onChanged: (v) => setD(() => active = v),
            ),
          ]),
        ),
        actions: [
          if (p != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(tr('delete'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(tr('save'))),
        ],
      ),
    ),
  );
  if (res == 'delete' && p?.id != null) {
    await Db.deletePromo(p!.id!);
    return;
  }
  if (res != 'ok' || code.text.trim().isEmpty) return;
  x
    ..code = code.text.trim().toUpperCase()
    ..name = name.text.trim()
    ..kind = kind
    ..value = parseNum(value.text) ?? 0
    ..start = start
    ..end = end
    ..minNights = (parseNum(min.text) ?? 0).round()
    ..active = active;
  await Db.savePromo(x);
}
