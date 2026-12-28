double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _dt(Object? v) => v == null || (v as String).isEmpty ? null : DateTime.tryParse(v);
String? _s(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();
bool _b(Object? v) => (v as num? ?? 0) == 1;

/// A date with no time, as kept in the database: "2026-12-28".
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Midnight of [d].
DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _day(Object? v) => dayOf(DateTime.parse(v as String));

/// What a line on the price list or a guest's bill is: a room night, food
/// and drinks (restaurant and room service), the minibar, laundry, a service
/// (spa, transfer, meeting room) or another charge.
const itemKinds = ['room', 'food', 'minibar', 'laundry', 'service', 'other'];

/// Kinds that can be on the price list (room nights come from the room rates).
const productKinds = ['food', 'minibar', 'laundry', 'service', 'other'];

/// An item on the price list: a dish or a drink, a minibar item, a laundry
/// service for a garment, a service such as an airport transfer, or a
/// supply kept in stock (amenities, linen, cleaning products).
class Product {
  int? id;
  String name;

  /// The shop's own code; also the barcode.
  String? barcode;
  String? category;

  /// food, minibar, laundry, service or other.
  String kind;
  double price;
  double cost;
  double stock;
  String? unit;
  double lowStock;
  bool trackStock;

  /// For laundry: the price of dry cleaning and of pressing only (the
  /// [price] is washing and pressing). 0 = not offered.
  double dryPrice;
  double pressPrice;

  Product({
    this.id,
    required this.name,
    this.barcode,
    this.category,
    this.kind = 'food',
    this.price = 0,
    this.cost = 0,
    this.stock = 0,
    this.unit,
    this.lowStock = 0,
    this.trackStock = false,
    this.dryPrice = 0,
    this.pressPrice = 0,
  });

  bool get isLow => trackStock && stock <= lowStock;
  bool get isLaundry => kind == 'laundry';

  factory Product.fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int?,
        name: m['name'] as String,
        barcode: m['barcode'] as String?,
        category: m['category'] as String?,
        kind: (m['kind'] as String?) ?? 'food',
        price: _d(m['price']),
        cost: _d(m['cost']),
        stock: _d(m['stock']),
        unit: m['unit'] as String?,
        lowStock: _d(m['low_stock']),
        trackStock: _b(m['track_stock']),
        dryPrice: _d(m['dry_price']),
        pressPrice: _d(m['press_price']),
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'barcode': (barcode ?? '').isEmpty ? null : barcode,
        'category': (category ?? '').isEmpty ? null : category,
        'kind': kind,
        'price': price,
        'cost': cost,
        'stock': stock,
        'unit': unit,
        'low_stock': lowStock,
        'track_stock': trackStock ? 1 : 0,
        'dry_price': dryPrice,
        'press_price': pressPrice,
      };
}

/// A guest (kind 'C'), which can also be a company with a corporate rate,
/// or a supplier ('S').
class Party {
  int? id;
  String kind;
  String name;
  String? phone;
  String? email;
  String? address;

  /// Notes, e.g. "high floor, no feather pillows".
  String? note;

  /// Positive: the guest owes the hotel (we owe a supplier). Negative: a
  /// deposit or prepaid credit the guest can spend on invoices.
  double balance;

  /// Guest number, given automatically.
  String? code;

  /// Commercial registration and VAT numbers, for a company account.
  String? crNo;
  String? vatNo;

  /// Who to deal with at a company.
  String? contact;

  /// A standing discount on every stay and invoice, in percent (a corporate rate).
  double discountPct;

  /// For the guest register: nationality, the ID document and its number.
  String? nationality;

  /// national_id, iqama, passport, gcc_id or other.
  String? idType;
  String? idNo;

  /// A guest to look after: shown on arrivals and in-house lists.
  bool vip;

  Party({
    this.id,
    required this.kind,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.note,
    this.balance = 0,
    this.code,
    this.crNo,
    this.vatNo,
    this.contact,
    this.discountPct = 0,
    this.nationality,
    this.idType,
    this.idNo,
    this.vip = false,
  });

  static const idTypes = ['national_id', 'iqama', 'passport', 'gcc_id', 'other'];

  bool get isClient => kind == 'C';
  bool get isBusiness => (crNo ?? '').isNotEmpty || (vatNo ?? '').isNotEmpty;

  /// A deposit or prepaid money the guest can spend on invoices.
  double get credit => balance < 0 ? -balance : 0;

  factory Party.fromMap(Map<String, Object?> m) => Party(
        id: m['id'] as int?,
        kind: m['kind'] as String,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        address: m['address'] as String?,
        note: m['note'] as String?,
        balance: _d(m['balance']),
        code: m['code'] as String?,
        crNo: m['cr_no'] as String?,
        vatNo: m['vat_no'] as String?,
        contact: m['contact'] as String?,
        discountPct: _d(m['discount_pct']),
        nationality: m['nationality'] as String?,
        idType: m['id_type'] as String?,
        idNo: m['id_no'] as String?,
        vip: _b(m['vip']),
      );

  Map<String, Object?> toMap() => {
        'kind': kind,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'note': note,
        'balance': balance,
        'code': _s(code),
        'cr_no': _s(crNo),
        'vat_no': _s(vatNo),
        'contact': _s(contact),
        'discount_pct': discountPct,
        'nationality': _s(nationality),
        'id_type': _s(idType),
        'id_no': _s(idNo),
        'vip': vip ? 1 : 0,
      };
}

/// A kind of room with its rates: a weekday and a weekend rate per night,
/// an hourly rate for day use, how many guests are included in the rate and
/// what each extra adult or child pays.
class RoomType {
  int? id;
  String name;

  /// A short code for the tape chart and the booking sites, e.g. "DBL".
  String? code;
  double rate;
  double weekendRate;

