import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../channels.dart';
import '../db.dart';
import '../device.dart';
import '../hotel.dart';
import '../models.dart';
import '../save_file.dart';
import '../server/shop_server.dart';
import '../widgets.dart';

/// Booking sites: each room's calendar link with Booking.com, Airbnb,
/// Expedia, Agoda, Gathern and others, read on demand; this hotel's own
/// calendar links for the sites; and a channel manager account.
class ChannelsScreen extends StatefulWidget {
  const ChannelsScreen({super.key});

  @override
  State<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends State<ChannelsScreen> {
  List<Channel> _items = [];
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await Db.channels();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _syncAll() async {
    setState(() => _syncing = true);
    try {
      final (n, errors) = await syncAll();
      if (mounted) toast(context, errors.isEmpty ? tr('synced_n').replaceAll('{n}', '$n') : errors.join('\n'));
    } finally {
      if (mounted) setState(() => _syncing = false);
      _load();
    }
  }

  Future<void> _sync(Channel c) async {
    try {
      final r = await syncIcal(c);
      if (mounted) toast(context, '${c.name}: $r');
    } catch (e) {
      if (mounted) toast(context, '${c.name}: $e');
    }
    _load();
  }

  /// The address a booking site reads this room's calendar from: the shop
  /// server must be running on a PC the site can reach.
  Future<String?> _exportUrl(Channel c) async {
    final base = app.get('public_url');
    if (base.isNotEmpty) return '${base.endsWith('/') ? base.substring(0, base.length - 1) : base}/ical/${c.exportToken}.ics';
    if (!ShopServer.running) return null;
    final ips = await ShopServer.addresses();
    if (ips.isEmpty) return null;
    return 'http://${ips.first}:${ShopServer.port ?? Device.port}/ical/${c.exportToken}.ics';
  }

  Future<void> _actions(Channel c) async {
    final url = await _exportUrl(c);
    if (!mounted) return;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            leading: const Icon(Icons.public_rounded),
            title: Text('${c.name}  ·  ${tr('room')} ${c.roomNo ?? ''}'),
            subtitle: Text([
              if (c.lastSync != null) '${tr('last_sync')}: ${app.dateTime(c.lastSync!)}',
              if ((c.message ?? '').isNotEmpty) c.message!,
            ].join('\n')),
          ),
          const Divider(height: 1),
          if ((c.importUrl ?? '').isNotEmpty)
            ListTile(leading: const Icon(Icons.sync_rounded), title: Text(tr('sync_now')), onTap: () => Navigator.pop(ctx, 'sync')),
          ListTile(
            leading: const Icon(Icons.link_rounded),
            title: Text(tr('copy_export_link')),
            subtitle: Text(url ?? tr('export_needs_server')),
            enabled: url != null,
            onTap: () => Navigator.pop(ctx, 'copy'),
          ),
          ListTile(leading: const Icon(Icons.download_rounded), title: Text(tr('save_calendar')), onTap: () => Navigator.pop(ctx, 'save')),
          ListTile(leading: const Icon(Icons.edit_rounded), title: Text(tr('edit')), onTap: () => Navigator.pop(ctx, 'edit')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (v) {
      case 'sync':
        await _sync(c);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: url!));
        if (mounted) toast(context, tr('copied'));
      case 'save':
        final body = await calendarFor(c);
        if (body != null) await saveBytesAs('room-${c.roomNo ?? c.id}.ics', Uint8List.fromList(utf8.encode(body)));
      case 'edit':
        await editChannel(context, c);
        _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final channex = Channex.fromSettings();
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('booking_sites')),
        actions: [
          IconButton(
            tooltip: tr('sync_all'),
            icon: _syncing
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.sync_rounded),
            onPressed: _syncing ? null : _syncAll,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await editChannel(context, null);
          _load();
        },
        icon: const Icon(Icons.add_link_rounded),
        label: Text(tr('add_calendar')),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(8, 8, 8, 96), children: [
        Card(
          color: cs.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr('ical_how'), style: const TextStyle(fontSize: 13)),
          ),
        ),
        SectionTitle(tr('calendars')),
        if (_items.where((c) => c.kind == 'ical').isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(tr('no_calendars'), style: TextStyle(color: cs.outline))),
        for (final c in _items.where((c) => c.kind == 'ical'))
          Card(
            child: ListTile(
              leading: CircleAvatar(child: Icon(sourceIcons[c.source] ?? Icons.public_rounded, size: 20)),
              title: Text('${c.name}  ·  ${tr('room')} ${c.roomNo ?? ''}'),
              subtitle: Text([
                tr('src_${c.source}'),
                if (c.lastSync != null) '${tr('last_sync')} ${app.dateTime(c.lastSync!)}' else tr('never_synced'),
              ].join('  ·  ')),
              trailing: Icon(
                c.status == 'error' ? Icons.error_rounded : (c.status == 'clash' ? Icons.warning_rounded : Icons.check_circle_rounded),
                color: c.status == 'error' ? cs.error : (c.status == 'clash' ? Colors.orange.shade800 : (c.status == null ? cs.outline : Colors.green.shade700)),
              ),
              onTap: () => _actions(c),
            ),
          ),
        SectionTitle(tr('channel_manager')),
        Card(
          child: ListTile(
            leading: const Icon(Icons.hub_rounded),
            title: const Text('Channex'),
            subtitle: Text(channex == null ? tr('channex_hint') : tr('channex_ready')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const ChannexScreen()));
              setState(() {});
            },
          ),
        ),
      ]),
    );
  }
}

