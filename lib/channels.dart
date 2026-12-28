import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'app_state.dart';
import 'db.dart';
import 'hotel.dart';
import 'models.dart';

/// Connections to booking sites.
///
/// iCal calendars work with no partner account: Booking.com, Airbnb,
/// Expedia/Vrbo, Agoda (for homes), Gathern, Google Vacation Rentals and
/// most channel managers give each room (listing) a calendar link to read,
/// and take a calendar link to read the hotel's own bookings. The app reads
/// the site's link on demand and blocks the room for each booking found,
/// and serves each room's calendar from the shop server for the site.
///
/// A calendar carries dates only (no guest details or prices), and sites
/// read the hotel's calendar every few hours, so a real-time two-way link
/// (rates, availability and full bookings for every site at once) needs a
/// channel manager account: see [Channex].

/// A random secret for a calendar link.
String newToken() {
  const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
  final r = Random.secure();
  return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
}

/// One booking read from a calendar.
class IcalEvent {
  final String uid;
  final DateTime start;
  final DateTime end;
  final String summary;
  final String? description;
  final bool cancelled;
  const IcalEvent(this.uid, this.start, this.end, this.summary, {this.description, this.cancelled = false});
}

/// Unfolds long lines (a line that starts with a space continues the last).
List<String> _unfold(String text) {
  final out = <String>[];
  for (final raw in const LineSplitter().convert(text)) {
    if ((raw.startsWith(' ') || raw.startsWith('\t')) && out.isNotEmpty) {
      out[out.length - 1] += raw.substring(1);
    } else {
      out.add(raw);
    }
  }
  return out;
}

