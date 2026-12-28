import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../hotel.dart';
import '../models.dart';
import '../widgets.dart';
import 'reservations.dart';

/// The tape chart: rooms down the side, days across, every stay as a bar.
/// Tap an empty night to book it; tap a bar to open the stay. Below it,
/// rooms left to sell per room type each night, with stays that still
/// need a room.
class TapeChartScreen extends StatefulWidget {
  const TapeChartScreen({super.key});

  @override
  State<TapeChartScreen> createState() => _TapeChartScreenState();
}

class _TapeChartScreenState extends State<TapeChartScreen> {
  static const _cell = 46.0, _row = 44.0, _side = 74.0;
  late DateTime _from = dayOf(DateTime.now()).subtract(const Duration(days: 1));
  int _days = 14;
  List<Room> _rooms = [];
  List<Reservation> _stays = [];
  List<RoomType> _types = [];
  Map<int, List<int>> _avail = {};

  @override
  void initState() {
    super.initState();
    Db.hotelChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.hotelChanged.removeListener(_load);
    super.dispose();
  }

  DateTime get _to => _from.add(Duration(days: _days));

  Future<void> _load() async {
    final rooms = await Db.rooms();
    final stays = await Db.chart(_from, _to);
    final types = await Db.roomTypes();
    final avail = await Db.availability(_from, _to);
    if (!mounted) return;
    setState(() {
      _rooms = rooms;
      _stays = stays;
      _types = types;
      _avail = avail;
    });
  }

  void _shift(int days) {
    setState(() => _from = _from.add(Duration(days: days)));
    _load();
  }

  Future<void> _book(Room r, DateTime day) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => ReservationForm(room: r, arrival: day, departure: day.add(const Duration(days: 1)))));
    _load();
  }

  Future<void> _open(Reservation x) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationScreen(id: x.id!)));
    _load();
  }

  Widget _header() {
    final today = dayOf(DateTime.now());
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      const SizedBox(width: _side),
      for (var i = 0; i < _days; i++)
        Builder(builder: (_) {
          final d = _from.add(Duration(days: i));
          final w = weekendNights().contains(d.weekday);
          return Container(
            width: _cell,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: d == today ? cs.primaryContainer : (w ? cs.surfaceContainerHigh : null),
              border: Border(right: BorderSide(color: cs.outlineVariant, width: 0.5)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(tr('wd_${d.weekday}'), style: const TextStyle(fontSize: 10)),
              Text('${d.day}/${d.month}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            ]),
          );
        }),
    ]);
  }

  Widget _roomRow(Room r) {
    final cs = Theme.of(context).colorScheme;
    final mine = _stays.where((x) => x.roomId == r.id && !x.dayUse).toList();
    final bars = <Widget>[];
    for (final x in mine) {
      final s = x.arrival.isBefore(_from) ? _from : x.arrival;
      final e = x.departure.isAfter(_to) ? _to : x.departure;
      final start = s.difference(_from).inDays, len = e.difference(s).inDays;
      if (len <= 0) continue;
      final c = resColors[x.status]!;
      bars.add(PositionedDirectional(
        start: start * _cell + (x.arrival.isBefore(_from) ? 0 : _cell / 2),
        top: 6,
        width: len * _cell - (x.arrival.isBefore(_from) ? 0 : _cell / 2) + (x.departure.isAfter(_to) ? 0 : _cell / 2) - 2,
        height: _row - 12,
        child: GestureDetector(
          onTap: () => _open(x),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: AlignmentDirectional.centerStart,
            decoration: BoxDecoration(
              color: c.withValues(alpha: x.status == 'checked_out' ? 0.35 : 0.9),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(x.partyName ?? '#${x.ticket}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ),
      ));
    }
    return SizedBox(
      height: _row,
      child: Row(children: [
        Container(
          width: _side,
          height: _row,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: roomColors[r.status]!, width: 4),
              bottom: BorderSide(color: cs.outlineVariant, width: 0.5),
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(r.number, style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(r.typeCode ?? r.typeName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: cs.outline)),
          ]),
        ),
        SizedBox(
          width: _days * _cell,
          height: _row,
          child: Stack(children: [
            Row(children: [
              for (var i = 0; i < _days; i++)
                GestureDetector(
                  onTap: r.outOfOrder ? null : () => _book(r, _from.add(Duration(days: i))),
                  child: Container(
                    width: _cell,
                    height: _row,
                    decoration: BoxDecoration(
                      color: r.outOfOrder ? cs.errorContainer.withValues(alpha: 0.4) : null,
                      border: Border(
                        right: BorderSide(color: cs.outlineVariant, width: 0.5),
                        bottom: BorderSide(color: cs.outlineVariant, width: 0.5),
                      ),
                    ),
                  ),
                ),
            ]),
            ...bars,
          ]),
        ),
      ]),
    );
  }

  Widget _availability() {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      for (final t in _types)
        Row(children: [
          Container(
            width: _side,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: AlignmentDirectional.centerStart,
            child: Text(t.code ?? t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          for (var i = 0; i < _days; i++)
            Builder(builder: (_) {
              final n = (_avail[t.id] ?? const [])[i];
              return Container(
                width: _cell,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: n <= 0 ? cs.errorContainer : (n == 1 ? Colors.orange.withValues(alpha: 0.15) : Colors.green.withValues(alpha: 0.10)),
                  border: Border(right: BorderSide(color: cs.outlineVariant, width: 0.5)),
                ),
                child: Text('$n', style: TextStyle(fontWeight: FontWeight.bold, color: n <= 0 ? cs.error : null)),
              );
            }),
        ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final unassigned = _stays.where((x) => x.roomId == null && x.live).toList();
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('tape_chart')),
        actions: [
          IconButton(tooltip: tr('earlier'), icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(app.rtl ? 7 : -7)),
          TextButton(
            onPressed: () {
              setState(() => _from = dayOf(DateTime.now()).subtract(const Duration(days: 1)));
              _load();
            },
            child: Text(tr('today'), style: const TextStyle(color: Colors.white)),
          ),
          IconButton(tooltip: tr('later'), icon: const Icon(Icons.chevron_right_rounded), onPressed: () => _shift(app.rtl ? -7 : 7)),
          PopupMenuButton<int>(
            icon: const Icon(Icons.calendar_view_week_rounded),
            onSelected: (v) {
              setState(() => _days = v);
              _load();
            },
            itemBuilder: (_) => [for (final d in [7, 14, 30]) PopupMenuItem(value: d, child: Text('$d ${tr('days')}'))],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationForm()));
          _load();
        },
        child: const Icon(Icons.add_rounded),
      ),
      body: _rooms.isEmpty
          ? Empty(icon: Icons.view_timeline_rounded, message: tr('no_rooms'))
          : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _header(),
                  for (final r in _rooms) _roomRow(r),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Text(tr('rooms_left'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  _availability(),
                ]),
              ),
              if (unassigned.isNotEmpty) ...[
                SectionTitle(tr('needs_room')),
                for (final x in unassigned) ResTile(x, onTap: () => _open(x)),
              ],
            ]),
    );
  }
}