/// Adds or edits a booking site calendar for one room.
Future<void> editChannel(BuildContext context, Channel? c) async {
  final x = c ?? Channel(name: 'Booking.com', exportToken: newToken());
  final rooms = await Db.rooms();
  if (!context.mounted) return;
  final name = TextEditingController(text: x.name);
  final url = TextEditingController(text: x.importUrl ?? '');
  final comm = TextEditingController(text: numText(x.commissionPct));
  var room = x.roomId;
  var source = x.source;
  var active = x.active;
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(c == null ? tr('add_calendar') : x.name),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (final s in const ['booking', 'airbnb', 'expedia', 'agoda', 'gathern', 'other'])
                ChoiceChip(
                  label: Text(tr('src_$s')),
                  selected: source == s,
                  onSelected: (_) => setD(() {
                    source = s;
                    if (name.text.isEmpty || const ['Booking.com', 'Airbnb', 'Expedia', 'Agoda', 'Gathern'].contains(name.text)) {
                      name.text = {'booking': 'Booking.com', 'airbnb': 'Airbnb', 'expedia': 'Expedia', 'agoda': 'Agoda', 'gathern': 'Gathern'}[s] ?? '';
                    }
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(controller: name, decoration: InputDecoration(labelText: tr('name'))),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: rooms.any((r) => r.id == room) ? room : null,
              decoration: InputDecoration(labelText: tr('room')),
              items: [for (final r in rooms) DropdownMenuItem(value: r.id, child: Text(r.label))],
              onChanged: (v) => setD(() => room = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(labelText: tr('import_url'), helperText: tr('import_url_hint'), helperMaxLines: 3),
            ),
            const SizedBox(height: 12),
            NumField(controller: comm, label: tr('commission_pct')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('active')),
              value: active,
              onChanged: (v) => setD(() => active = v),
            ),
          ]),
        ),
        actions: [
          if (c != null) TextButton(onPressed: () => Navigator.pop(ctx, 'delete'), child: Text(tr('delete'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: Text(tr('save'))),
        ],
      ),
    ),
  );
  if (res == 'delete' && c?.id != null) {
    await Db.deleteChannel(c!.id!);
    return;
  }
  if (res != 'ok' || room == null || name.text.trim().isEmpty) return;
  x
    ..name = name.text.trim()
    ..roomId = room
    ..importUrl = url.text.trim()
    ..source = source
    ..commissionPct = parseNum(comm.text) ?? 0
    ..active = active;
  await Db.saveChannel(x);
}

