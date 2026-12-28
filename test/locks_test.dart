import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hotel_manager/locks.dart';
import 'package:hotel_manager/models.dart';

/// The lock systems' requests, against fake TTLock and bridge servers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final from = DateTime(2027, 1, 4, 14), to = DateTime(2027, 1, 6, 12);
  final stay = Reservation(id: 42, partyName: 'Huda', arrival: from, departure: to);
  final room = Room(id: 3, number: '204', lockRef: '987654');

  test('TTLock adds a door code and a card for the stay and deletes both', () async {
    final calls = <String>[];
    final client = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      final b = req.method == 'GET' ? req.url.queryParameters : Uri.splitQueryString(req.body);
      switch (req.url.path) {
        case '/oauth2/token':
          expect(b['password'], TTLockSystem.md5Of('secret'));
          return http.Response(jsonEncode({'access_token': 'T1'}), 200);
        case '/v3/keyboardPwd/add':
          expect(b['lockId'], '987654');
          expect(b['accessToken'], 'T1');
          expect(b['keyboardPwdType'], '3');
          expect(b['startDate'], '${from.millisecondsSinceEpoch}');
          expect(b['endDate'], '${to.millisecondsSinceEpoch}');
          return http.Response(jsonEncode({'keyboardPwdId': 11}), 200);
        case '/v3/identityCard/addForReversedCardNumber':
          expect(b['cardNumber'], 'C-77');
          return http.Response(jsonEncode({'cardId': 22}), 200);
        case '/v3/keyboardPwd/delete':
          expect(b['keyboardPwdId'], '11');
          return http.Response(jsonEncode({'errcode': 0}), 200);
        case '/v3/identityCard/delete':
          expect(b['cardId'], '22');
          return http.Response(jsonEncode({'errcode': 0}), 200);
        case '/v3/lock/list':
          return http.Response(jsonEncode({'list': []}), 200);
      }
      return http.Response(jsonEncode({'errcode': 1, 'errmsg': 'unknown'}), 200);
    });
    final t = TTLockSystem(
        clientId: 'id', clientSecret: 'sec', username: 'hotel', passwordMd5: TTLockSystem.md5Of('secret'), client: client);
    final k = await t.issue(stay, room, cardNo: 'C-77', from: from, to: to);
    expect(k.pin, matches(RegExp(r'^\d{6}$')));
    expect(k.ref, '987654|pwd:11,card:22');
    expect(k.system, 'ttlock');
    await t.revoke(k);
    expect(await t.test(), isNull);
    expect(calls.where((c) => c.endsWith('/oauth2/token')), hasLength(1), reason: 'the token is kept');
    expect(calls, contains('GET /v3/lock/list'));
  });

  test('TTLock errors and a room without a lock id are reported', () async {
    final client = MockClient((req) async => req.url.path == '/oauth2/token'
        ? http.Response(jsonEncode({'access_token': 'T'}), 200)
        : http.Response(jsonEncode({'errcode': -3, 'errmsg': 'Invalid lock'}), 200));
    final t = TTLockSystem(clientId: 'a', clientSecret: 'b', username: 'c', passwordMd5: 'd', client: client);
    expect(() => t.issue(stay, room, from: from, to: to), throwsA(predicate((e) => '$e'.contains('Invalid lock'))));
    expect(() => t.issue(stay, Room(id: 1, number: '101'), from: from, to: to), throwsStateError);
    expect(TTLockSystem(clientId: '', clientSecret: '', username: '', passwordMd5: '').test(), completion(isNotNull));
  });

  test('the encoder bridge gets the stay as JSON with its key', () async {
    final client = MockClient((req) async {
      expect(req.headers['x-key'], 'K');
      if (req.url.path == '/ping') return http.Response('ok', 200);
      final b = jsonDecode(req.body) as Map<String, dynamic>;
      if (req.url.path == '/issue') {
        expect(b['room'], '204');
        expect(b['lock'], '987654');
        expect(b['res'], 42);
        return http.Response(jsonEncode({'ok': true, 'card': 'E-5', 'ref': 'r9'}), 200);
      }
      if (req.url.path == '/revoke') {
        expect(b['ref'], 'r9');
        return http.Response(jsonEncode({'ok': false, 'error': 'encoder busy'}), 200);
      }
      return http.Response('', 404);
    });
    final b = BridgeLocks('http://192.168.1.5:9000/', 'K', client: client);
    final k = await b.issue(stay, room, from: from, to: to);
    expect(k.cardNo, 'E-5');
    expect(k.ref, 'r9');
    expect(() => b.revoke(k), throwsA(predicate((e) => '$e'.contains('encoder busy'))));
    expect(await b.test(), isNull);
  });

  test('door codes need no lock link', () async {
    final k = await CodeLocks().issue(stay, room, from: from, to: to);
    expect(k.pin, isNotEmpty);
    expect(k.system, 'code');
    final m = await ManualLocks().issue(stay, room, cardNo: '1234', from: from, to: to);
    expect(m.cardNo, '1234');
    expect(m.pin, isNull);
  });
}
