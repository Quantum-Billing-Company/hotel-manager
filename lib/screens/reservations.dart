import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../db.dart';
import '../hotel.dart';
import '../locks.dart';
import '../models.dart';
import '../print_docs.dart';
import '../receipt.dart';
import '../send.dart';
import '../widgets.dart';
import 'appointments.dart';
import 'clients.dart';
import 'invoice.dart';
import 'laundry.dart';
import 'products.dart';
import 'rooms.dart';
import 'scanner.dart';
import 'sell.dart';
import 'staff.dart';

/// Finds a reservation by scanning its barcode (on the registration card
/// and the key sleeve), or typing its number, the room or the booking
/// site's reference, and opens it.
Future<void> findReservation(BuildContext context) async {
  final c = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('find_reservation')),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(
          labelText: tr('res_or_room'),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: hasCameraScan
              ? IconButton(
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  onPressed: () async {
                    final v = await scanBarcode(ctx);
                    if (v != null && ctx.mounted) Navigator.pop(ctx, v);
                  },
                )
              : null,
        ),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(tr('ok'))),
      ],
    ),
  );
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  final r = await Db.reservationByCode(code);
  if (!context.mounted) return;
  if (r != null) {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationScreen(id: r.id!)));
  } else {
    toast(context, tr('res_not_found'));
  }
}

/// A reservation in a list: guest, room, dates, status and where it came from.
class ResTile extends StatelessWidget {
  const ResTile(this.r, {super.key, this.onTap});
  final Reservation r;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      leading: r.roomNo == null
          ? CircleAvatar(backgroundColor: cs.secondaryContainer, child: const Icon(Icons.meeting_room_outlined, size: 20))
          : RoomChip(r.roomNo!),
      title: Row(children: [
        if (r.vip) const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.star_rounded, size: 18, color: Color(0xFFC9A227))),
        Flexible(child: Text(r.partyName ?? tr('no_guest_yet'), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
      subtitle: Text([
        '${app.date(r.arrival)} → ${app.date(r.departure)}',
        r.dayUse ? tr('day_use') : '${r.nights} ${tr('nights')}',
        if ((r.typeName ?? '').isNotEmpty) r.typeName!,
        if (r.source != 'direct') tr('src_${r.source}'),
      ].join('  ·  ')),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('#${r.ticket}', style: TextStyle(fontSize: 11, color: cs.outline)),
        const SizedBox(height: 2),
        Pill(tr('rv_${r.status}'), resColors[r.status]!, icon: resIcons[r.status]),
      ]),
    );
  }
}

/// The front desk: today's arrivals, guests in the hotel, today's
/// departures, reservations to come, and past stays.
class ReservationsScreen extends StatefulWidget {
  const ReservationsScreen({super.key, this.tab = 0});
  final int tab;

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen> with SingleTickerProviderStateMixin {
  static const _tabs = ['arrivals', 'in_house', 'departures', 'upcoming', 'history'];
  late final _tc = TabController(length: _tabs.length, vsync: this, initialIndex: widget.tab);
  final _q = TextEditingController();
  List<Reservation>? _items;
  final _counts = <String, int>{};

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      if (!_tc.indexIsChanging) _load();
    });
    Db.hotelChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.hotelChanged.removeListener(_load);
    _tc.dispose();
    super.dispose();
  }

  Future<List<Reservation>> _list(String tab, String q) {
    final today = dayOf(DateTime.now());
    return switch (tab) {
      'arrivals' => Db.reservations(statuses: ['booked', 'confirmed'], arrival: today, q: q),
      'in_house' => Db.reservations(statuses: ['checked_in'], q: q),
      'departures' => Db.reservations(statuses: ['checked_in'], departure: today, q: q),
      'upcoming' => Db.reservations(statuses: ['booked', 'confirmed'], q: q),
      _ => Db.reservations(statuses: ['checked_out', 'cancelled', 'no_show'], q: q, limit: 200),
    };
  }

  Future<void> _load() async {
    final q = _q.text.trim();
    final items = await _list(_tabs[_tc.index], q);
    for (final t in _tabs.take(3)) {
      _counts[t] = (await _list(t, '')).length;
    }
    if (_tabs[_tc.index] == 'history') items.sort((a, b) => b.departure.compareTo(a.departure));
    if (mounted) setState(() => _items = items);
  }

  Future<void> _open(Reservation r) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationScreen(id: r.id!)));
    _load();
  }

  /// No-shows: arrivals from before today that never came.
  Future<void> _nightAudit() async {
    final today = dayOf(DateTime.now());
    final late = (await Db.reservations(statuses: ['booked', 'confirmed'], arrival: today.subtract(const Duration(days: 1))))
        .where((r) => !r.dayUse)
        .toList();
    final overdue = await Db.reservations(statuses: ['checked_in'], departure: today.subtract(const Duration(days: 1)));
    final hk = await Db.addStayoverTasks();
    if (!mounted) return;
    final mark = <int>{for (final r in late) r.id!};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('night_audit')),
          content: SizedBox(
            width: 420,
            child: ListView(shrinkWrap: true, children: [
              Text(tr('audit_stayovers').replaceAll('{n}', '$hk')),
              const SizedBox(height: 8),
              if (overdue.isNotEmpty) ...[
                Text(tr('audit_overdue'), style: const TextStyle(fontWeight: FontWeight.bold)),
                for (final r in overdue) Text('• ${r.roomNo ?? ''} ${r.partyName ?? ''} (${app.date(r.departure)})'),
                const SizedBox(height: 8),
              ],
              Text(late.isEmpty ? tr('audit_no_noshow') : tr('audit_noshow'), style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final r in late)
                CheckboxListTile(
                  dense: true,
                  value: mark.contains(r.id),
                  title: Text('#${r.ticket} ${r.partyName ?? ''}'),
                  subtitle: Text(app.date(r.arrival)),
                  onChanged: (v) => setD(() => v == true ? mark.add(r.id!) : mark.remove(r.id)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(late.isEmpty ? 'ok' : 'mark_no_show'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    for (final id in mark) {
      await Db.cancelReservation(id, noShow: true);
    }
    await app.set('last_audit', DateTime.now().toIso8601String());
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('front_desk')),
        actions: [
          IconButton(tooltip: tr('night_audit'), icon: const Icon(Icons.nightlight_round), onPressed: _nightAudit),
          IconButton(
            tooltip: tr('find_reservation'),
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: () async {
              await findReservation(context);
              _load();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tc,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [
            for (final t in _tabs) Tab(text: _counts[t] == null ? tr('tab_$t') : '${tr('tab_$t')} (${_counts[t]})'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationForm()));
          _load();
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('new_reservation')),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: TextField(
            controller: _q,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('search_res')),
            onChanged: (_) => _load(),
          ),
        ),
        Expanded(
          child: items == null
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? Empty(icon: Icons.event_available_rounded, message: tr('no_res_${_tabs[_tc.index]}'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) => ResTile(items[i], onTap: () => _open(items[i])),
                      ),
                    ),
        ),
      ]),
    );
  }
}

