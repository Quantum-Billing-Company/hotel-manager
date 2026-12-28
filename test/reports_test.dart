import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hotel_manager/app_state.dart';
import 'package:hotel_manager/db.dart';
import 'package:hotel_manager/models.dart';
import 'package:hotel_manager/receipt.dart';
import 'package:hotel_manager/reports_data.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Every report runs its SQL against a real SQLite file with a little data.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final from = DateTime(now.year, now.month);
  final to = DateTime(now.year, now.month + 1);

  setUpAll(() async {
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final f = File(await Db.path());
    if (f.existsSync()) f.deleteSync();
    await app.set('lang', 'en');

    await Db.saveProduct(Product(name: 'Club sandwich', category: 'Restaurant', kind: 'food', price: 38));
    await Db.saveProduct(Product(name: 'Water', kind: 'minibar', price: 10, cost: 6, stock: 2, lowStock: 5, trackStock: true));
    final ali = await Db.saveParty(Party(kind: 'C', name: 'Ali', phone: '0500000000'));
    final supplier = await Db.saveParty(Party(kind: 'S', name: 'Gulf Supplies'));
    final staff = await Db.saveStaff(Staff(name: 'Sara', role: 'housekeeping', commission: 10, salary: 3000));
    final type = await Db.saveRoomType(RoomType(name: 'Deluxe', rate: 30));
    final room = await Db.saveRoom(Room(number: '101', typeId: type));
    await Db.saveRoom(Room(number: '102', typeId: type));
    final day = DateTime(now.year, now.month, 1, 10);
    final stay = Reservation(
      date: day,
      partyId: ali,
      roomId: room,
      typeId: type,
      arrival: day,
      departure: day.add(const Duration(days: 2)),
      source: 'booking',
      status: 'checked_out',
      items: [ResItem(name: 'Room 101', kind: 'room', qty: 2, price: 30)],
    );
    final resId = await Db.saveReservation(stay);
    await Db.saveReservation(Reservation(
        date: day, partyId: ali, typeId: type, arrival: day, departure: day.add(const Duration(days: 1)), status: 'no_show'));
    // Tax inclusive at 15 %: 115 total of which 15 tax; Ali pays 100 and owes 15.
    await Db.saveSale(Sale(
      date: day,
      partyId: ali,
      staffId: staff,
      subtotal: 115,
      tax: 15,
      total: 115,
      paid: 100,
      method: 'card',
      resId: resId,
      roomId: room,
      items: [
        SaleItem(name: 'Room 101', qty: 2, price: 30, cost: 0, kind: 'room', staffId: staff, commissionPct: 10),
        SaleItem(productId: 1, name: 'Club sandwich', qty: 1, price: 36, cost: 0, kind: 'food'),
        SaleItem(productId: 2, name: 'Water', qty: 1, price: 14, cost: 6, kind: 'minibar'),
        SaleItem(name: 'Transfer', qty: 1, price: 5, cost: 0, kind: 'service'),
      ],
    ));
    await Db.saveHkTask(HkTask(roomId: room, date: day, status: 'done', staffId: staff, doneAt: day.add(const Duration(minutes: 30))));
    await Db.saveLaundry(LaundryOrder(date: day, roomId: room, items: [LaundryItem(name: 'Shirt', qty: 3, price: 8)]));
    final voided = await Db.saveSale(Sale(date: day, subtotal: 10, total: 10, paid: 10, items: [
      SaleItem(productId: 2, name: 'Water', qty: 1, price: 10, cost: 6, kind: 'minibar'),
    ]));
    await Db.voidSale(voided);
    await Db.topUp(ali, 50, 10);
    await Db.saveAppointment(Appointment(start: day, name: 'Ali', kind: 'spa', status: 'done', staffId: staff));
    await Db.saveExpense(Expense(date: day, category: 'Rent', amount: 50, note: 'Building'));
    await Db.savePurchase(
        Purchase(date: day, partyId: supplier, total: 40, paid: 30, items: [PurchaseItem(productId: 2, name: 'Water', qty: 1, cost: 4)]),
        updateCost: false);
  });

  Map<String, String> rows(List<Section> sections) => {
        for (final s in sections)
          for (final r in s.$2) '${s.$1}/${r.$1}': r.$2,
      };

  test('every report builds, with a PDF', () async {
    for (final kind in ['financial_summary', ...reportKinds]) {
      final s = await reportSections(kind, from, to);
      expect(s, isNotEmpty, reason: kind);
      final pdf = await reportPdf(reportTitle(kind, from, to), s);
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-', reason: kind);
    }
  });

  test('sales report leaves out voided invoices', () async {
    final r = rows(await reportSections('sales_report', from, to));
    expect(r['${tr('sales')}/${tr('invoices_count')}'], '1');
    expect(r['${tr('sales')}/${tr('due')}'], contains('15'));
    expect(r.keys, contains('${tr('by_method')}/${tr('card')} (1)'));
    expect(r.keys, contains('${tr('by_customer')}/Ali (1)'));
    expect(r['${tr('voided')}/${tr('invoices_count')}'], '1');
  });

  test('occupancy, front office, revenue, housekeeping and laundry', () async {
    final o = rows(await reportSections('occupancy_report', from, to));
    expect(o['${tr('occupancy')}/${tr('nights_sold')}'], '2');
    expect(o.keys.any((k) => k.startsWith('${tr('by_source')}/${tr('src_booking')} (2)')), isTrue);
    final f = rows(await reportSections('front_office_report', from, to));
    expect(f['${tr('front_office_report')}/${tr('bookings_made')}'], '2');
    expect(f['${tr('front_office_report')}/${tr('rv_no_show')}'], startsWith('1'));
    final r = rows(await reportSections('revenue_report', from, to));
    expect(r.keys.any((k) => k.startsWith('${tr('revenue_report')}/${tr('kind_room')} (2)')), isTrue);
    expect(r['${tr('revenue_report')}/${tr('stay_invoices')}'], startsWith('1'));
    expect(r.keys.any((k) => k.startsWith('${tr('top_items')}/Club sandwich')), isTrue);
    final h = rows(await reportSections('housekeeping_report', from, to));
    expect(h.keys.any((k) => k.startsWith('${tr('by_housekeeper')}/Sara')), isTrue, reason: '$h');
    final l = rows(await reportSections('laundry_report', from, to));
    expect(l['${tr('laundry')}/${tr('pieces')}'], '3');
    final c = rows(await reportSections('clients_report', from, to));
    expect(c['${tr('clients')}/${tr('topups')}'], contains('50'));
    expect(c['${tr('clients')}/${tr('bonus_given')}'], contains('10'));
  });

  test('tax, balances, expenses, purchases and stock', () async {
    final tax = rows(await reportSections('tax_report', from, to));
    expect(tax.values, contains(contains('15')));
    // Ali owed 15 and then prepaid 60: no longer a receivable.
    final recv = rows(await reportSections('receivables', from, to));
    expect(recv.keys.any((k) => k.contains('Ali')), isFalse);
    final pay = rows(await reportSections('payables', from, to));
    expect(pay.keys.any((k) => k.contains('Gulf Supplies')), isTrue);
    final exp = rows(await reportSections('expense_report', from, to));
    expect(exp.keys.any((k) => k.contains('/Rent (1)')), isTrue);
    final pur = rows(await reportSections('purchase_report', from, to));
    expect(pur.keys.any((k) => k.contains('Gulf Supplies (1)')), isTrue);
    final inv = rows(await reportSections('inventory_report', from, to));
    expect(inv.keys.any((k) => k.endsWith('/Water')), isTrue, reason: 'low stock');
  });
}
