import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hotel_manager/app_state.dart';
import 'package:hotel_manager/booking.dart';
import 'package:hotel_manager/channels.dart';
import 'package:hotel_manager/db.dart';
import 'package:hotel_manager/device.dart';
import 'package:hotel_manager/hotel.dart';
import 'package:hotel_manager/locks.dart';
import 'package:hotel_manager/models.dart';
import 'package:hotel_manager/screens/sell.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The hotel rules: rates, discounts, bills, availability, check-in and
/// out, keys, laundry and booking-site calendars.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('hotel');
    Db.overridePath = '${dir.path}/hotel.db';
    Device.overrideDir = dir.path;
    await Device.load();
    await app.load();
    await app.set('lang', 'en');
    await app.set('store_name', 'Palm Hotel');
    await app.set('tax_mode', 'exclusive');
    await app.set('tax_rate', '15');
  });

  final std = RoomType(id: 1, name: 'Standard', rate: 300, weekendRate: 360, hourRate: 50, baseAdults: 2, maxAdults: 3, extraAdult: 60, extraChild: 20);
  // 2027-01-04 is a Monday: Thursday 7th and Friday 8th are weekend nights.
  final mon = DateTime(2027, 1, 4);

  group('rates', () {
    test('weekend nights take the weekend rate', () {
      final q = quoteStay(std, mon, mon.add(const Duration(days: 7)), seasons: [], weekend: {4, 5});
      expect(q.nights.length, 7);
      expect(q.nights.map((n) => n.rate), [300, 300, 300, 360, 360, 300, 300]);
      expect(q.subtotal, 2220);
      expect(q.discount, 0);
      expect(q.average, closeTo(317.14, 0.01));
    });

    test('a season for the type beats a season for all types', () {
      final all = Season(name: 'Holiday', start: mon, end: mon.add(const Duration(days: 30)), rate: 400);
      final mine = Season(name: 'Event', typeId: 1, start: mon, end: mon, rate: 500, weekendRate: 0, minNights: 3);
      final q = quoteStay(std, mon, mon.add(const Duration(days: 2)), seasons: [all, mine], weekend: {4, 5});
      expect(q.nights.map((n) => n.rate), [500, 400]);
      expect(q.nights.first.season, 'Event');
      expect(q.minNights, 3, reason: 'two nights are fewer than the season asks');
      final other = RoomType(id: 2, name: 'Suite', rate: 900);
      expect(nightRate(other, mon, [all, mine], weekend: {}).$1, 400);
    });

    test('extra adults and children are charged every night', () {
      final q = quoteStay(std, mon, mon.add(const Duration(days: 1)), seasons: [], adults: 3, children: 2, weekend: {});
      expect(q.subtotal, 300 + 60 + 40);
    });

    test('the corporate or long-stay discount, whichever is bigger, then the promo code', () {
      final week = mon.add(const Duration(days: 7));
      var q = quoteStay(std, mon, week, seasons: [], weekend: {}, weeklyPct: 10, partyDiscountPct: 5);
      expect(q.subtotal, 2100);
      expect(q.discount, 210);
      expect(q.reasons.single, contains('10%'));
      final promo = Promo(code: 'SAVE50', kind: 'amount', value: 50);
      q = quoteStay(std, mon, week, seasons: [], weekend: {}, partyDiscountPct: 15, promo: promo);
      expect(q.discount, 315 + 50);
      expect(q.reasons.length, 2);
      final pct = Promo(code: 'TEN', value: 10, minNights: 10);
      q = quoteStay(std, mon, week, seasons: [], weekend: {}, promo: pct);
      expect(q.discount, 0, reason: 'the code needs 10 nights');
      final month = quoteStay(std, mon, mon.add(const Duration(days: 28)), seasons: [], weekend: {}, weeklyPct: 10, monthlyPct: 25);
      expect(month.discount, month.subtotal * 0.25);
    });

    test('an agreed rate replaces the rates, and day use is priced by the hour', () {
      expect(quoteStay(std, mon, mon.add(const Duration(days: 3)), seasons: [], fixedRate: 250).subtotal, 750);
      final day = quoteStay(std, mon, mon, seasons: [], dayUseHours: 4);
      expect(day.subtotal, 200);
      expect(day.nights.length, 1);
    });

    test('consecutive nights at one rate make one bill line', () {
      final q = quoteStay(std, mon, mon.add(const Duration(days: 7)), seasons: [], weekend: {4, 5});
      final lines = roomLines(q, title: 'Room 101 · Standard');
      expect(lines.map((l) => (l.qty, l.price)), [(3.0, 300.0), (2.0, 360.0), (2.0, 300.0)]);
      expect(lines.first.note, '04/01 - 07/01');
      expect(lines.every((l) => l.isRoom), isTrue);
      expect(lines.fold(0.0, (a, l) => a + l.qty * l.price), q.subtotal);
    });
  });

  group('messages', () {
    test('stay messages fill every field', () {
      final r = Reservation(
        id: 12,
        partyName: 'Huda',
        roomNo: '204',
        typeName: 'Deluxe',
        arrival: mon,
        departure: mon.add(const Duration(days: 2)),
        items: [ResItem(name: 'Room', kind: 'room', qty: 2, price: 400)],
      );
      for (final key in ['confirm_msg', 'welcome_msg', 'thanks_msg']) {
        final m = stayMessage(r, key: key, pin: '482913');
        expect(m, contains('Huda'), reason: key);
        expect(m, isNot(contains('{')), reason: key);
      }
      final c = stayMessage(r);
      expect(c, contains('00012'));
      expect(c, contains('Deluxe'));
      expect(c, contains('920'), reason: '800 plus 15% VAT');
      expect(stayMessage(r, key: 'welcome_msg', pin: '482913'), contains('482913'));
    });

    test('session confirmation fills every field', () {
      final a = Appointment(start: DateTime(2026, 12, 9, 16, 5), name: 'Ali', roomNo: '101', kind: 'spa', note: 'Hot stone');
      for (final m in [bookingMessage(a), bookingMessage(a, reminder: true)]) {
        expect(m, contains('Ali'));
        expect(m, contains('16:05'));
        expect(m, isNot(contains('{')));
        expect(m, isNot(contains('kind_')));
      }
      expect(bookingMessage(Appointment(start: DateTime(2026), name: 'Mona')), isNot(contains('  ')));
    });
  });

  group('calendars', () {
    test('reads a booking site calendar with folded lines and cancellations', () {
      const text = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:abc123@airbnb.com\r\n'
          'DTSTART;VALUE=DATE:20270104\r\nDTEND;VALUE=DATE:20270107\r\nSUMMARY:Reserved\r\n'
          'DESCRIPTION:Reservation URL: https://www.airbnb.com/hosting/reservations/details/HM\r\n ABC123\r\n'
          'END:VEVENT\r\nBEGIN:VEVENT\r\nUID:x2\r\nDTSTART:20270110T140000Z\r\nDTEND:20270112T100000Z\r\n'
          'SUMMARY:Booked\\, 2 guests\r\nSTATUS:CANCELLED\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final ev = parseIcal(text);
      expect(ev.length, 2);
      expect(ev.first.uid, 'abc123@airbnb.com');
      expect(ev.first.start, DateTime(2027, 1, 4));
      expect(ev.first.end, DateTime(2027, 1, 7));
      expect(ev.first.description, endsWith('HMABC123'));
      expect(ev.last.summary, 'Booked, 2 guests');
      expect(ev.last.cancelled, isTrue);
    });

    test('a room calendar leaves out the site\'s own bookings', () {
      final stays = [
        Reservation(id: 1, arrival: mon, departure: mon.add(const Duration(days: 2)), status: 'confirmed'),
        Reservation(id: 2, arrival: mon, departure: mon.add(const Duration(days: 1)), status: 'confirmed', channelId: 7),
        Reservation(id: 3, arrival: mon, departure: mon.add(const Duration(days: 1)), status: 'cancelled'),
      ];
      final cal = buildIcal('Room 101', stays, except: 7, now: DateTime.utc(2027));
      expect('BEGIN:VEVENT'.allMatches(cal).length, 1);
      expect(cal, contains('UID:res-1@quantum-hotel'));
      expect(cal, contains('DTSTART;VALUE=DATE:20270104'));
      final back = parseIcal(cal);
      expect(back.single.end, DateTime(2027, 1, 6));
      expect(buildIcal('Blocked', [], blocked: true, now: DateTime(2027)), contains('Not available'));
    });

    test('channel manager ids map room types', () async {
      await app.set('channex_rooms', '1=abc, 2 = def,bad');
      expect(idMap('channex_rooms'), {1: 'abc', 2: 'def'});
      expect(newToken(), hasLength(greaterThanOrEqualTo(20)));
      expect(newToken(), isNot(newToken()));
    });
  });

  test('door codes have the digits asked for', () {
    for (var i = 0; i < 50; i++) {
      final p = newPin(digits: 6);
      expect(p, matches(RegExp(r'^[1-9]\d{5}$')));
    }
    expect(newPin(digits: 4), hasLength(4));
  });

  Future<double> stockOf(int id) async => (await Db.products()).firstWhere((p) => p.id == id).stock;

  group('in the database', () {
    late RoomType deluxe;
    late Room r101, r102;
    late Party guest;

    setUpAll(() async {
      deluxe = RoomType(name: 'Deluxe', code: 'DLX', rate: 400, weekendRate: 400, maxAdults: 2, maxChildren: 1);
      deluxe.id = await Db.saveRoomType(deluxe);
      r101 = Room(number: '101', typeId: deluxe.id, floor: '1');
      r101.id = await Db.saveRoom(r101);
      r102 = Room(number: '102', typeId: deluxe.id, floor: '1');
      r102.id = await Db.saveRoom(r102);
      guest = Party(kind: 'C', name: 'Omar Alqahtani', phone: '0500000009', idType: 'national_id', idNo: '1000000001');
      await Db.saveParty(guest);
    });

    Future<Reservation> book(DateTime a, int nights, {Room? room, String status = 'confirmed'}) async {
      final x = Reservation(
          partyId: guest.id, roomId: room?.id, roomNo: room?.number, typeId: deluxe.id, arrival: a, departure: a.add(Duration(days: nights)), status: status);
      await priceStay(x);
      await Db.saveReservation(x);
      return (await Db.reservation(x.id))!;
    }

    test('stays block their room and the type\'s availability', () async {
      final a = DateTime(2027, 3, 1);
      final x = await book(a, 3, room: r101);
      expect(x.items.where((i) => i.isRoom).fold(0.0, (s, i) => s + i.qty * i.price), 1200);
      expect(x.nights, 3);
      expect((await Db.roomClashes(r101.id!, a.add(const Duration(days: 2)), a.add(const Duration(days: 5)))).single.id, x.id);
      expect(await Db.roomClashes(r101.id!, a.add(const Duration(days: 3)), a.add(const Duration(days: 4))), isEmpty,
          reason: 'a guest can arrive the day another leaves');
      final free = await Db.freeRooms(a, a.add(const Duration(days: 1)), typeId: deluxe.id);
      expect(free.map((r) => r.number), ['102']);
      final av = await Db.availability(a, a.add(const Duration(days: 4)));
      expect(av[deluxe.id], [1, 1, 1, 2]);
      await book(a, 1);
      expect((await Db.availability(a, a.add(const Duration(days: 1))))[deluxe.id], [0]);
      final o = await Db.occupancy(a, a.add(const Duration(days: 4)));
      expect(o.available, 8);
      expect(o.sold, 4);
      expect(o.pct, 50);
      expect(o.adr, 400);
    });

    test('check-in, charges, deposit and check-out make one invoice', () async {
      final today = dayOf(DateTime.now());
      final x = await book(today, 2, room: r102);
      await Db.addDeposit(x, 300);
      expect((await Db.party(guest.id!))!.balance, -300);
      await Db.checkIn(x);
      expect((await Db.inHouse()).map((r) => r.id), contains(x.id));
      expect((await Db.room(r102.id))!.occupied, isTrue);
      final water = Product(name: 'Water', kind: 'minibar', price: 5, stock: 10, trackStock: true);
      await Db.saveProduct(water);
      await Db.postCharges(x.id!, [ResItem(productId: water.id, name: 'Water', kind: 'minibar', qty: 2, price: 5)]);
      expect((await stockOf(water.id!)), 8);
      final order = LaundryOrder(resId: x.id, roomId: r102.id, items: [LaundryItem(name: 'Shirt', qty: 3, price: 8)]);
      await Db.saveLaundry(order);
      var stay = (await Db.reservation(x.id))!;
      expect(stay.deposits, 300);
      expect(stay.extrasTotal, 10 + 24);
      expect(stay.items.where((i) => i.kind == 'laundry').single.ref, 'laundry:${order.id}');
      final key = await issueKey(stay, (await Db.room(r102.id))!, cardNo: 'C-1', from: DateTime.now(), to: stay.departure);
      expect((await Db.keyCards(resId: x.id, activeOnly: true)).single.id, key.id);

      final cart = Cart()..setCustomer((await Db.party(guest.id!))!);
      cart.fromReservation(stay);
      expect(cart.itemsTotal, 800 + 34);
      final (tax, total) = app.applyTax(cart.itemsTotal);
      final sub = cart.itemsTotal;
      final sale = Sale(
          date: DateTime.now(),
          partyId: guest.id,
          resId: stay.id,
          roomId: stay.roomId,
          subtotal: sub,
          tax: tax,
          total: total,
          paid: total,
          method: 'cash',
          items: [for (final l in cart.lines) l.toItem()]);
      final id = await Db.saveSale(sale);
      await Db.checkOut(stay);
      stay = (await Db.reservation(x.id))!;
      expect(stay.status, 'checked_out');
      expect(stay.saleId, id);
      expect(stay.invoiced, isTrue);
      expect((await Db.room(r102.id))!.status, 'dirty');
      expect((await Db.hkTasks(openOnly: true)).where((h) => h.roomId == r102.id), isNotEmpty);
      expect((await Db.keyCards(resId: x.id, activeOnly: true)), isEmpty);
      expect((await stockOf(water.id!)), 8, reason: 'the invoice does not take the minibar out twice');
      final s = (await Db.sale(id))!;
      expect(s.resId, x.id);
      expect(s.roomNo, '102');
      final counts = await Db.counts();
      expect(counts.rooms, 2);
      expect(counts.dirty, greaterThanOrEqualTo(1));
    });

    test('a booking site calendar adds, moves and cancels stays', () async {
      final c = Channel(name: 'Airbnb 101', roomId: r101.id, importUrl: 'https://example.test/cal.ics', exportToken: newToken(), source: 'airbnb');
      await Db.saveChannel(c);
      final a = dayOf(DateTime.now()).add(const Duration(days: 40));
      String d(DateTime x) => '${x.year}${x.month.toString().padLeft(2, '0')}${x.day.toString().padLeft(2, '0')}';
      String cal(DateTime s, DateTime e) => 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:HM1\r\nDTSTART;VALUE=DATE:${d(s)}\r\n'
          'DTEND;VALUE=DATE:${d(e)}\r\nSUMMARY:Reserved\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      var res = await syncIcal(c, body: cal(a, a.add(const Duration(days: 2))));
      expect(res.added, 1);
      final x = (await Db.reservationByRef(c.id!, 'HM1'))!;
      expect(x.source, 'airbnb');
      expect(x.roomId, r101.id);
      expect(x.nights, 2);
      res = await syncIcal(c, body: cal(a, a.add(const Duration(days: 3))));
      expect(res.updated, 1);
      expect((await Db.reservation(x.id))!.nights, 3);
      res = await syncIcal(c, body: 'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n');
      expect(res.cancelled, 1);
      expect((await Db.reservation(x.id))!.status, 'cancelled');
      final mine = await calendarFor(c);
      expect(mine, isNot(contains('HM1')));
      expect(syncIcal(c, body: '<html>'), throwsStateError);
    });

    test('stayover cleaning, laundry steps and shifts', () async {
      final n = await Db.addStayoverTasks();
      expect(n, greaterThanOrEqualTo(0));
      final o = LaundryOrder(roomId: r101.id, items: [LaundryItem(name: 'Thobe', service: 'dry', qty: 1, price: 16)]);
      await Db.saveLaundry(o);
      await Db.setLaundryStatus(o.id!, 'delivered');
      expect((await Db.laundryOrder(o.id!))!.status, 'delivered');
      final listed = (await Db.laundryOrders()).firstWhere((x) => x.id == o.id);
      expect(listed.total, 16, reason: 'the list shows the total without reading the items');
      expect(listed.pieces, 1);
      final s = Shift(openingCash: 500);
      await Db.saveShift(s);
      expect((await Db.openShift())!.openingCash, 500);
      expect(await Db.cashTaken(s.openedAt), greaterThanOrEqualTo(0));
    });
  });
}