  /// Day use (a few hours, no night), per hour; 0 = not offered.
  double hourRate;

  /// Guests included in the rate, and the most the room takes.
  int baseAdults;
  int maxAdults;
  int maxChildren;
  double extraAdult;
  double extraChild;

  /// e.g. "1 king bed" or "2 single beds".
  String? beds;
  String? description;
  int color;
  bool active;

  /// Rooms of this type (filled by queries).
  int rooms;

  RoomType({
    this.id,
    required this.name,
    this.code,
    this.rate = 0,
    this.weekendRate = 0,
    this.hourRate = 0,
    this.baseAdults = 2,
    this.maxAdults = 2,
    this.maxChildren = 1,
    this.extraAdult = 0,
    this.extraChild = 0,
    this.beds,
    this.description,
    this.color = 0xFF1E88E5,
    this.active = true,
    this.rooms = 0,
  });

  String get label => (code ?? '').isEmpty ? name : '$name ($code)';

  factory RoomType.fromMap(Map<String, Object?> m) => RoomType(
        id: m['id'] as int?,
        name: m['name'] as String,
        code: m['code'] as String?,
        rate: _d(m['rate']),
        weekendRate: _d(m['weekend_rate']),
        hourRate: _d(m['hour_rate']),
        baseAdults: _i(m['base_adults']),
        maxAdults: _i(m['max_adults']),
        maxChildren: _i(m['max_children']),
        extraAdult: _d(m['extra_adult']),
        extraChild: _d(m['extra_child']),
        beds: m['beds'] as String?,
        description: m['description'] as String?,
        color: (m['color'] as int?) ?? 0xFF1E88E5,
        active: _b(m['active'] ?? 1),
        rooms: _i(m['rooms']),
      );

  Map<String, Object?> toMap() => {
        'name': name.trim(),
        'code': _s(code)?.toUpperCase(),
        'rate': rate,
        'weekend_rate': weekendRate,
        'hour_rate': hourRate,
        'base_adults': baseAdults,
        'max_adults': maxAdults,
        'max_children': maxChildren,
        'extra_adult': extraAdult,
        'extra_child': extraChild,
        'beds': _s(beds),
        'description': _s(description),
        'color': color,
        'active': active ? 1 : 0,
      };
}

/// A room: its number, type and floor, and its housekeeping status.
class Room {
  int? id;
  String number;
  int? typeId;
  String? typeName;
  String? typeCode;
  int? typeColor;
  String? floor;

  /// clean, dirty, cleaning, inspected or out_of_order.
  String status;

  /// Why it is out of order, or a note for housekeeping.
  String? note;

  /// The room's number in the door lock system, when it differs.
  String? lockRef;
  bool active;

  /// The stay in the room now, if any (filled by queries).
  int? resId;
  String? guest;
  DateTime? departure;

  Room({
    this.id,
    required this.number,
    this.typeId,
    this.typeName,
    this.typeCode,
    this.typeColor,
    this.floor,
    this.status = 'clean',
    this.note,
    this.lockRef,
    this.active = true,
    this.resId,
    this.guest,
    this.departure,
  });

  static const statuses = ['clean', 'dirty', 'cleaning', 'inspected', 'out_of_order'];

  bool get occupied => resId != null;
  bool get outOfOrder => status == 'out_of_order';

  /// Ready to give to an arriving guest.
  bool get ready => status == 'clean' || status == 'inspected';

  String get label => typeName == null ? number : '$number · $typeName';

  factory Room.fromMap(Map<String, Object?> m) => Room(
        id: m['id'] as int?,
        number: (m['number'] as String?) ?? '',
        typeId: m['type_id'] as int?,
        typeName: m['type_name'] as String?,
        typeCode: m['type_code'] as String?,
        typeColor: m['type_color'] as int?,
        floor: m['floor'] as String?,
        status: (m['status'] as String?) ?? 'clean',
        note: m['note'] as String?,
        lockRef: m['lock_ref'] as String?,
        active: _b(m['active'] ?? 1),
        resId: m['res_id'] as int?,
        guest: m['guest'] as String?,
        departure: m['res_departure'] == null ? null : _day(m['res_departure']),
      );

  Map<String, Object?> toMap() => {
        'number': number.trim(),
        'type_id': typeId,
        'floor': _s(floor),
        'status': status,
        'note': _s(note),
        'lock_ref': _s(lockRef),
        'active': active ? 1 : 0,
      };
}

/// A season or an event with its own rates, for one room type or all of
/// them, from [start] to [end] (both nights included).
class Season {
  int? id;
  String name;
  int? typeId;
  String? typeName;
  DateTime start;
  DateTime end;
  double rate;
  double weekendRate;

  /// The shortest stay accepted in the season (0 = any).
  int minNights;

  Season({
    this.id,
    required this.name,
    this.typeId,
    this.typeName,
    required this.start,
    required this.end,
    this.rate = 0,
    this.weekendRate = 0,
    this.minNights = 0,
  });

  bool covers(DateTime night) {
    final d = dayOf(night);
    return !d.isBefore(dayOf(start)) && !d.isAfter(dayOf(end));
  }

  factory Season.fromMap(Map<String, Object?> m) => Season(
        id: m['id'] as int?,
        name: m['name'] as String,
        typeId: m['type_id'] as int?,
        typeName: m['type_name'] as String?,
        start: _day(m['start']),
        end: _day(m['end']),
        rate: _d(m['rate']),
        weekendRate: _d(m['weekend_rate']),
        minNights: _i(m['min_nights']),
      );

  Map<String, Object?> toMap() => {
        'name': name.trim(),
        'type_id': typeId,
        'start': dayKey(start),
        'end': dayKey(end),
        'rate': rate,
        'weekend_rate': weekendRate,
        'min_nights': minNights,
      };
}

