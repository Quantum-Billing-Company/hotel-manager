import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'app_state.dart';
import 'db.dart';
import 'models.dart';
import 'receipt.dart';
import 'screens/pdf_preview.dart';

/// A4 papers for guests: the registration card, the guest bill (folio) and
/// the statement.
/// They use the print language from Settings, which can differ from the app's.

pw.Font? _lalezar;
Future<pw.Font> _titleFont(String lang) async => lang == 'ar'
    ? _lalezar ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Lalezar-Regular.ttf'))
    : cairoFont();

const _accent = PdfColor.fromInt(0xFF0B3C5D);
const _line = PdfColor.fromInt(0xFFD5DEE6);
const _shade = PdfColor.fromInt(0xFFF3F6F9);
const _small = pw.TextStyle(fontSize: 9, color: PdfColors.grey700);
const _normal = pw.TextStyle(fontSize: 10.5);
const _bold = pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold);
const _head = pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white, wordSpacing: 1.8);

/// Everything a printout needs about who and when.
class PrintContext {
  final Party? client;
  final DateTime date;
  final String lang;
  PrintContext(this.client, this.date, {String? lang}) : lang = lang ?? app.printLang;

  String t(String key) => app.tIn(lang, key);
  bool get rtl => lang == 'ar';
}

pw.Widget _letterhead(PrintContext c, pw.Font title) {
  final logo = logoImage();
  final store = app.storeName.isEmpty ? c.t('app') : app.storeName;
  return pw.Column(children: [
    pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Expanded(
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(store, style: pw.TextStyle(font: title, fontSize: 18, color: _accent)),
          if (app.storeNameAlt.isNotEmpty) pw.Text(app.storeNameAlt, style: _bold.copyWith(color: _accent)),
          if (app.storeAddress.isNotEmpty) pw.Text(app.storeAddress, style: _small),
          if (app.storePhone.isNotEmpty) pw.Text(app.storePhone, style: _small),
          if (app.taxNumber.isNotEmpty) pw.Text('${c.t('vat_number')}: ${app.taxNumber}', style: _small),
        ]),
      ),
      if (logo != null) pw.Image(logo, height: 70, width: 120, fit: pw.BoxFit.contain),
    ]),
    pw.SizedBox(height: 10),
    pw.Container(height: 2, color: _accent),
  ]);
}

pw.Widget _titleBand(String text, pw.Font title) => pw.Container(
      margin: const pw.EdgeInsets.symmetric(vertical: 10),
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(color: _shade, borderRadius: pw.BorderRadius.circular(4)),
      child: pw.Text(text, style: pw.TextStyle(font: title, fontSize: 17, color: _accent)),
    );

pw.Widget _kv(String k, String v) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Text('$k: ', style: _small),
        pw.Flexible(child: pw.Text(v, style: _bold)),
      ]),
    );

/// The customer: who the paper is for.
pw.Widget _clientBox(PrintContext c, {String? number, List<(String, String)> extra = const []}) {
  final p = c.client;
  return pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(4)),
    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Expanded(
        flex: 3,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (p != null) _kv(c.t('guest'), p.name),
          if ((p?.code ?? '').isNotEmpty) _kv(c.t('client_no'), p!.code!),
          if ((p?.nationality ?? '').isNotEmpty) _kv(c.t('nationality'), p!.nationality!),
          if ((p?.idNo ?? '').isNotEmpty) _kv(c.t('id_${p!.idType ?? 'other'}'), p.idNo!),
          if ((p?.contact ?? '').isNotEmpty) _kv(c.t('contact_person'), p!.contact!),
          if ((p?.vatNo ?? '').isNotEmpty) _kv(c.t('vat_number'), p!.vatNo!),
          if ((p?.phone ?? '').isNotEmpty) _kv(c.t('phone'), p!.phone!),
          if ((p?.address ?? '').isNotEmpty) _kv(c.t('address'), p!.address!),
        ]),
      ),
      pw.Expanded(
        flex: 2,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (number != null) _kv(c.t('number'), number),
          _kv(c.t('date'), app.date(c.date)),
          for (final e in extra) _kv(e.$1, e.$2),
        ]),
      ),
    ]),
  );
}

pw.Widget _signatures(PrintContext c) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 36),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
        pw.Container(
          width: 110,
          height: 70,
          alignment: pw.Alignment.center,
          decoration:
              pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(40)),
          child: pw.Text(c.t('stamp'), style: _small),
        ),
      ]),
    );

Future<Uint8List> _page(PrintContext c, String heading, List<pw.Widget> Function(pw.Font title) body,
    {String? number, List<(String, String)> extra = const [], pw.Widget? signatures}) async {
  final font = await cairoFont();
  final title = await _titleFont(c.lang);
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: font, bold: font), title: heading);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    textDirection: c.rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
    header: (ctx) => ctx.pageNumber == 1
        ? pw.SizedBox()
        : pw.Text('${c.client?.name ?? ''}  •  $heading', style: _small),
    footer: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line, width: 0.5))),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text(app.receiptFooter, style: _small)),
        pw.Text(c.t('page'), style: _small),
        pw.SizedBox(width: 4),
        pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: _small, textDirection: pw.TextDirection.ltr),
      ]),
    ),
    build: (_) => [
      _letterhead(c, title),
      _titleBand(heading, title),
      _clientBox(c, number: number, extra: extra),
      pw.SizedBox(height: 12),
      ...body(title),
      signatures ?? _signatures(c),
    ],
  ));
  return doc.save();
}