/// The Channex channel manager: API key, property, and each room type
/// mapped to its Channex room type and rate plan.
class ChannexScreen extends StatefulWidget {
  const ChannexScreen({super.key});

  @override
  State<ChannexScreen> createState() => _ChannexScreenState();
}

class _ChannexScreenState extends State<ChannexScreen> {
  final _key = TextEditingController(text: app.get('channex_key'));
  final _prop = TextEditingController(text: app.get('channex_property'));
  final _host = TextEditingController(text: app.get('channex_host', 'app.channex.io'));
  List<RoomType> _types = [];
  final _roomIds = <int, TextEditingController>{};
  final _planIds = <int, TextEditingController>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Db.roomTypes().then((t) {
      final rooms = idMap('channex_rooms'), plans = idMap('channex_plans');
      if (!mounted) return;
      setState(() {
        _types = t;
        for (final x in t) {
          _roomIds[x.id!] = TextEditingController(text: rooms[x.id] ?? '');
          _planIds[x.id!] = TextEditingController(text: plans[x.id] ?? '');
        }
      });
    });
  }

  Future<void> _save() async {
    await app.set('channex_key', _key.text.trim());
    await app.set('channex_property', _prop.text.trim());
    await app.set('channex_host', _host.text.trim().isEmpty ? 'app.channex.io' : _host.text.trim());
    String join(Map<int, TextEditingController> m) =>
        [for (final e in m.entries) if (e.value.text.trim().isNotEmpty) '${e.key}=${e.value.text.trim()}'].join(',');
    await app.set('channex_rooms', join(_roomIds));
    await app.set('channex_plans', join(_planIds));
  }

  Future<void> _run(Future<String> Function(Channex c) f) async {
    await _save();
    final c = Channex.fromSettings();
    if (c == null) {
      toast(context, tr('channex_hint'));
      return;
    }
    setState(() => _busy = true);
    try {
      final msg = await f(c);
      if (mounted) toast(context, msg);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12, width: 12);
    final from = dayOf(DateTime.now());
    final to = from.add(const Duration(days: 365));
    return Scaffold(
      appBar: BlueBar(
        title: const Text('Channex'),
        actions: [
          IconButton(
            icon: const Icon(Icons.check_rounded),
            onPressed: () async {
              await _save();
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('channex_about'), style: const TextStyle(fontSize: 13)),
        gap,
        TextField(controller: _key, obscureText: true, decoration: InputDecoration(labelText: tr('api_key'))),
        gap,
        TextField(controller: _prop, decoration: InputDecoration(labelText: tr('property_id'))),
        gap,
        TextField(controller: _host, decoration: InputDecoration(labelText: tr('server_host'), helperText: 'app.channex.io / staging.channex.io')),
        SectionTitle(tr('map_room_types')),
        for (final t in _types)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              SizedBox(width: 90, child: Text(t.label, maxLines: 2)),
              gap,
              Expanded(child: TextField(controller: _roomIds[t.id], decoration: InputDecoration(labelText: tr('channex_room_type')))),
              gap,
              Expanded(child: TextField(controller: _planIds[t.id], decoration: InputDecoration(labelText: tr('channex_rate_plan')))),
            ]),
          ),
        gap,
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _run((c) async => (await c.test()) ?? tr('connected')),
            icon: const Icon(Icons.wifi_tethering_rounded),
            label: Text(tr('test_connection')),
          ),
          FilledButton.tonalIcon(
            onPressed: _busy
                ? null
                : () => _run((c) async {
                      await c.pushAvailability(from, to, idMap('channex_rooms'));
                      await c.pushRates(from, to, idMap('channex_plans'));
                      return tr('sent');
                    }),
            icon: const Icon(Icons.upload_rounded),
            label: Text(tr('send_ari')),
          ),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run((c) async {
                      final rev = idMap('channex_rooms');
                      final r = await c.pullBookings({for (final e in rev.entries) e.value: e.key});
                      return '${tr('bookings_pulled')}: $r';
                    }),
            icon: const Icon(Icons.download_rounded),
            label: Text(tr('pull_bookings')),
          ),
        ]),
        if (_busy) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
      ]),
    );
  }
}
