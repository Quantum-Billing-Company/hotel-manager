import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hotel_manager/app_state.dart';
import 'package:hotel_manager/db.dart';
import 'package:hotel_manager/escpos.dart';
import 'package:hotel_manager/print_docs.dart';
import 'package:hotel_manager/models.dart';
import 'package:hotel_manager/receipt.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // In the app, Flutter's localizations load the date formats.
  setUpAll(() async {
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    Db.overridePath = '${Directory.systemTemp.createTempSync('pdf').path}/pdf.db';
  });

  // No customer id: the PDF is built without touching the database.
  Sale sale(int lines) => Sale(
        id: 42,
        date: DateTime(2026, 12, 7, 10, 30),
        partyName: 'Huda Al-Harbi',
        partyPhone: '0551234567',
        subtotal: 100,
        discount: 5,
        tax: 14.25,
        total: 109.25,
        paid: 50,
        method: 'cash',
        note: 'Late check-out agreed',
        resId: 7,
        roomNo: '204',
        arrival: DateTime(2026, 12, 4),
        departure: DateTime(2026, 12, 7),
        items: [
          for (var i = 0; i < lines; i++)
            SaleItem(
                name: 'Item ${i + 1} — غرفة',
                qty: 2,
                price: 10,
                cost: 0,
                kind: i.isEven ? 'room' : 'food',
                note: i.isEven ? '04/12 - 06/12' : null),
          SaleItem(name: 'Airport transfer', qty: 1, price: 5, cost: 0, kind: 'service'),
        ],
      );

  Reservation stay() => Reservation(
        id: 7,
        partyName: 'Huda Al-Harbi',
        partyPhone: '0551234567',
        roomNo: '204',
        typeName: 'Deluxe king',
        arrival: DateTime(2026, 12, 4),
        departure: DateTime(2026, 12, 7),
        adults: 2,
        children: 1,
        status: 'checked_in',
        source: 'booking',
        sourceRef: '4419002331',
        board: 'breakfast',
        deposits: 300,
        guests: 'Sara Al-Harbi',
        items: [
          ResItem(name: 'Room 204 · Deluxe king', kind: 'room', qty: 3, price: 420, note: '04/12 - 07/12'),
          ResItem(name: 'Club sandwich', kind: 'food', qty: 2, price: 38),
          ResItem(name: 'Shirt', kind: 'laundry', qty: 3, price: 8),
        ],
      );

  bool isPdf(List<int> b) => latin1.decode(b.sublist(0, 5)) == '%PDF-';

  // The receipt paper is unset in tests, so this is the 80 mm roll.
  test('A4 invoice, the receipt and the key sleeve all build', () async {
    expect(isPdf(await invoiceA4Pdf(sale(3))), isTrue);
    expect(isPdf(await receiptPdf(sale(3))), isTrue);
    expect(isPdf(await receiptPdf(sale(3), copies: 2)), isTrue);
    expect(isPdf(await keySleevePdf(stay(), pin: '482913')), isTrue);
  });

  test('registration card and folio build in both languages', () async {
    for (final lang in ['en', 'ar']) {
      await app.set('lang', lang);
      expect(isPdf(await registrationPdf(stay())), isTrue);
      expect(isPdf(await folioPdf(stay())), isTrue);
    }
    await app.set('lang', 'en');
  });

  test('the 58 mm roll builds too', () async {
    await app.set('paper', '58');
    expect(isPdf(await receiptPdf(sale(2))), isTrue);
    expect(isPdf(await keySleevePdf(stay())), isTrue);
    await app.set('paper', '80');
  });

  test('a line reads item and note', () {
    final t = itemText(SaleItem(name: 'Room 204', qty: 3, price: 420, cost: 0, kind: 'room', note: '04/12 - 07/12'));
    expect(t, contains('Room 204'));
    expect(t, contains('04/12 - 07/12'));
    expect(itemText(SaleItem(name: 'Water', qty: 1, price: 3, cost: 0)), 'Water');
    expect(resCode(42), 'RES42');
    expect(invoiceCode(42), 'INV42');
  });

  // 120 lines need several pages: MultiPage throws if a row cannot be placed.
  test('A long A4 invoice builds', () async {
    final many = await invoiceA4Pdf(sale(120));
    expect(isPdf(many), isTrue);
    expect(many.length, greaterThan((await invoiceA4Pdf(sale(3))).length));
  });

  test('ESC/POS raster: black pixels become bits, in bands', () {
    // A 16 x 2 image: the first pixel black, the rest white.
    final rgba = List<int>.filled(16 * 2 * 4, 255);
    rgba[0] = rgba[1] = rgba[2] = 0;
    final out = EscPos.raster(Uint8List.fromList(rgba), 16, 2, 16);
    expect(out.sublist(0, 4), [0x1D, 0x76, 0x30, 0x00]);
    expect(out[4], 2, reason: '2 bytes a row');
    expect(out[6], 2, reason: '2 rows');
    expect(out[8], 0x80, reason: 'first pixel black');
    expect(out.sublist(9).every((b) => b == 0), isTrue);
  });
}

