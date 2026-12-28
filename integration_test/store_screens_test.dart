// Store and website screenshots: fills a demo hotel and opens the main
// screens. Run by .github/workflows/screenshots.yml with
// --dart-define=SHOT_LANG=en or ar.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hotel_manager/app_state.dart';
import 'package:hotel_manager/db.dart';
import 'package:hotel_manager/device.dart';
import 'package:hotel_manager/hotel.dart';
import 'package:hotel_manager/main.dart';
import 'package:hotel_manager/models.dart';
import 'package:hotel_manager/samples.dart';
import 'package:hotel_manager/screens/housekeeping.dart';
import 'package:hotel_manager/screens/laundry.dart';
import 'package:hotel_manager/screens/reservations.dart';
import 'package:hotel_manager/screens/rooms.dart';
import 'package:hotel_manager/screens/sell.dart';
import 'package:hotel_manager/screens/tape_chart.dart';
import 'package:hotel_manager/update_check.dart';
import 'package:path_provider/path_provider.dart';

const lang = String.fromEnvironment('SHOT_LANG', defaultValue: 'en');
final ar = lang == 'ar';
String s(String en, String a) => ar ? a : en;

late int stayShown;

Future<void> seed() async {
  await app.set('lang', lang);
  await app.set('store_name', s('Palm Gardens Hotel', 'فندق حدائق النخيل'));
  await app.set('country', 'SA');
  await app.set('currency', s('SAR', 'ر.س'));
  await app.set('tax_mode', 'exclusive');
  await app.set('tax_rate', '15');
  await app.set('sound', '0');
  await app.set('multi_staff', '1');
  await app.set('lock_system', 'code');
  await app.set('wifi_name', 'PalmGardens-Guest');
  await addSamplePriceList();
  final products = await Db.products();
  Product p(String en, String a) => products.firstWhere((x) => x.name == s(en, a));

  final me = Staff(name: s('Huda Al-Harbi', 'هدى الحربي'), role: 'reception');
  final maria = Staff(name: s('Maria Santos', 'ماريا سانتوس'), role: 'housekeeping');
  final joy = Staff(name: s('Joy Reyes', 'جوي رييس'), role: 'housekeeping');
  final sami = Staff(name: s('Sami Ahmed', 'سامي أحمد'), role: 'driver');
  final lina = Staff(name: s('Lina Haddad', 'لينا حداد'), role: 'therapist', commission: 10);
  for (final st in [me, maria, joy, sami, lina]) {
    await Db.saveStaff(st);
  }
  await app.set('main_staff_id', '${me.id}');

  final guests = <Party>[];
  for (final (name, phone, nat) in [
    (s('Omar Al-Qahtani', 'عمر القحطاني'), '0551234567', s('Saudi', 'سعودي')),
    (s('Fatimah Al-Zahrani', 'فاطمة الزهراني'), '0559876543', s('Saudi', 'سعودية')),
    (s('Ahmed Hassan', 'أحمد حسن'), '0503344556', s('Egyptian', 'مصري')),
    (s('Khalid Al-Shehri', 'خالد الشهري'), '0541122334', s('Saudi', 'سعودي')),
    (s('Noura Al-Otaibi', 'نورة العتيبي'), '0567788990', s('Saudi', 'سعودية')),
    (s('John Miller', 'جون ميلر'), '0598877665', s('British', 'بريطاني')),
    (s('Yousef Al-Dosari', 'يوسف الدوسري'), '0533445566', s('Saudi', 'سعودي')),
    (s('Mariam Saleh', 'مريم صالح'), '0577665544', s('Jordanian', 'أردنية')),
  ]) {
    final c = Party(kind: 'C', name: name, phone: phone, nationality: nat, idType: 'national_id', idNo: '10${phone.substring(2)}');
    await Db.saveParty(c);
    guests.add(c);
  }
  final corp = Party(kind: 'C', name: s('Al Noor Trading Co.', 'شركة النور التجارية'), phone: '0112223344', discountPct: 10);
  await Db.saveParty(corp);
  await Db.saveParty(Party(kind: 'S', name: s('Gulf Hotel Supplies', 'الخليج لمستلزمات الفنادق')));

  final rooms = await Db.rooms();
  final today = dayOf(DateTime.now());
  Future<int> stay(int g, int room, int from, int nights, String status, String source, {int adults = 2, int children = 0}) async {
    final r = rooms[room];
    final x = Reservation(
      partyId: guests[g].id,
      roomId: r.id,
      roomNo: r.number,
      typeId: r.typeId,
      arrival: today.add(Duration(days: from)),
      departure: today.add(Duration(days: from + nights)),
      adults: adults,
      children: children,
      status: status == 'checked_in' ? 'confirmed' : status,
      source: source,
      board: room.isEven ? 'breakfast' : 'room_only',
      staffId: me.id,
    );
    await priceStay(x);
    final id = await Db.saveReservation(x);
    if (status == 'checked_in') await Db.checkIn((await Db.reservation(id))!);
    return id;
  }

  stayShown = await stay(0, 12, -1, 3, 'checked_in', 'booking', children: 1);
  await stay(1, 1, -2, 4, 'checked_in', 'direct');
  await stay(2, 7, 0, 2, 'checked_in', 'airbnb');
  await stay(3, 13, -3, 3, 'checked_in', 'corporate');
  await stay(4, 3, 0, 1, 'confirmed', 'website');
  await stay(5, 16, 0, 5, 'confirmed', 'expedia', adults: 3, children: 2);
  await stay(6, 0, 1, 2, 'booked', 'phone');
  await stay(7, 8, 2, 3, 'confirmed', 'gathern');
  await stay(0, 5, 4, 2, 'booked', 'booking');
  await stay(3, 14, 3, 7, 'confirmed', 'corporate');
  await stay(1, 10, 6, 3, 'booked', 'agoda');

  final shown = (await Db.reservation(stayShown))!;
  await Db.addDeposit(shown, 500);
  await Db.postCharges(stayShown, [
    chargeOf(p('Breakfast buffet', 'بوفيه الإفطار'), qty: 3),
    chargeOf(p('Chicken kabsa', 'كبسة دجاج'), qty: 2),
    chargeOf(p('Water 330 ml', 'مياه 330 مل'), qty: 4),
    chargeOf(p('Airport transfer', 'توصيل المطار')),
  ]);
  await Db.saveLaundry(LaundryOrder(resId: stayShown, roomId: shown.roomId, express: true, staffId: me.id, items: [
    LaundryItem(name: p('Thobe', 'ثوب').name, qty: 3, price: 12),
    LaundryItem(name: p('Shemagh / ghutra', 'شماغ / غترة').name, qty: 2, price: 6),
    LaundryItem(name: p('Suit (2 pieces)', 'بدلة (قطعتان)').name, service: 'dry', qty: 1, price: 35),
  ]));
  await Db.saveKeyCard(KeyCard(
      resId: stayShown, roomId: shown.roomId!, pin: '482913', system: 'code', validFrom: DateTime.now(), validTo: shown.departure));
  await Db.setRoomStatus(rooms[2].id!, 'dirty');
  await Db.setRoomStatus(rooms[4].id!, 'cleaning');
  await Db.setRoomStatus(rooms[9].id!, 'out_of_order', note: s('A/C leaking', 'تسريب في المكيف'));
  await Db.saveHkTask(HkTask(roomId: rooms[2].id!, kind: 'checkout', staffId: maria.id));
  await Db.saveHkTask(HkTask(roomId: rooms[4].id!, kind: 'checkout', staffId: joy.id, status: 'in_progress'));
  await Db.saveHkTask(HkTask(roomId: rooms[9].id!, kind: 'maintenance', note: s('A/C leaking', 'تسريب في المكيف')));
  await Db.addStayoverTasks();

  final day = DateTime(today.year, today.month, today.day);
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 10)), name: guests[0].name, partyId: guests[0].id, roomId: shown.roomId, resId: stayShown,
      staffId: lina.id, kind: 'spa', price: 250, note: s('Hot stone massage', 'مساج بالأحجار الساخنة')));
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 14)), name: guests[5].name, partyId: guests[5].id, staffId: sami.id, kind: 'transfer',
      price: 150, address: s('King Khalid Airport', 'مطار الملك خالد')));
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 17)), name: corp.name, partyId: corp.id, kind: 'meeting', minutes: 120, price: 400));
  await Db.saveExpense(Expense(date: day.subtract(const Duration(days: 1)), category: s('Water and electricity', 'مياه وكهرباء'), amount: 4200));
  await app.set('onboarded', '1');
}