pw.Widget _cell(String text, {int flex = 2, pw.TextStyle? style, bool num = false}) => pw.Expanded(
      flex: flex,
      child: pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: pw.Text(text, style: style ?? _normal, textAlign: num ? pw.TextAlign.end : pw.TextAlign.start),
      ),
    );

pw.Widget _total(String k, String v, {bool strong = false}) => pw.Container(
      padding: pw.EdgeInsets.symmetric(horizontal: 8, vertical: strong ? 6 : 3),
      color: strong ? _accent : null,
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text(k, style: strong ? _head.copyWith(fontSize: 11) : _normal)),
        pw.Text(v, style: strong ? _head.copyWith(fontSize: 11) : _normal),
      ]),
    );

/// A customer's statement: their invoices, what was paid, and payments and
/// prepaid credit on account, with the balance.
Future<Uint8List> statementPdf(Party p) async {
  final c = PrintContext(p, DateTime.now());
  final rows = (await Db.partyLedger(p)).reversed.toList();
  final head = _head;
  return _page(
    c,
    c.t('customer_statement'),
    extra: [(c.t('balance'), app.money(p.balance))],
    signatures: _signatures(c),
    (title) => [
      pw.Container(
        color: _accent,
        child: pw.Row(children: [
          _cell(c.t('date'), flex: 3, style: head),
          _cell(c.t('description'), flex: 5, style: head),
          _cell(c.t('total'), flex: 3, style: head, num: true),
          _cell(c.t('paid'), flex: 3, style: head, num: true),
        ]),
      ),
      for (var i = 0; i < rows.length; i++)
        pw.Container(
          decoration: pw.BoxDecoration(
            color: i.isOdd ? _shade : null,
            border: const pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
          ),
          child: pw.Row(children: [
            _cell(app.date(DateTime.parse(rows[i]['date'] as String)), flex: 3),
            _cell(
                switch (rows[i]['type']) {
                  'sale' => '${c.t('invoice')} #${ticketOf(rows[i]['id'] as int)}',
                  'topup' => c.t('top_up'),
                  'deposit' => c.t('deposit'),
                  'bonus' => c.t('top_up_bonus'),
                  _ => c.t('payment'),
                },
                flex: 5),
            _cell(rows[i]['type'] == 'sale' ? app.money((rows[i]['amount'] as num).toDouble()) : '', flex: 3, num: true),
            _cell(
                app.money(((rows[i]['type'] == 'sale' ? rows[i]['paid'] : rows[i]['amount']) as num?)?.toDouble() ?? 0),
                flex: 3,
                num: true),
          ]),
        ),
      pw.SizedBox(height: 14),
      pw.Row(children: [
        pw.Expanded(child: pw.SizedBox()),
        pw.SizedBox(
          width: 230,
          child: _total(p.balance >= 0 ? c.t('client_owes') : c.t('credit_balance'), app.money(p.balance.abs()), strong: true),
        ),
      ]),
    ],
  );
}

/// Opens a customer's statement in the preview, to print or share.
Future<void> printStatement(Party p) async =>
    previewPdf(await statementPdf(p), 'statement-${p.code ?? p.id}', title: tr('customer_statement'));

/// Every paper opens in the preview first; print or share from there.
Future<void> printPdf(Uint8List bytes, String name, {String? title}) => previewPdf(bytes, name, title: title);

Future<void> sharePdf(Uint8List bytes, String name) => Printing.sharePdf(bytes: bytes, filename: '$name.pdf');