/// A promotion code: a percent or an amount off the room charges.
class Promo {
  int? id;
  String code;
  String? name;

  /// pct or amount.
  String kind;
  double value;
  DateTime? start;
  DateTime? end;
  int minNights;
  bool active;

  Promo({
    this.id,
    required this.code,
    this.name,
    this.kind = 'pct',
    this.value = 0,
    this.start,
    this.end,
    this.minNights = 0,
    this.active = true,
  });

  /// Valid for a stay arriving on [arrival] with [nights] nights.
  bool validFor(DateTime arrival, int nights) =>
      active &&
      (start == null || !dayOf(arrival).isBefore(dayOf(start!))) &&
      (end == null || !dayOf(arrival).isAfter(dayOf(end!))) &&
      nights >= minNights;

  factory Promo.fromMap(Map<String, Object?> m) => Promo(
        id: m['id'] as int?,
        code: m['code'] as String,
        name: m['name'] as String?,
        kind: (m['kind'] as String?) ?? 'pct',
        value: _d(m['value']),
        start: _dt(m['start']),
        end: _dt(m['end']),
        minNights: _i(m['min_nights']),
        active: _b(m['active'] ?? 1),
      );

  Map<String, Object?> toMap() => {
        'code': code.trim().toUpperCase(),
        'name': _s(name),
        'kind': kind,
        'value': value,
        'start': start == null ? null : dayKey(start!),
        'end': end == null ? null : dayKey(end!),
        'min_nights': minNights,
        'active': active ? 1 : 0,
      };
}

/// A line on a guest's bill (folio): room nights, a meal from the
/// restaurant or room service, the minibar, laundry, a service or another
/// charge. [ref] tells where it came from, e.g. "laundry:12" or "pos".
class ResItem {
  int? id;
  int? productId;
  DateTime date;
  String name;
  String kind;
  double qty;
  double price;
  double cost;
  String? note;
  int? staffId;
  String? staffName;
  double commissionPct;
  String? ref;

  ResItem({
    this.id,
    this.productId,
    DateTime? date,
    required this.name,
    this.kind = 'other',
    this.qty = 1,
    this.price = 0,
    this.cost = 0,
    this.note,
    this.staffId,
    this.staffName,
    this.commissionPct = 0,
    this.ref,
  }) : date = date ?? DateTime.now();

  double get total => qty * price;
  bool get isRoom => kind == 'room';

  ResItem copy() => ResItem(
        id: id,
        productId: productId,
        date: date,
        name: name,
        kind: kind,
        qty: qty,
        price: price,
        cost: cost,
        note: note,
        staffId: staffId,
        staffName: staffName,
        commissionPct: commissionPct,
        ref: ref,
      );

  factory ResItem.fromMap(Map<String, Object?> m) => ResItem(
        id: m['id'] as int?,
        productId: m['product_id'] as int?,
        date: DateTime.parse(m['date'] as String),
        name: m['name'] as String,
        kind: (m['kind'] as String?) ?? 'other',
        qty: _d(m['qty']),
        price: _d(m['price']),
        cost: _d(m['cost']),
        note: m['note'] as String?,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        commissionPct: _d(m['commission_pct']),
        ref: m['ref'] as String?,
      );

  Map<String, Object?> toMap() => {
        'product_id': productId,
        'date': date.toIso8601String(),
        'name': name,
        'kind': kind,
        'qty': qty,
        'price': price,
        'cost': cost,
        'note': _s(note),
        'staff_id': staffId,
        'commission_pct': commissionPct,
        'ref': ref,
      };
}

/// A reservation, and the stay it becomes: the guest, the room (or only
/// the room type until a room is given), the dates and guests, where it was
/// booked, the rate and discount, and the bill (folio) with its lines.
class Reservation {
  int? id;

  /// When the reservation was made.
  DateTime date;
  int? partyId;
  String? partyName;
  String? partyPhone;
  bool vip;
  int? roomId;
  String? roomNo;
  int? typeId;
  String? typeName;

  /// The first night and the morning of departure.
  DateTime arrival;
  DateTime departure;
  int adults;
  int children;

  /// booked, confirmed, checked_in, checked_out, cancelled or no_show.
  String status;

  /// direct, walk_in, phone, website, booking, airbnb, expedia, agoda,
  /// gathern, corporate or other; and the booking site's reference.
  String source;
  String? sourceRef;

  /// room_only, breakfast, half_board or full_board.
  String board;

  /// A fixed rate per night agreed with the guest; 0 = from the room rates.
  double rate;

  /// Discount on the room charges, as an amount, and the promotion code used.
  double discount;
  String? promoCode;
  DateTime? checkedInAt;
  DateTime? checkedOutAt;

  /// The invoice made at check-out.
  int? saleId;
  bool voided;
  String? note;
  int? staffId;
  String? staffName;

  /// Day use: a few hours without a night.
  bool dayUse;
  double hours;

  /// Expected arrival time, e.g. "22:30", and the other guests' names.
  String? eta;
  String? guests;

  /// The channel it came from (iCal or a channel manager).
  int? channelId;

  /// Deposits taken (filled by queries).
  double deposits;
  List<ResItem> items;

  Reservation({
    this.id,
    DateTime? date,
    this.partyId,
    this.partyName,
    this.partyPhone,
    this.vip = false,
    this.roomId,
    this.roomNo,
    this.typeId,
    this.typeName,
    required DateTime arrival,
    required DateTime departure,
    this.adults = 1,
    this.children = 0,
    this.status = 'booked',
    this.source = 'direct',
    this.sourceRef,
    this.board = 'room_only',
    this.rate = 0,
    this.discount = 0,
    this.promoCode,
    this.checkedInAt,
    this.checkedOutAt,
    this.saleId,
    this.voided = false,
    this.note,
    this.staffId,
    this.staffName,
    this.dayUse = false,
    this.hours = 0,
    this.eta,
    this.guests,
    this.channelId,
    this.deposits = 0,
    List<ResItem>? items,
  })  : date = date ?? DateTime.now(),
        arrival = dayOf(arrival),
        departure = dayOf(departure),
        items = items ?? [];