/// A new reservation, a walk-in, or changes to one: the guest, the dates,
/// the room type and room, the guests, the board, where it was booked, the
/// rate and the promotion code, with the price worked out as you go.
class ReservationForm extends StatefulWidget {
  const ReservationForm({super.key, this.reservation, this.guest, this.room, this.arrival, this.departure, this.source});
  final Reservation? reservation;
  final Party? guest;
  final Room? room;
  final DateTime? arrival, departure;
  final String? source;

  @override
  State<ReservationForm> createState() => _ReservationFormState();
}

class _ReservationFormState extends State<ReservationForm> {
  late final Reservation x = widget.reservation ??
      Reservation(
        arrival: widget.arrival ?? dayOf(DateTime.now()),
        departure: widget.departure ?? dayOf(DateTime.now()).add(const Duration(days: 1)),
        source: widget.source ?? 'direct',
        status: 'confirmed',
      );
  late final _ref = TextEditingController(text: x.sourceRef ?? '');
  late final _promo = TextEditingController(text: x.promoCode ?? '');
  late final _rate = TextEditingController(text: numText(x.rate));
  late final _hours = TextEditingController(text: x.hours > 0 ? app.number(x.hours) : '3');
  late final _eta = TextEditingController(text: x.eta ?? '');
  late final _guests = TextEditingController(text: x.guests ?? '');
  late final _note = TextEditingController(text: x.note ?? '');
  Party? _guest;
  Room? _room;
  Staff? _staff;
  List<RoomType> _types = [];
  List<Season> _seasons = [];
  late int? _type = x.typeId ?? widget.room?.typeId;
  late DateTime _arrival = x.arrival, _departure = x.departure;
  late int _adults = x.adults, _children = x.children;
  late String _board = x.board, _source = x.source;
  late bool _dayUse = x.dayUse;
  Promo? _promoFound;
  bool _saving = false;

