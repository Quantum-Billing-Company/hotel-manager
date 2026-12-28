import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'models.dart';

/// Hotel rules: nightly rates from the room types and seasons, extra
/// guests, discounts, and the room-night lines on a guest's bill.

/// Nights that are charged the weekend rate (DateTime weekdays). Saudi
/// hotels usually count Thursday and Friday nights; set in Settings.
Set<int> weekendNights() {
  final v = app.get('weekend_days', '4,5');
  return {for (final p in v.split(',')) if (int.tryParse(p.trim()) != null) int.parse(p.trim())};
}

/// The price of one night in a room of type [t], before discounts.
/// A season for this type wins over a season for all types; weekend
/// nights take the weekend rate when there is one.
(double, Season?) nightRate(RoomType t, DateTime night, List<Season> seasons, {Set<int>? weekend}) {
  final w = (weekend ?? weekendNights()).contains(night.weekday);
  Season? best;
  for (final s in seasons) {
    if (!s.covers(night)) continue;
    if (s.typeId != null && s.typeId != t.id) continue;
    if (best == null || (best.typeId == null && s.typeId != null)) best = s;
  }
  if (best != null) {
    final r = w && best.weekendRate > 0 ? best.weekendRate : best.rate;
    if (r > 0) return (r, best);
  }
  return (w && t.weekendRate > 0 ? t.weekendRate : t.rate, null);
}

/// What extra guests add to a night: adults over those included in the
/// rate, and every child (children ride free when the type has no child charge).
double extraGuests(RoomType t, int adults, int children) {
  final extraA = adults > t.baseAdults ? adults - t.baseAdults : 0;
  return extraA * t.extraAdult + children * t.extraChild;
}

/// One night of a stay with its price.
class Night {
  final DateTime date;
  final double rate;
  final String? season;
  const Night(this.date, this.rate, [this.season]);
}

/// The price of a stay: each night, the room charges, the discount and why.
class Quote {
  final List<Night> nights;
  final double subtotal;
  final double discount;

  /// The parts of the discount, e.g. ["promo SUMMER 10%", "corporate 5%"].
  final List<String> reasons;

  /// A season asks for more nights than the stay has.
  final int minNights;
  const Quote(this.nights, this.subtotal, this.discount, this.reasons, {this.minNights = 0});

  double get total => subtotal - discount;
  double get average => nights.isEmpty ? subtotal : subtotal / nights.length;
}

/// The quote for a stay of [t] from [arrival] to [departure].
/// [fixedRate] > 0 replaces the rates (an agreed price per night).
/// [dayUseHours] > 0 prices day use by the hour instead of nights.
Quote quoteStay(
  RoomType t,
  DateTime arrival,
  DateTime departure, {
  required List<Season> seasons,
  int adults = 1,
  int children = 0,
  double fixedRate = 0,
  double dayUseHours = 0,
  Promo? promo,
  double partyDiscountPct = 0,
  double weeklyPct = 0,
  double monthlyPct = 0,
  Set<int>? weekend,
}) {
  if (dayUseHours > 0) {
    final price = fixedRate > 0 ? fixedRate : t.hourRate * dayUseHours;
    final sub = r2(price);
    final pct = partyDiscountPct;
    return Quote([Night(dayOf(arrival), sub)], sub, r2(sub * pct / 100), [if (pct > 0) '${app.number(pct)}%']);
  }
  final nights = <Night>[];
  var minNights = 0;
  final extra = extraGuests(t, adults, children);
  for (var d = dayOf(arrival); d.isBefore(dayOf(departure)); d = DateTime(d.year, d.month, d.day + 1)) {
    if (fixedRate > 0) {
      nights.add(Night(d, fixedRate));
      continue;
    }
    final (rate, season) = nightRate(t, d, seasons, weekend: weekend);
    if (season != null && season.minNights > minNights) minNights = season.minNights;
    nights.add(Night(d, rate + extra, season?.name));
  }
  final sub = r2(nights.fold(0.0, (a, n) => a + n.rate));
  // The guest's standing (corporate) discount or a long-stay discount,
  // whichever is bigger, then a promotion code on top.
  final reasons = <String>[];
  final longPct = nights.length >= 28 && monthlyPct > 0
      ? monthlyPct
      : (nights.length >= 7 && weeklyPct > 0 ? weeklyPct : 0.0);
  var pct = 0.0;
  if (partyDiscountPct >= longPct && partyDiscountPct > 0) {
    pct = partyDiscountPct;
    reasons.add('${tr('corporate_rate')} ${app.number(pct)}%');
  } else if (longPct > 0) {
    pct = longPct;
    reasons.add('${tr('long_stay')} ${app.number(pct)}%');
  }
  var discount = sub * pct / 100;
  if (promo != null && promo.validFor(arrival, nights.length)) {
    final after = sub - discount;
    final p = promo.kind == 'pct' ? after * promo.value / 100 : promo.value;
    discount += p.clamp(0, after).toDouble();
    reasons.add('${promo.code} ${promo.kind == 'pct' ? '${app.number(promo.value)}%' : app.money(promo.value)}');
  }
  return Quote(nights, sub, r2(discount), reasons, minNights: nights.length < minNights ? minNights : 0);
}

