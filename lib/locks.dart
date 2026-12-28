import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'app_state.dart';
import 'db.dart';
import 'models.dart';

/// Room keys. The front desk issues a key for a stay (a card, a door code
/// or both) valid from check-in to check-out; check-out, a room move or a
/// lost card stops it.
///
/// Door locks are made by many vendors, each with its own encoder and
/// software. The app talks to them through a [LockSystem]:
/// - [ManualLocks]: no link to the locks. Staff encode the card on the
///   vendor's encoder as usual; the app records the card number, the room
///   and the dates, and prints the key sleeve.
/// - [CodeLocks]: keypad locks. The app makes a door code for the stay,
///   prints it on the sleeve and can send it to the guest.
/// - [TTLockSystem]: TTLock cloud locks (sold under many brands): the app
///   adds a door code (and an IC card when the card number is known) to the
///   lock for the dates of the stay, and deletes it at check-out. Needs a
///   TTLock developer account (client id and secret) and the hotel's TTLock
///   login.
/// - [BridgeLocks]: an encoder on the front desk PC (Salto, dormakaba,
///   ASSA ABLOY VingCard, Onity, MIWA and others) driven by a small bridge
///   program that takes the JSON requests below and calls the vendor's
///   SDK. Needs the vendor's SDK and licence.
abstract class LockSystem {
  String get id;

  /// Makes a key for [room] valid [from]..[to]. [cardNo] is the card read
  /// or typed at the desk, if any. Returns the key with what the lock
  /// system gave (a door code, its own reference).
  Future<KeyCard> issue(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to});

  /// Stops a key working (check-out, a lost card, a room move).
  Future<void> revoke(KeyCard k);

  /// Checks the connection; returns an error, or null when all is well.
  Future<String?> test();

  static const ids = ['manual', 'code', 'ttlock', 'bridge'];

  /// The lock system chosen in Settings.
  static LockSystem current() => switch (app.get('lock_system', 'manual')) {
        'code' => CodeLocks(),
        'ttlock' => TTLockSystem(
            clientId: app.get('ttlock_client_id'),
            clientSecret: app.get('ttlock_client_secret'),
            username: app.get('ttlock_user'),
            passwordMd5: app.get('ttlock_password_md5'),
            host: app.get('ttlock_host', 'euapi.ttlock.com'),
          ),
        'bridge' => BridgeLocks(app.get('lock_bridge_url'), app.get('lock_bridge_key')),
        _ => ManualLocks(),
      };
}

/// A door code of [digits] digits, never all one digit and never starting
/// with 0 (some keypads and lock apps drop a leading zero).
String newPin({int digits = 6, Random? rand}) {
  final r = rand ?? Random.secure();
  while (true) {
    final p = List.generate(digits, (i) => i == 0 ? 1 + r.nextInt(9) : r.nextInt(10)).join();
    if (p.split('').toSet().length > 1) return p;
  }
}

/// Records keys encoded by hand on the vendor's own encoder.
class ManualLocks implements LockSystem {
  @override
  String get id => 'manual';

  @override
  Future<KeyCard> issue(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to}) async =>
      KeyCard(
          resId: r.id, roomId: room.id!, roomNo: room.number, cardNo: cardNo, validFrom: from, validTo: to, system: id);

  @override
  Future<void> revoke(KeyCard k) async {}

  @override
  Future<String?> test() async => null;
}

/// Keypad locks: a new door code for each stay.
class CodeLocks implements LockSystem {
  @override
  String get id => 'code';

  @override
  Future<KeyCard> issue(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to}) async =>
      KeyCard(
        resId: r.id,
        roomId: room.id!,
        roomNo: room.number,
        cardNo: cardNo,
        pin: newPin(digits: int.tryParse(app.get('pin_digits', '6')) ?? 6),
        validFrom: from,
        validTo: to,
        system: id,
      );

  @override
  Future<void> revoke(KeyCard k) async {}

  @override
  Future<String?> test() async => null;
}