/// A bill line for [p], as the room-service screen makes it.
ResItem chargeOf(Product p, {double qty = 1}) =>
    ResItem(productId: p.id, name: p.name, kind: p.kind, qty: qty, price: p.price, cost: p.cost);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screens $lang', (t) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/store_shots_$lang.db');
    if (f.existsSync()) f.deleteSync();
    Db.overridePath = f.path;
    Device.overrideDir = dir.path;
    await Device.load();
    await app.load();
    await seed();

    await t.pumpWidget(const HotelApp());
    await binding.convertFlutterSurfaceToImage();

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      await settle();
      n++;
      await binding.takeScreenshot('${lang}_${n.toString().padLeft(2, '0')}_$name');
    }

    Future<void> home() async {
      navKey.currentState?.popUntil((r) => r.isFirst);
      await settle();
    }

    Future<void> push(Widget w) async {
      navKey.currentState?.push(MaterialPageRoute(builder: (_) => w));
      await settle();
    }

    Future<bool> open(String label) async {
      final f = find.text(label);
      if (f.evaluate().isEmpty) return false;
      await t.tap(f.last);
      await settle();
      return true;
    }

    await shot('home');
    await push(const ReservationsScreen(tab: 1));
    await shot('front_desk');
    await home();
    await push(const TapeChartScreen());
    await shot('room_chart');
    await home();
    await push(ReservationScreen(id: stayShown));
    await shot('stay');
    await home();
    await push(const ReservationForm());
    await shot('new_reservation');
    await home();
    await push(const RoomsScreen());
    await shot('rooms');
    await home();
    await push(const HousekeepingScreen());
    await shot('housekeeping');
    await home();
    await push(const LaundryOrdersScreen());
    await shot('laundry');
    await home();
    await push(const SellScreen(kind: 'food'));
    await shot('room_service');
    await home();
    for (final (k, name) in [
      ('appointments', 'sessions'),
      ('reports', 'reports'),
    ]) {
      if (await open(tr(k))) await shot(name);
      await home();
    }
  });
}