DateTime? _icalDate(String v) {
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(v.trim());
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

String _unescape(String v) =>
    v.replaceAll(r'\n', '\n').replaceAll(r'\N', '\n').replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\\', r'\');

String _escape(String v) =>
    v.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll('\n', r'\n');

/// The bookings in an iCal calendar (VEVENTs with a start and an end date).
List<IcalEvent> parseIcal(String text) {
  final out = <IcalEvent>[];
  Map<String, String>? cur;
  for (final line in _unfold(text)) {
    if (line == 'BEGIN:VEVENT') {
      cur = {};
      continue;
    }
    if (line == 'END:VEVENT') {
      final c = cur;
      cur = null;
      if (c == null) continue;
      final s = _icalDate(c['DTSTART'] ?? ''), e = _icalDate(c['DTEND'] ?? '');
      if (s == null) continue;
      final end = e == null || !e.isAfter(s) ? s.add(const Duration(days: 1)) : e;
      out.add(IcalEvent(
        c['UID'] ?? '${dayKey(s)}-${dayKey(end)}',
        s,
        end,
        _unescape(c['SUMMARY'] ?? ''),
        description: c['DESCRIPTION'] == null ? null : _unescape(c['DESCRIPTION']!),
        cancelled: (c['STATUS'] ?? '').toUpperCase() == 'CANCELLED',
      ));
      continue;
    }
    if (cur == null) continue;
    final i = line.indexOf(':');
    if (i <= 0) continue;
    // "DTSTART;VALUE=DATE:20261228" -> DTSTART
    final key = line.substring(0, i).split(';').first.toUpperCase();
    cur[key] = line.substring(i + 1);
  }
  return out;
}

/// A room's calendar for a booking site to read: every live stay from
/// [stays] as a busy event, and out-of-order rooms blocked for a year.
/// Stays that came from [except] (that site's own bookings) are left out,
/// so a site never reads its own bookings back.
String buildIcal(String name, List<Reservation> stays, {int? except, bool blocked = false, DateTime? now}) {
  final b = StringBuffer()
    ..write('BEGIN:VCALENDAR\r\n')
    ..write('VERSION:2.0\r\n')
    ..write('PRODID:-//Quantum Billing//Quantum Hotel//EN\r\n')
    ..write('CALSCALE:GREGORIAN\r\n')
    ..write('METHOD:PUBLISH\r\n')
    ..write('X-WR-CALNAME:${_escape(name)}\r\n');
  String d(DateTime x) => '${x.year.toString().padLeft(4, '0')}${x.month.toString().padLeft(2, '0')}${x.day.toString().padLeft(2, '0')}';
  final stamp = (now ?? DateTime.now()).toUtc();
  final st = '${d(stamp)}T${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}00Z';
  void event(String uid, DateTime s, DateTime e, String summary) {
    b
      ..write('BEGIN:VEVENT\r\n')
      ..write('UID:$uid\r\n')
      ..write('DTSTAMP:$st\r\n')
      ..write('DTSTART;VALUE=DATE:${d(s)}\r\n')
      ..write('DTEND;VALUE=DATE:${d(e)}\r\n')
      ..write('SUMMARY:${_escape(summary)}\r\n')
      ..write('END:VEVENT\r\n');
  }

  for (final r in stays) {
    if (!r.live || r.dayUse) continue;
    if (except != null && r.channelId == except) continue;
    event('res-${r.id}@quantum-hotel', r.arrival, r.departure, 'Reserved');
  }
  if (blocked) {
    final today = dayOf(now ?? DateTime.now());
    event('blocked@quantum-hotel', today, today.add(const Duration(days: 365)), 'Not available');
  }
  b.write('END:VCALENDAR\r\n');
  return b.toString();
}

/// The calendar a site reads for [c]'s room, built from the database.
Future<String?> calendarFor(Channel c) async {
  if (c.roomId == null) return null;
  final room = await Db.room(c.roomId);
  if (room == null) return null;
  final today = dayOf(DateTime.now());
  final stays = await Db.reservations(
      roomId: room.id, statuses: Reservation.holding, from: today, to: today.add(const Duration(days: 730)));
  return buildIcal('${app.storeName.isEmpty ? tr('app') : app.storeName} ${room.number}', stays,
      except: c.id, blocked: room.outOfOrder);
}

/// What a sync did.
class SyncResult {
  int added = 0, updated = 0, cancelled = 0;
  final clashes = <String>[];
  @override
  String toString() => '+$added  ~$updated  -$cancelled${clashes.isEmpty ? '' : '  !${clashes.length}'}';
}

/// Reads [c]'s calendar from the site and brings its bookings up to date:
/// new ones are added as reservations for the room (with the site as the
/// source), changed dates are moved, and bookings gone from the calendar
/// (or cancelled) are cancelled if the guest has not checked in.
Future<SyncResult> syncIcal(Channel c, {http.Client? client, String? body}) async {
  final res = SyncResult();
  try {
    if (c.roomId == null || (c.importUrl ?? '').isEmpty) throw StateError(tr('channel_incomplete'));
    final text = body ??
        (await (client ?? http.Client())
                .get(Uri.parse(c.importUrl!), headers: {'User-Agent': 'QuantumHotel/1.0'}).timeout(const Duration(seconds: 30)))
            .body;
    if (!text.contains('BEGIN:VCALENDAR')) throw StateError(tr('not_a_calendar'));
    final events = parseIcal(text);
    final room = await Db.room(c.roomId);
    final today = dayOf(DateTime.now());
    final seen = <String>{};
    for (final e in events) {
      if (!e.end.isAfter(today)) continue;
      seen.add(e.uid);
      final old = await Db.reservationByRef(c.id!, e.uid);
      if (e.cancelled) {
        if (old != null && old.upcoming) {
          await Db.cancelReservation(old.id!);
          res.cancelled++;
        }
        continue;
      }
      if (old != null) {
        if (old.arrival != e.start || old.departure != e.end) {
          if (old.upcoming) {
            old
              ..arrival = e.start
              ..departure = e.end;
            await priceStay(old);
            await Db.saveReservation(old);
            res.updated++;
          }
        }
        continue;
      }
      final clash = await Db.roomClashes(c.roomId!, e.start, e.end);
      final x = Reservation(
        roomId: c.roomId,
        roomNo: room?.number,
        typeId: room?.typeId,
        arrival: e.start,
        departure: e.end,
        source: c.source,
        sourceRef: e.uid,
        channelId: c.id,
        status: 'confirmed',
        note: [c.name, if (e.summary.isNotEmpty) e.summary, if ((e.description ?? '').isNotEmpty) e.description!]
            .join(' · '),
      );
      await priceStay(x);
      await Db.saveReservation(x);
      res.added++;
      if (clash.isNotEmpty) res.clashes.add('${room?.number ?? ''} ${app.date(e.start)}: #${clash.first.ticket}');
    }
    // Bookings the calendar no longer shows were cancelled on the site.
    final mine = await Db.reservations(roomId: c.roomId, statuses: ['booked', 'confirmed'], from: today, to: today.add(const Duration(days: 730)));
    for (final r in mine) {
      if (r.channelId == c.id && !seen.contains(r.sourceRef)) {
        await Db.cancelReservation(r.id!);
        res.cancelled++;
      }
    }
    c
      ..lastSync = DateTime.now()
      ..status = res.clashes.isEmpty ? 'ok' : 'clash'
      ..message = res.clashes.isEmpty ? res.toString() : '${res.toString()}\n${res.clashes.join('\n')}';
  } catch (e) {
    c
      ..lastSync = DateTime.now()
      ..status = 'error'
      ..message = '$e';
    await Db.saveChannel(c);
    rethrow;
  }
  await Db.saveChannel(c);
  return res;
}

/// Reads every active iCal channel. Returns (channels read, errors).
Future<(int, List<String>)> syncAll() async {
  var n = 0;
  final errors = <String>[];
  for (final c in await Db.channels()) {
    if (!c.active || c.kind != 'ical' || (c.importUrl ?? '').isEmpty) continue;
    try {
      await syncIcal(c);
      n++;
    } catch (e) {
      errors.add('${c.name} ${c.roomNo ?? ''}: $e');
    }
  }
  return (n, errors);
}

/// Channex (https://channex.io), a channel manager that connects one hotel
/// to Booking.com, Expedia, Airbnb, Agoda and hundreds of other sites with
/// rates, availability and full bookings. Needs a Channex account and API
/// key, the property id, and each room type and rate plan mapped to its
/// Channex id (Settings > Booking sites).
class Channex {
  Channex({required this.apiKey, required this.propertyId, this.host = 'app.channex.io', http.Client? client})
      : _client = client ?? http.Client();
  final String apiKey, propertyId, host;
  final http.Client _client;

  static Channex? fromSettings() {
    final key = app.get('channex_key'), prop = app.get('channex_property');
    if (key.isEmpty || prop.isEmpty) return null;
    return Channex(apiKey: key, propertyId: prop, host: app.get('channex_host', 'app.channex.io'));
  }

  Map<String, String> get _headers => {'user-api-key': apiKey, 'content-type': 'application/json'};

  Future<Map<String, dynamic>> _send(String method, String path, [Object? body]) async {
    final uri = Uri.https(host, '/api/v1$path');
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 30)));
    if (res.statusCode >= 300) throw StateError('Channex ${res.statusCode}: ${res.body}');
    return res.body.isEmpty ? {} : jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Sends rooms left to sell per room type for [from]..[to] (exclusive).
  /// [map]: our room type id to Channex room type id.
  Future<void> pushAvailability(DateTime from, DateTime to, Map<int, String> map) async {
    final avail = await Db.availability(from, to);
    final values = <Map<String, Object?>>[];
    for (final e in avail.entries) {
      final ch = map[e.key];
      if (ch == null) continue;
      for (var i = 0; i < e.value.length; i++) {
        final day = DateTime(from.year, from.month, from.day + i);
        values.add({
          'property_id': propertyId,
          'room_type_id': ch,
          'date': dayKey(day),
          'availability': e.value[i] < 0 ? 0 : e.value[i],
        });
      }
    }
    if (values.isEmpty) return;
    await _send('POST', '/availability', {'values': values});
  }

  /// Sends each night's rate per rate plan for [from]..[to] (exclusive).
  /// [map]: our room type id to Channex rate plan id.
  Future<void> pushRates(DateTime from, DateTime to, Map<int, String> map) async {
    final seasons = await Db.seasons();
    final values = <Map<String, Object?>>[];
    for (final t in await Db.roomTypes()) {
      final plan = map[t.id];
      if (plan == null) continue;
      for (var d = dayOf(from); d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
        final (rate, season) = nightRate(t, d, seasons);
        values.add({
          'property_id': propertyId,
          'rate_plan_id': plan,
          'date': dayKey(d),
          'rate': (rate * 100).round(),
          if ((season?.minNights ?? 0) > 0) 'min_stay_arrival': season!.minNights,
        });
      }
    }
    if (values.isEmpty) return;
    await _send('POST', '/restrictions', {'values': values});
  }

  /// New and changed bookings since the last acknowledgement, each acknowledged
  /// once it is saved here. [typeMap]: Channex room type id to our room type id.
  Future<SyncResult> pullBookings(Map<String, int> typeMap) async {
    final res = SyncResult();
    final feed = await _send('GET', '/booking_revisions/feed?filter[property_id]=$propertyId');
    for (final item in (feed['data'] as List? ?? const [])) {
      final m = item as Map<String, dynamic>;
      final a = (m['attributes'] as Map?)?.cast<String, dynamic>() ?? const {};
      final ref = '${a['ota_reservation_code'] ?? a['booking_id'] ?? m['id']}';
      final status = '${a['status'] ?? 'new'}';
      final rooms = (a['rooms'] as List? ?? const []).cast<Map>();
      final customer = (a['customer'] as Map?)?.cast<String, dynamic>() ?? const {};
      final arrival = DateTime.tryParse('${a['arrival_date']}');
      final departure = DateTime.tryParse('${a['departure_date']}');
      if (arrival == null || departure == null) continue;
      final existing = await Db.reservations(q: ref, limit: 5);
      final mine = existing.where((r) => r.sourceRef == ref).toList();
      if (status == 'cancelled') {
        for (final r in mine) {
          if (r.upcoming) {
            await Db.cancelReservation(r.id!);
            res.cancelled++;
          }
        }
      } else if (mine.isEmpty) {
        final guestName = [customer['name'], customer['surname']].whereType<String>().join(' ').trim();
        final guest = Party(
          kind: 'C',
          name: guestName.isEmpty ? '${a['ota_name'] ?? 'OTA'} $ref' : guestName,
          phone: customer['phone'] as String?,
          email: customer['mail'] as String?,
          nationality: customer['country'] as String?,
        );
        await Db.saveParty(guest);
        for (final room in rooms.isEmpty ? [<String, Object?>{}] : rooms) {
          final typeId = typeMap['${room['room_type_id']}'];
          final x = Reservation(
            partyId: guest.id,
            typeId: typeId,
            arrival: arrival,
            departure: departure,
            adults: ((room['occupancy'] as Map?)?['adults'] as int?) ?? 1,
            children: ((room['occupancy'] as Map?)?['children'] as int?) ?? 0,
            source: _source('${a['ota_name'] ?? ''}'),
            sourceRef: ref,
            status: 'confirmed',
            note: 'Channex · ${a['ota_name'] ?? ''}',
          );
          final amount = double.tryParse('${room['amount'] ?? ''}');
          if (amount != null && x.nights > 0) x.rate = r2(amount / x.nights);
          if (typeId != null) await priceStay(x, guest: guest);
          await Db.saveReservation(x);
          res.added++;
        }
      } else {
        for (final r in mine) {
          if (r.upcoming && (r.arrival != dayOf(arrival) || r.departure != dayOf(departure))) {
            r
              ..arrival = arrival
              ..departure = departure;
            if (r.typeId != null) await priceStay(r);
            await Db.saveReservation(r);
            res.updated++;
          }
        }
      }
      await _send('POST', '/booking_revisions/${m['id']}/ack');
    }
    return res;
  }

  static String _source(String ota) {
    final o = ota.toLowerCase();
    for (final s in ['booking', 'airbnb', 'expedia', 'agoda']) {
      if (o.contains(s)) return s;
    }
    return 'other';
  }

  Future<String?> test() async {
    try {
      await _send('GET', '/properties/$propertyId');
      return null;
    } catch (e) {
      return '$e';
    }
  }
}

/// Our room type id to the channel manager's id, kept in Settings as
/// "1=abc,2=def".
Map<int, String> idMap(String key) => {
      for (final p in app.get(key).split(','))
        if (p.contains('=') && int.tryParse(p.split('=').first.trim()) != null)
          int.parse(p.split('=').first.trim()): p.split('=').last.trim(),
    };