  bool get _editing => x.id != null;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final types = await Db.roomTypes();
    final seasons = await Db.seasons();
    final g = widget.guest ?? await Db.party(x.partyId ?? -1);
    final room = widget.room ?? await Db.room(x.roomId);
    final st = x.staffId != null ? await Db.staffMember(x.staffId) : await defaultStaff();
    final promo = _promo.text.trim().isEmpty ? null : await Db.promoByCode(_promo.text);
    if (!mounted) return;
    setState(() {
      _types = types;
      _seasons = seasons;
      _guest = g;
      _room = room;
      _staff = st;
      _promoFound = promo;
      _type ??= room?.typeId ?? (types.isEmpty ? null : types.first.id);
      if (!_editing && g != null && g.vip) {}
    });
  }

  RoomType? get _t => _types.where((t) => t.id == _type).firstOrNull;

  Quote? get _quote {
    final t = _t;
    if (t == null) return null;
    return quoteStay(t, _arrival, _dayUse ? _arrival : _departure,
        seasons: _seasons,
        adults: _adults,
        children: _children,
        fixedRate: parseNum(_rate.text) ?? 0,
        dayUseHours: _dayUse ? (parseNum(_hours.text) ?? 1) : 0,
        promo: _promoFound,
        partyDiscountPct: _guest?.discountPct ?? 0,
        weeklyPct: double.tryParse(app.get('weekly_pct')) ?? 0,
        monthlyPct: double.tryParse(app.get('monthly_pct')) ?? 0);
  }

  Future<void> _pickGuest() async {
    final p = await pickClient(context);
    if (p == null || p.id == null) return;
    setState(() => _guest = p);
  }

  Future<void> _pickDates() async {
    if (_dayUse) {
      final d = await showDatePicker(
          context: context,
          initialDate: _arrival,
          firstDate: DateTime.now().subtract(const Duration(days: 30)),
          lastDate: DateTime.now().add(const Duration(days: 730)));
      if (d != null) {
        setState(() {
          _arrival = dayOf(d);
          _departure = _arrival;
        });
      }
      return;
    }
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 60)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      initialDateRange: DateTimeRange(start: _arrival, end: _departure.isAfter(_arrival) ? _departure : _arrival.add(const Duration(days: 1))),
      helpText: tr('stay_dates'),
    );
    if (r == null) return;
    setState(() {
      _arrival = dayOf(r.start);
      _departure = dayOf(r.end).isAfter(_arrival) ? dayOf(r.end) : _arrival.add(const Duration(days: 1));
    });
    await _checkRoom();
  }

  /// The chosen room may no longer be free for the new dates.
  Future<void> _checkRoom() async {
    if (_room?.id == null) return;
    final c = await Db.roomClashes(_room!.id!, _arrival, _dayUse ? _arrival : _departure, except: x.id);
    if (c.isNotEmpty && mounted) {
      toast(context, tr('room_taken').replaceAll('{room}', _room!.number).replaceAll('{res}', c.first.ticket));
      setState(() => _room = null);
    }
  }

  Future<void> _pickRoom() async {
    final r = await pickRoom(context, arrival: _arrival, departure: _dayUse ? _arrival : _departure, typeId: _type, except: x.id);
    if (r == null) return;
    setState(() {
      _room = r;
      _type = r.typeId;
    });
  }

  Future<void> _checkPromo() async {
    final code = _promo.text.trim();
    if (code.isEmpty) {
      setState(() => _promoFound = null);
      return;
    }
    final p = await Db.promoByCode(code);
    if (!mounted) return;
    setState(() => _promoFound = p);
    if (p == null) {
      toast(context, tr('promo_unknown'));
    } else if (!p.validFor(_arrival, _dayUse ? 0 : _departure.difference(_arrival).inDays)) {
      toast(context, tr('promo_not_valid'));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_guest?.id == null) {
      toast(context, tr('customer_required'));
      return;
    }
    final t = _t;
    if (t == null) {
      toast(context, tr('add_type_first'));
      return;
    }
    if (x.invoiced) {
      toast(context, tr('res_invoiced'));
      return;
    }
    final dep = _dayUse ? _arrival : _departure;
    if (_room != null) {
      final c = await Db.roomClashes(_room!.id!, _arrival, dep, except: x.id);
      if (c.isNotEmpty) {
        if (mounted) toast(context, tr('room_taken').replaceAll('{room}', _room!.number).replaceAll('{res}', c.first.ticket));
        return;
      }
    } else if (!_dayUse) {
      // Without a room, there must still be a room of the type left each night.
      final avail = await Db.availability(_arrival, dep);
      final left = (avail[t.id] ?? const <int>[]).fold<int>(1 << 30, (a, b) => b < a ? b : a);
      final mine = _editing && x.roomId == null && x.typeId == t.id ? 1 : 0;
      if (left + mine <= 0 && mounted && !await confirm(context, tr('type_full_confirm'))) return;
    }
    if (!mounted) return;
    if (_adults > t.maxAdults || _children > t.maxChildren) {
      if (!await confirm(context, tr('over_capacity').replaceAll('{max}', '${t.maxAdults}+${t.maxChildren}'))) return;
    }
    final q = _quote;
    if (q != null && q.minNights > 0 && mounted) {
      if (!await confirm(context, tr('min_nights_confirm').replaceAll('{n}', '${q.minNights}'))) return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    x
      ..partyId = _guest!.id
      ..partyName = _guest!.name
      ..partyPhone = _guest!.phone
      ..roomId = _room?.id
      ..roomNo = _room?.number
      ..typeId = t.id
      ..typeName = t.name
      ..arrival = _arrival
      ..departure = dep
      ..adults = _adults
      ..children = _children
      ..board = _board
      ..source = _source
      ..sourceRef = _ref.text.trim()
      ..promoCode = _promoFound?.code
      ..rate = parseNum(_rate.text) ?? 0
      ..dayUse = _dayUse
      ..hours = _dayUse ? (parseNum(_hours.text) ?? 1) : 0
      ..eta = _eta.text.trim()
      ..guests = _guests.text.trim()
      ..note = _note.text.trim()
      ..staffId = _staff?.id;
    try {
      await priceStay(x, promo: _promoFound, guest: _guest);
      await Db.saveReservation(x);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, '$e');
      }
      return;
    }
    if (!mounted) return;
    if (_editing) {
      Navigator.pop(context, true);
      return;
    }
    await Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => ReservationScreen(id: x.id!, justMade: true)), result: true);
  }

  Widget _stepper(String label, int value, int min, ValueChanged<int> set) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              Text(label, style: const TextStyle(fontSize: 12)),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    onPressed: value > min ? () => set(value - 1) : null, icon: const Icon(Icons.remove_circle_outline_rounded)),
                Text('$value', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                IconButton(onPressed: value < 20 ? () => set(value + 1) : null, icon: const Icon(Icons.add_circle_outline_rounded)),
              ]),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 12, width: 12);
    final q = _quote;
    final (tax, total) = q == null ? (0.0, 0.0) : app.applyTax(q.total);
    return Scaffold(
      appBar: BlueBar(
        title: Text(_editing ? '${tr('reservation')} #${x.ticket}' : tr('new_reservation')),
        actions: [IconButton(onPressed: _saving ? null : _save, icon: const Icon(Icons.check_rounded))],
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          color: _guest == null ? cs.secondaryContainer : null,
          child: ListTile(
            leading: CircleAvatar(child: Icon(_guest?.vip == true ? Icons.star_rounded : Icons.person_rounded)),
            title: Text(_guest?.name ?? tr('choose_client')),
            subtitle: Text(_guest == null
                ? tr('quick_customer')
                : [clientLine(_guest!), if (_guest!.discountPct > 0) '${tr('corporate_rate')} ${app.number(_guest!.discountPct)}%']
                    .where((s) => s.isNotEmpty)
                    .join('  ·  ')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _pickGuest,
          ),
        ),
        Card(
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Icons.wb_twilight_rounded),
              title: Text(tr('day_use')),
              subtitle: Text(tr('day_use_hint')),
              value: _dayUse,
              onChanged: (v) => setState(() {
                _dayUse = v;
                if (!v && !_departure.isAfter(_arrival)) _departure = _arrival.add(const Duration(days: 1));
              }),
            ),
            ListTile(
              leading: const Icon(Icons.date_range_rounded),
              title: Text(_dayUse
                  ? app.date(_arrival)
                  : '${app.date(_arrival)}  →  ${app.date(_departure)}'),
              subtitle: Text(_dayUse ? tr('day_use') : '${_departure.difference(_arrival).inDays} ${tr('nights')}'),
              trailing: const Icon(Icons.edit_calendar_rounded),
              onTap: _pickDates,
            ),
            if (_dayUse)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: NumField(controller: _hours, label: tr('hours_long'), onChanged: (_) => setState(() {})),
              ),
          ]),
        ),
        gap,
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: _types.any((t) => t.id == _type) ? _type : null,
          decoration: InputDecoration(labelText: tr('room_type'), prefixIcon: const Icon(Icons.king_bed_rounded)),
          items: [
            for (final t in _types)
              DropdownMenuItem(
                  value: t.id, child: Text('${t.label}  ·  ${app.money(t.rate)}', maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            _type = v;
            if (_room != null && _room!.typeId != v) _room = null;
          }),
        ),
        gap,
        Card(
          color: _room == null ? cs.surfaceContainerHigh : null,
          child: ListTile(
            leading: _room == null ? const Icon(Icons.meeting_room_outlined) : RoomChip(_room!.number, status: _room!.status),
            title: Text(_room == null ? tr('assign_room') : _room!.label),
            subtitle: Text(_room == null ? tr('assign_later') : tr('rs_${_room!.status}')),
            trailing: _room == null
                ? const Icon(Icons.chevron_right_rounded)
                : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _room = null)),
            onTap: _pickRoom,
          ),
        ),
        Row(children: [
          _stepper(tr('adults'), _adults, 1, (v) => setState(() => _adults = v)),
          _stepper(tr('children'), _children, 0, (v) => setState(() => _children = v)),
        ]),
        gap,
        DropdownButtonFormField<String>(
          initialValue: _board,
          decoration: InputDecoration(labelText: tr('board'), prefixIcon: const Icon(Icons.free_breakfast_rounded)),
          items: [for (final b in Reservation.boards) DropdownMenuItem(value: b, child: Text(tr('board_$b')))],
          onChanged: (v) => setState(() => _board = v ?? _board),
        ),
        gap,
        Text(tr('source'), style: TextStyle(color: cs.outline, fontSize: 12)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final s in Reservation.sources)
            ChoiceChip(
              avatar: Icon(sourceIcons[s], size: 16),
              label: Text(tr('src_$s')),
              selected: _source == s,
              onSelected: (_) => setState(() => _source = s),
            ),
        ]),
        if (!['direct', 'walk_in', 'phone'].contains(_source)) ...[
          gap,
          TextField(controller: _ref, decoration: InputDecoration(labelText: tr('booking_ref'), prefixIcon: const Icon(Icons.tag_rounded))),
        ],
        gap,
        Row(children: [
          Expanded(
            child: TextField(
              controller: _promo,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: tr('promo_code'),
                prefixIcon: Icon(Icons.local_offer_rounded, color: _promoFound != null ? Colors.green.shade700 : null),
              ),
              onSubmitted: (_) => _checkPromo(),
              onEditingComplete: _checkPromo,
            ),
          ),
          gap,
          Expanded(
            child: NumField(controller: _rate, label: tr('fixed_rate'), onChanged: (_) => setState(() {})),
          ),
        ]),
        if (q != null) ...[
          gap,
          Card(
            color: cs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                if (!_dayUse) KV(tr('average_rate'), app.money(q.average)),
                KV(tr('room_charges'), app.money(q.subtotal)),
                for (final r in q.reasons) KV(r, ''),
                if (q.discount > 0) KV(tr('discount'), '- ${app.money(q.discount)}'),
                if (tax > 0) KV(tr('tax'), app.money(tax)),
                const Divider(),
                KV(tr('total'), app.money(total), bold: true),
                if (q.minNights > 0) KV(tr('min_nights'), '${q.minNights}', color: cs.error),
              ]),
            ),
          ),
        ],
        gap,
        Row(children: [
          Expanded(
            child: TextField(
                controller: _eta,
                decoration: InputDecoration(labelText: tr('eta'), hintText: '22:30', prefixIcon: const Icon(Icons.schedule_rounded))),
          ),
          if (app.multiStaff) ...[
            gap,
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.support_agent_rounded),
                label: Text(_staff?.name ?? tr('no_staff'), overflow: TextOverflow.ellipsis),
                onPressed: () async {
                  final s = await pickStaff(context);
                  if (s != null) setState(() => _staff = s.id == null ? null : s);
                },
              ),
            ),
          ],
        ]),
        gap,
        TextField(controller: _guests, decoration: InputDecoration(labelText: tr('other_guests'), hintText: tr('other_guests_hint'))),
        gap,
        TextField(controller: _note, maxLines: 2, decoration: InputDecoration(labelText: tr('note'), hintText: tr('preferences_hint2'))),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
          icon: const Icon(Icons.check_circle_outline_rounded),
          label: Text(tr(_editing ? 'save' : 'book_it'), style: const TextStyle(fontSize: 18)),
        ),
      ]),
    );
  }
}

