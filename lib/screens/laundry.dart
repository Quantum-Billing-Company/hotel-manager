import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../models.dart';
import '../widgets.dart';
import 'products.dart';
import 'reservations.dart';
import 'rooms.dart';

const laundryColors = {
  'received': Color(0xFF5C6BC0),
  'washing': Color(0xFF0288D1),
  'ready': Color(0xFF2E7D32),
  'delivered': Color(0xFF607D8B),
};

const laundryIcons = {
  'received': Icons.inventory_rounded,
  'washing': Icons.local_laundry_service_rounded,
  'ready': Icons.checkroom_rounded,
  'delivered': Icons.door_front_door_rounded,
};

/// Guests' laundry: bags collected from rooms, washed and returned, with
/// each garment charged to the guest's bill.
class LaundryOrdersScreen extends StatefulWidget {
  const LaundryOrdersScreen({super.key});

  @override
  State<LaundryOrdersScreen> createState() => _LaundryOrdersScreenState();
}

class _LaundryOrdersScreenState extends State<LaundryOrdersScreen> {
  List<LaundryOrder>? _items;
  bool _done = false;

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

  Future<void> _load() async {
    final items = await Db.laundryOrders(statuses: _done ? ['delivered'] : ['received', 'washing', 'ready'], limit: 200);
    if (mounted) setState(() => _items = items);
  }

  Future<void> _new() async {
    final r = await pickInHouse(context);
    if (r == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LaundryForm(reservation: r)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('laundry')),
        actions: [
          IconButton(
            tooltip: tr('ls_delivered'),
            icon: Icon(_done ? Icons.history_toggle_off_rounded : Icons.history_rounded),
            onPressed: () {
              setState(() => _done = !_done);
              _load();
            },
          ),
          IconButton(
            tooltip: tr('laundry_prices'),
            icon: const Icon(Icons.price_change_rounded),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductsScreen(kind: 'laundry'))),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _new,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('new_laundry')),
      ),
      body: items == null
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? Empty(icon: Icons.local_laundry_service_rounded, message: tr('no_laundry'))
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final l = items[i];
                    return ListTile(
                      leading: l.roomNo == null ? const Icon(Icons.local_laundry_service_rounded) : RoomChip(l.roomNo!),
                      title: Row(children: [
                        Flexible(child: Text(l.guest ?? '', overflow: TextOverflow.ellipsis)),
                        if (l.express)
                          Padding(
                              padding: const EdgeInsetsDirectional.only(start: 6),
                              child: Icon(Icons.bolt_rounded, size: 18, color: Colors.orange.shade800)),
                      ]),
                      subtitle: Text('#${l.ticket}  ·  ${app.dateTime(l.date)}  ·  ${app.money(l.total)}'),
                      trailing: Pill(tr('ls_${l.status}'), laundryColors[l.status] ?? cs.primary, icon: laundryIcons[l.status]),
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => LaundryScreen(id: l.id!)));
                        _load();
                      },
                    );
                  },
                ),
    );
  }
}

/// A laundry bag: the garments, the service of each and the price, and
/// express service with its surcharge.
class LaundryForm extends StatefulWidget {
  const LaundryForm({super.key, this.reservation, this.order});
  final Reservation? reservation;
  final LaundryOrder? order;

  @override
  State<LaundryForm> createState() => _LaundryFormState();
}

class _LaundryFormState extends State<LaundryForm> {
  late final LaundryOrder o = widget.order ??
      LaundryOrder(resId: widget.reservation?.id, roomId: widget.reservation?.roomId, roomNo: widget.reservation?.roomNo, guest: widget.reservation?.partyName);
  List<Product> _prices = [];
  late final List<LaundryItem> _items = [for (final i in o.items) LaundryItem.fromMap(i.toMap())];
  late bool _express = o.express;
  late final _note = TextEditingController(text: o.note ?? '');
  String _service = 'wash';
  bool _saving = false;

  double get _expressPct => double.tryParse(app.get('express_pct', '50')) ?? 50;

  @override
  void initState() {
    super.initState();
    Db.products(kind: 'laundry').then((p) {
      if (mounted) setState(() => _prices = p);
    });
  }