/// TTLock Open Platform (https://euopen.ttlock.com): door codes and IC
/// cards for a period, added through the lock's gateway.
class TTLockSystem implements LockSystem {
  TTLockSystem({
    required this.clientId,
    required this.clientSecret,
    required this.username,
    required this.passwordMd5,
    this.host = 'euapi.ttlock.com',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String clientId, clientSecret, username, passwordMd5, host;
  final http.Client _client;
  String? _token;

  @override
  String get id => 'ttlock';

  /// TTLock wants the password as its MD5, lower case.
  static String md5Of(String password) => md5.convert(utf8.encode(password)).toString();

  Future<Map<String, dynamic>> _post(String path, Map<String, String> body, {bool get = false}) async {
    final res = await (get ? _client.get(Uri.https(host, path, body)) : _client.post(Uri.https(host, path), body: body))
        .timeout(const Duration(seconds: 20));
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    final err = m['errcode'];
    if (res.statusCode != 200 || (err != null && err != 0)) {
      throw StateError('TTLock: ${m['errmsg'] ?? m['description'] ?? res.statusCode}');
    }
    return m;
  }

  Future<String> _accessToken() async {
    if (_token != null) return _token!;
    if (clientId.isEmpty || clientSecret.isEmpty || username.isEmpty || passwordMd5.isEmpty) {
      throw StateError(tr('lock_not_set'));
    }
    final m = await _post('/oauth2/token',
        {'clientId': clientId, 'clientSecret': clientSecret, 'username': username, 'password': passwordMd5});
    return _token = m['access_token'] as String;
  }

  Map<String, String> _base(String token) =>
      {'clientId': clientId, 'accessToken': token, 'date': '${DateTime.now().millisecondsSinceEpoch}'};

  @override
  Future<KeyCard> issue(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to}) async {
    final lockId = room.lockRef ?? '';
    if (lockId.isEmpty) throw StateError(tr('lock_ref_missing').replaceAll('{room}', room.number));
    final token = await _accessToken();
    final pin = newPin(digits: int.tryParse(app.get('pin_digits', '6')) ?? 6);
    final range = {'startDate': '${from.millisecondsSinceEpoch}', 'endDate': '${to.millisecondsSinceEpoch}'};
    final pw = await _post('/v3/keyboardPwd/add', {
      ..._base(token),
      'lockId': lockId,
      'keyboardPwd': pin,
      'keyboardPwdName': '${tr('reservation')} ${r.ticket}',
      'keyboardPwdType': '3',
      ...range,
      'addType': '2',
    });
    final refs = ['pwd:${pw['keyboardPwdId']}'];
    if ((cardNo ?? '').isNotEmpty) {
      final card = await _post('/v3/identityCard/addForReversedCardNumber', {
        ..._base(token),
        'lockId': lockId,
        'cardNumber': cardNo!,
        'cardName': '${tr('reservation')} ${r.ticket}',
        ...range,
        'addType': '2',
      });
      refs.add('card:${card['cardId']}');
    }
    return KeyCard(
      resId: r.id,
      roomId: room.id!,
      roomNo: room.number,
      cardNo: cardNo,
      pin: pin,
      validFrom: from,
      validTo: to,
      system: id,
      ref: '$lockId|${refs.join(',')}',
    );
  }

  @override
  Future<void> revoke(KeyCard k) async {
    final ref = k.ref ?? '';
    final bar = ref.indexOf('|');
    if (bar < 0) return;
    final lockId = ref.substring(0, bar);
    final token = await _accessToken();
    for (final part in ref.substring(bar + 1).split(',')) {
      final kv = part.split(':');
      if (kv.length != 2) continue;
      if (kv[0] == 'pwd') {
        await _post('/v3/keyboardPwd/delete', {..._base(token), 'lockId': lockId, 'keyboardPwdId': kv[1], 'deleteType': '2'});
      } else if (kv[0] == 'card') {
        await _post('/v3/identityCard/delete', {..._base(token), 'lockId': lockId, 'cardId': kv[1], 'deleteType': '2'});
      }
    }
  }

  @override
  Future<String?> test() async {
    try {
      final token = await _accessToken();
      await _post('/v3/lock/list', {..._base(token), 'pageNo': '1', 'pageSize': '1'}, get: true);
      return null;
    } catch (e) {
      return '$e';
    }
  }
}

/// An encoder bridge on the front desk PC. The app POSTs JSON to
/// `<url>/issue` and `<url>/revoke` with the header `x-key`:
///
///     {"room": "101", "lock": "101", "from": "2026-12-28T14:00:00",
///      "to": "2026-12-30T12:00:00", "card": "", "guest": "...", "res": 42}
///
/// and the bridge answers `{"ok": true, "card": "...", "pin": "...", "ref": "..."}`
/// (or `{"ok": false, "error": "..."}`) once the card is on the encoder.
class BridgeLocks implements LockSystem {
  BridgeLocks(this.url, this.key, {http.Client? client}) : _client = client ?? http.Client();
  final String url, key;
  final http.Client _client;