  static const statuses = ['booked', 'confirmed', 'checked_in', 'checked_out', 'cancelled', 'no_show'];

  /// The steps shown on a reservation.
  static const steps = ['booked', 'confirmed', 'checked_in', 'checked_out'];

  /// Statuses that hold a room.
  static const holding = ['booked', 'confirmed', 'checked_in'];
  static const sources = [
    'direct',
    'walk_in',
    'phone',
    'website',
    'booking',
    'airbnb',
    'expedia',
    'agoda',
    'gathern',
    'corporate',
    'other'
  ];
  static const boards = ['room_only', 'breakfast', 'half_board', 'full_board'];

  int get nights => dayUse ? 0 : departure.difference(arrival).inDays;

  /// Still holds the room: booked, confirmed or in the hotel.
  bool get live => !voided && holding.contains(status);
  bool get inHouse => !voided && status == 'checked_in';
  bool get upcoming => !voided && (status == 'booked' || status == 'confirmed');
  bool get invoiced => saleId != null;

  /// Arrives today (or should have).
  bool arrivesBy(DateTime now) => upcoming && !arrival.isAfter(dayOf(now));

  /// Leaves today (or should have).
  bool departsBy(DateTime now) => inHouse && !departure.isAfter(dayOf(now));

  double get roomTotal => items.where((i) => i.isRoom).fold(0.0, (a, i) => a + i.total);
  double get extrasTotal => items.where((i) => !i.isRoom).fold(0.0, (a, i) => a + i.total);
  double get itemsTotal => items.fold(0.0, (a, i) => a + i.total);

  String? get nextStatus => switch (voided ? '' : status) {
        'booked' => 'confirmed',
        'confirmed' => 'checked_in',
        'checked_in' => 'checked_out',
        _ => null,
      };

  /// The reservation number as printed.
  String get ticket => ticketOf(id);

  factory Reservation.fromMap(Map<String, Object?> m, [List<ResItem>? items]) => Reservation(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        partyId: m['party_id'] as int?,
        partyName: m['party_name'] as String?,
        partyPhone: m['party_phone'] as String?,
        vip: _b(m['party_vip']),
        roomId: m['room_id'] as int?,
        roomNo: m['room_no'] as String?,
        typeId: m['type_id'] as int?,
        typeName: m['type_name'] as String?,
        arrival: _day(m['arrival']),
        departure: _day(m['departure']),
        adults: _i(m['adults']),
        children: _i(m['children']),
        status: (m['status'] as String?) ?? 'booked',
        source: (m['source'] as String?) ?? 'direct',
        sourceRef: m['source_ref'] as String?,
        board: (m['board'] as String?) ?? 'room_only',
        rate: _d(m['rate']),
        discount: _d(m['discount']),
        promoCode: m['promo_code'] as String?,
        checkedInAt: _dt(m['checked_in_at']),
        checkedOutAt: _dt(m['checked_out_at']),
        saleId: m['sale_id'] as int?,
        voided: _b(m['voided']),
        note: m['note'] as String?,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        dayUse: _b(m['day_use']),
        hours: _d(m['hours']),
        eta: m['eta'] as String?,
        guests: m['guests'] as String?,
        channelId: m['channel_id'] as int?,
        deposits: _d(m['deposits']),
        items: items,
      );

  Map<String, Object?> toMap() => {
        'date': date.toIso8601String(),
        'party_id': partyId,
        'room_id': roomId,
        'type_id': typeId,
        'arrival': dayKey(arrival),
        'departure': dayKey(departure),
        'adults': adults,
        'children': children,
        'status': status,
        'source': source,
        'source_ref': _s(sourceRef),
        'board': board,
        'rate': rate,
        'discount': discount,
        'promo_code': _s(promoCode)?.toUpperCase(),
        'checked_in_at': checkedInAt?.toIso8601String(),
        'checked_out_at': checkedOutAt?.toIso8601String(),
        'sale_id': saleId,
        'voided': voided ? 1 : 0,
        'note': _s(note),
        'staff_id': staffId,
        'day_use': dayUse ? 1 : 0,
        'hours': hours,
        'eta': _s(eta),
        'guests': _s(guests),
        'channel_id': channelId,
      };
}

/// A housekeeping job on a room: cleaning after check-out, the daily
/// service of an occupied room, turn-down, an inspection or a repair.
class HkTask {
  int? id;
  int roomId;
  String? roomNo;
  String? floor;
  DateTime date;

  /// checkout, stayover, turndown, inspect, deep or maintenance.
  String kind;

  /// open, in_progress or done.
  String status;
  int? staffId;
  String? staffName;
  String? note;
  DateTime? doneAt;

  HkTask({
    this.id,
    required this.roomId,
    this.roomNo,
    this.floor,
    DateTime? date,
    this.kind = 'checkout',
    this.status = 'open',
    this.staffId,
    this.staffName,
    this.note,
    this.doneAt,
  }) : date = dayOf(date ?? DateTime.now());

  static const kinds = ['checkout', 'stayover', 'turndown', 'inspect', 'deep', 'maintenance'];
  static const statuses = ['open', 'in_progress', 'done'];

  bool get open => status != 'done';

  factory HkTask.fromMap(Map<String, Object?> m) => HkTask(
        id: m['id'] as int?,
        roomId: m['room_id'] as int,
        roomNo: m['room_no'] as String?,
        floor: m['floor'] as String?,
        date: _day(m['date']),
        kind: (m['kind'] as String?) ?? 'checkout',
        status: (m['status'] as String?) ?? 'open',
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        note: m['note'] as String?,
        doneAt: _dt(m['done_at']),
      );

