import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../locks.dart';
import '../models.dart';
import '../widgets.dart';

/// Room keys: every key issued and still working, and how the app talks to
/// the door locks.
class KeysScreen extends StatefulWidget {
  const KeysScreen({super.key});

  @override
  State<KeysScreen> createState() => _KeysScreenState();
}

class _KeysScreenState extends State<KeysScreen> {
  List<KeyCard> _items = [];
  bool _all = false;
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await Db.keyCards(activeOnly: !_all);
    final q = _q.text.trim();
    if (mounted) {
      setState(() => _items = q.isEmpty
          ? items
          : items.where((k) => (k.cardNo ?? '').contains(q) || (k.roomNo ?? '') == q || (k.guest ?? '').contains(q)).toList());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('keys')),
        actions: [
          IconButton(
            tooltip: tr('lock_system'),
            icon: const Icon(Icons.settings_rounded),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const LockSettingsScreen()));
              setState(() {});
            },
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('search_key')),
                onChanged: (_) => _load(),
              ),
            ),
            const SizedBox(width: 8),
            FilterChip(
              label: Text(tr('all')),
              selected: _all,
              onSelected: (v) {
                setState(() => _all = v);
                _load();
              },
            ),
          ]),
        ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.lock_rounded),
          title: Text('${tr('lock_system')}: ${tr('lock_${app.get('lock_system', 'manual')}')}'),
        ),
        Expanded(
          child: _items.isEmpty
              ? Empty(icon: Icons.key_off_rounded, message: tr('no_keys'))
              : ListView.separated(
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final k = _items[i];
                    return ListTile(
                      leading: Icon(k.active ? Icons.key_rounded : Icons.key_off_rounded,
                          color: k.active ? Colors.green.shade700 : cs.outline),
                      title: Text('${tr('room')} ${k.roomNo ?? ''}  ·  ${k.guest ?? ''}'),
                      subtitle: Text([
                        if ((k.cardNo ?? '').isNotEmpty) k.cardNo!,
                        if ((k.pin ?? '').isNotEmpty) '${tr('door_code')} ${k.pin}',
                        tr('ks_${k.status}'),
                        '${tr('until')} ${app.dateTime(k.validTo)}',
                        if ((k.message ?? '').isNotEmpty) k.message!,
                      ].join('  ·  ')),
                      trailing: k.active
                          ? IconButton(
                              tooltip: tr('key_lost'),
                              icon: const Icon(Icons.block_rounded),
                              onPressed: () async {
                                if (!await confirm(context, tr('revoke_key_confirm'))) return;
                                try {
                                  await revokeKey(k, status: 'lost');
                                } catch (e) {
                                  if (context.mounted) toast(context, '$e');
                                }
                                _load();
                              },
                            )
                          : null,
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// How the app talks to the door locks.
class LockSettingsScreen extends StatefulWidget {
  const LockSettingsScreen({super.key});

  @override
  State<LockSettingsScreen> createState() => _LockSettingsScreenState();
}

class _LockSettingsScreenState extends State<LockSettingsScreen> {
  late String _sys = app.get('lock_system', 'manual');
  final _digits = TextEditingController(text: app.get('pin_digits', '6'));
  final _clientId = TextEditingController(text: app.get('ttlock_client_id'));
  final _secret = TextEditingController(text: app.get('ttlock_client_secret'));
  final _user = TextEditingController(text: app.get('ttlock_user'));
  final _pass = TextEditingController();
  final _host = TextEditingController(text: app.get('ttlock_host', 'euapi.ttlock.com'));
  final _bridge = TextEditingController(text: app.get('lock_bridge_url'));
  final _bridgeKey = TextEditingController(text: app.get('lock_bridge_key'));
  bool _testing = false;

  Future<void> _save() async {
    await app.set('lock_system', _sys);
    await app.set('pin_digits', '${(parseNum(_digits.text) ?? 6).round().clamp(4, 10)}');
    await app.set('ttlock_client_id', _clientId.text.trim());
    await app.set('ttlock_client_secret', _secret.text.trim());
    await app.set('ttlock_user', _user.text.trim());
    if (_pass.text.isNotEmpty) await app.set('ttlock_password_md5', TTLockSystem.md5Of(_pass.text));
    await app.set('ttlock_host', _host.text.trim().isEmpty ? 'euapi.ttlock.com' : _host.text.trim());
    await app.set('lock_bridge_url', _bridge.text.trim());
    await app.set('lock_bridge_key', _bridgeKey.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('lock_system')),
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
        for (final id in LockSystem.ids)
          Card(
            child: RadioListTile<String>(
              value: id,
              groupValue: _sys,
              onChanged: (v) => setState(() => _sys = v ?? _sys),
              title: Text(tr('lock_$id')),
              subtitle: Text(tr('lock_hint_$id'), style: const TextStyle(fontSize: 12)),
            ),
          ),
        gap,
        if (_sys == 'code' || _sys == 'ttlock') NumField(controller: _digits, label: tr('pin_digits')),
        if (_sys == 'ttlock') ...[
          gap,
          TextField(controller: _clientId, decoration: const InputDecoration(labelText: 'Client ID')),
          gap,
          TextField(controller: _secret, obscureText: true, decoration: const InputDecoration(labelText: 'Client secret')),
          gap,
          TextField(controller: _user, decoration: InputDecoration(labelText: tr('ttlock_user'))),
          gap,
          TextField(
            controller: _pass,
            obscureText: true,
            decoration: InputDecoration(
                labelText: tr('ttlock_password'),
                helperText: app.get('ttlock_password_md5').isEmpty ? null : tr('password_saved')),
          ),
          gap,
          TextField(controller: _host, decoration: InputDecoration(labelText: tr('server_host'))),
          gap,
          Text(tr('ttlock_rooms_hint'), style: const TextStyle(fontSize: 12)),
        ],
        if (_sys == 'bridge') ...[
          gap,
          TextField(controller: _bridge, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: tr('bridge_url'), hintText: 'http://127.0.0.1:9300')),
          gap,
          TextField(controller: _bridgeKey, obscureText: true, decoration: InputDecoration(labelText: tr('bridge_key'))),
          gap,
          Text(tr('bridge_hint'), style: const TextStyle(fontSize: 12)),
        ],
        if (_sys == 'ttlock' || _sys == 'bridge') ...[
          gap,
          OutlinedButton.icon(
            onPressed: _testing
                ? null
                : () async {
                    setState(() => _testing = true);
                    await _save();
                    final err = await LockSystem.current().test();
                    if (!context.mounted) return;
                    setState(() => _testing = false);
                    toast(context, err ?? tr('connected'));
                  },
            icon: const Icon(Icons.wifi_tethering_rounded),
            label: Text(tr('test_connection')),
          ),
        ],
      ]),
    );
  }
}
