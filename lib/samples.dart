import 'app_state.dart';
import 'db.dart';
import 'models.dart';

/// A small hotel to start from, in the app's language: room types with
/// their rates, rooms on two floors, a restaurant menu, a minibar, laundry
/// prices and services. Prices are a starting point in Saudi riyals.
Future<void> addSamplePriceList() async {
  final ar = app.rtl;
  String s(String en, String a) => ar ? a : en;

  // Room types: (name, code, rate, weekend, hour, base adults, max adults, max children, extra adult, beds, colour)
  final types = [
    (s('Standard room', 'غرفة قياسية'), 'STD', 280.0, 330.0, 60.0, 2, 2, 1, 60.0, s('1 queen bed', 'سرير كوين'), 0xFF1E88E5),
    (s('Twin room', 'غرفة بسريرين'), 'TWN', 300.0, 350.0, 60.0, 2, 3, 1, 60.0, s('2 single beds', 'سريران مفردان'), 0xFF00897B),
    (s('Deluxe room', 'غرفة ديلوكس'), 'DLX', 420.0, 480.0, 90.0, 2, 3, 2, 80.0, s('1 king bed', 'سرير كينج'), 0xFF8E24AA),
    (s('Family suite', 'جناح عائلي'), 'STE', 650.0, 750.0, 0.0, 2, 4, 3, 100.0, s('1 king and 2 single beds', 'سرير كينج وسريران مفردان'), 0xFFC9A227),
  ];
  final ids = <String, int>{};
  for (final t in types) {
    ids[t.$2] = await Db.saveRoomType(RoomType(
      name: t.$1,
      code: t.$2,
      rate: t.$3,
      weekendRate: t.$4,
      hourRate: t.$5,
      baseAdults: t.$6,
      maxAdults: t.$7,
      maxChildren: t.$8,
      extraAdult: t.$9,
      extraChild: t.$9 / 2,
      beds: t.$10,
      color: t.$11,
    ));
  }
  // Rooms: floor 1 standard and twin, floor 2 deluxe and suites.
  for (final (n, code, floor) in [
    for (var i = 101; i <= 106; i++) ('$i', 'STD', '1'),
    for (var i = 107; i <= 110; i++) ('$i', 'TWN', '1'),
    for (var i = 201; i <= 206; i++) ('$i', 'DLX', '2'),
    for (var i = 207; i <= 208; i++) ('$i', 'STE', '2'),
  ]) {
    await Db.saveRoom(Room(number: n, typeId: ids[code], floor: floor));
  }
  final now = DateTime.now();
  await Db.saveSeason(Season(
    name: s('Summer high season', 'موسم الصيف'),
    start: DateTime(now.year, 6, 15),
    end: DateTime(now.year, 8, 31),
    rate: 0,
    weekendRate: 0,
    minNights: 2,
  ));
  await Db.savePromo(Promo(code: 'WELCOME10', name: s('Welcome offer', 'عرض الترحيب'), kind: 'pct', value: 10));

  // Restaurant and room service: (name, category, price, cost)
  final food = s('Restaurant', 'المطعم');
  final drinks = s('Drinks', 'المشروبات');
  for (final f in [
    (s('Breakfast buffet', 'بوفيه الإفطار'), food, 45.0, 18.0),
    (s('Club sandwich', 'كلوب ساندويتش'), food, 38.0, 14.0),
    (s('Chicken kabsa', 'كبسة دجاج'), food, 55.0, 22.0),
    (s('Grilled mixed platter', 'مشويات مشكلة'), food, 85.0, 38.0),
    (s('Caesar salad', 'سلطة سيزر'), food, 32.0, 11.0),
    (s('Arabic coffee and dates', 'قهوة عربية وتمر'), drinks, 25.0, 6.0),
    (s('Fresh orange juice', 'عصير برتقال طازج'), drinks, 18.0, 6.0),
    (s('Cappuccino', 'كابتشينو'), drinks, 16.0, 4.0),
  ]) {
    await Db.saveProduct(Product(name: f.$1, category: f.$2, kind: 'food', price: f.$3, cost: f.$4));
  }
  // Minibar, counted per room and kept in stock.
  final minibar = s('Minibar', 'الميني بار');
  for (final m in [
    (s('Water 330 ml', 'مياه 330 مل'), 3.0, 0.8),
    (s('Soft drink can', 'مشروب غازي علبة'), 8.0, 2.5),
    (s('Juice 250 ml', 'عصير 250 مل'), 7.0, 2.0),
    (s('Chocolate bar', 'لوح شوكولاتة'), 10.0, 3.5),
    (s('Mixed nuts', 'مكسرات مشكلة'), 15.0, 6.0),
    (s('Potato chips', 'شيبس'), 6.0, 2.0),
  ]) {
    await Db.saveProduct(Product(
        name: m.$1, category: minibar, kind: 'minibar', price: m.$2, cost: m.$3, stock: 48, lowStock: 12, trackStock: true));
  }
  // Laundry: (garment, wash, dry clean, press)
  final laundry = s('Laundry', 'المغسلة');
  for (final l in [
    (s('Shirt', 'قميص'), 8.0, 12.0, 5.0),
    (s('Trousers', 'بنطلون'), 10.0, 14.0, 6.0),
    (s('Thobe', 'ثوب'), 12.0, 16.0, 7.0),
    (s('Shemagh / ghutra', 'شماغ / غترة'), 6.0, 10.0, 4.0),
    (s('Abaya', 'عباية'), 15.0, 20.0, 8.0),
    (s('Dress', 'فستان'), 15.0, 25.0, 10.0),
    (s('Suit (2 pieces)', 'بدلة (قطعتان)'), 25.0, 35.0, 15.0),
    (s('Underwear / socks', 'ملابس داخلية / جوارب'), 4.0, 0.0, 0.0),
  ]) {
    await Db.saveProduct(Product(name: l.$1, category: laundry, kind: 'laundry', price: l.$2, dryPrice: l.$3, pressPrice: l.$4));
  }
  // Services charged to the room.
  final services = s('Services', 'الخدمات');
  for (final o in [
    (s('Airport transfer', 'توصيل المطار'), 150.0),
    (s('Extra bed (per night)', 'سرير إضافي (لليلة)'), 80.0),
    (s('Late check-out', 'تأخير المغادرة'), 100.0),
    (s('Spa massage (60 min)', 'مساج سبا (60 دقيقة)'), 250.0),
    (s('Meeting room (hour)', 'قاعة اجتماعات (ساعة)'), 200.0),
    (s('Damage / lost key card', 'تلف / فقدان بطاقة الغرفة'), 50.0),
  ]) {
    await Db.saveProduct(Product(name: o.$1, category: services, kind: 'service', price: o.$2));
  }
  await Db.saveParty(Party(kind: 'S', name: s('Hotel supplies co. (sample)', 'شركة مستلزمات الفنادق (مثال)')));
}