  Map<String, Object?> toMap() => {
        'room_id': roomId,
        'date': dayKey(date),
        'kind': kind,
        'status': status,
        'staff_id': staffId,
        'note': _s(note),
        'done_at': doneAt?.toIso8601String(),
      };
}

/// A garment in a guest's laundry: what it is, the service and the price.
class LaundryItem {
  int? productId;
  String name;

  /// wash (wash and press), dry (dry cleaning) or press (pressing only).
  String service;
  double qty;
  double price;

  LaundryItem({this.productId, required this.name, this.service = 'wash', this.qty = 1, this.price = 0});

  static const services = ['wash', 'dry', 'press'];

  double get total => qty * price;

  factory LaundryItem.fromMap(Map<String, Object?> m) => LaundryItem(
        productId: m['product_id'] as int?,
        name: m['name'] as String,
        service: (m['service'] as String?) ?? 'wash',
        qty: _d(m['qty']),
        price: _d(m['price']),
      );

  Map<String, Object?> toMap() => {'product_id': productId, 'name': name, 'service': service, 'qty': qty, 'price': price};
}

/// A guest's laundry bag: collected from the room, washed and returned; its
/// garments are charged to the guest's bill.
class LaundryOrder {
  int? id;
  DateTime date;
  int? resId;
  int? roomId;
  String? roomNo;
  String? guest;

  /// received, washing, ready or delivered.
  String status;
  bool express;
  DateTime? readyAt;
  DateTime? deliveredAt;
  String? note;
  int? staffId;
  List<LaundryItem> items;

  /// The order's total and pieces from a list query, which reads no items.
  final double listedTotal, listedPieces;

  LaundryOrder({
    this.id,
    DateTime? date,
    this.resId,
    this.roomId,
    this.roomNo,
    this.guest,
    this.status = 'received',
    this.express = false,
    this.readyAt,
    this.deliveredAt,
    this.note,
    this.staffId,
    List<LaundryItem>? items,
    this.listedTotal = 0,
    this.listedPieces = 0,
  })  : date = date ?? DateTime.now(),
        items = items ?? [];

  static const statuses = ['received', 'washing', 'ready', 'delivered'];

  double get pieces => items.isEmpty ? listedPieces : items.fold(0.0, (a, i) => a + i.qty);
  double get total => items.isEmpty ? listedTotal : items.fold(0.0, (a, i) => a + i.total);
  bool get open => status != 'delivered';
  String get ticket => ticketOf(id);

  factory LaundryOrder.fromMap(Map<String, Object?> m, [List<LaundryItem>? items]) => LaundryOrder(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        resId: m['res_id'] as int?,
        roomId: m['room_id'] as int?,
        roomNo: m['room_no'] as String?,
        guest: m['guest'] as String?,
        status: (m['status'] as String?) ?? 'received',
        express: _b(m['express']),
        readyAt: _dt(m['ready_at']),
        deliveredAt: _dt(m['delivered_at']),
        note: m['note'] as String?,
        staffId: m['staff_id'] as int?,
        items: items,
        listedTotal: _d(m['amount']),
        listedPieces: _d(m['qty']),
      );

  Map<String, Object?> toMap() => {
        'date': date.toIso8601String(),
        'res_id': resId,
        'room_id': roomId,
        'status': status,
        'express': express ? 1 : 0,
        'ready_at': readyAt?.toIso8601String(),
        'delivered_at': deliveredAt?.toIso8601String(),
        'note': _s(note),
        'staff_id': staffId,
      };
}

/// A room key: a key card encoded for a stay, or a door code, valid from
/// check-in to check-out.
class KeyCard {
  int? id;
  int? resId;
  int roomId;
  String? roomNo;
  String? guest;

  /// The card's number (as printed or read by the encoder) and a door code.
  String? cardNo;
  String? pin;
  DateTime validFrom;
  DateTime validTo;

  /// active, returned, revoked or lost.
  String status;
  DateTime issuedAt;
  DateTime? revokedAt;

  /// The lock system that made it, and its own reference for the key.
  String system;
  String? ref;
  String? message;

  KeyCard({
    this.id,
    this.resId,
    required this.roomId,
    this.roomNo,
    this.guest,
    this.cardNo,
    this.pin,
    required this.validFrom,
    required this.validTo,
    this.status = 'active',
    DateTime? issuedAt,
    this.revokedAt,
    this.system = 'manual',
    this.ref,
    this.message,
  }) : issuedAt = issuedAt ?? DateTime.now();

  static const statuses = ['active', 'returned', 'revoked', 'lost'];

  bool get active => status == 'active';

  factory KeyCard.fromMap(Map<String, Object?> m) => KeyCard(
        id: m['id'] as int?,
        resId: m['res_id'] as int?,
        roomId: m['room_id'] as int,
        roomNo: m['room_no'] as String?,
        guest: m['guest'] as String?,
        cardNo: m['card_no'] as String?,
        pin: m['pin'] as String?,
        validFrom: DateTime.parse(m['valid_from'] as String),
        validTo: DateTime.parse(m['valid_to'] as String),
        status: (m['status'] as String?) ?? 'active',
        issuedAt: DateTime.parse(m['issued_at'] as String),
        revokedAt: _dt(m['revoked_at']),
        system: (m['system'] as String?) ?? 'manual',
        ref: m['ref'] as String?,
        message: m['message'] as String?,
      );