/// The room-night lines for a bill: consecutive nights at the same rate
/// become one line ("Room 101 · Deluxe" × 3, "28/12 - 31/12").
List<ResItem> roomLines(Quote q, {required String title, bool dayUse = false, double hours = 0}) {
  final out = <ResItem>[];
  if (dayUse) {
    final n = q.nights.first;
    out.add(ResItem(
        date: n.date, name: title, kind: 'room', qty: 1, price: n.rate, note: '${tr('day_use')} ${app.number(hours)} ${tr('hours')}'));
    return out;
  }
  var i = 0;
  while (i < q.nights.length) {
    var j = i;
    while (j + 1 < q.nights.length && (q.nights[j + 1].rate - q.nights[i].rate).abs() < 0.005) {
      j++;
    }
    final from = q.nights[i].date;
    final to = q.nights[j].date.add(const Duration(days: 1));
    out.add(ResItem(
      date: from,
      name: title,
      kind: 'room',
      qty: (j - i + 1).toDouble(),
      price: q.nights[i].rate,
      note: '${shortDate(from)} - ${shortDate(to)}${q.nights[i].season == null ? '' : ' · ${q.nights[i].season}'}',
    ));
    i = j + 1;
  }
  return out;
}

String shortDate(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// Prices the stay of [r] from the current rates and puts its room-night
/// lines on the bill, keeping every other line. Returns the quote.
Future<Quote?> priceStay(Reservation r, {Promo? promo, Party? guest}) async {
  final t = await Db.roomType(r.typeId);
  if (t == null) return null;
  final seasons = await Db.seasons();
  final p = promo ?? ((r.promoCode ?? '').isEmpty ? null : await Db.promoByCode(r.promoCode!));
  final g = guest ?? await Db.party(r.partyId ?? -1);
  final q = quoteStay(t, r.arrival, r.departure,
      seasons: seasons,
      adults: r.adults,
      children: r.children,
      fixedRate: r.rate,
      dayUseHours: r.dayUse ? r.hours : 0,
      promo: p,
      partyDiscountPct: g?.discountPct ?? 0,
      weeklyPct: double.tryParse(app.get('weekly_pct')) ?? 0,
      monthlyPct: double.tryParse(app.get('monthly_pct')) ?? 0);
  final title = [if ((r.roomNo ?? '').isNotEmpty) '${tr('room')} ${r.roomNo}', t.name].join(' · ');
  r.items
    ..removeWhere((i) => i.isRoom)
    ..insertAll(0, roomLines(q, title: title, dayUse: r.dayUse, hours: r.hours));
  r.discount = q.discount;
  r.typeName = t.name;
  return q;
}

/// When guests arrive and leave, from Settings ("14:00" and "12:00").
TimeOfDay checkInTime() => _time(app.get('check_in_time', '14:00'), 14);
TimeOfDay checkOutTime() => _time(app.get('check_out_time', '12:00'), 12);

TimeOfDay _time(String v, int fallback) {
  final p = v.split(':');
  return TimeOfDay(hour: int.tryParse(p.first) ?? fallback, minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}

DateTime at(DateTime day, TimeOfDay t) => DateTime(day.year, day.month, day.day, t.hour, t.minute);

String kindName(String? k) => k == null ? tr('kind_other') : tr('kind_$k');

const kindIcons = {
  'room': Icons.bed_rounded,
  'food': Icons.restaurant_rounded,
  'minibar': Icons.local_bar_rounded,
  'laundry': Icons.local_laundry_service_rounded,
  'service': Icons.spa_rounded,
  'other': Icons.add_box_outlined,
};

IconData productIcon(Product p) => kindIcons[p.kind] ?? Icons.add_box_outlined;

const resColors = {
  'booked': Color(0xFF1E88E5),
  'confirmed': Color(0xFF5E35B1),
  'checked_in': Color(0xFF2E7D32),
  'checked_out': Color(0xFF546E7A),
  'cancelled': Color(0xFFC62828),
  'no_show': Color(0xFF8D6E63),
};

const resIcons = {
  'booked': Icons.event_note_rounded,
  'confirmed': Icons.verified_rounded,
  'checked_in': Icons.login_rounded,
  'checked_out': Icons.logout_rounded,
  'cancelled': Icons.cancel_rounded,
  'no_show': Icons.person_off_rounded,
};

const roomColors = {
  'clean': Color(0xFF2E7D32),
  'inspected': Color(0xFF00897B),
  'dirty': Color(0xFFEF6C00),
  'cleaning': Color(0xFF1E88E5),
  'out_of_order': Color(0xFFC62828),
};

const roomIcons = {
  'clean': Icons.check_circle_rounded,
  'inspected': Icons.verified_rounded,
  'dirty': Icons.cleaning_services_rounded,
  'cleaning': Icons.dry_cleaning_rounded,
  'out_of_order': Icons.build_rounded,
};

const sourceIcons = {
  'direct': Icons.storefront_rounded,
  'walk_in': Icons.directions_walk_rounded,
  'phone': Icons.call_rounded,
  'website': Icons.language_rounded,
  'booking': Icons.public_rounded,
  'airbnb': Icons.house_rounded,
  'expedia': Icons.flight_rounded,
  'agoda': Icons.travel_explore_rounded,
  'gathern': Icons.cottage_rounded,
  'corporate': Icons.business_rounded,
  'other': Icons.more_horiz_rounded,
};

/// The confirmation, welcome or thank-you message for a stay, from the
/// hotel's own wording in Settings or the built-in one.
/// Fields: {name} {store} {res} {room} {type} {arrival} {departure} {nights}
/// {total} {due} {checkin} {checkout} {pin}.
String stayMessage(Reservation r, {String key = 'confirm_msg', double? due, String? pin}) {
  final template = app.get(key).isEmpty ? tr(key) : app.get(key);
  final total = r.itemsTotal - r.discount;
  return template
      .replaceAll('{name}', r.partyName ?? '')
      .replaceAll('{store}', app.storeName.isEmpty ? tr('app') : app.storeName)
      .replaceAll('{res}', r.ticket)
      .replaceAll('{room}', r.roomNo ?? '')
      .replaceAll('{type}', r.typeName ?? '')
      .replaceAll('{arrival}', app.date(r.arrival))
      .replaceAll('{departure}', app.date(r.departure))
      .replaceAll('{nights}', '${r.nights}')
      .replaceAll('{total}', app.money(app.applyTax(total < 0 ? 0 : total).$2))
      .replaceAll('{due}', due == null || due <= 0.004 ? '' : app.money(due))
      .replaceAll('{checkin}', app.get('check_in_time', '14:00'))
      .replaceAll('{checkout}', app.get('check_out_time', '12:00'))
      .replaceAll('{pin}', pin ?? '')
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
}

/// A Saudi VAT number: 15 digits starting and ending with 3.
bool validSaudiVat(String? v) => RegExp(r'^3\d{13}3$').hasMatch((v ?? '').trim());

/// Whether [start]..[start]+[minutes] falls on the staff member's working day and hours.
bool withinHours(Staff s, DateTime start, int minutes) {
  if (!s.days.contains(start.weekday)) return false;
  final from = at(start, _tod(s.from));
  var to = at(start, _tod(s.to));
  if (!to.isAfter(from)) to = to.add(const Duration(days: 1)); // hours past midnight
  final end = start.add(Duration(minutes: minutes));
  return !start.isBefore(from) && !end.isAfter(to);
}

TimeOfDay _tod(String hhmm) {
  final p = hhmm.split(':');
  return TimeOfDay(hour: int.tryParse(p.first) ?? 0, minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0);
}
