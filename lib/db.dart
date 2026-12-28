import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'app_state.dart';
import 'device.dart';
import 'models.dart';
import 'server/remote_db.dart';

double r2(num v) => (v * 100).roundToDouble() / 100;

/// All data lives in one SQLite file: on this device, or on the shop's PC
/// when this device is connected to its server (see lib/server/).
class Db {
  Db._();
  static Database? _db;
  static const _name = 'quantum_hotel.db';

  /// Set at start-up on Windows (lib/windows_data.dart) and in tests; null uses sqflite's folder.
  static String? overridePath;

  static Future<String> path() async => overridePath ?? p.join(await getDatabasesPath(), _name);

  static Future<Database> get db async => _db ??= await _open();

  /// True when the data is on another device's server.
  static bool get remote => Device.isClient;

  static Future<Database> _open() async {
    if (Device.isClient) return RemoteDatabase(Device.serverUrl, Device.serverToken);
    return openDatabase(await path(), version: 1, onCreate: (d, v) async {
      final b = d.batch();
      for (final sql in schema) {
        b.execute(sql);
      }
      await b.commit(noResult: true);
    });
  }

  /// The whole database, version 1.
  static const schema = [
    'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
    'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE)',
    // The price list: food and drinks, minibar, laundry, services, supplies.
    '''CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, barcode TEXT, category TEXT,
        kind TEXT NOT NULL DEFAULT 'food', price REAL NOT NULL DEFAULT 0,
        cost REAL NOT NULL DEFAULT 0, stock REAL NOT NULL DEFAULT 0, unit TEXT, low_stock REAL NOT NULL DEFAULT 0,
        track_stock INTEGER NOT NULL DEFAULT 0, dry_price REAL NOT NULL DEFAULT 0,
        press_price REAL NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1)''',
    'CREATE INDEX idx_products_barcode ON products(barcode)',
    // Guests and companies (C), and suppliers (S).
    '''CREATE TABLE parties(
        id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, name TEXT NOT NULL,
        phone TEXT, email TEXT, address TEXT, note TEXT, balance REAL NOT NULL DEFAULT 0,
        code TEXT, cr_no TEXT, vat_no TEXT, contact TEXT, discount_pct REAL NOT NULL DEFAULT 0,
        nationality TEXT, id_type TEXT, id_no TEXT, vip INTEGER NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_parties_kind ON parties(kind, name)',
    'CREATE INDEX idx_parties_phone ON parties(phone)',
    // Room types with their rates, and the rooms.
    '''CREATE TABLE room_types(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, code TEXT, rate REAL NOT NULL DEFAULT 0,
        weekend_rate REAL NOT NULL DEFAULT 0, hour_rate REAL NOT NULL DEFAULT 0,
        base_adults INTEGER NOT NULL DEFAULT 2, max_adults INTEGER NOT NULL DEFAULT 2,
        max_children INTEGER NOT NULL DEFAULT 1, extra_adult REAL NOT NULL DEFAULT 0,
        extra_child REAL NOT NULL DEFAULT 0, beds TEXT, description TEXT, color INTEGER,
        active INTEGER NOT NULL DEFAULT 1)''',
    '''CREATE TABLE rooms(
        id INTEGER PRIMARY KEY AUTOINCREMENT, number TEXT NOT NULL, type_id INTEGER, floor TEXT,
        status TEXT NOT NULL DEFAULT 'clean', note TEXT, lock_ref TEXT, active INTEGER NOT NULL DEFAULT 1)''',
    'CREATE INDEX idx_rooms_number ON rooms(number)',
    // Seasons and events with their own rates, and promotion codes.
    '''CREATE TABLE seasons(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type_id INTEGER, start TEXT NOT NULL,
        end TEXT NOT NULL, rate REAL NOT NULL DEFAULT 0, weekend_rate REAL NOT NULL DEFAULT 0,
        min_nights INTEGER NOT NULL DEFAULT 0)''',
    '''CREATE TABLE promos(
        id INTEGER PRIMARY KEY AUTOINCREMENT, code TEXT NOT NULL UNIQUE, name TEXT, kind TEXT NOT NULL DEFAULT 'pct',
        value REAL NOT NULL DEFAULT 0, start TEXT, end TEXT, min_nights INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1)''',
    // Reservations and stays, and the lines on each guest's bill (folio).
    '''CREATE TABLE reservations(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER, room_id INTEGER,
        type_id INTEGER, arrival TEXT NOT NULL, departure TEXT NOT NULL, adults INTEGER NOT NULL DEFAULT 1,
        children INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'booked',
        source TEXT NOT NULL DEFAULT 'direct', source_ref TEXT, board TEXT NOT NULL DEFAULT 'room_only',
        rate REAL NOT NULL DEFAULT 0, discount REAL NOT NULL DEFAULT 0, promo_code TEXT,
        checked_in_at TEXT, checked_out_at TEXT, sale_id INTEGER, voided INTEGER NOT NULL DEFAULT 0,
        note TEXT, staff_id INTEGER, day_use INTEGER NOT NULL DEFAULT 0, hours REAL NOT NULL DEFAULT 0,
        eta TEXT, guests TEXT, channel_id INTEGER)''',
    'CREATE INDEX idx_res_dates ON reservations(arrival, departure)',
    'CREATE INDEX idx_res_room ON reservations(room_id)',
    'CREATE INDEX idx_res_party ON reservations(party_id)',
    'CREATE INDEX idx_res_ref ON reservations(source_ref)',
    '''CREATE TABLE res_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, res_id INTEGER NOT NULL, product_id INTEGER, date TEXT NOT NULL,
        name TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'other', qty REAL NOT NULL, price REAL NOT NULL,
        cost REAL NOT NULL DEFAULT 0, note TEXT, staff_id INTEGER, commission_pct REAL NOT NULL DEFAULT 0, ref TEXT)''',
    'CREATE INDEX idx_res_items_res ON res_items(res_id)',
    // Housekeeping jobs.
    '''CREATE TABLE hk_tasks(
        id INTEGER PRIMARY KEY AUTOINCREMENT, room_id INTEGER NOT NULL, date TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'checkout', status TEXT NOT NULL DEFAULT 'open', staff_id INTEGER,
        note TEXT, done_at TEXT)''',
    'CREATE INDEX idx_hk_status ON hk_tasks(status, date)',
    // Guests' laundry.
    '''CREATE TABLE laundry_orders(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, res_id INTEGER, room_id INTEGER,
        status TEXT NOT NULL DEFAULT 'received', express INTEGER NOT NULL DEFAULT 0, ready_at TEXT,
        delivered_at TEXT, note TEXT, staff_id INTEGER)''',
    '''CREATE TABLE laundry_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, order_id INTEGER NOT NULL, product_id INTEGER, name TEXT NOT NULL,
        service TEXT NOT NULL DEFAULT 'wash', qty REAL NOT NULL, price REAL NOT NULL)''',
    // Room keys: key cards and door codes.
    '''CREATE TABLE key_cards(
        id INTEGER PRIMARY KEY AUTOINCREMENT, res_id INTEGER, room_id INTEGER NOT NULL, card_no TEXT, pin TEXT,
        valid_from TEXT NOT NULL, valid_to TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
        issued_at TEXT NOT NULL, revoked_at TEXT, system TEXT NOT NULL DEFAULT 'manual', ref TEXT, message TEXT)''',
    'CREATE INDEX idx_keys_res ON key_cards(res_id)',
    // Booking sites (iCal) and channel managers.
    '''CREATE TABLE channels(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'ical',
        room_id INTEGER, import_url TEXT, export_token TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'booking',
        commission_pct REAL NOT NULL DEFAULT 0, last_sync TEXT, status TEXT, message TEXT,
        active INTEGER NOT NULL DEFAULT 1)''',
    // Cashier shifts.
    '''CREATE TABLE shifts(
        id INTEGER PRIMARY KEY AUTOINCREMENT, staff_id INTEGER, opened_at TEXT NOT NULL, closed_at TEXT,
        opening_cash REAL NOT NULL DEFAULT 0, counted_cash REAL, cash_in REAL, note TEXT)''',
    // Invoices: a guest's bill at check-out, or a sale at an outlet.
    '''CREATE TABLE sales(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER,
        subtotal REAL NOT NULL, discount REAL NOT NULL DEFAULT 0, tax REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL, paid REAL NOT NULL, method TEXT, note TEXT,
        voided INTEGER NOT NULL DEFAULT 0, service REAL NOT NULL DEFAULT 0, staff_id INTEGER,
        res_id INTEGER, room_id INTEGER)''',
    'CREATE INDEX idx_sales_date ON sales(date)',
    'CREATE INDEX idx_sales_party ON sales(party_id)',
    'CREATE INDEX idx_sales_res ON sales(res_id)',
    '''CREATE TABLE sale_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL, product_id INTEGER,
        name TEXT NOT NULL, qty REAL NOT NULL, price REAL NOT NULL, cost REAL NOT NULL,
        kind TEXT, note TEXT, staff_id INTEGER, commission_pct REAL NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_items_sale ON sale_items(sale_id)',
    // Signed ZATCA documents: the invoice (388) of a sale, and the credit
    // note (381) issued when a signed sale is voided.
    '''CREATE TABLE zatca_docs(
        id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL, type TEXT NOT NULL,
        uuid TEXT NOT NULL, icv INTEGER NOT NULL, hash TEXT NOT NULL, qr TEXT NOT NULL,
        xml TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', message TEXT, created TEXT NOT NULL)''',
    '''CREATE TABLE staff(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT,
        commission REAL NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1,
        role TEXT NOT NULL DEFAULT 'reception', salary REAL NOT NULL DEFAULT 0,
        days TEXT, hours_from TEXT, hours_to TEXT)''',
    // Sessions and services: spa, gym, pool, meeting rooms, transfers, tours.
    '''CREATE TABLE appointments(
        id INTEGER PRIMARY KEY AUTOINCREMENT, start TEXT NOT NULL, minutes INTEGER NOT NULL DEFAULT 60,
        party_id INTEGER, name TEXT NOT NULL, phone TEXT, email TEXT, address TEXT, staff_id INTEGER,
        room_id INTEGER, res_id INTEGER, status TEXT NOT NULL DEFAULT 'booked', note TEXT,
        reminded INTEGER NOT NULL DEFAULT 0, kind TEXT NOT NULL DEFAULT 'spa', price REAL NOT NULL DEFAULT 0,
        charged INTEGER NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_appointments_start ON appointments(start)',
    '''CREATE TABLE purchases(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER,
        total REAL NOT NULL, paid REAL NOT NULL, note TEXT)''',
    '''CREATE TABLE purchase_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_id INTEGER NOT NULL, product_id INTEGER,
        name TEXT NOT NULL, qty REAL NOT NULL, cost REAL NOT NULL)''',
    '''CREATE TABLE expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, category TEXT,
        amount REAL NOT NULL, note TEXT)''',
    // Money received from (or paid to) a party. sale_id: paid on that
    // invoice after it was made. kind: payment, deposit (res_id: for that
    // stay), or topup / bonus for prepaid credit.
    '''CREATE TABLE payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER NOT NULL,
        amount REAL NOT NULL, note TEXT, sale_id INTEGER, method TEXT, kind TEXT NOT NULL DEFAULT 'payment',
        res_id INTEGER)''',
  ];

  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// Opens the database again, e.g. after connecting to a server.
  static Future<void> reopen() async {
    await close();
    await db;
  }

  /// Replaces the database with [file] (a backup). Returns false if it is not one.
  static Future<bool> restore(String file) async {
    try {
      final test = await openReadOnlyDatabase(file);
      final t = await test.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('sales','sale_items','products','parties','reservations','rooms')");
      final cols = await test.rawQuery('PRAGMA table_info(reservations)');
      await test.close();
      if (t.length < 6 || !cols.any((c) => c['name'] == 'channel_id')) return false;
    } catch (_) {
      return false;
    }
    await close();
    await File(file).copy(await path());
    return true;
  }

  // ---------- settings ----------
  static Future<Map<String, String>> settings() async {
    final rows = await (await db).query('settings');
    return {for (final r in rows) r['key'] as String: (r['value'] ?? '') as String};
  }

  static Future<void> setSetting(String key, String value) async {
    await (await db).insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------- categories ----------
  static Future<List<String>> categories() async {
    final rows = await (await db).query('categories', orderBy: 'id');
    return rows.map((r) => r['name'] as String).toList();
  }

  static Future<void> addCategory(String name) async {
    await (await db).insert('categories', {'name': name}, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> deleteCategory(String name) async {
    await (await db).delete('categories', where: 'name=?', whereArgs: [name]);
  }

  // ---------- products ----------
  /// The price list. [kind]: one kind only (food, minibar, laundry, service,
  /// other); [supplies] true: stock items only.
  static Future<List<Product>> products(
      {String q = '', String? category, bool lowOnly = false, bool? supplies, String? kind}) async {
    final where = <String>['active=1'];
    final args = <Object?>[];
    if (q.isNotEmpty) {
      where.add('(name LIKE ? OR barcode LIKE ? OR category LIKE ?)');
      args.addAll(['%$q%', '$q%', '%$q%']);
    }
    if (category != null) {
      where.add('category=?');
      args.add(category);
    }
    if (kind != null) {
      where.add('kind=?');
      args.add(kind);
    }
    if (supplies != null) where.add('track_stock=${supplies ? 1 : 0}');
    if (lowOnly) where.add('track_stock=1 AND stock<=low_stock');
    final rows = await (await db).query('products', where: where.join(' AND '), whereArgs: args, orderBy: 'id');
    return rows.map(Product.fromMap).toList();
  }

  static Future<Product?> productByBarcode(String code) async {
    final rows = await (await db).query('products', where: 'barcode=? AND active=1', whereArgs: [code], limit: 1);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// Ticks when products change outside the products screen.
  static final productsChanged = ValueNotifier<int>(0);

  static Future<void> saveProduct(Product pr) async {
    final d = await db;
    if (pr.id == null) {
      pr.id = await d.insert('products', pr.toMap());
    } else {
      await d.update('products', pr.toMap(), where: 'id=?', whereArgs: [pr.id]);
    }
    if ((pr.category ?? '').isNotEmpty) await addCategory(pr.category!);
  }

  /// Products are hidden, not deleted, so old invoices keep their lines.
  static Future<void> deleteProduct(int id) async {
    await (await db).update('products', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> adjustStock(int id, double delta) async {
    await (await db).rawUpdate('UPDATE products SET stock=stock+? WHERE id=?', [delta, id]);
  }

  // ---------- parties (customers, suppliers) ----------
  /// Guests are found by name, phone, guest number, ID, CR or VAT number.
  static Future<List<Party>> parties(String kind, {String q = '', int limit = 500}) async {
    final rows = await (await db).rawQuery(
        'SELECT * FROM parties WHERE kind=?'
        '${q.isEmpty ? '' : ' AND (name LIKE ? OR phone LIKE ? OR code=? OR cr_no LIKE ? OR vat_no LIKE ? OR id_no LIKE ?)'}'
        ' ORDER BY name LIMIT $limit',
        q.isEmpty ? [kind] : [kind, '%$q%', '%$q%', q, '$q%', '$q%', '$q%']);
    return rows.map(Party.fromMap).toList();
  }

  static Future<Party?> party(int id) async {
    final rows = await (await db).query('parties', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : Party.fromMap(rows.first);
  }

  /// A customer with this phone number (digits compared), if any.
  static Future<Party?> customerByPhone(String phone, {int? except}) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) return null;
    final tail = digits.substring(digits.length - 9 < 0 ? 0 : digits.length - 9);
    final rows = await (await db).query('parties',
        where: "kind='C' AND phone LIKE ? AND id<>?", whereArgs: ['%$tail', except ?? -1], limit: 1);
    return rows.isEmpty ? null : Party.fromMap(rows.first);
  }

  /// The next customer number: one more than the largest so far.
  static Future<String> nextClientNo() async {
    final r = (await (await db).rawQuery(
            "SELECT MAX(CAST(code AS INTEGER)) m FROM parties WHERE kind='C' AND code GLOB '[0-9]*'"))
        .first;
    return '${((r['m'] as num?)?.toInt() ?? 0) + 1}';
  }

  static Future<int> saveParty(Party pa) async {
    final d = await db;
    if (pa.isClient && (pa.code ?? '').trim().isEmpty) pa.code = await nextClientNo();
    final m = pa.toMap()..remove('balance');
    if (pa.id == null) return pa.id = await d.insert('parties', m);
    await d.update('parties', m, where: 'id=?', whereArgs: [pa.id]);
    return pa.id!;
  }

  /// Deletes a party with no balance and nothing recorded against it.
  static Future<bool> deleteParty(int id) async {
    final d = await db;
    final p = await party(id);
    if (p == null) return true;
    if (p.balance.abs() > 0.004) return false;
    for (final t in ['sales', 'purchases', 'payments', 'reservations']) {
      final n = await d.rawQuery('SELECT 1 FROM $t WHERE party_id=? LIMIT 1', [id]);
      if (n.isNotEmpty) return false;
    }
    await d.delete('parties', where: 'id=?', whereArgs: [id]);
    return true;
  }

  /// A payment on account. Positive balance = the customer owes us / we owe
  /// a supplier.
  static Future<void> addPayment(int partyId, double amount, String note, {String method = 'cash'}) async {
    final d = await db;
    await d.transaction((t) async {
      await t.insert('payments', {
        'date': DateTime.now().toIso8601String(),
        'party_id': partyId,
        'amount': amount,
        'note': note,
        'method': method,
      });
      await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [amount, partyId]);
    });
  }

  /// Prepaid credit: the customer pays [amount] and gets [bonus] on top
  /// (e.g. pay 100, get 120 to spend). Their balance goes down by both.
  static Future<void> topUp(int partyId, double amount, double bonus, {String method = 'cash'}) async {
    final d = await db;
    final now = DateTime.now().toIso8601String();
    await d.transaction((t) async {
      await t.insert('payments',
          {'date': now, 'party_id': partyId, 'amount': amount, 'note': '', 'method': method, 'kind': 'topup'});
      if (bonus > 0) {
        await t.insert('payments',
            {'date': now, 'party_id': partyId, 'amount': bonus, 'note': '', 'method': 'bonus', 'kind': 'bonus'});
      }
      await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [amount + bonus, partyId]);
    });
  }

  /// A customer's or supplier's documents and payments, newest first.
  static Future<List<Map<String, Object?>>> partyLedger(Party pa) async {
    final d = await db;
    final docs = pa.kind == 'C'
        ? await d.rawQuery(
            "SELECT 'sale' AS type, id, date, total AS amount, paid, method FROM sales WHERE party_id=? AND voided=0",
            [pa.id])
        : await d.rawQuery(
            "SELECT 'purchase' AS type, id, date, total AS amount, paid FROM purchases WHERE party_id=?", [pa.id]);
    // Payments taken on an invoice are in that invoice's paid.
    final pays = await d.rawQuery(
        "SELECT kind AS type, id, date, amount, note, method FROM payments WHERE party_id=? AND sale_id IS NULL",
        [pa.id]);
    final all = [...docs, ...pays];
    all.sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    return all;
  }

  // ---------- invoices (sales) ----------
  /// What an invoice adds to its customer's balance: the unpaid part, and
  /// what was paid from prepaid credit (the credit is spent).
  static double _balanceEffect(Sale s) => r2(s.due + (s.method == 'wallet' ? s.paid : 0));

  /// Saves an invoice: stock items leave stock, the guest's balance takes
  /// what is unpaid, and a stay it bills is linked to it. A stay's bill
  /// lines already left stock when they were charged.
  static Future<int> saveSale(Sale s) async {
    final d = await db;
    final id = await d.transaction((t) async {
      final id = await t.insert('sales', s.toMap()..remove('id'));
      for (final it in s.items) {
        await t.insert('sale_items', {...it.toMap(), 'sale_id': id});
        if (it.productId != null && s.resId == null) {
          await t.rawUpdate(
              'UPDATE products SET stock=stock-? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
        }
      }
      final effect = _balanceEffect(s);
      if (s.partyId != null && effect != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [effect, s.partyId]);
      }
      if (s.resId != null) await t.update('reservations', {'sale_id': id}, where: 'id=?', whereArgs: [s.resId]);
      return id;
    });
    hotelChanged.value++;
    return id;
  }

  /// Voids an invoice: returns its stock items, reverses its effect on the
  /// guest's balance, and frees its stay's bill to be invoiced again.
  static Future<void> voidSale(int id) async {
    final d = await db;
    final s = await sale(id);
    if (s == null || s.voided) return;
    final effect = await _currentEffect(s);
    await d.transaction((t) async {
      await t.update('sales', {'voided': 1}, where: 'id=?', whereArgs: [id]);
      for (final it in s.items) {
        if (it.productId != null && s.resId == null) {
          await t.rawUpdate(
              'UPDATE products SET stock=stock+? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
        }
      }
      if (s.partyId != null && effect != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [effect, s.partyId]);
      }
      await t.update('reservations', {'sale_id': null}, where: 'sale_id=?', whereArgs: [id]);
    });
    hotelChanged.value++;
  }

  /// The sale's whole effect on the balance so far, with its later payments.
  static Future<double> _currentEffect(Sale s) async {
    final rows = await (await db).rawQuery(
        "SELECT SUM(amount) a FROM payments WHERE sale_id=? AND method='wallet'", [s.id]);
    final fromWallet = (rows.first['a'] as num?)?.toDouble() ?? 0;
    return r2(s.due + (s.method == 'wallet' ? s.paid : fromWallet));
  }

  /// Takes a payment on invoice [id] after it was made. Paid from prepaid
  /// credit ([method] wallet), the customer's balance is unchanged: the debt
  /// and the credit cancel out.
  static Future<void> payInvoice(int id, double amount, String method) async {
    final s = await sale(id);
    if (s == null || amount <= 0) return;
    final pay = r2(amount > s.due ? s.due : amount);
    if (pay <= 0) return;
    final d = await db;
    await d.transaction((t) async {
      await t.rawUpdate('UPDATE sales SET paid=paid+? WHERE id=?', [pay, id]);
      await t.insert('payments', {
        'date': DateTime.now().toIso8601String(),
        'party_id': s.partyId ?? 0,
        'amount': pay,
        'note': '#${s.ticket}',
        'sale_id': id,
        'method': method,
      });
      if (s.partyId != null && method != 'wallet') {
        await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [pay, s.partyId]);
      }
    });
    hotelChanged.value++;
  }

  static Future<Sale?> sale(int id) async {
    final d = await db;
    final rows = await d.rawQuery('${_saleSelect}WHERE s.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.rawQuery(
        'SELECT i.*, st.name AS staff_name FROM sale_items i LEFT JOIN staff st ON st.id=i.staff_id '
        'WHERE i.sale_id=? ORDER BY i.id',
        [id]);
    return Sale.fromMap(rows.first, items.map(SaleItem.fromMap).toList());
  }

  static const _saleSelect = 'SELECT s.*, p.name AS party_name, p.phone AS party_phone, st.name AS staff_name, '
      'r.number AS room_no, x.arrival AS res_arrival, x.departure AS res_departure '
      'FROM sales s LEFT JOIN parties p ON p.id=s.party_id LEFT JOIN staff st ON st.id=s.staff_id '
      'LEFT JOIN rooms r ON r.id=s.room_id LEFT JOIN reservations x ON x.id=s.res_id ';

  static Future<List<Sale>> sales(DateTime from, DateTime to, {int? partyId, int? roomId}) async {
    final rows = await (await db).rawQuery(
        '${_saleSelect}WHERE s.date>=? AND s.date<?${partyId == null ? '' : ' AND s.party_id=$partyId'}'
        '${roomId == null ? '' : ' AND s.room_id=$roomId'}'
        ' ORDER BY s.date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map((r) => Sale.fromMap(r, const [])).toList();
  }

  /// A guest's invoices, newest first.
  static Future<List<Sale>> clientSales(int partyId) => sales(DateTime(2000), _tomorrow, partyId: partyId);

  static DateTime get _tomorrow => DateTime.now().add(const Duration(days: 1));

  /// SQL for a sale line's net value (sale_items i JOIN sales s): after the
  /// invoice discount, with its share of the service charge, without tax.
  static const netLine = 'i.qty*i.price'
      ' * (CASE WHEN s.subtotal>0 THEN (s.subtotal-s.discount)/s.subtotal ELSE 1 END)'
      ' * (CASE WHEN (s.subtotal-s.discount+s.service)>0'
      ' THEN (s.total-s.tax)/(s.subtotal-s.discount+s.service) ELSE 1 END)';

  // ---------- room types and rooms ----------
  static Future<List<RoomType>> roomTypes({bool all = false}) async {
    final rows = await (await db).rawQuery(
        'SELECT t.*, (SELECT COUNT(*) FROM rooms r WHERE r.type_id=t.id AND r.active=1) rooms FROM room_types t'
        '${all ? '' : ' WHERE t.active=1'} ORDER BY t.rate, t.id');
    return rows.map(RoomType.fromMap).toList();
  }

  static Future<RoomType?> roomType(int? id) async {
    if (id == null) return null;
    final rows = await (await db).query('room_types', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : RoomType.fromMap(rows.first);
  }

  static Future<int> saveRoomType(RoomType t) async {
    final d = await db;
    if (t.id == null) return t.id = await d.insert('room_types', t.toMap());
    await d.update('room_types', t.toMap(), where: 'id=?', whereArgs: [t.id]);
    hotelChanged.value++;
    return t.id!;
  }

  /// Room types are hidden, not deleted, so old stays keep their names.
  static Future<void> deleteRoomType(int id) async {
    await (await db).update('room_types', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }

  static const _roomSelect = 'SELECT r.*, t.name AS type_name, t.code AS type_code, t.color AS type_color, '
      "x.id AS res_id, x.departure AS res_departure, g.name AS guest FROM rooms r "
      'LEFT JOIN room_types t ON t.id=r.type_id '
      "LEFT JOIN reservations x ON x.room_id=r.id AND x.status='checked_in' AND x.voided=0 "
      'LEFT JOIN parties g ON g.id=x.party_id ';

  /// Rooms with their type and the guest in each now.
  static Future<List<Room>> rooms({int? typeId, String? status, String q = '', bool all = false}) async {
    final where = <String>[if (!all) 'r.active=1'];
    final args = <Object?>[];
    if (typeId != null) {
      where.add('r.type_id=?');
      args.add(typeId);
    }
    if (status != null) {
      where.add('r.status=?');
      args.add(status);
    }
    if (q.isNotEmpty) {
      where.add('(r.number LIKE ? OR t.name LIKE ? OR g.name LIKE ?)');
      args.addAll(['$q%', '%$q%', '%$q%']);
    }
    final rows = await (await db).rawQuery(
        '$_roomSelect${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}GROUP BY r.id '
        'ORDER BY r.floor, CAST(r.number AS INTEGER), r.number',
        args);
    return rows.map(Room.fromMap).toList();
  }

  static Future<Room?> room(int? id) async {
    if (id == null) return null;
    final rows = await (await db).rawQuery('${_roomSelect}WHERE r.id=? GROUP BY r.id', [id]);
    return rows.isEmpty ? null : Room.fromMap(rows.first);
  }

  static Future<Room?> roomByNumber(String number, {int? except}) async {
    final rows = await (await db).rawQuery(
        '${_roomSelect}WHERE r.active=1 AND r.number=? AND r.id<>? GROUP BY r.id', [number.trim(), except ?? -1]);
    return rows.isEmpty ? null : Room.fromMap(rows.first);
  }

  static Future<int> saveRoom(Room r) async {
    final d = await db;
    if (r.id == null) {
      r.id = await d.insert('rooms', r.toMap());
    } else {
      await d.update('rooms', r.toMap(), where: 'id=?', whereArgs: [r.id]);
    }
    hotelChanged.value++;
    return r.id!;
  }

  /// Rooms are hidden, not deleted, so their history stays.
  static Future<void> deleteRoom(int id) async {
    await (await db).update('rooms', {'active': 0}, where: 'id=?', whereArgs: [id]);
    hotelChanged.value++;
  }

  /// Sets a room's housekeeping status, with an optional note.
  static Future<void> setRoomStatus(int id, String status, {String? note}) async {
    await (await db).update('rooms', {'status': status, if (note != null) 'note': note.isEmpty ? null : note},
        where: 'id=?', whereArgs: [id]);
    hotelChanged.value++;
  }

  // ---------- seasons and promotion codes ----------
  static Future<List<Season>> seasons() async {
    final rows = await (await db).rawQuery(
        'SELECT s.*, t.name AS type_name FROM seasons s LEFT JOIN room_types t ON t.id=s.type_id ORDER BY s.start');
    return rows.map(Season.fromMap).toList();
  }

  static Future<void> saveSeason(Season s) async {
    final d = await db;
    if (s.id == null) {
      s.id = await d.insert('seasons', s.toMap());
    } else {
      await d.update('seasons', s.toMap(), where: 'id=?', whereArgs: [s.id]);
    }
  }

  static Future<void> deleteSeason(int id) async => (await db).delete('seasons', where: 'id=?', whereArgs: [id]);

  static Future<List<Promo>> promos() async =>
      (await (await db).query('promos', orderBy: 'active DESC, code')).map(Promo.fromMap).toList();

  static Future<Promo?> promoByCode(String code) async {
    final rows = await (await db).query('promos', where: 'code=?', whereArgs: [code.trim().toUpperCase()], limit: 1);
    return rows.isEmpty ? null : Promo.fromMap(rows.first);
  }

  static Future<void> savePromo(Promo p) async {
    final d = await db;
    if (p.id == null) {
      p.id = await d.insert('promos', p.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    } else {
      await d.update('promos', p.toMap(), where: 'id=?', whereArgs: [p.id]);
    }
  }

  static Future<void> deletePromo(int id) async => (await db).delete('promos', where: 'id=?', whereArgs: [id]);

  // ---------- reservations and stays ----------
  static const _resSelect = 'SELECT x.*, p.name AS party_name, p.phone AS party_phone, p.vip AS party_vip, '
      'r.number AS room_no, t.name AS type_name, st.name AS staff_name, '
      "(SELECT SUM(amount) FROM payments y WHERE y.res_id=x.id AND y.kind='deposit') deposits "
      'FROM reservations x LEFT JOIN parties p ON p.id=x.party_id LEFT JOIN rooms r ON r.id=x.room_id '
      'LEFT JOIN room_types t ON t.id=x.type_id LEFT JOIN staff st ON st.id=x.staff_id ';

  /// Saves a reservation with its bill lines (the lines are replaced).
  static Future<int> saveReservation(Reservation x) async {
    final d = await db;
    final id = await d.transaction((t) async {
      final int id;
      if (x.id == null) {
        id = await t.insert('reservations', x.toMap());
      } else {
        id = x.id!;
        await t.update('reservations', x.toMap(), where: 'id=?', whereArgs: [id]);
        await t.delete('res_items', where: 'res_id=?', whereArgs: [id]);
      }
      for (final it in x.items) {
        it.id = await t.insert('res_items', {...it.toMap(), 'res_id': id});
      }
      return id;
    });
    x.id = id;
    hotelChanged.value++;
    return id;
  }

  static Future<Reservation?> reservation(int? id) async {
    if (id == null) return null;
    final d = await db;
    final rows = await d.rawQuery('${_resSelect}WHERE x.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.rawQuery(
        'SELECT i.*, st.name AS staff_name FROM res_items i LEFT JOIN staff st ON st.id=i.staff_id '
        'WHERE i.res_id=? ORDER BY i.kind<>\'room\', i.date, i.id',
        [id]);
    return Reservation.fromMap(rows.first, items.map(ResItem.fromMap).toList());
  }

  /// Reservations: by [statuses], arriving or staying within [from]..[to],
  /// found by number, guest, phone, room or booking reference.
  static Future<List<Reservation>> reservations({
    List<String>? statuses,
    String q = '',
    int? partyId,
    int? roomId,
    DateTime? from,
    DateTime? to,
    DateTime? arrival,
    DateTime? departure,
    int limit = 500,
  }) async {
    final where = <String>['x.voided=0'];
    final args = <Object?>[];
    if (statuses != null) {
      where.add('x.status IN (${List.filled(statuses.length, '?').join(',')})');
      args.addAll(statuses);
    }
    if (partyId != null) {
      where.add('x.party_id=?');
      args.add(partyId);
    }
    if (roomId != null) {
      where.add('x.room_id=?');
      args.add(roomId);
    }
    if (from != null && to != null) {
      where.add('x.arrival<? AND (x.departure>? OR (x.day_use=1 AND x.arrival>=?))');
      args.addAll([dayKey(to), dayKey(from), dayKey(from)]);
    }
    if (arrival != null) {
      where.add('x.arrival<=?');
      args.add(dayKey(arrival));
    }
    if (departure != null) {
      where.add('x.departure<=?');
      args.add(dayKey(departure));
    }
    if (q.isNotEmpty) {
      final n = int.tryParse(q.replaceAll(RegExp(r'^[#A-Za-z]+'), ''));
      where.add('(x.id=? OR p.name LIKE ? OR p.phone LIKE ? OR r.number=? OR x.source_ref LIKE ?)');
      args.addAll([n ?? -1, '%$q%', '%$q%', q, '%$q%']);
    }
    final rows = await (await db).rawQuery(
        '${_resSelect}WHERE ${where.join(' AND ')} ORDER BY x.arrival, x.id LIMIT $limit', args);
    return rows.map((r) => Reservation.fromMap(r)).toList();
  }

  /// Guests arriving by [day] who have not checked in.
  static Future<List<Reservation>> arrivals(DateTime day) =>
      reservations(statuses: ['booked', 'confirmed'], arrival: day);

  /// Guests in the hotel due to leave by [day].
  static Future<List<Reservation>> departures(DateTime day) => reservations(statuses: ['checked_in'], departure: day);

  static Future<List<Reservation>> inHouse() => reservations(statuses: ['checked_in']);

  /// The reservation with this code: "RES42", "#42", "42", a room number
  /// (its guest now) or a booking site reference.
  static Future<Reservation?> reservationByCode(String code) async {
    final c = code.trim().toUpperCase();
    final rm = await roomByNumber(c);
    if (rm?.resId != null) return reservation(rm!.resId);
    final n = int.tryParse(c.replaceAll(RegExp(r'^(RES|#)'), '').split('-').first);
    if (n != null) {
      final r = await reservation(n);
      if (r != null) return r;
    }
    final rows = await (await db).query('reservations', where: 'source_ref=? AND voided=0', whereArgs: [code.trim()], limit: 1);
    return rows.isEmpty ? null : reservation(rows.first['id'] as int);
  }

  static Future<void> setReservation(int id, Map<String, Object?> values) async {
    await (await db).update('reservations', values, where: 'id=?', whereArgs: [id]);
    hotelChanged.value++;
  }

  /// Other live stays in room [roomId] overlapping [arrival]..[departure].
  static Future<List<Reservation>> roomClashes(int roomId, DateTime arrival, DateTime departure, {int? except}) async {
    final rows = await (await db).rawQuery(
        "${_resSelect}WHERE x.voided=0 AND x.status IN ('booked','confirmed','checked_in') AND x.room_id=? AND x.id<>? "
        'AND x.arrival<? AND x.departure>?',
        [roomId, except ?? -1, dayKey(departure.isAfter(arrival) ? departure : arrival.add(const Duration(days: 1))), dayKey(arrival)]);
    return rows.map((r) => Reservation.fromMap(r)).toList();
  }

  /// Rooms free for the whole of [arrival]..[departure] (out-of-order rooms
  /// left out), of [typeId] when given.
  static Future<List<Room>> freeRooms(DateTime arrival, DateTime departure, {int? typeId, int? except}) async {
    final end = departure.isAfter(arrival) ? departure : arrival.add(const Duration(days: 1));
    final rows = await (await db).rawQuery(
        "${_roomSelect}WHERE r.active=1 AND r.status<>'out_of_order'${typeId == null ? '' : ' AND r.type_id=$typeId'} "
        'AND r.id NOT IN (SELECT room_id FROM reservations WHERE room_id IS NOT NULL AND voided=0 '
        "AND status IN ('booked','confirmed','checked_in') AND id<>? AND arrival<? AND departure>?) "
        'GROUP BY r.id ORDER BY r.floor, CAST(r.number AS INTEGER), r.number',
        [except ?? -1, dayKey(end), dayKey(arrival)]);
    return rows.map(Room.fromMap).toList();
  }

  /// Rooms of each type still to sell on each night of [from]..[to]:
  /// rooms of the type, minus out of order, minus stays (with or without a
  /// room given). Map of type id to one number per night.
  static Future<Map<int, List<int>>> availability(DateTime from, DateTime to) async {
    final d = await db;
    final days = to.difference(from).inDays;
    final types = await roomTypes();
    final rooms = await d.rawQuery(
        "SELECT type_id t, COUNT(*) c FROM rooms WHERE active=1 AND status<>'out_of_order' GROUP BY type_id");
    final stays = await d.rawQuery(
        'SELECT x.type_id t, x.arrival a, x.departure dp FROM reservations x WHERE x.voided=0 AND x.day_use=0 '
        "AND x.status IN ('booked','confirmed','checked_in') AND x.arrival<? AND x.departure>?",
        [dayKey(to), dayKey(from)]);
    final out = <int, List<int>>{};
    for (final t in types) {
      final n = (rooms.where((r) => r['t'] == t.id).firstOrNull?['c'] as int?) ?? 0;
      out[t.id!] = List.filled(days, n);
    }
    for (final s in stays) {
      final list = out[s['t'] as int? ?? -1];
      if (list == null) continue;
      final a = DateTime.parse(s['a'] as String), b = DateTime.parse(s['dp'] as String);
      for (var i = 0; i < days; i++) {
        final night = DateTime(from.year, from.month, from.day + i);
        if (!night.isBefore(a) && night.isBefore(b)) list[i]--;
      }
    }
    return out;
  }

  /// Checks a guest in: the stay and the time, and the room is occupied.
  static Future<void> checkIn(Reservation x) async {
    await setReservation(x.id!, {'status': 'checked_in', 'checked_in_at': DateTime.now().toIso8601String(), 'room_id': x.roomId});
  }

  /// Checks a guest out: the stay ends, its keys stop working, and the room
  /// is dirty with a cleaning job for housekeeping.
  static Future<void> checkOut(Reservation x) async {
    final d = await db;
    final now = DateTime.now();
    await d.transaction((t) async {
      await t.update('reservations', {'status': 'checked_out', 'checked_out_at': now.toIso8601String()},
          where: 'id=?', whereArgs: [x.id]);
      await t.update('key_cards', {'status': 'revoked', 'revoked_at': now.toIso8601String()},
          where: "res_id=? AND status='active'", whereArgs: [x.id]);
      if (x.roomId != null) {
        await t.update('rooms', {'status': 'dirty'}, where: 'id=? AND status<>?', whereArgs: [x.roomId, 'out_of_order']);
        await t.insert('hk_tasks', HkTask(roomId: x.roomId!, kind: 'checkout', date: now).toMap());
      }
    });
    hotelChanged.value++;
  }

  /// Cancels a reservation, or marks it a no-show. Its deposits stay as
  /// credit on the guest's account.
  static Future<void> cancelReservation(int id, {bool noShow = false}) async {
    await setReservation(id, {'status': noShow ? 'no_show' : 'cancelled'});
  }

  /// Puts lines on a guest's bill (room service, minibar, laundry, a session).
  static Future<void> postCharges(int resId, List<ResItem> items) async {
    final d = await db;
    await d.transaction((t) async {
      for (final it in items) {
        it.id = await t.insert('res_items', {...it.toMap(), 'res_id': resId});
        if (it.productId != null) {
          await t.rawUpdate('UPDATE products SET stock=stock-? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
        }
      }
    });
    hotelChanged.value++;
  }

  /// Takes a deposit for a stay: credit on the guest's account, spent on the
  /// invoice at check-out.
  static Future<void> addDeposit(Reservation x, double amount, {String method = 'cash'}) async {
    if (x.partyId == null || amount <= 0) return;
    final d = await db;
    await d.transaction((t) async {
      await t.insert('payments', {
        'date': DateTime.now().toIso8601String(),
        'party_id': x.partyId,
        'amount': amount,
        'note': '#${x.ticket}',
        'method': method,
        'kind': 'deposit',
        'res_id': x.id,
      });
      await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [amount, x.partyId]);
    });
    hotelChanged.value++;
  }

  /// The tape chart: live stays (and those that ended) touching [from]..[to].
  static Future<List<Reservation>> chart(DateTime from, DateTime to) =>
      reservations(from: from, to: to, statuses: ['booked', 'confirmed', 'checked_in', 'checked_out']);

  /// Ticks when rooms, reservations or invoices change outside their screens.
  static final hotelChanged = ValueNotifier<int>(0);

  /// Today's figures on the home screen.
  static Future<HotelCounts> counts() async {
    final d = await db;
    final now = DateTime.now();
    final today = dayKey(now);
    final from = DateTime(now.year, now.month, now.day).toIso8601String();
    final to = DateTime(now.year, now.month, now.day + 1).toIso8601String();
    int one(List<Map<String, Object?>> r) => (r.first['c'] as int?) ?? 0;
    final rooms = await d.rawQuery("SELECT status s, COUNT(*) c FROM rooms WHERE active=1 GROUP BY status");
    int c(String s) => (rooms.where((r) => r['s'] == s).firstOrNull?['c'] as int?) ?? 0;
    final total = rooms.fold(0, (a, r) => a + ((r['c'] as int?) ?? 0));
    final occupied = one(await d.rawQuery(
        "SELECT COUNT(DISTINCT room_id) c FROM reservations WHERE voided=0 AND status='checked_in' AND room_id IS NOT NULL"));
    final arrivals = one(await d.rawQuery(
        "SELECT COUNT(*) c FROM reservations WHERE voided=0 AND status IN ('booked','confirmed') AND arrival<=?", [today]));
    final departures = one(await d.rawQuery(
        "SELECT COUNT(*) c FROM reservations WHERE voided=0 AND status='checked_in' AND departure<=?", [today]));
    final sessions = one(await d.rawQuery(
        "SELECT COUNT(*) c FROM appointments WHERE start>=? AND start<? AND status IN ('booked','confirmed')", [from, to]));
    final laundry = one(await d.rawQuery("SELECT COUNT(*) c FROM laundry_orders WHERE status<>'delivered'"));
    final rev = (await d.rawQuery('SELECT SUM(total) t FROM sales WHERE voided=0 AND date>=? AND date<?', [from, to])).first['t'];
    return HotelCounts(
      rooms: total,
      occupied: occupied,
      arrivals: arrivals,
      departures: departures,
      dirty: c('dirty') + c('cleaning'),
      outOfOrder: c('out_of_order'),
      sessionsToday: sessions,
      laundryOpen: laundry,
      revenueToday: (rev as num?)?.toDouble() ?? 0,
    );
  }

  // ---------- housekeeping ----------
  static const _hkSelect = 'SELECT h.*, r.number AS room_no, r.floor, st.name AS staff_name FROM hk_tasks h '
      'LEFT JOIN rooms r ON r.id=h.room_id LEFT JOIN staff st ON st.id=h.staff_id ';

  /// Housekeeping jobs: open ones, and those done on [day].
  static Future<List<HkTask>> hkTasks({DateTime? day, bool openOnly = false, int? staffId}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (openOnly) {
      where.add("h.status<>'done'");
    } else {
      final d = dayKey(day ?? DateTime.now());
      where.add("(h.status<>'done' OR h.date=? OR substr(h.done_at,1,10)=?)");
      args.addAll([d, d]);
    }
    if (staffId != null) {
      where.add('h.staff_id=?');
      args.add(staffId);
    }
    final rows = await (await db).rawQuery(
        '$_hkSelect${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
        "ORDER BY h.status='done', h.kind<>'checkout', r.floor, CAST(r.number AS INTEGER), h.id",
        args);
    return rows.map(HkTask.fromMap).toList();
  }

  static Future<int> saveHkTask(HkTask h) async {
    final d = await db;
    if (h.id == null) {
      h.id = await d.insert('hk_tasks', h.toMap());
    } else {
      await d.update('hk_tasks', h.toMap(), where: 'id=?', whereArgs: [h.id]);
    }
    hotelChanged.value++;
    return h.id!;
  }

  static Future<void> deleteHkTask(int id) async {
    await (await db).delete('hk_tasks', where: 'id=?', whereArgs: [id]);
    hotelChanged.value++;
  }

  /// Moves a housekeeping job on; a finished cleaning makes the room clean
  /// (or inspected), a finished repair puts it back in service.
  static Future<void> setHkStatus(HkTask h, String status) async {
    h.status = status;
    h.doneAt = status == 'done' ? DateTime.now() : null;
    await saveHkTask(h);
    if (status == 'in_progress' && h.kind != 'maintenance' && h.kind != 'inspect') {
      await (await db).update('rooms', {'status': 'cleaning'}, where: "id=? AND status IN ('dirty','clean')", whereArgs: [h.roomId]);
    }
    if (status == 'done') {
      final to = h.kind == 'inspect' ? 'inspected' : 'clean';
      await (await db).update('rooms', {'status': to},
          where: h.kind == 'maintenance' ? 'id=?' : "id=? AND status<>'out_of_order'", whereArgs: [h.roomId]);
    }
    hotelChanged.value++;
  }

  /// Daily service for every occupied room that has no open job today.
  static Future<int> addStayoverTasks() async {
    final d = await db;
    final today = dayKey(DateTime.now());
    final rows = await d.rawQuery(
        "SELECT DISTINCT room_id FROM reservations WHERE voided=0 AND status='checked_in' AND room_id IS NOT NULL "
        "AND departure>? AND room_id NOT IN (SELECT room_id FROM hk_tasks WHERE date=? OR status<>'done')",
        [today, today]);
    for (final r in rows) {
      await d.insert('hk_tasks', HkTask(roomId: r['room_id'] as int, kind: 'stayover').toMap());
    }
    if (rows.isNotEmpty) hotelChanged.value++;
    return rows.length;
  }

  // ---------- guest laundry ----------
  static const _laundrySelect = 'SELECT l.*, r.number AS room_no, p.name AS guest, '
      '(SELECT SUM(qty*price) FROM laundry_items i WHERE i.order_id=l.id) AS amount, '
      '(SELECT SUM(qty) FROM laundry_items i WHERE i.order_id=l.id) AS qty FROM laundry_orders l '
      'LEFT JOIN rooms r ON r.id=l.room_id LEFT JOIN reservations x ON x.id=l.res_id '
      'LEFT JOIN parties p ON p.id=x.party_id ';

  static Future<List<LaundryOrder>> laundryOrders({List<String>? statuses, int? resId, int limit = 300}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (statuses != null) {
      where.add('l.status IN (${List.filled(statuses.length, '?').join(',')})');
      args.addAll(statuses);
    }
    if (resId != null) {
      where.add('l.res_id=?');
      args.add(resId);
    }
    final rows = await (await db).rawQuery(
        '$_laundrySelect${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}'
        "ORDER BY l.status='delivered', l.express DESC, l.date DESC LIMIT $limit",
        args);
    return rows.map((r) => LaundryOrder.fromMap(r)).toList();
  }

  static Future<LaundryOrder?> laundryOrder(int id) async {
    final d = await db;
    final rows = await d.rawQuery('${_laundrySelect}WHERE l.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.query('laundry_items', where: 'order_id=?', whereArgs: [id], orderBy: 'id');
    return LaundryOrder.fromMap(rows.first, items.map(LaundryItem.fromMap).toList());
  }

  /// Saves a laundry order; its garments go on the guest's bill (replacing
  /// what an earlier save put there), unless the bill is already invoiced.
  static Future<int> saveLaundry(LaundryOrder o) async {
    final d = await db;
    final x = o.resId == null ? null : await reservation(o.resId);
    final id = await d.transaction((t) async {
      final int id;
      if (o.id == null) {
        id = await t.insert('laundry_orders', o.toMap());
      } else {
        id = o.id!;
        await t.update('laundry_orders', o.toMap(), where: 'id=?', whereArgs: [id]);
        await t.delete('laundry_items', where: 'order_id=?', whereArgs: [id]);
      }
      for (final it in o.items) {
        await t.insert('laundry_items', {...it.toMap(), 'order_id': id});
      }
      if (x != null && !x.invoiced) {
        await t.delete('res_items', where: 'res_id=? AND ref=?', whereArgs: [x.id, 'laundry:$id']);
        for (final it in o.items) {
          await t.insert('res_items', {
            ...ResItem(
              productId: it.productId,
              date: o.date,
              name: it.name,
              kind: 'laundry',
              qty: it.qty,
              price: it.price,
              note: '${o.express ? 'express · ' : ''}#${ticketOf(id)}',
              ref: 'laundry:$id',
            ).toMap(),
            'res_id': x.id,
          });
        }
      }
      return id;
    });
    o.id = id;
    hotelChanged.value++;
    return id;
  }

  static Future<void> setLaundryStatus(int id, String status) async {
    final now = DateTime.now().toIso8601String();
    await (await db).update(
        'laundry_orders',
        {
          'status': status,
          if (status == 'ready') 'ready_at': now,
          if (status == 'delivered') 'delivered_at': now,
        },
        where: 'id=?',
        whereArgs: [id]);
    hotelChanged.value++;
  }

  // ---------- keys ----------
  static const _keySelect = 'SELECT k.*, r.number AS room_no, p.name AS guest FROM key_cards k '
      'LEFT JOIN rooms r ON r.id=k.room_id LEFT JOIN reservations x ON x.id=k.res_id LEFT JOIN parties p ON p.id=x.party_id ';

  static Future<List<KeyCard>> keyCards({int? resId, bool activeOnly = false, int limit = 300}) async {
    final where = <String>[if (resId != null) 'k.res_id=$resId', if (activeOnly) "k.status='active'"];
    final rows = await (await db).rawQuery(
        '$_keySelect${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')} '}ORDER BY k.issued_at DESC LIMIT $limit');
    return rows.map(KeyCard.fromMap).toList();
  }

  static Future<int> saveKeyCard(KeyCard k) async {
    final d = await db;
    if (k.id == null) {
      k.id = await d.insert('key_cards', k.toMap());
    } else {
      await d.update('key_cards', k.toMap(), where: 'id=?', whereArgs: [k.id]);
    }
    hotelChanged.value++;
    return k.id!;
  }

  /// The active key with this card number, if any.
  static Future<KeyCard?> keyByCard(String cardNo) async {
    final rows = await (await db).rawQuery("${_keySelect}WHERE k.card_no=? AND k.status='active' LIMIT 1", [cardNo.trim()]);
    return rows.isEmpty ? null : KeyCard.fromMap(rows.first);
  }

  // ---------- booking channels ----------
  static Future<List<Channel>> channels() async {
    final rows = await (await db).rawQuery(
        'SELECT c.*, r.number AS room_no FROM channels c LEFT JOIN rooms r ON r.id=c.room_id ORDER BY c.name, r.number');
    return rows.map(Channel.fromMap).toList();
  }

  static Future<Channel?> channelByToken(String token) async {
    if (token.length < 8) return null;
    final rows = await (await db).rawQuery(
        'SELECT c.*, r.number AS room_no FROM channels c LEFT JOIN rooms r ON r.id=c.room_id WHERE c.export_token=? LIMIT 1',
        [token]);
    return rows.isEmpty ? null : Channel.fromMap(rows.first);
  }

  static Future<int> saveChannel(Channel c) async {
    final d = await db;
    if (c.id == null) return c.id = await d.insert('channels', c.toMap());
    await d.update('channels', c.toMap(), where: 'id=?', whereArgs: [c.id]);
    return c.id!;
  }

  static Future<void> deleteChannel(int id) async => (await db).delete('channels', where: 'id=?', whereArgs: [id]);

  /// The reservation a booking site sent with this reference, if we have it.
  static Future<Reservation?> reservationByRef(int channelId, String ref) async {
    final rows = await (await db).query('reservations',
        columns: ['id'], where: 'channel_id=? AND source_ref=?', whereArgs: [channelId, ref], limit: 1);
    return rows.isEmpty ? null : reservation(rows.first['id'] as int);
  }

  // ---------- shifts ----------
  static const _shiftSelect = 'SELECT s.*, st.name AS staff_name FROM shifts s LEFT JOIN staff st ON st.id=s.staff_id ';

  static Future<List<Shift>> shifts({int limit = 60}) async {
    final rows = await (await db).rawQuery('${_shiftSelect}ORDER BY s.opened_at DESC LIMIT $limit');
    return rows.map(Shift.fromMap).toList();
  }

  static Future<Shift?> openShift() async {
    final rows = await (await db).rawQuery('${_shiftSelect}WHERE s.closed_at IS NULL ORDER BY s.opened_at DESC LIMIT 1');
    return rows.isEmpty ? null : Shift.fromMap(rows.first);
  }

  static Future<int> saveShift(Shift s) async {
    final d = await db;
    if (s.id == null) return s.id = await d.insert('shifts', s.toMap());
    await d.update('shifts', s.toMap(), where: 'id=?', whereArgs: [s.id]);
    return s.id!;
  }

  /// Cash taken since [from] (to [to]): paid in cash on invoices, payments
  /// on account and deposits in cash.
  static Future<double> cashTaken(DateTime from, [DateTime? to]) async {
    final d = await db;
    final a = [from.toIso8601String(), (to ?? DateTime.now().add(const Duration(days: 1))).toIso8601String()];
    final s = (await d.rawQuery("SELECT SUM(paid) t FROM sales WHERE voided=0 AND method='cash' AND date>=? AND date<?", a))
        .first['t'];
    final p = (await d.rawQuery(
            "SELECT SUM(amount) t FROM payments WHERE COALESCE(method,'cash')='cash' AND kind<>'bonus' AND date>=? AND date<? AND sale_id IS NULL "
            "AND party_id IN (SELECT id FROM parties WHERE kind='C')",
            a))
        .first['t'];
    return r2(((s as num?)?.toDouble() ?? 0) + ((p as num?)?.toDouble() ?? 0));
  }

  // ---------- staff ----------
  static Future<List<Staff>> staff({bool all = false, bool drivers = false}) async {
    final where = [if (!all) 'active=1', if (drivers) "role='driver'"];
    final rows = await (await db).query('staff', where: where.isEmpty ? null : where.join(' AND '), orderBy: 'name');
    return rows.map(Staff.fromMap).toList();
  }

  /// Drivers, or everyone when the hotel has none.
  static Future<List<Staff>> drivers() async {
    final d = await staff(drivers: true);
    return d.isNotEmpty ? d : staff();
  }

  /// Housekeeping staff, or everyone when there are none.
  static Future<List<Staff>> housekeepers() async {
    final all = await staff();
    final t = all.where((s) => s.isHousekeeper).toList();
    return t.isNotEmpty ? t : all;
  }

  static Future<Staff?> staffMember(int? id) async {
    if (id == null) return null;
    final rows = await (await db).query('staff', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : Staff.fromMap(rows.first);
  }

  static Future<int> saveStaff(Staff st) async {
    final d = await db;
    if (st.id == null) return st.id = await d.insert('staff', st.toMap());
    await d.update('staff', st.toMap(), where: 'id=?', whereArgs: [st.id]);
    return st.id!;
  }

  /// Staff are hidden, not deleted, so past stays and invoices keep their names.
  static Future<void> deleteStaff(int id) async {
    await (await db).update('staff', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }

  /// Each staff member's invoice lines in [from]..[to]: the line after the
  /// invoice discount and without tax, and the commission at the rate saved
  /// with the invoice.
  static Future<List<StaffCommission>> commissions(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        'SELECT i.staff_id id, COALESCE(st.name, \'#\' || i.staff_id) name, COUNT(*) q, SUM($netLine) n, '
        'SUM($netLine * i.commission_pct / 100) c '
        'FROM sale_items i JOIN sales s ON s.id=i.sale_id LEFT JOIN staff st ON st.id=i.staff_id '
        'WHERE s.voided=0 AND i.staff_id IS NOT NULL AND s.date>=? AND s.date<? '
        'GROUP BY i.staff_id ORDER BY c DESC, n DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    return [
      for (final r in rows) StaffCommission(r['id'] as int, r['name'] as String, n(r['q']), r2(n(r['n'])), r2(n(r['c']))),
    ];
  }

  // ---------- sessions and services ----------
  static const _apptSelect = 'SELECT a.*, st.name AS staff_name, r.number AS room_no FROM appointments a '
      'LEFT JOIN staff st ON st.id=a.staff_id LEFT JOIN rooms r ON r.id=a.room_id ';

  static Future<List<Appointment>> appointments(DateTime from, DateTime to, {int? staffId, int? partyId}) async {
    final rows = await (await db).rawQuery(
        '${_apptSelect}WHERE a.start>=? AND a.start<?'
        '${staffId == null ? '' : ' AND a.staff_id=$staffId'}${partyId == null ? '' : ' AND a.party_id=$partyId'}'
        ' ORDER BY a.start',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map(Appointment.fromMap).toList();
  }

  /// A guest's sessions, newest first.
  static Future<List<Appointment>> clientAppointments(int partyId) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.party_id=? ORDER BY a.start DESC', [partyId]);
    return rows.map(Appointment.fromMap).toList();
  }

  /// A stay's sessions and services.
  static Future<List<Appointment>> resAppointments(int resId) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.res_id=? ORDER BY a.start', [resId]);
    return rows.map(Appointment.fromMap).toList();
  }

  static Future<Appointment?> appointment(int id) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.id=?', [id]);
    return rows.isEmpty ? null : Appointment.fromMap(rows.first);
  }

  static Future<int> saveAppointment(Appointment a) async {
    final d = await db;
    if (a.id == null) {
      a.id = await d.insert('appointments', a.toMap());
    } else {
      await d.update('appointments', a.toMap(), where: 'id=?', whereArgs: [a.id]);
    }
    appointmentsChanged.value++;
    return a.id!;
  }

  static Future<void> setAppointment(int id, Map<String, Object?> values) async {
    await (await db).update('appointments', values, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> deleteAppointment(int id) async {
    await (await db).delete('appointments', where: 'id=?', whereArgs: [id]);
  }

  /// Another live booking of the same staff member overlapping [a].
  static Future<Appointment?> clash(Appointment a) async {
    if (a.staffId == null) return null;
    final rows = await (await db).rawQuery(
        "${_apptSelect}WHERE a.staff_id=? AND a.status IN ('booked','confirmed') AND a.id<>? AND a.start<? AND a.start>=?",
        [a.staffId, a.id ?? -1, a.end.toIso8601String(), a.start.subtract(const Duration(days: 1)).toIso8601String()]);
    for (final r in rows) {
      final o = Appointment.fromMap(r);
      if (o.end.isAfter(a.start)) return o;
    }
    return null;
  }

  /// Ticks when bookings change outside the schedule screen.
  static final appointmentsChanged = ValueNotifier<int>(0);

  // ---------- ZATCA documents ----------
  static Future<int> addZatcaDoc(Map<String, Object?> row) async => (await db).insert('zatca_docs', row);

  static Future<Map<String, Object?>?> zatcaDoc(int saleId, String type) async {
    final rows = await (await db).query('zatca_docs',
        where: 'sale_id=? AND type=?', whereArgs: [saleId, type], orderBy: 'id DESC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Documents not yet accepted by ZATCA, oldest first.
  static Future<List<Map<String, Object?>>> zatcaPending() async =>
      (await db).query('zatca_docs', where: "status<>'reported'", orderBy: 'id');

  static Future<void> setZatcaStatus(int id, String status, String message) async {
    await (await db).update('zatca_docs', {'status': status, 'message': message}, where: 'id=?', whereArgs: [id]);
  }

  // ---------- purchases ----------
  static Future<int> savePurchase(Purchase pu, {bool updateCost = true}) async {
    final d = await db;
    return d.transaction((t) async {
      final id = await t.insert('purchases', pu.toMap()..remove('id'));
      for (final it in pu.items) {
        await t.insert('purchase_items', {...it.toMap(), 'purchase_id': id});
        if (it.productId != null) {
          await t.rawUpdate('UPDATE products SET stock=stock+? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
          if (updateCost) {
            await t.rawUpdate('UPDATE products SET cost=? WHERE id=?', [it.cost, it.productId]);
          }
        }
      }
      final due = r2(pu.total - pu.paid);
      if (pu.partyId != null && due != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [due, pu.partyId]);
      }
      return id;
    });
  }

  static const _purchaseSelect =
      'SELECT u.*, p.name AS party_name FROM purchases u LEFT JOIN parties p ON p.id=u.party_id ';

  static Future<List<Purchase>> purchases(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        '${_purchaseSelect}WHERE u.date>=? AND u.date<? ORDER BY u.date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map((r) => Purchase.fromMap(r, const [])).toList();
  }

  static Future<Purchase?> purchase(int id) async {
    final d = await db;
    final rows = await d.rawQuery('${_purchaseSelect}WHERE u.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.query('purchase_items', where: 'purchase_id=?', whereArgs: [id], orderBy: 'id');
    return Purchase.fromMap(rows.first, items.map(PurchaseItem.fromMap).toList());
  }

  // ---------- expenses ----------
  static Future<void> saveExpense(Expense e) async {
    final d = await db;
    if (e.id == null) {
      e.id = await d.insert('expenses', e.toMap()..remove('id'));
    } else {
      await d.update('expenses', e.toMap(), where: 'id=?', whereArgs: [e.id]);
    }
  }

  static Future<void> deleteExpense(int id) async {
    await (await db).delete('expenses', where: 'id=?', whereArgs: [id]);
  }

  static Future<List<Expense>> expenses(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        'SELECT * FROM expenses WHERE date>=? AND date<? ORDER BY date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map(Expense.fromMap).toList();
  }

  // ---------- reports ----------
  /// Money received in [from]..[to]: paid on invoices (not from prepaid
  /// credit), paid later, on account and top-ups.
  static Future<double> collected(DateTime from, DateTime to) async {
    final d = await db;
    final a = [from.toIso8601String(), to.toIso8601String()];
    final s = (await d.rawQuery(
            "SELECT SUM(paid) t FROM sales WHERE voided=0 AND method<>'wallet' AND date>=? AND date<?", a))
        .first['t'];
    final p = (await d.rawQuery(
            "SELECT SUM(p.amount) t FROM payments p JOIN parties x ON x.id=p.party_id "
            "WHERE x.kind='C' AND p.kind<>'bonus' AND COALESCE(p.method,'')<>'wallet' AND p.date>=? AND p.date<?",
            a))
        .first['t'];
    return r2(((s as num?)?.toDouble() ?? 0) + ((p as num?)?.toDouble() ?? 0));
  }

  static Future<Report> report(DateTime from, DateTime to) async {
    final d = await db;
    final a = [from.toIso8601String(), to.toIso8601String()];
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    final s = (await d.rawQuery(
        'SELECT COUNT(*) c, SUM(total) t, SUM(discount) dis, SUM(tax) tax '
        'FROM sales WHERE voided=0 AND date>=? AND date<?',
        a))
        .first;
    final cogs = (await d.rawQuery(
        'SELECT SUM(i.qty*i.cost) c FROM sale_items i JOIN sales s ON s.id=i.sale_id '
        'WHERE s.voided=0 AND s.date>=? AND s.date<?',
        a))
        .first;
    final exp = (await d.rawQuery('SELECT SUM(amount) t FROM expenses WHERE date>=? AND date<?', a)).first;
    final pur = (await d.rawQuery('SELECT SUM(total) t FROM purchases WHERE date>=? AND date<?', a)).first;
    final top = await d.rawQuery(
        'SELECT i.name, SUM(i.qty) q, SUM(i.qty*i.price) t FROM sale_items i JOIN sales s ON s.id=i.sale_id '
        'WHERE s.voided=0 AND s.date>=? AND s.date<? GROUP BY i.name ORDER BY t DESC LIMIT 10',
        a);
    final byExp = await d.rawQuery(
        "SELECT COALESCE(NULLIF(category,''),'-') c, SUM(amount) t FROM expenses WHERE date>=? AND date<? "
        'GROUP BY c ORDER BY t DESC',
        a);
    final recv = (await d.rawQuery("SELECT SUM(balance) t FROM parties WHERE kind='C' AND balance>0")).first;
    final payable = (await d.rawQuery("SELECT SUM(balance) t FROM parties WHERE kind='S'")).first;
    final stock = (await d.rawQuery(
            'SELECT SUM(stock*cost) c, SUM(stock*price) p FROM products WHERE active=1 AND track_stock=1 AND stock>0'))
        .first;
    // Sales are stored tax-inclusive; revenue excludes tax collected.
    final revenue = n(s['t']) - n(s['tax']);
    return Report(
      count: (s['c'] as int?) ?? 0,
      sales: n(s['t']),
      tax: n(s['tax']),
      discount: n(s['dis']),
      collected: await collected(from, to),
      cogs: n(cogs['c']),
      gross: revenue - n(cogs['c']),
      expenses: n(exp['t']),
      purchases: n(pur['t']),
      receivable: n(recv['t']),
      payable: n(payable['t']),
      stockCost: n(stock['c']),
      stockValue: n(stock['p']),
      top: top.map((r) => (r['name'] as String, n(r['q']), n(r['t']))).toList(),
      expenseByCategory: byExp.map((r) => (r['c'] as String, n(r['t']))).toList(),
    );
  }

  /// Occupancy in [from]..[to] (to exclusive): room nights to sell and sold,
  /// room revenue after discounts and without tax, by booking source and by
  /// room type. Stays booked ahead count too, so a future period is a forecast.
  static Future<Occupancy> occupancy(DateTime from, DateTime to) async {
    final d = await db;
    final nights = to.difference(from).inDays;
    final rooms = (await d.rawQuery("SELECT COUNT(*) c FROM rooms WHERE active=1 AND status<>'out_of_order'")).first['c']
            as int? ??
        0;
    final rows = await d.rawQuery(
        'SELECT x.id, x.arrival, x.departure, x.source, x.discount, t.name tname, '
        "(SELECT SUM(qty*price) FROM res_items i WHERE i.res_id=x.id AND i.kind='room') room "
        'FROM reservations x LEFT JOIN room_types t ON t.id=x.type_id '
        "WHERE x.voided=0 AND x.day_use=0 AND x.status IN ('booked','confirmed','checked_in','checked_out') "
        'AND x.arrival<? AND x.departure>?',
        [dayKey(to), dayKey(from)]);
    var sold = 0;
    var revenue = 0.0;
    final bySource = <String, (int, double)>{};
    final byType = <String, (int, double)>{};
    for (final r in rows) {
      final a = DateTime.parse(r['arrival'] as String), b = DateTime.parse(r['departure'] as String);
      final total = b.difference(a).inDays;
      if (total <= 0) continue;
      final s = a.isBefore(from) ? from : a, e = b.isAfter(to) ? to : b;
      final n = e.difference(s).inDays;
      if (n <= 0) continue;
      final room = ((r['room'] as num?)?.toDouble() ?? 0) - ((r['discount'] as num?)?.toDouble() ?? 0);
      // Room lines are stored as the guest pays them; take out the tax when prices include it.
      final net = app.taxMode == TaxMode.inclusive ? room * 100 / (100 + app.taxRate) : room;
      final share = net * n / total;
      sold += n;
      revenue += share;
      final src = r['source'] as String? ?? 'other';
      final ty = r['tname'] as String? ?? '-';
      final x = bySource[src] ?? (0, 0.0), y = byType[ty] ?? (0, 0.0);
      bySource[src] = (x.$1 + n, x.$2 + share);
      byType[ty] = (y.$1 + n, y.$2 + share);
    }
    List<(String, int, double)> list(Map<String, (int, double)> m) =>
        [for (final e in m.entries) (e.key, e.value.$1, r2(e.value.$2))]..sort((a, b) => b.$3.compareTo(a.$3));
    return Occupancy(rooms * nights, sold, r2(revenue), list(bySource), list(byType));
  }

  /// Sales totals across [from]..[to] (to exclusive): one bar a day for up to
  /// 62 days, otherwise one a month. Returns (bucket start, total, monthly).
  static Future<(List<(DateTime, double)>, bool)> series(DateTime from, DateTime to) async {
    final monthly = to.difference(from).inDays > 62;
    final len = monthly ? 7 : 10;
    final rows = await (await db).rawQuery(
        'SELECT substr(date,1,$len) d, SUM(total) t FROM sales WHERE voided=0 AND date>=? AND date<? GROUP BY d',
        [from.toIso8601String(), to.toIso8601String()]);
    final m = {for (final r in rows) r['d'] as String: (r['t'] as num?)?.toDouble() ?? 0};
    final out = <(DateTime, double)>[];
    var d = monthly ? DateTime(from.year, from.month) : DateTime(from.year, from.month, from.day);
    while (d.isBefore(to) && out.length < 400) {
      out.add((d, m[d.toIso8601String().substring(0, len)] ?? 0));
      d = monthly ? DateTime(d.year, d.month + 1) : DateTime(d.year, d.month, d.day + 1);
    }
    return (out, monthly);
  }

  /// Daily totals for the last [days] days (oldest first).
  static Future<List<(DateTime, double)>> daily(int days) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));
    final rows = await (await db).rawQuery(
        'SELECT substr(date,1,10) d, SUM(total) t FROM sales WHERE voided=0 AND date>=? GROUP BY d',
        [start.toIso8601String()]);
    final m = {for (final r in rows) r['d'] as String: (r['t'] as num).toDouble()};
    return List.generate(days, (i) {
      final day = start.add(Duration(days: i));
      final k = day.toIso8601String().substring(0, 10);
      return (day, m[k] ?? 0);
    });
  }
}