  Map<String, Object?> toMap() => {
        'res_id': resId,
        'room_id': roomId,
        'card_no': _s(cardNo),
        'pin': _s(pin),
        'valid_from': validFrom.toIso8601String(),
        'valid_to': validTo.toIso8601String(),
        'status': status,
        'issued_at': issuedAt.toIso8601String(),
        'revoked_at': revokedAt?.toIso8601String(),
        'system': system,
        'ref': _s(ref),
        'message': _s(message),
      };
}

/// A connection to a booking site or a channel manager: an iCal calendar
/// for one room (Booking.com, Airbnb, Expedia, Vrbo and others offer one),
/// or a channel manager account.
class Channel {
  int? id;
  String name;

  /// ical or channex.
  String kind;

  /// The room whose calendar this is (iCal).
  int? roomId;
  String? roomNo;

  /// The booking site's calendar link to read (iCal).
  String? importUrl;

  /// The secret part of this hotel's own calendar link for the site to read.
  String exportToken;

  /// Booking source given to reservations from this channel.
  String source;
  double commissionPct;
  DateTime? lastSync;

  /// ok or error, with what happened last.
  String? status;
  String? message;
  bool active;

  Channel({
    this.id,
    required this.name,
    this.kind = 'ical',
    this.roomId,
    this.roomNo,
    this.importUrl,
    required this.exportToken,
    this.source = 'booking',
    this.commissionPct = 0,
    this.lastSync,
    this.status,
    this.message,
    this.active = true,
  });

  static const kinds = ['ical', 'channex'];

  factory Channel.fromMap(Map<String, Object?> m) => Channel(
        id: m['id'] as int?,
        name: m['name'] as String,
        kind: (m['kind'] as String?) ?? 'ical',
        roomId: m['room_id'] as int?,
        roomNo: m['room_no'] as String?,
        importUrl: m['import_url'] as String?,
        exportToken: (m['export_token'] as String?) ?? '',
        source: (m['source'] as String?) ?? 'booking',
        commissionPct: _d(m['commission_pct']),
        lastSync: _dt(m['last_sync']),
        status: m['status'] as String?,
        message: m['message'] as String?,
        active: _b(m['active'] ?? 1),
      );

  Map<String, Object?> toMap() => {
        'name': name.trim(),
        'kind': kind,
        'room_id': roomId,
        'import_url': _s(importUrl),
        'export_token': exportToken,
        'source': source,
        'commission_pct': commissionPct,
        'last_sync': lastSync?.toIso8601String(),
        'status': status,
        'message': _s(message),
        'active': active ? 1 : 0,
      };
}

/// A cashier's shift (session) at the front desk or a restaurant: the cash
/// in the drawer at the start, and what was counted at the end against what
/// the shift took in cash.
class Shift {
  int? id;
  int? staffId;
  String? staffName;
  DateTime openedAt;
  DateTime? closedAt;
  double openingCash;
  double? countedCash;

  /// Cash taken during the shift, saved when it closes.
  double? cashIn;
  String? note;

  Shift({
    this.id,
    this.staffId,
    this.staffName,
    DateTime? openedAt,
    this.closedAt,
    this.openingCash = 0,
    this.countedCash,
    this.cashIn,
    this.note,
  }) : openedAt = openedAt ?? DateTime.now();

  bool get open => closedAt == null;

  /// What should be in the drawer.
  double get expected => openingCash + (cashIn ?? 0);

  /// Counted minus expected: negative is a shortage.
  double? get difference => countedCash == null ? null : countedCash! - expected;

  factory Shift.fromMap(Map<String, Object?> m) => Shift(
        id: m['id'] as int?,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        openedAt: DateTime.parse(m['opened_at'] as String),
        closedAt: _dt(m['closed_at']),
        openingCash: _d(m['opening_cash']),
        countedCash: (m['counted_cash'] as num?)?.toDouble(),
        cashIn: (m['cash_in'] as num?)?.toDouble(),
        note: m['note'] as String?,
      );

  Map<String, Object?> toMap() => {
        'staff_id': staffId,
        'opened_at': openedAt.toIso8601String(),
        'closed_at': closedAt?.toIso8601String(),
        'opening_cash': openingCash,
        'counted_cash': countedCash,
        'cash_in': cashIn,
        'note': _s(note),
      };
}

/// One line of an invoice: room nights, food, minibar, laundry, a service
/// or another charge.
class SaleItem {
  int? productId;
  String name;
  double qty;
  double price;
  double cost;

  /// room, food, minibar, laundry, service or other; null for a line typed in.
  String? kind;

  /// A note, e.g. the nights' dates.
  String? note;

  /// Who did the work (optional), the staff member's commission rate at the
  /// time of the sale, and their name for display.
  int? staffId;
  double commissionPct;
  String? staffName;

  SaleItem({
    this.productId,
    required this.name,
    required this.qty,
    required this.price,
    required this.cost,
    this.kind,
    this.note,
    this.staffId,
    this.commissionPct = 0,
    this.staffName,
  });

  double get total => qty * price;

  factory SaleItem.fromMap(Map<String, Object?> m) => SaleItem(
        productId: m['product_id'] as int?,
        name: m['name'] as String,
        qty: _d(m['qty']),
        price: _d(m['price']),
        cost: _d(m['cost']),
        kind: m['kind'] as String?,
        note: m['note'] as String?,
        staffId: m['staff_id'] as int?,
        commissionPct: _d(m['commission_pct']),
        staffName: m['staff_name'] as String?,
      );

  Map<String, Object?> toMap() => {
        'product_id': productId,
        'name': name,
        'qty': qty,
        'price': price,
        'cost': cost,
        'kind': kind,
        'note': _s(note),
        'staff_id': staffId,
        'commission_pct': commissionPct,
      };
}