/// The guest registration card on A4, signed by the guest at check-in: the
/// guest and their ID, the stay, the room and the rate, and the hotel's terms.
Future<Uint8List> registrationPdf(Reservation r) async {
  final client = r.partyId == null ? null : await Db.party(r.partyId!);
  final c = PrintContext(client, r.checkedInAt ?? DateTime.now());
  String t(String k) => c.t(k);
  final terms = app.get('hotel_terms').isEmpty ? t('hotel_terms_default') : app.get('hotel_terms');
  final (_, total) = app.applyTax((r.itemsTotal - r.discount).clamp(0, double.infinity).toDouble());
  return _page(
    c,
    t('registration_card'),
    number: r.ticket,
    extra: [
      (t('room'), r.roomNo ?? '-'),
      if ((r.typeName ?? '').isNotEmpty) (t('room_type'), r.typeName!),
      (t('arrival'), app.date(r.arrival)),
      (t('departure'), app.date(r.departure)),
      if (!r.dayUse) (t('nights'), '${r.nights}'),
      (t('guests_count'), '${r.adults} ${t('adults')}${r.children > 0 ? ' + ${r.children} ${t('children')}' : ''}'),
      (t('board'), t('board_${r.board}')),
      (t('source'), t('src_${r.source}')),
    ],
    signatures: pw.Padding(
      padding: const pw.EdgeInsets.only(top: 28),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(t('guest_agrees'), style: _small),
            pw.SizedBox(height: 26),
            pw.Container(width: 200, height: 0.8, color: PdfColors.grey600),
            pw.Text(t('guest_signature'), style: _small),
          ]),
        ),
        pw.Container(
          width: 110,
          height: 70,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(40)),
          child: pw.Text(t('stamp'), style: _small),
        ),
      ]),
    ),
    (title) => [
      if ((r.guests ?? '').isNotEmpty) _kv(t('other_guests'), r.guests!),
      if ((client?.email ?? '').isNotEmpty) _kv(t('email'), client!.email!),
      if ((r.sourceRef ?? '').isNotEmpty) _kv(t('booking_ref'), r.sourceRef!),
      pw.SizedBox(height: 6),
      pw.Row(children: [
        pw.Expanded(child: pw.SizedBox()),
        pw.SizedBox(
          width: 230,
          child: pw.Column(children: [
            _total(t('room_charges'), app.money(r.roomTotal)),
            if (r.discount > 0) _total(t('discount'), app.money(r.discount)),
            if (r.deposits > 0) _total(t('deposit'), app.money(r.deposits)),
            pw.SizedBox(height: 4),
            _total(t('total'), app.money(total), strong: true),
          ]),
        ),
      ]),
      pw.SizedBox(height: 12),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(4)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(t('hotel_terms'), style: _small),
          pw.Text(terms, style: _normal),
        ]),
      ),
    ],
  );
}

Future<void> printRegistration(Reservation r) async =>
    previewPdf(await registrationPdf(r), 'registration-${r.ticket}', title: '${tr('registration_card')} #${r.ticket}');

/// The guest's bill (folio) on A4 before check-out: every charge with its
/// date, the discount, deposits and what is left to pay. Not an invoice;
/// the invoice is made at check-out.
Future<Uint8List> folioPdf(Reservation r) async {
  final client = r.partyId == null ? null : await Db.party(r.partyId!);
  final c = PrintContext(client, DateTime.now());
  String t(String k) => c.t(k);
  final net = (r.itemsTotal - r.discount).clamp(0, double.infinity).toDouble();
  final service = r2(net * app.servicePct / 100);
  final (tax, total) = app.applyTax(net + service);
  final head = _head;
  return _page(
    c,
    t('guest_folio'),
    number: r.ticket,
    extra: [
      (t('room'), r.roomNo ?? '-'),
      (t('arrival'), app.date(r.arrival)),
      (t('departure'), app.date(r.departure)),
    ],
    signatures: pw.SizedBox(),
    (title) => [
      pw.Container(
        color: _accent,
        child: pw.Row(children: [
          _cell(t('date'), flex: 3, style: head),
          _cell(t('description'), flex: 7, style: head),
          _cell(t('qty'), flex: 2, style: head, num: true),
          _cell(t('unit_price'), flex: 3, style: head, num: true),
          _cell(t('total'), flex: 3, style: head, num: true),
        ]),
      ),
      for (var i = 0; i < r.items.length; i++)
        pw.Container(
          decoration: pw.BoxDecoration(
            color: i.isOdd ? _shade : null,
            border: const pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
          ),
          child: pw.Row(children: [
            _cell(app.date(r.items[i].date), flex: 3),
            _cell('${r.items[i].name}${(r.items[i].note ?? '').isEmpty ? '' : '\n${r.items[i].note}'}', flex: 7),
            _cell(app.number(r.items[i].qty), flex: 2, num: true),
            _cell(app.money(r.items[i].price), flex: 3, num: true),
            _cell(app.money(r.items[i].total), flex: 3, num: true),
          ]),
        ),
      pw.SizedBox(height: 12),
      pw.Row(children: [
        pw.Expanded(child: pw.Text(t('folio_note'), style: _small)),
        pw.SizedBox(
          width: 230,
          child: pw.Column(children: [
            _total(t('subtotal'), app.money(r.itemsTotal)),
            if (r.discount > 0) _total(t('discount'), app.money(r.discount)),
            if (service > 0) _total(t('service'), app.money(service)),
            if (tax > 0) _total(t('tax'), app.money(tax)),
            pw.SizedBox(height: 4),
            _total(t('total'), app.money(total), strong: true),
            if (r.deposits > 0) _total(t('deposit'), app.money(r.deposits)),
            if (r.deposits > 0) _total(t('due'), app.money((total - r.deposits).clamp(0, double.infinity).toDouble())),
          ]),
        ),
      ]),
    ],
  );
}

Future<void> printFolio(Reservation r) async =>
    previewPdf(await folioPdf(r), 'folio-${r.ticket}', title: '${tr('guest_folio')} #${r.ticket}');
