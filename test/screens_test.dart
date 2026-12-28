import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hotel_manager/app_state.dart';
import 'package:hotel_manager/db.dart';
import 'package:hotel_manager/device.dart';
import 'package:hotel_manager/models.dart';
import 'package:hotel_manager/samples.dart';
import 'package:hotel_manager/hotel.dart';
import 'package:hotel_manager/screens/appointments.dart';
import 'package:hotel_manager/screens/channels.dart';
import 'package:hotel_manager/screens/clients.dart';
import 'package:hotel_manager/screens/expenses.dart';
import 'package:hotel_manager/screens/home.dart';
import 'package:hotel_manager/screens/housekeeping.dart';
import 'package:hotel_manager/screens/invoice.dart';
import 'package:hotel_manager/screens/invoices.dart';
import 'package:hotel_manager/screens/laundry.dart';
import 'package:hotel_manager/screens/locks.dart';
import 'package:hotel_manager/screens/onboarding.dart';
import 'package:hotel_manager/screens/parties.dart';
import 'package:hotel_manager/screens/products.dart';
import 'package:hotel_manager/screens/purchases.dart';
import 'package:hotel_manager/screens/reports.dart';
import 'package:hotel_manager/screens/reservations.dart';
import 'package:hotel_manager/screens/rooms.dart';
import 'package:hotel_manager/screens/sell.dart';
import 'package:hotel_manager/screens/server.dart';
import 'package:hotel_manager/screens/settings.dart';
import 'package:hotel_manager/screens/shifts.dart';
import 'package:hotel_manager/screens/staff.dart';
import 'package:hotel_manager/screens/tape_chart.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Opens every main screen, in English and Arabic, on a phone and a wide
/// screen, with data in the database: a layout overflow or an exception
/// while building fails the test.
void main() {
  late Party client;
  late Staff driver;
  late Room room;
  late int stayId, upcomingId, invoiceId, laundryId;
  late Cart cart;

  setUpAll(() async {
    await initializeDateFormatting();
    PackageInfo.setMockInitialValues(
        appName: 'Quantum Hotel', packageName: 'hotel_manager', version: '1.0.0', buildNumber: '1', buildSignature: '');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('screens');
    Db.overridePath = '${dir.path}/screens.db';
    Device.overrideDir = dir.path;
    await Device.load();
    await app.load();
    await app.set('lang', 'en');
    await app.set('store_name', 'Palm Gardens Hotel and Residential Suites');
    await app.set('onboarded', '1');
    await app.set('sound', '0');
    await app.set('country', 'SA');
    await app.set('multi_staff', '1');
    await app.set('lock_system', 'code');
    await addSamplePriceList();
    final me = Staff(name: 'Huda Alharbi', role: 'reception', commission: 5);
    await Db.saveStaff(me);
    final hk = Staff(name: 'Maria the housekeeper', role: 'housekeeping');
    await Db.saveStaff(hk);
    driver = Staff(name: 'Sami the driver', role: 'driver');
    await Db.saveStaff(driver);
    await app.set('main_staff_id', '${me.id}');
    client = Party(
      kind: 'C',
      name: 'Abdullah Mohammed Al Qahtani Trading Company',
      phone: '0500000001',
      vatNo: '300000000000003',
      contact: 'Omar Abdullah Alqahtani',
      address: 'King Fahd Road, Riyadh',
      note: 'Quiet room, high floor',
      nationality: 'Saudi',
      idType: 'national_id',
      idNo: '1012345678',
      vip: true,
      discountPct: 10,
    );
    await Db.saveParty(client);
    await Db.topUp(client.id!, 200, 20);
    await Db.saveParty(Party(kind: 'S', name: 'Gulf Hotel Supplies'));
    final rooms = await Db.rooms();
    room = rooms.first;
    final today = dayOf(DateTime.now());
    final stay = Reservation(
      partyId: client.id,
      roomId: room.id,
      roomNo: room.number,
      typeId: room.typeId,
      arrival: today.subtract(const Duration(days: 1)),
      departure: today.add(const Duration(days: 2)),
      adults: 2,
      children: 1,
      source: 'booking',
      sourceRef: '4419002331',
      board: 'breakfast',
      staffId: me.id,
      guests: 'Sara Al Qahtani',
      note: 'Late arrival, extra pillows',
    );
    await priceStay(stay);
    stayId = await Db.saveReservation(stay);
    await Db.checkIn((await Db.reservation(stayId))!);
    await Db.addDeposit((await Db.reservation(stayId))!, 300);
    await Db.postCharges(stayId, [
      ResItem(name: 'Club sandwich', kind: 'food', qty: 2, price: 38),
      ResItem(name: 'Water 330 ml', kind: 'minibar', qty: 3, price: 3),
    ]);
    final next = Reservation(
        partyId: client.id, typeId: rooms.last.typeId, arrival: today.add(const Duration(days: 3)), departure: today.add(const Duration(days: 6)), source: 'airbnb');
    await priceStay(next);
    upcomingId = await Db.saveReservation(next);
    final arriving = Reservation(
        partyName: 'Walk-in', roomId: rooms[3].id, typeId: rooms[3].typeId, arrival: today, departure: today.add(const Duration(days: 1)), status: 'confirmed');
    await priceStay(arriving);
    await Db.saveReservation(arriving);
    laundryId = await Db.saveLaundry(LaundryOrder(
        resId: stayId,
        roomId: room.id,
        express: true,
        readyAt: DateTime.now().add(const Duration(hours: 4)),
        items: [LaundryItem(name: 'Thobe', service: 'wash', qty: 2, price: 12), LaundryItem(name: 'Suit (2 pieces)', service: 'dry', qty: 1, price: 35)]));
    await Db.saveKeyCard(KeyCard(resId: stayId, roomId: room.id!, pin: '482913', system: 'code', validFrom: today, validTo: today.add(const Duration(days: 2))));
    await Db.setRoomStatus(rooms[1].id!, 'dirty');
    await Db.setRoomStatus(rooms[2].id!, 'out_of_order', note: 'A/C leaking');
    await Db.saveHkTask(HkTask(roomId: rooms[1].id!, kind: 'checkout', staffId: hk.id));
    await Db.saveHkTask(HkTask(roomId: rooms[2].id!, kind: 'maintenance', note: 'A/C leaking'));
    await Db.saveChannel(Channel(
        name: 'Booking.com room ${room.number}', roomId: room.id, importUrl: 'https://example.test/cal.ics', exportToken: 'tok', lastSync: DateTime.now(), status: 'ok', message: '+1'));
    final s = (await Db.reservation(stayId))!;
    invoiceId = await Db.saveSale(Sale(
      date: DateTime.now(),
      partyId: client.id,
      staffId: me.id,
      subtotal: 410,
      tax: 61.5,
      total: 471.5,
      paid: 200,
      method: 'cash',
      roomId: room.id,
      items: [for (final i in s.items) SaleItem(name: i.name, qty: i.qty, price: i.price, cost: 0, kind: i.kind, note: i.note)],
    ));
    await Db.saveAppointment(Appointment(
        start: DateTime.now(), name: client.name, partyId: client.id, staffId: driver.id, kind: 'transfer', roomId: room.id, resId: stayId, address: 'King Khalid Airport', price: 150));
    await Db.saveAppointment(Appointment(start: DateTime.now().add(const Duration(hours: 2)), name: 'Mona', kind: 'spa', note: 'Hot stone massage', price: 250));
    await Db.savePurchase(
        Purchase(date: DateTime.now(), total: 300, paid: 300, items: [PurchaseItem(name: 'Water 330 ml', qty: 48, cost: 0.8)]),
        updateCost: false);
    await Db.saveExpense(Expense(date: DateTime.now(), category: 'Electricity', amount: 900));
    await Db.saveShift(Shift(staffId: me.id, openingCash: 500));
    await app.set('tax_mode', 'exclusive');
    await app.set('tax_rate', '15');
    cart = Cart();
    cart.setCustomer(client);
    cart.fromReservation((await Db.reservation(stayId))!);
  });

  final screens = <String, Widget Function()>{
    'home': () => const HomeScreen(),
    'onboarding': () => const OnboardingScreen(),
    'front desk': () => const ReservationsScreen(),
    'in house': () => const ReservationsScreen(tab: 1),
    'new reservation': () => ReservationForm(guest: client, room: room),
    'edit reservation': () => ReservationForm(reservation: Reservation(id: upcomingId, arrival: DateTime.now(), departure: DateTime.now().add(const Duration(days: 2)))),
    'stay': () => ReservationScreen(id: stayId),
    'upcoming stay': () => ReservationScreen(id: upcomingId),
    'just booked': () => ReservationScreen(id: upcomingId, justMade: true),
    'room chart': () => const TapeChartScreen(),
    'rooms': () => const RoomsScreen(),
    'room types': () => const RoomsScreen(tab: 1),
    'rates': () => const RoomsScreen(tab: 2),
    'room form': () => RoomForm(room: room),
    'room type form': () => RoomTypeForm(type: RoomType(name: 'Deluxe king', rate: 420, weekendRate: 480, beds: '1 king bed')),
    'housekeeping': () => const HousekeepingScreen(),
    'keys': () => const KeysScreen(),
    'lock settings': () => const LockSettingsScreen(),
    'laundry': () => const LaundryOrdersScreen(),
    'laundry order': () => LaundryScreen(id: laundryId),
    'laundry form': () => const LaundryForm(),
    'booking sites': () => const ChannelsScreen(),
    'channel manager': () => const ChannexScreen(),
    'shifts': () => const ShiftsScreen(),
    'counter sale': () => SellScreen(customer: client, kind: 'food'),
    'checkout': () => CheckoutScreen(cart: cart),
    'invoice': () => InvoiceScreen(id: invoiceId),
    'just invoiced': () => InvoiceScreen(id: invoiceId, justSold: true, change: 5),
    'invoices': () => const InvoicesScreen(),
    'guests': () => const ClientsScreen(),
    'guest': () => ClientScreen(id: client.id!),
    'guest form': () => ClientForm(client: client, idFocus: true),
    'products': () => const ProductsScreen(),
    'laundry prices': () => const ProductsScreen(kind: 'laundry'),
    'laundry product form': () => ProductForm(product: Product(name: 'Thobe', kind: 'laundry', price: 12, dryPrice: 16, pressPrice: 7)),
    'minibar form': () => ProductForm(product: Product(name: 'Water', kind: 'minibar', price: 3, trackStock: true, stock: 48)),
    'sessions': () => const AppointmentsScreen(),
    'session form': () => AppointmentForm(day: DateTime.now(), client: client, kind: 'transfer', resId: stayId, roomId: room.id),
    'purchase form': () => const PurchaseForm(),
    'expenses': () => const ExpensesScreen(),
    'staff': () => const StaffScreen(),
    'staff form': () => StaffForm(staff: driver),
    'suppliers': () => const PartiesScreen(kind: 'S'),
    'reports': () => const ReportsScreen(),
    'settings': () => const SettingsScreen(),
    'shop server': () => const ServerScreen(),
  };

  for (final lang in ['en', 'ar']) {
    for (final size in [const Size(400, 860), const Size(1280, 860)]) {
      for (final e in screens.entries) {
        testWidgets('${e.key} • $lang • ${size.width.toInt()}', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.runAsync(() async {
            await app.set('lang', lang);
            await tester.pumpWidget(MaterialApp(
              locale: Locale(lang),
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: e.value(),
            ));
            // Let the screen's database reads finish.
            for (var i = 0; i < 6; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 60));
              await tester.pump();
            }
          });
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsWidgets);
        });
      }
    }
  }

  Future<void> openTabs(WidgetTester tester, Widget screen, int tabs) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await app.set('lang', 'en');
      await tester.pumpWidget(MaterialApp(home: screen));
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await tester.pump();
      }
    });
    expect(find.byType(Tab), findsNWidgets(tabs));
    for (var tab = 1; tab < tabs; tab++) {
      await tester.ensureVisible(find.byType(Tab).at(tab));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byType(Tab).at(tab));
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump();
        }
      });
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'tab $tab');
    }
  }

  testWidgets('the guest opens each tab', (tester) => openTabs(tester, ClientScreen(id: client.id!), 4));
  testWidgets('the front desk opens each tab', (tester) => openTabs(tester, const ReservationsScreen(), 5));
  testWidgets('rooms open each tab', (tester) => openTabs(tester, const RoomsScreen(), 3));
  testWidgets('housekeeping opens each tab', (tester) => openTabs(tester, const HousekeepingScreen(), 2));

  test('every string has English and Arabic', () {
    for (final k in ['rv_checked_in', 'rs_dirty', 'server', 'top_up', 'welcome_msg', 'kind_minibar', 'night_audit', 'ls_washing', 'hk_turndown']) {
      expect(app.tIn('en', k), isNot(k));
      expect(app.tIn('ar', k), isNot(app.tIn('en', k)));
    }
  });
}