  double _price(Product p) {
    final base = switch (_service) {
      'dry' => p.dryPrice > 0 ? p.dryPrice : p.price,
      'press' => p.pressPrice > 0 ? p.pressPrice : p.price,
      _ => p.price,
    };
    return _express ? r2(base * (1 + _expressPct / 100)) : base;
  }

  void _add(Product p) {
    final i = _items.indexWhere((x) => x.productId == p.id && x.service == _service);
    setState(() {
      if (i >= 0) {
        _items[i].qty += 1;
      } else {
        _items.add(LaundryItem(productId: p.id, name: p.name, service: _service, price: _price(p)));
      }
    });
  }

  void _setExpress(bool v) {
    setState(() {
      _express = v;
      for (final it in _items) {
        final p = _prices.where((x) => x.id == it.productId).firstOrNull;
        if (p == null) continue;
        final keep = _service;
        _service = it.service;
        it.price = _price(p);
        _service = keep;
      }
    });
  }

  Future<void> _save() async {
    if (_items.isEmpty || _saving) {
      toast(context, tr('add_garments'));
      return;
    }
    setState(() => _saving = true);
    o
      ..express = _express
      ..note = _note.text.trim()
      ..items = [
        for (final i in _items)
          LaundryItem(
              productId: i.productId,
              name: i.service == 'wash' ? i.name : (i.name.contains('(') ? i.name : '${i.name} (${tr('svc_${i.service}')})'),
              service: i.service,
              qty: i.qty,
              price: i.price)
      ];
    if (o.readyAt == null) {
      final hours = double.tryParse(app.get(_express ? 'laundry_express_hours' : 'laundry_hours', _express ? '4' : '24')) ?? 24;
      o.readyAt = o.date.add(Duration(minutes: (hours * 60).round()));
    }
    await Db.saveLaundry(o);
    if (!mounted) return;
    toast(context, tr('laundry_saved'));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final total = _items.fold(0.0, (a, i) => a + i.total);
    return Scaffold(
      appBar: BlueBar(
        title: Text(o.id == null ? tr('new_laundry') : '${tr('laundry')} #${o.ticket}'),
        actions: [IconButton(onPressed: _saving ? null : _save, icon: const Icon(Icons.check_rounded))],
      ),
      body: Column(children: [
        ListTile(
          leading: o.roomNo == null ? const Icon(Icons.person_rounded) : RoomChip(o.roomNo!),
          title: Text(o.guest ?? ''),
          trailing: FilterChip(
            avatar: Icon(Icons.bolt_rounded, color: _express ? Colors.white : Colors.orange.shade800),
            label: Text('${tr('express')} +${app.number(_expressPct)}%'),
            selected: _express,
            selectedColor: Colors.orange.shade800,
            showCheckmark: false,
            labelStyle: TextStyle(color: _express ? Colors.white : null),
            onSelected: _setExpress,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SegmentedButton<String>(
            segments: [for (final s in LaundryItem.services) ButtonSegment(value: s, label: Text(tr('svc_$s')))],
            selected: {_service},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _service = v.first),
          ),
        ),
        Expanded(
          flex: 3,
          child: _prices.isEmpty
              ? Empty(icon: Icons.checkroom_rounded, message: tr('no_laundry_prices'))
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 140, childAspectRatio: 1.0, mainAxisSpacing: 6, crossAxisSpacing: 6),
                  itemCount: _prices.length,
                  itemBuilder: (_, i) {
                    final p = _prices[i];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _add(p),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(Icons.checkroom_rounded, color: cs.primary, size: 20),
                            Text(p.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                            Text(app.money(_price(p)), style: TextStyle(color: cs.primary, fontWeight: FontWeight.bold)),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const Divider(height: 1),
        Expanded(
          flex: 2,
          child: ListView(children: [
            for (final it in _items)
              ListTile(
                dense: true,
                title: Text(it.name),
                subtitle: Text('${tr('svc_${it.service}')}  ·  ${app.money(it.price)}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    icon: Icon(Icons.remove_circle_outline_rounded, color: cs.primary),
                    onPressed: () => setState(() {
                      it.qty -= 1;
                      if (it.qty <= 0) _items.remove(it);
                    }),
                  ),
                  Text(app.number(it.qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  IconButton(
                      icon: Icon(Icons.add_circle_outline_rounded, color: cs.primary), onPressed: () => setState(() => it.qty += 1)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: TextField(controller: _note, decoration: InputDecoration(labelText: tr('laundry_note'), hintText: tr('laundry_note_hint'))),
            ),
          ]),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(14)),
              child: Row(children: [
                const Icon(Icons.meeting_room_rounded),
                const SizedBox(width: 12),
                Expanded(child: Text(tr('charge_to_room'))),
                Text('${app.number(_items.fold(0.0, (a, i) => a + i.qty))} · ${app.money(total)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A laundry bag's progress: received, washing, ready, back in the room.
class LaundryScreen extends StatefulWidget {
  const LaundryScreen({super.key, required this.id});
  final int id;

  @override
  State<LaundryScreen> createState() => _LaundryScreenState();
}

class _LaundryScreenState extends State<LaundryScreen> {
  LaundryOrder? _o;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final o = await Db.laundryOrder(widget.id);
    if (mounted) setState(() => _o = o);
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final cs = Theme.of(context).colorScheme;
    if (o == null) return Scaffold(appBar: BlueBar(), body: const Center(child: CircularProgressIndicator()));
    final at = LaundryOrder.statuses.indexOf(o.status);
    final next = at + 1 < LaundryOrder.statuses.length ? LaundryOrder.statuses[at + 1] : null;
    return Scaffold(
      appBar: BlueBar(
        title: Text('${tr('laundry')} #${o.ticket}'),
        actions: [
          if (o.open)
            IconButton(
              icon: const Icon(Icons.edit_rounded),
              onPressed: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => LaundryForm(order: o)));
                _load();
              },
            ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                if (o.roomNo != null) RoomChip(o.roomNo!, big: true),
                const SizedBox(width: 12),
                Expanded(child: Text(o.guest ?? '', style: Theme.of(context).textTheme.titleMedium)),
                if (o.express) Pill(tr('express'), Colors.orange.shade800, icon: Icons.bolt_rounded),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                for (var i = 0; i < LaundryOrder.statuses.length; i++)
                  Expanded(
                    child: Column(children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: i <= at ? laundryColors[LaundryOrder.statuses[i]] : cs.surfaceContainerHighest,
                        child: Icon(laundryIcons[LaundryOrder.statuses[i]], size: 16, color: i <= at ? Colors.white : cs.outline),
                      ),
                      const SizedBox(height: 4),
                      Text(tr('ls_${LaundryOrder.statuses[i]}'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
              ]),
              if (next != null) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: laundryColors[next], padding: const EdgeInsets.all(14)),
                  onPressed: () async {
                    await Db.setLaundryStatus(o.id!, next);
                    _load();
                  },
                  icon: Icon(laundryIcons[next]),
                  label: Text(tr('ls_next_$next')),
                ),
              ],
            ]),
          ),
        ),
        Card(
          child: Column(children: [
            for (final it in o.items)
              ListTile(
                dense: true,
                title: Text(it.name),
                subtitle: Text('${app.number(it.qty)} × ${app.money(it.price)}'),
                trailing: Text(app.money(it.total), style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                KV(tr('pieces'), app.number(o.pieces)),
                KV(tr('total'), app.money(o.total), bold: true),
                KV(tr('received_at'), app.dateTime(o.date)),
                if (o.readyAt != null) KV(tr('ready_by'), app.dateTime(o.readyAt!)),
                if (o.deliveredAt != null) KV(tr('ls_delivered'), app.dateTime(o.deliveredAt!)),
                if ((o.note ?? '').isNotEmpty) KV(tr('note'), o.note!),
              ]),
            ),
          ]),
        ),
        if (o.resId != null)
          TextButton.icon(
            icon: const Icon(Icons.hotel_rounded),
            label: Text(tr('open_stay')),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReservationScreen(id: o.resId!))),
          ),
      ]),
    );
  }
}