/// An invoice: a guest's bill at check-out, or a sale at the restaurant,
/// the café or the front desk. Once saved it is not changed (a Saudi Phase 2
/// invoice is signed); it is cancelled with a credit note instead.
class Sale {
  int? id;
  DateTime date;
  int? partyId;
  String? partyName;
  String? partyPhone;
  double subtotal;
  double discount;
  double service;
  double tax;
  double total;
  double paid;

  /// cash, card, transfer, credit (pay later) or wallet (deposit / prepaid credit).
  String method;
  String? note;
  bool voided;
  List<SaleItem> items;

  /// The staff member who made the invoice.
  int? staffId;
  String? staffName;

  /// The stay it bills, the room, and the stay's dates.
  int? resId;
  int? roomId;
  String? roomNo;
  DateTime? arrival;
  DateTime? departure;

  Sale({
    this.id,
    required this.date,
    this.partyId,
    this.partyName,
    this.partyPhone,
    required this.subtotal,
    this.discount = 0,
    this.service = 0,
    this.tax = 0,
    required this.total,
    required this.paid,
    this.method = 'cash',
    this.note,
    this.voided = false,
    this.items = const [],
    this.staffId,
    this.staffName,
    this.resId,
    this.roomId,
    this.roomNo,
    this.arrival,
    this.departure,
  });

  /// What the guest still owes on this invoice.
  double get due => total - paid;

  /// The invoice number as printed.
  String get ticket => ticketOf(id);

  factory Sale.fromMap(Map<String, Object?> m, List<SaleItem> items) => Sale(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        partyId: m['party_id'] as int?,
        partyName: m['party_name'] as String?,
        partyPhone: m['party_phone'] as String?,
        subtotal: _d(m['subtotal']),
        discount: _d(m['discount']),
        service: _d(m['service']),
        tax: _d(m['tax']),
        total: _d(m['total']),
        paid: _d(m['paid']),
        method: (m['method'] as String?) ?? 'cash',
        note: m['note'] as String?,
        voided: _b(m['voided']),
        items: items,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        resId: m['res_id'] as int?,
        roomId: m['room_id'] as int?,
        roomNo: m['room_no'] as String?,
        arrival: m['res_arrival'] == null ? null : _day(m['res_arrival']),
        departure: m['res_departure'] == null ? null : _day(m['res_departure']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'party_id': partyId,
        'subtotal': subtotal,
        'discount': discount,
        'service': service,
        'tax': tax,
        'total': total,
        'paid': paid,
        'method': method,
        'note': note,
        'staff_id': staffId,
        'res_id': resId,
        'room_id': roomId,
      };
}

/// A reservation or invoice number as printed: five digits, e.g. 00042.
String ticketOf(int? id) => '${id ?? 0}'.padLeft(5, '0');

class PurchaseItem {
  int? productId;
  String name;
  double qty;
  double cost;

  PurchaseItem({this.productId, required this.name, required this.qty, required this.cost});

  double get total => qty * cost;

  factory PurchaseItem.fromMap(Map<String, Object?> m) => PurchaseItem(
      productId: m['product_id'] as int?, name: m['name'] as String, qty: _d(m['qty']), cost: _d(m['cost']));

  Map<String, Object?> toMap() => {'product_id': productId, 'name': name, 'qty': qty, 'cost': cost};
}

/// A bill from a supplier: food and drinks, linen, amenities, cleaning supplies.
class Purchase {
  int? id;
  DateTime date;
  int? partyId;
  String? partyName;
  double total;
  double paid;
  String? note;
  List<PurchaseItem> items;

  Purchase({
    this.id,
    required this.date,
    this.partyId,
    this.partyName,
    required this.total,
    required this.paid,
    this.note,
    this.items = const [],
  });

  factory Purchase.fromMap(Map<String, Object?> m, List<PurchaseItem> items) => Purchase(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        partyId: m['party_id'] as int?,
        partyName: m['party_name'] as String?,
        total: _d(m['total']),
        paid: _d(m['paid']),
        note: m['note'] as String?,
        items: items,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'party_id': partyId,
        'total': total,
        'paid': paid,
        'note': note,
      };
}

/// A running cost: rent, electricity, salaries, maintenance, booking commissions.
class Expense {
  int? id;
  DateTime date;
  String? category;
  double amount;
  String? note;

  Expense({this.id, required this.date, this.category, required this.amount, this.note});

  factory Expense.fromMap(Map<String, Object?> m) => Expense(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        category: m['category'] as String?,
        amount: _d(m['amount']),
        note: m['note'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'amount': amount,
        'note': note,
      };
}

class Report {
  final int count;
  final double sales, tax, discount, collected, cogs, gross, expenses, purchases;
  final double receivable, payable, stockCost, stockValue;
  final List<(String, double, double)> top;
  final List<(String, double)> expenseByCategory;

  const Report({
    required this.count,
    required this.sales,
    required this.tax,
    required this.discount,
    required this.collected,
    required this.cogs,
    required this.gross,
    required this.expenses,
    required this.purchases,
    required this.receivable,
    required this.payable,
    required this.stockCost,
    required this.stockValue,
    required this.top,
    required this.expenseByCategory,
  });

  double get net => gross - expenses;
}

/// A member of the hotel's staff: reception, housekeeping, laundry, kitchen
/// and service, maintenance, drivers. Staff may earn a commission on the
/// lines they do (a spa therapist, a tour guide).
class Staff {
  int? id;
  String name;
  String? phone;
  double commission;
  bool active;

  /// manager, reception, housekeeping, laundry, kitchen, waiter,
  /// maintenance, driver, therapist or other.
  String role;

  /// Monthly salary, shown in the staff report.
  double salary;

  /// Working days (DateTime.monday..sunday) and hours ('HH:mm').
  List<int> days;
  String from;
  String to;