  @override
  String get id => 'bridge';

  Future<Map<String, dynamic>> _call(String op, Map<String, Object?> body) async {
    if (url.isEmpty) throw StateError(tr('lock_not_set'));
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    final res = await _client
        .post(Uri.parse('$base/$op'), headers: {'content-type': 'application/json', 'x-key': key}, body: jsonEncode(body))
        .timeout(const Duration(seconds: 60));
    final m = jsonDecode(res.body) as Map<String, dynamic>;
    if (m['ok'] != true) throw StateError('${m['error'] ?? res.statusCode}');
    return m;
  }

  @override
  Future<KeyCard> issue(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to}) async {
    final m = await _call('issue', {
      'room': room.number,
      'lock': room.lockRef ?? room.number,
      'from': from.toIso8601String(),
      'to': to.toIso8601String(),
      'card': cardNo ?? '',
      'guest': r.partyName ?? '',
      'res': r.id,
    });
    return KeyCard(
      resId: r.id,
      roomId: room.id!,
      roomNo: room.number,
      cardNo: (m['card'] as String?) ?? cardNo,
      pin: m['pin'] as String?,
      validFrom: from,
      validTo: to,
      system: id,
      ref: m['ref'] as String?,
    );
  }

  @override
  Future<void> revoke(KeyCard k) async {
    await _call('revoke', {'room': k.roomNo, 'card': k.cardNo ?? '', 'ref': k.ref ?? '', 'res': k.resId});
  }

  @override
  Future<String?> test() async {
    try {
      final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
      final res = await _client.get(Uri.parse('$base/ping'), headers: {'x-key': key}).timeout(const Duration(seconds: 8));
      return res.statusCode == 200 ? null : 'HTTP ${res.statusCode}';
    } catch (e) {
      return '$e';
    }
  }
}

/// Issues a key for the stay [r] in [room] with the chosen lock system and
/// keeps it. Valid from now (or the check-in time) to the check-out time.
Future<KeyCard> issueKey(Reservation r, Room room, {String? cardNo, required DateTime from, required DateTime to}) async {
  final sys = LockSystem.current();
  final k = await sys.issue(r, room, cardNo: cardNo, from: from, to: to);
  await Db.saveKeyCard(k);
  return k;
}

/// Stops [k] working: in the lock system, then here. A lock system that
/// can't be reached leaves the key marked with the error.
Future<void> revokeKey(KeyCard k, {String status = 'revoked'}) async {
  String? error;
  try {
    await (k.system == 'ttlock' || k.system == 'bridge' ? LockSystem.current() : ManualLocks()).revoke(k);
  } catch (e) {
    error = '$e';
  }
  k
    ..status = status
    ..revokedAt = DateTime.now()
    ..message = error;
  await Db.saveKeyCard(k);
  if (error != null) throw StateError(error);
}