/// A reservation and its stay: the guest, the room, the dates, the steps
/// from booked to checked out, the bill with every charge, deposits, keys,
/// laundry and sessions, and the invoice at check-out.
class ReservationScreen extends StatefulWidget {
  const ReservationScreen({super.key, required this.id, this.justMade = false});
  final int id;
  final bool justMade;

  @override
  State<ReservationScreen> createState() => _ReservationScreenState();
}

class _ReservationScreenState extends State<ReservationScreen> {
  Reservation? _r;
  Party? _guest;
  Sale? _sale;
  List<KeyCard> _keys = [];
  List<LaundryOrder> _laundry = [];
  List<Appointment> _sessions = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await Db.reservation(widget.id);
    final g = r?.partyId == null ? null : await Db.party(r!.partyId!);
    final s = r?.saleId == null ? null : await Db.sale(r!.saleId!);
    final keys = await Db.keyCards(resId: widget.id);
    final laundry = await Db.laundryOrders(resId: widget.id);
    final sessions = await Db.resAppointments(widget.id);
    if (!mounted) return;
    setState(() {
      _r = r;
      _guest = g;
      _sale = s;
      _keys = keys;
      _laundry = laundry;
      _sessions = sessions;
    });
  }

  Reservation get r => _r!;

  /// Charges can change until the bill is invoiced.
  bool get _editable => !r.voided && !r.invoiced && r.status != 'cancelled' && r.status != 'no_show';

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _addCharge() async {
    final p = await pickProduct(context);
    if (p == null || !mounted) return;
    final it = chargeFrom(p);
    final edited = await _editLine(it, isNew: true);
    if (edited == null) return;
    await Db.postCharges(r.id!, [edited]);
    await _load();
  }

  Future<void> _addTyped() async {
    final edited = await _editLine(ResItem(name: '', kind: 'other'), isNew: true);
    if (edited == null || edited.name.isEmpty) return;
    await Db.postCharges(r.id!, [edited]);
    await _load();
  }

  Future<ResItem?> _editLine(ResItem it, {bool isNew = false}) async {
    final l = it.copy();
    final name = TextEditingController(text: l.name);
    final qty = TextEditingController(text: app.number(l.qty));
    final price = TextEditingController(text: numText(l.price));
    final note = TextEditingController(text: l.note ?? '');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(isNew ? tr('add_line') : tr('edit_line')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final k in productKinds)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(kindIcons[k], size: 16),
                    label: Text(kindName(k)),
                    selected: l.kind == k,
                    onSelected: (_) => setD(() => l.kind = k),
                  ),
              ]),
              const SizedBox(height: 12),
              TextField(controller: name, autofocus: l.name.isEmpty, decoration: InputDecoration(labelText: tr('description'))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: NumField(controller: qty, label: tr('qty'))),
                const SizedBox(width: 8),
                Expanded(child: NumField(controller: price, label: tr('unit_price'))),
              ]),
              const SizedBox(height: 12),
              TextField(controller: note, decoration: InputDecoration(labelText: tr('note'))),
            ]),
          ),
          actions: [
            if (!isNew) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(tr('delete'))),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(tr('ok'))),
          ],
        ),
      ),
    );
    if (res == null) return null;
    if (res == 'delete') {
      r.items.remove(it);
      await Db.saveReservation(r);
      await _load();
      return null;
    }
    l
      ..name = name.text.trim()
      ..qty = (parseNum(qty.text) ?? 1).clamp(0.01, 1e9).toDouble()
      ..price = (parseNum(price.text) ?? 0).clamp(0, 1e12).toDouble()
      ..note = note.text.trim().isEmpty ? null : note.text.trim();
    if (l.name.isEmpty) return null;
    return l;
  }

  Future<void> _tapLine(ResItem it) async {
    if (!_editable) return;
    if (it.isRoom) {
      toast(context, tr('room_line_hint'));
      return;
    }
    final edited = await _editLine(it);
    if (edited == null) return;
    final i = r.items.indexOf(it);
    if (i < 0) return;
    r.items[i] = edited;
    await Db.saveReservation(r);
    await _load();
  }

  Future<void> _deposit() async {
    final amount = TextEditingController();
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('take_deposit')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            NumField(controller: amount, label: tr('amount'), autofocus: true),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [for (final m in ['cash', 'card', 'transfer']) ButtonSegment(value: m, label: Text(tr(m)))],
              selected: {method},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setD(() => method = v.first),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('ok'))),
          ],
        ),
      ),
    );
    final a = parseNum(amount.text) ?? 0;
    if (ok != true || a <= 0) return;
    await Db.addDeposit(r, a, method: method);
    await _load();
    if (mounted) toast(context, tr('deposit_taken'));
  }

  /// Checks the guest in: a room, a word about a room not yet clean, the
  /// guest's ID, the key and the welcome message.
  Future<void> _checkIn() async {
    if (r.arrival.isAfter(dayOf(DateTime.now())) && !await confirm(context, tr('early_check_in'))) return;
    if (!mounted) return;
    var room = await Db.room(r.roomId);
    if (room == null) {
      room = await pickRoom(context, arrival: r.arrival, departure: r.dayUse ? r.arrival : r.departure, typeId: r.typeId, except: r.id);
      if (room == null || !mounted) return;
      r
        ..roomId = room.id
        ..roomNo = room.number;
      if (room.typeId != r.typeId) {
        r.typeId = room.typeId;
      }
      await priceStay(r);
      await Db.saveReservation(r);
    }
    if (!mounted) return;
    if (room.occupied && room.resId != r.id) {
      toast(context, tr('room_occupied').replaceAll('{room}', room.number));
      return;
    }
    if (!room.ready && !await confirm(context, tr('room_not_ready').replaceAll('{status}', tr('rs_${room.status}')))) return;
    if (!mounted) return;
    // The guest register needs an ID.
    final g = _guest;
    if (g != null && (g.idNo ?? '').isEmpty && app.get('require_id', '1') == '1') {
      final saved = await Navigator.push<Party>(context, MaterialPageRoute(builder: (_) => ClientForm(client: g, idFocus: true)));
      if (saved != null) _guest = saved;
      if (!mounted) return;
    }
    await Db.checkIn(r);
    await _load();
    if (!mounted) return;
    toast(context, tr('checked_in_toast').replaceAll('{room}', room.number));
    await _issueKey(first: true);
    if (!mounted) return;
    if ((r.partyPhone ?? '').isNotEmpty && await confirm(context, tr('send_welcome'))) {
      final pin = _keys.where((k) => k.active && (k.pin ?? '').isNotEmpty).firstOrNull?.pin;
      await whatsapp(r.partyPhone!, stayMessage(r, key: 'welcome_msg', pin: pin));
    }
  }

  /// Makes a key for the stay: the card number from the encoder or a USB
  /// card reader (optional), then the lock system, then the key sleeve.
  Future<void> _issueKey({bool first = false}) async {
    final room = await Db.room(r.roomId);
    if (room == null || !mounted) return;
    final card = TextEditingController();
    final sys = app.get('lock_system', 'manual');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${tr('issue_key')} · ${tr('room')} ${room.number}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('lock_hint_$sys'), style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: card,
            autofocus: true,
            decoration: InputDecoration(labelText: tr('card_no'), helperText: tr('card_no_hint'), prefixIcon: const Icon(Icons.credit_card_rounded)),
            onSubmitted: (_) => Navigator.pop(ctx, true),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(first ? 'later' : 'cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('issue_key'))),
        ],
      ),
    );
    if (ok != true) return;
    final from = DateTime.now();
    final to = at(r.dayUse ? r.arrival : r.departure, checkOutTime());
    try {
      final k = await issueKey(r, room, cardNo: card.text.trim(), from: from, to: r.dayUse ? from.add(Duration(minutes: (r.hours * 60).round())) : to);
      await _load();
      if (!mounted) return;
      toast(context, (k.pin ?? '').isEmpty ? tr('key_issued') : '${tr('key_issued')} · ${tr('door_code')}: ${k.pin}');
      if (app.printSleeve) await printKeySleeve(r, pin: k.pin, direct: app.autoPrint);
    } catch (e) {
      if (mounted) toast(context, '${tr('key_failed')}: $e');
    }
  }

  Future<void> _keyActions(KeyCard k) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.key_rounded),
            title: Text([if ((k.cardNo ?? '').isNotEmpty) k.cardNo!, if ((k.pin ?? '').isNotEmpty) '${tr('door_code')} ${k.pin}'].join(' · ')),
            subtitle: Text('${app.dateTime(k.validFrom)} - ${app.dateTime(k.validTo)}'),
          ),
          if (k.active) ...[
            ListTile(leading: const Icon(Icons.assignment_return_rounded), title: Text(tr('key_returned')), onTap: () => Navigator.pop(ctx, 'returned')),
            ListTile(leading: const Icon(Icons.report_rounded), title: Text(tr('key_lost')), onTap: () => Navigator.pop(ctx, 'lost')),
          ],
          ListTile(leading: const Icon(Icons.print_rounded), title: Text(tr('print_sleeve')), onTap: () => Navigator.pop(ctx, 'print')),
        ]),
      ),
    );
    if (v == null) return;
    if (v == 'print') {
      await _guard(() => printKeySleeve(r, pin: k.pin));
      return;
    }
    await _guard(() => revokeKey(k, status: v));
    await _load();
  }

  /// Moves the guest to another room: the old room is dirty, keys stop
  /// and a new key is made.
  Future<void> _moveRoom() async {
    final room = await pickRoom(context, arrival: dayOf(DateTime.now()), departure: r.departure, typeId: r.typeId, except: r.id);
    if (room == null || !mounted || room.id == r.roomId) return;
    final old = r.roomId;
    final reprice = r.typeId != room.typeId && await confirm(context, tr('reprice_confirm'));
    r
      ..roomId = room.id
      ..roomNo = room.number
      ..typeId = reprice ? room.typeId : r.typeId;
    if (reprice || r.items.where((i) => i.isRoom).isNotEmpty) await priceStay(r);
    await Db.saveReservation(r);
    if (r.inHouse && old != null) {
      await Db.setRoomStatus(old, 'dirty');
      await Db.saveHkTask(HkTask(roomId: old, kind: 'checkout', note: '${tr('moved_to')} ${room.number}'));
      for (final k in _keys.where((k) => k.active)) {
        try {
          await revokeKey(k);
        } catch (_) {}
      }
    }
    await _load();
    if (r.inHouse && mounted) await _issueKey();
  }

  /// Checks out: the invoice (if not made), the keys stop, the room goes
  /// to housekeeping.
  Future<void> _checkOut() async {
    final open = _laundry.where((l) => l.open).length;
    if (open > 0 && !await confirm(context, tr('laundry_open_confirm').replaceAll('{n}', '$open'))) return;
    if (!mounted) return;
    var s = _sale;
    if (s == null && r.items.isNotEmpty) {
      final made = await _invoice();
      if (!made || !mounted) return;
      await _load();
      s = _sale;
    }
    if (!mounted) return;
    if (s != null && s.due > 0.004 && !await confirm(context, tr('check_out_with_due').replaceAll('{due}', app.money(s.due)))) return;
    for (final k in _keys.where((k) => k.active)) {
      try {
        await revokeKey(k);
      } catch (e) {
        if (mounted) toast(context, '${tr('key_failed')}: $e');
      }
    }
    await Db.checkOut(r);
    await _load();
    if (!mounted) return;
    toast(context, tr('checked_out_toast'));
    if ((r.partyPhone ?? '').isNotEmpty && await confirm(context, tr('send_thanks'))) {
      await whatsapp(r.partyPhone!, stayMessage(r, key: 'thanks_msg', due: _sale?.due));
    }
  }

  /// Makes the invoice from the bill. Returns true when it was saved.
  Future<bool> _invoice() async {
    if (r.items.isEmpty) {
      toast(context, tr('nothing_to_bill'));
      return false;
    }
    final cart = Cart()
      ..setCustomer(_guest)
      ..fromReservation(r)
      ..staff = await Db.staffMember(r.staffId) ?? await defaultStaff();
    if (!mounted) return false;
    final done = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => CheckoutScreen(cart: cart)));
    await _load();
    return done == true || _sale != null;
  }

  Future<void> _advance() async {
    switch (r.nextStatus) {
      case 'confirmed':
        await Db.setReservation(r.id!, {'status': 'confirmed'});
        await _load();
        if (mounted && (r.partyPhone ?? '').isNotEmpty && await confirm(context, tr('send_confirmation_q'))) {
          await whatsapp(r.partyPhone!, stayMessage(r));
        }
      case 'checked_in':
        await _checkIn();
      case 'checked_out':
        await _checkOut();
    }
  }

  Future<void> _cancel({bool noShow = false}) async {
    final msg = tr(noShow ? 'no_show_confirm' : 'cancel_res_confirm') +
        (r.deposits > 0 ? '\n${tr('deposit_kept').replaceAll('{amount}', app.money(r.deposits))}' : '');
    if (!await confirm(context, msg)) return;
    await Db.cancelReservation(r.id!, noShow: noShow);
    await _load();
  }

  Widget _progress() {
    final cs = Theme.of(context).colorScheme;
    final at = Reservation.steps.indexOf(r.status);
    return Row(children: [
      for (var i = 0; i < Reservation.steps.length; i++)
        Expanded(
          child: Column(children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: i <= at ? resColors[Reservation.steps[i]] : cs.surfaceContainerHighest,
              child: Icon(resIcons[Reservation.steps[i]], size: 16, color: i <= at ? Colors.white : cs.outline),
            ),
            const SizedBox(height: 4),
            Text(tr('rv_${Reservation.steps[i]}'),
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 10, fontWeight: i == at ? FontWeight.bold : null)),
          ]),
        ),
    ]);
  }

  Widget _bill() {
    final cs = Theme.of(context).colorScheme;
    final net = (r.itemsTotal - r.discount).clamp(0, double.infinity).toDouble();
    final service = r2(net * app.servicePct / 100);
    final (tax, total) = app.applyTax(net + service);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.receipt_long_rounded, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('guest_folio'), style: const TextStyle(fontWeight: FontWeight.bold))),
            if (_editable) ...[
              IconButton(tooltip: tr('add_line'), icon: const Icon(Icons.playlist_add_rounded), onPressed: _addTyped),
              FilledButton.tonalIcon(onPressed: _addCharge, icon: const Icon(Icons.add_rounded), label: Text(tr('add_charge'))),
            ],
          ]),
          if (r.items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('no_charges'), textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
            ),
          for (final it in r.items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              onTap: () => _tapLine(it),
              leading: Icon(kindIcons[it.kind] ?? Icons.add_box_outlined, color: cs.primary),
              title: Text(it.name),
              subtitle: Text([
                '${app.number(it.qty)} × ${app.money(it.price)}',
                if (!it.isRoom) app.date(it.date),
                if ((it.note ?? '').isNotEmpty) it.note!,
              ].join('  ·  ')),
              trailing: Text(app.money(it.total), style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          if (r.items.isNotEmpty) ...[
            const Divider(),
            KV(tr('room_charges'), app.money(r.roomTotal)),
            if (r.extrasTotal > 0) KV(tr('extras'), app.money(r.extrasTotal)),
            if (r.discount > 0) KV('${tr('discount')}${(r.promoCode ?? '').isEmpty ? '' : ' (${r.promoCode})'}', '- ${app.money(r.discount)}'),
            if (service > 0) KV(tr('service'), app.money(service)),
            if (tax > 0) KV(tr('tax'), app.money(tax)),
            KV(tr('total'), app.money(total), bold: true),
            if (r.deposits > 0) KV(tr('deposit'), app.money(r.deposits), color: Colors.green.shade800),
            if (r.deposits > 0 && _sale == null)
              KV(tr('due'), app.money((total - r.deposits).clamp(0, double.infinity).toDouble()), bold: true, color: cs.error),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rr = _r;
    final cs = Theme.of(context).colorScheme;
    if (rr == null) return Scaffold(appBar: BlueBar(), body: const Center(child: CircularProgressIndicator()));
    final next = rr.nextStatus;
    final s = _sale;
    final cancelled = rr.status == 'cancelled' || rr.status == 'no_show';
    return Scaffold(
      appBar: BlueBar(
        title: Text('${tr('reservation')} #${rr.ticket}'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationForm(reservation: rr)));
                  _load();
                case 'move':
                  await _moveRoom();
                case 'deposit':
                  await _deposit();
                case 'key':
                  await _issueKey();
                case 'laundry':
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => LaundryForm(reservation: rr)));
                  _load();
                case 'session':
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => AppointmentForm(day: DateTime.now(), client: _guest, resId: rr.id, roomId: rr.roomId)));
                  _load();
                case 'registration':
                  await _guard(() => printRegistration(rr));
                case 'folio':
                  await _guard(() => printFolio(rr));
                case 'sleeve':
                  await _guard(() => printKeySleeve(rr, pin: _keys.where((k) => k.active).firstOrNull?.pin));
                case 'confirm_msg':
                  if ((rr.partyPhone ?? '').isNotEmpty) await whatsapp(rr.partyPhone!, stayMessage(rr));
                case 'guest':
                  if (rr.partyId != null) {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => ClientScreen(id: rr.partyId!)));
                    _load();
                  }
                case 'no_show':
                  await _cancel(noShow: true);
                case 'cancel':
                  await _cancel();
              }
            },
            itemBuilder: (_) => [
              if (!rr.invoiced && !cancelled) PopupMenuItem(value: 'edit', child: Text(tr('edit_reservation'))),
              if (rr.inHouse) PopupMenuItem(value: 'move', child: Text(tr('move_room'))),
              if (rr.live && rr.partyId != null) PopupMenuItem(value: 'deposit', child: Text(tr('take_deposit'))),
              if (rr.inHouse) PopupMenuItem(value: 'key', child: Text(tr('issue_key'))),
              if (rr.inHouse) PopupMenuItem(value: 'laundry', child: Text(tr('new_laundry'))),
              if (rr.live) PopupMenuItem(value: 'session', child: Text(tr('book_session'))),
              PopupMenuItem(value: 'registration', child: Text(tr('print_registration'))),
              PopupMenuItem(value: 'folio', child: Text(tr('print_folio'))),
              if (rr.inHouse) PopupMenuItem(value: 'sleeve', child: Text(tr('print_sleeve'))),
              if ((rr.partyPhone ?? '').isNotEmpty) PopupMenuItem(value: 'confirm_msg', child: Text(tr('send_confirmation'))),
              if (rr.partyId != null) PopupMenuItem(value: 'guest', child: Text(tr('client_file'))),
              if (rr.upcoming && !rr.arrival.isAfter(dayOf(DateTime.now()))) PopupMenuItem(value: 'no_show', child: Text(tr('mark_no_show'))),
              if (rr.upcoming) PopupMenuItem(value: 'cancel', child: Text(tr('cancel_reservation'))),
            ],
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
        if (widget.justMade) ...[
          Icon(Icons.check_circle_rounded, size: 56, color: Colors.green.shade700),
          Text(tr('res_made'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (rr.roomNo != null) RoomChip(rr.roomNo!, big: true) else Chip(label: Text(tr('no_room_yet'))),
                Pill(tr('rv_${rr.status}'), resColors[rr.status]!, icon: resIcons[rr.status]),
                if (rr.source != 'direct') Pill(tr('src_${rr.source}'), cs.secondary, icon: sourceIcons[rr.source]),
                if (rr.dayUse) Pill(tr('day_use'), const Color(0xFFEF6C00), icon: Icons.wb_twilight_rounded),
              ]),
              const SizedBox(height: 8),
              Text(
                rr.dayUse
                    ? '${app.date(rr.arrival)}  ·  ${app.number(rr.hours)} ${tr('hours_long')}'
                    : '${app.date(rr.arrival)}  →  ${app.date(rr.departure)}  ·  ${rr.nights} ${tr('nights')}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text([
                if ((rr.typeName ?? '').isNotEmpty) rr.typeName!,
                '${rr.adults} ${tr('adults')}${rr.children > 0 ? ' + ${rr.children} ${tr('children')}' : ''}',
                tr('board_${rr.board}'),
              ].join('  ·  ')),
              const SizedBox(height: 12),
              if (!cancelled) _progress(),
              if (next != null && !cancelled) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _advance,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.all(14), backgroundColor: resColors[next]),
                  icon: Icon(resIcons[next]),
                  label: Text(tr('rv_next_$next')),
                ),
              ],
              if (rr.inHouse && s == null)
                TextButton.icon(onPressed: _invoice, icon: const Icon(Icons.receipt_rounded), label: Text(tr('invoice_now'))),
            ]),
          ),
        ),
        Card(
          child: Column(children: [
            ListTile(
              leading: Icon(rr.vip ? Icons.star_rounded : Icons.person_rounded, color: rr.vip ? const Color(0xFFC9A227) : null),
              title: Text(rr.partyName ?? tr('no_guest_yet')),
              subtitle: Text([
                if ((rr.partyPhone ?? '').isNotEmpty) rr.partyPhone!,
                if ((_guest?.idNo ?? '').isNotEmpty) '${tr('id_${_guest!.idType ?? 'other'}')}: ${_guest!.idNo}',
                if ((_guest?.note ?? '').isNotEmpty) _guest!.note!,
              ].join('\n')),
              trailing: (rr.partyPhone ?? '').isEmpty
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: tr('call_customer'),
                        icon: const Icon(Icons.call_rounded),
                        onPressed: () => launchUrl(Uri(scheme: 'tel', path: rr.partyPhone)),
                      ),
                      IconButton(
                        tooltip: tr('whatsapp_chat'),
                        icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
                        onPressed: () => whatsapp(
                            rr.partyPhone!,
                            stayMessage(rr,
                                key: switch (rr.status) {
                                  'checked_in' => 'welcome_msg',
                                  'checked_out' => 'thanks_msg',
                                  _ => 'confirm_msg',
                                },
                                pin: _keys.where((k) => k.active).firstOrNull?.pin)),
                      ),
                    ]),
            ),
            if ((rr.sourceRef ?? '').isNotEmpty)
              ListTile(dense: true, leading: const Icon(Icons.tag_rounded), title: Text(tr('booking_ref')), trailing: Text(rr.sourceRef!)),
            if ((rr.eta ?? '').isNotEmpty)
              ListTile(dense: true, leading: const Icon(Icons.schedule_rounded), title: Text(tr('eta')), trailing: Text(rr.eta!)),
            if ((rr.guests ?? '').isNotEmpty)
              ListTile(dense: true, leading: const Icon(Icons.groups_rounded), title: Text(tr('other_guests')), subtitle: Text(rr.guests!)),
            if ((rr.note ?? '').isNotEmpty)
              ListTile(dense: true, leading: const Icon(Icons.sticky_note_2_rounded), title: Text(rr.note!)),
            if (app.multiStaff && rr.staffName != null)
              ListTile(dense: true, leading: const Icon(Icons.support_agent_rounded), title: Text(tr('staff_member')), trailing: Text(rr.staffName!)),
            ListTile(dense: true, leading: const Icon(Icons.edit_calendar_rounded), title: Text(tr('booked_on')), trailing: Text(app.dateTime(rr.date))),
            if (rr.checkedInAt != null)
              ListTile(dense: true, leading: Icon(resIcons['checked_in']), title: Text(tr('rv_checked_in')), trailing: Text(app.dateTime(rr.checkedInAt!))),
            if (rr.checkedOutAt != null)
              ListTile(dense: true, leading: Icon(resIcons['checked_out']), title: Text(tr('rv_checked_out')), trailing: Text(app.dateTime(rr.checkedOutAt!))),
          ]),
        ),
        _bill(),
        if (_keys.isNotEmpty || rr.inHouse)
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.vpn_key_rounded),
                title: Text(tr('keys'), style: const TextStyle(fontWeight: FontWeight.bold)),
                trailing: rr.inHouse ? TextButton(onPressed: _issueKey, child: Text(tr('issue_key'))) : null,
              ),
              for (final k in _keys)
                ListTile(
                  dense: true,
                  leading: Icon(k.active ? Icons.key_rounded : Icons.key_off_rounded, color: k.active ? Colors.green.shade700 : cs.outline),
                  title: Text([
                    if ((k.cardNo ?? '').isNotEmpty) k.cardNo!,
                    if ((k.pin ?? '').isNotEmpty) '${tr('door_code')} ${k.pin}',
                    if ((k.cardNo ?? '').isEmpty && (k.pin ?? '').isEmpty) tr('key_card'),
                  ].join('  ·  ')),
                  subtitle: Text([
                    '${tr('room')} ${k.roomNo ?? ''}',
                    tr('ks_${k.status}'),
                    '${tr('until')} ${app.dateTime(k.validTo)}',
                    if ((k.message ?? '').isNotEmpty) k.message!,
                  ].join('  ·  ')),
                  onTap: () => _keyActions(k),
                ),
            ]),
          ),
        if (_laundry.isNotEmpty)
          Card(
            child: Column(children: [
              ListTile(leading: const Icon(Icons.local_laundry_service_rounded), title: Text(tr('laundry'), style: const TextStyle(fontWeight: FontWeight.bold))),
              for (final l in _laundry)
                ListTile(
                  dense: true,
                  title: Text('#${l.ticket}  ·  ${app.number(l.pieces)} ${tr('pieces')}'),
                  subtitle: Text('${tr('ls_${l.status}')}  ·  ${app.dateTime(l.date)}'),
                  trailing: Text(app.money(l.total)),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => LaundryScreen(id: l.id!)));
                    _load();
                  },
                ),
            ]),
          ),
        if (_sessions.isNotEmpty)
          Card(
            child: Column(children: [
              ListTile(leading: const Icon(Icons.spa_rounded), title: Text(tr('appointments'), style: const TextStyle(fontWeight: FontWeight.bold))),
              for (final a in _sessions)
                ListTile(
                  dense: true,
                  leading: Icon(appointmentIcons[a.kind]),
                  title: Text('${tr('kind_${a.kind}')}  ·  ${app.dateTime(a.start)}'),
                  subtitle: Text([tr('st_${a.status}'), if (a.staffName != null) a.staffName!, if (a.price > 0) app.money(a.price)].join('  ·  ')),
                ),
            ]),
          ),
        if (s != null)
          Card(
            color: s.voided ? cs.errorContainer : null,
            child: ListTile(
              leading: const Icon(Icons.receipt_rounded),
              title: Text('${tr('invoice')} #${s.ticket}'),
              subtitle: Text([
                app.dateTime(s.date),
                if (s.voided) tr('voided') else if (s.due > 0.004) '${tr('due')}: ${app.money(s.due)}' else tr('paid_in_full'),
              ].join('  ·  ')),
              trailing: Text(app.money(s.total), style: const TextStyle(fontWeight: FontWeight.bold)),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => InvoiceScreen(id: s.id!)));
                _load();
              },
            ),
          ),
      ]),
    );
  }
}

/// Chooses a guest in the hotel (by room or name), to charge to their room.
Future<Reservation?> pickInHouse(BuildContext context) => showModalBottomSheet<Reservation>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.8, child: _InHousePicker()),
    );

class _InHousePicker extends StatefulWidget {
  const _InHousePicker();

  @override
  State<_InHousePicker> createState() => _InHousePickerState();
}

class _InHousePickerState extends State<_InHousePicker> {
  final _q = TextEditingController();
  List<Reservation>? _items;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await Db.reservations(statuses: ['checked_in'], q: _q.text.trim());
    items.sort((a, b) => (int.tryParse(a.roomNo ?? '') ?? 0).compareTo(int.tryParse(b.roomNo ?? '') ?? 0));
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: _q,
          autofocus: true,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('room_or_guest')),
          onChanged: (_) => _load(),
        ),
      ),
      Expanded(
        child: items == null
            ? const Center(child: CircularProgressIndicator())
            : items.isEmpty
                ? Empty(icon: Icons.hotel_rounded, message: tr('no_res_in_house'))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => ResTile(items[i], onTap: () => Navigator.pop(context, items[i])),
                  ),
      ),
    ]);
  }
}