  Staff({
    this.id,
    required this.name,
    this.phone,
    this.commission = 0,
    this.active = true,
    this.role = 'reception',
    this.salary = 0,
    List<int>? days,
    this.from = '08:00',
    this.to = '20:00',
  }) : days = days ?? const [1, 2, 3, 4, 5, 6, 7];

  bool get isDriver => role == 'driver';

  /// Cleans rooms: housekeeping staff.
  bool get isHousekeeper => role == 'housekeeping';

  static const roles = [
    'manager',
    'reception',
    'housekeeping',
    'laundry',
    'kitchen',
    'waiter',
    'maintenance',
    'driver',
    'therapist',
    'other'
  ];

  factory Staff.fromMap(Map<String, Object?> m) => Staff(
        id: m['id'] as int?,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        commission: _d(m['commission']),
        active: (m['active'] as int? ?? 1) == 1,
        role: m['role'] as String? ?? 'reception',
        salary: _d(m['salary']),
        days: [
          for (final p in ((m['days'] as String?) ?? '1,2,3,4,5,6,7').split(','))
            if (int.tryParse(p) != null) int.parse(p)
        ],
        from: m['hours_from'] as String? ?? '08:00',
        to: m['hours_to'] as String? ?? '20:00',
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'phone': phone,
        'commission': commission,
        'active': active ? 1 : 0,
        'role': role,
        'salary': salary,
        'days': days.join(','),
        'hours_from': from,
        'hours_to': to,
      };
}


/// A booked session or service: a spa treatment, the gym or the pool, a
/// meeting room, an airport transfer or a tour, for a guest in the hotel or
/// a visitor. Its price can go on the guest's bill.
class Appointment {
  int? id;
  DateTime start;
  int minutes;
  int? partyId;
  String name;
  String? phone;
  String? email;

  /// Where to collect the guest (a transfer), or the meeting room's name.
  String? address;
  int? staffId;
  String? staffName;

  /// The guest's room and stay, when the session is for a guest in the hotel.
  int? roomId;
  String? roomNo;
  int? resId;

  /// booked, confirmed, done, cancelled or no_show.
  String status;

  /// What it is for, e.g. "60-minute massage".
  String? note;
  bool reminded;

  /// spa, gym, pool, meeting, transfer, tour or other.
  String kind;

  /// Price of the session, and whether it went on the guest's bill.
  double price;
  bool charged;

  Appointment({
    this.id,
    required this.start,
    this.minutes = 60,
    this.partyId,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.staffId,
    this.staffName,
    this.roomId,
    this.roomNo,
    this.resId,
    this.status = 'booked',
    this.note,
    this.reminded = false,
    this.kind = 'spa',
    this.price = 0,
    this.charged = false,
  });

  DateTime get end => start.add(Duration(minutes: minutes));

  /// Still to happen.
  bool get open => status == 'booked' || status == 'confirmed';

  /// A driver goes out for it.
  bool get trip => kind == 'transfer';

  static const statuses = ['booked', 'confirmed', 'done', 'cancelled', 'no_show'];
  static const kinds = ['spa', 'gym', 'pool', 'meeting', 'transfer', 'tour', 'other'];

  factory Appointment.fromMap(Map<String, Object?> m) => Appointment(
        id: m['id'] as int?,
        start: DateTime.parse(m['start'] as String),
        minutes: m['minutes'] as int? ?? 60,
        partyId: m['party_id'] as int?,
        name: m['name'] as String? ?? '',
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        address: m['address'] as String?,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        roomId: m['room_id'] as int?,
        roomNo: m['room_no'] as String?,
        resId: m['res_id'] as int?,
        status: m['status'] as String? ?? 'booked',
        note: m['note'] as String?,
        reminded: _b(m['reminded']),
        kind: m['kind'] as String? ?? 'spa',
        price: _d(m['price']),
        charged: _b(m['charged']),
      );

  Map<String, Object?> toMap() => {
        'start': start.toIso8601String(),
        'minutes': minutes,
        'party_id': partyId,
        'name': name,
        'phone': phone,
        'email': email,
        'address': _s(address),
        'staff_id': staffId,
        'room_id': roomId,
        'res_id': resId,
        'status': status,
        'note': note,
        'reminded': reminded ? 1 : 0,
        'kind': kind,
        'price': price,
        'charged': charged ? 1 : 0,
      };
}

/// One staff member's work in a period: lines, net sales and commission.
class StaffCommission {
  final int staffId;
  final String name;
  final double services, net, commission;
  const StaffCommission(this.staffId, this.name, this.services, this.net, this.commission);
}

/// Today's figures on the home screen.
class HotelCounts {
  final int rooms, occupied, arrivals, departures, dirty, outOfOrder, sessionsToday, laundryOpen;
  final double revenueToday;
  const HotelCounts({
    this.rooms = 0,
    this.occupied = 0,
    this.arrivals = 0,
    this.departures = 0,
    this.dirty = 0,
    this.outOfOrder = 0,
    this.sessionsToday = 0,
    this.laundryOpen = 0,
    this.revenueToday = 0,
  });

  int get vacant => rooms - occupied - outOfOrder;

  /// Occupied rooms in percent of the rooms that can be sold.
  double get occupancy => rooms - outOfOrder <= 0 ? 0 : occupied * 100 / (rooms - outOfOrder);
}

/// Occupancy figures for a period: nights available and sold, room revenue,
/// average daily rate (ADR) and revenue per available room (RevPAR).
class Occupancy {
  final int available, sold;
  final double roomRevenue;
  final List<(String, int, double)> bySource;
  final List<(String, int, double)> byType;
  const Occupancy(this.available, this.sold, this.roomRevenue, this.bySource, this.byType);

  double get pct => available == 0 ? 0 : sold * 100 / available;
  double get adr => sold == 0 ? 0 : roomRevenue / sold;
  double get revpar => available == 0 ? 0 : roomRevenue / available;
}
