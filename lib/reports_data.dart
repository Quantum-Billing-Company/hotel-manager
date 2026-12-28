import 'app_state.dart';
import 'db.dart';
import 'hotel.dart';
import 'receipt.dart' show resCode;
import 'models.dart';

/// A report section: a title and its (label, value) rows.
typedef Section = (String, List<(String, String)>);

/// The reports listed on the Reports page besides the summary and
/// commissions, which have their own screens.
const reportKinds = [
  'occupancy_report',
  'front_office_report',
  'revenue_report',
  'housekeeping_report',
  'laundry_report',
  'bookings_report',
  'staff_report',
  'clients_report',
  'sales_report',
  'product_profit',
  'tax_report',
  'expense_report',
  'purchase_report',
  'receivables',
  'payables',
  'inventory_report',
];

/// Reports that show the current state rather than a period.
const snapshotReports = {'receivables', 'payables', 'inventory_report'};

/// Hotel reports shown first on the Reports page.
const hotelReports = [
  'occupancy_report',
  'front_office_report',
  'revenue_report',
  'housekeeping_report',
  'laundry_report',
  'bookings_report',
  'staff_report',
  'clients_report',
];

double _n(Object? v) => (v as num?)?.toDouble() ?? 0;
String _m(Object? v) => app.money(_n(v));
String _pct(double part, double whole) => whole == 0 ? '' : ' (${(part / whole * 100).toStringAsFixed(1)}%)';

/// The financial summary: sales, profit, purchases and balances.
List<Section> summarySections(Report r) => [
      (tr('sales'), [
        (tr('invoices_count'), '${r.count}'),
        (tr('sales'), app.money(r.sales)),
        (tr('discount'), app.money(r.discount)),
        (tr('tax'), app.money(r.tax)),
        (tr('revenue'), app.money(r.sales - r.tax)),
        (tr('collected'), app.money(r.collected)),
      ]),
      (tr('profit'), [
        (tr('revenue'), app.money(r.sales - r.tax)),
        (tr('cogs'), '- ${app.money(r.cogs)}'),
        (tr('gross_profit'), app.money(r.gross)),
        (tr('expenses'), '- ${app.money(r.expenses)}'),
        (tr('net_profit'), app.money(r.net)),
      ]),
      (tr('purchases'), [(tr('purchases'), app.money(r.purchases))]),
      (tr('balance'), [
        (tr('receivable'), app.money(r.receivable)),
        (tr('payable'), app.money(r.payable)),
        (tr('stock_cost'), app.money(r.stockCost)),
        (tr('stock_value'), app.money(r.stockValue)),
      ]),
      if (r.top.isNotEmpty)
        (tr('top_products'), [for (final t in r.top) ('${t.$1} (${app.number(t.$2)})', app.money(t.$3))]),
      if (r.expenseByCategory.isNotEmpty)
        (tr('expenses_by_cat'), [for (final e in r.expenseByCategory) (e.$1, app.money(e.$2))]),
    ];

/// The report title with its date or period, for the PDF.
String reportTitle(String kind, DateTime from, DateTime to) => snapshotReports.contains(kind)
    ? '${tr(kind)} ${app.date(DateTime.now())}'
    : '${tr(kind)} ${app.date(from)} - ${app.date(to.subtract(const Duration(days: 1)))}';

/// The sections of report [kind] for [from]..[to] (to exclusive).
Future<List<Section>> reportSections(String kind, DateTime from, DateTime to) async {
  final d = await Db.db;
  final a = [from.toIso8601String(), to.toIso8601String()];
  switch (kind) {
    case 'financial_summary':
      return summarySections(await Db.report(from, to));

    case 'sales_report':
      final (series, monthly) = await Db.series(from, to);
      final totals = (await d.rawQuery(
              'SELECT COUNT(*) c, SUM(total) t, SUM(tax) x, SUM(discount) dis, SUM(paid) p '
              'FROM sales WHERE voided=0 AND date>=? AND date<?',
              a))
          .first;
      final byMethod = await d.rawQuery(
          "SELECT COALESCE(NULLIF(method,''),'cash') k, COUNT(*) c, SUM(total) t FROM sales "
          'WHERE voided=0 AND date>=? AND date<? GROUP BY k ORDER BY t DESC',
          a);
      final byCustomer = await d.rawQuery(
          'SELECT p.name k, COUNT(*) c, SUM(s.total) t FROM sales s LEFT JOIN parties p ON p.id=s.party_id '
          'WHERE s.voided=0 AND s.date>=? AND s.date<? GROUP BY s.party_id ORDER BY t DESC LIMIT 50',
          a);
      final voided = (await d.rawQuery(
              'SELECT COUNT(*) c, SUM(total) t FROM sales WHERE voided=1 AND date>=? AND date<?', a))
          .first;
      final count = (totals['c'] as int?) ?? 0;
      return [
        (tr('sales'), [
          (tr('invoices_count'), '$count'),
          (tr('total'), _m(totals['t'])),
          (tr('discount'), _m(totals['dis'])),
          (tr('tax'), _m(totals['x'])),
          (tr('collected'), _m(totals['p'])),
          (tr('due'), app.money(_n(totals['t']) - _n(totals['p']))),
          (tr('avg_invoice'), app.money(count == 0 ? 0 : _n(totals['t']) / count)),
        ]),
        (tr(monthly ? 'sales_by_month' : 'sales_by_day'), [
          for (final x in series)
            if (x.$2 != 0) (monthly ? '${x.$1.year}/${x.$1.month.toString().padLeft(2, '0')}' : app.date(x.$1), app.money(x.$2)),
        ]),
        (tr('by_method'), [for (final r in byMethod) ('${tr(r['k'] as String)} (${r['c']})', _m(r['t']))]),
        (tr('by_customer'), [
          for (final r in byCustomer) ('${(r['k'] as String?) ?? tr('walk_in')} (${r['c']})', _m(r['t'])),
        ]),
        (tr('voided'), [(tr('invoices_count'), '${voided['c'] ?? 0}'), (tr('total'), _m(voided['t']))]),
      ];

    case 'product_profit':
      final rows = await d.rawQuery(
          'SELECT i.name, SUM(i.qty) q, SUM(${Db.netLine}) t, SUM(i.qty*i.cost) c '
          'FROM sale_items i JOIN sales s ON s.id=i.sale_id WHERE s.voided=0 AND s.date>=? AND s.date<? '
          'GROUP BY i.name ORDER BY (t-c) DESC',
          a);
      var revenue = 0.0, cost = 0.0;
      for (final r in rows) {
        revenue += _n(r['t']);
        cost += _n(r['c']);
      }
      return [
        (tr('profit'), [
          (tr('revenue'), app.money(revenue)),
          (tr('cogs'), app.money(cost)),
          (tr('gross_profit'), app.money(revenue - cost) + _pct(revenue - cost, revenue)),
        ]),
        (tr('profit_by_product'), [
          for (final r in rows)
            ('${r['name']} (${app.number(_n(r['q']))})',
                app.money(_n(r['t']) - _n(r['c'])) + _pct(_n(r['t']) - _n(r['c']), _n(r['t']))),
        ]),
      ];

    case 'tax_report':
      final t = (await d.rawQuery(
              'SELECT COUNT(*) c, SUM(total) t, SUM(tax) x FROM sales WHERE voided=0 AND date>=? AND date<?', a))
          .first;
      final monthly = to.difference(from).inDays > 62;
      final len = monthly ? 7 : 10;
      final rows = await d.rawQuery(
          'SELECT substr(date,1,$len) k, SUM(total) t, SUM(tax) x FROM sales '
          'WHERE voided=0 AND date>=? AND date<? GROUP BY k ORDER BY k',
          a);
      return [
        (tr('tax_report'), [
          (tr('invoices_count'), '${t['c'] ?? 0}'),
          (tr('taxable_amount'), app.money(_n(t['t']) - _n(t['x']))),
          (tr('tax'), _m(t['x'])),
          (tr('total_with_tax'), _m(t['t'])),
          if (app.taxNumber.isNotEmpty) (tr(app.country == 'SA' ? 'vat_number' : 'tax_number'), app.taxNumber),
        ]),
        (tr(monthly ? 'tax_by_month' : 'tax_by_day'), [
          for (final r in rows)
            ((r['k'] as String).replaceAll('-', '/'), '${_m(r['x'])}  /  ${app.money(_n(r['t']) - _n(r['x']))}'),
        ]),
      ];

    case 'expense_report':
      final byCat = await d.rawQuery(
          "SELECT COALESCE(NULLIF(category,''),'-') c, COUNT(*) n, SUM(amount) t FROM expenses "
          'WHERE date>=? AND date<? GROUP BY c ORDER BY t DESC',
          a);
      final all = await d.rawQuery(
          'SELECT date, category, note, amount FROM expenses WHERE date>=? AND date<? ORDER BY date DESC', a);
      final total = byCat.fold(0.0, (s, r) => s + _n(r['t']));
      return [
        (tr('expenses_by_cat'), [
          for (final r in byCat) ('${r['c']} (${r['n']})', _m(r['t']) + _pct(_n(r['t']), total)),
          (tr('total'), app.money(total)),
        ]),
        (tr('expenses'), [
          for (final r in all)
            ([
              app.date(DateTime.parse(r['date'] as String)),
              if ((r['category'] as String? ?? '').isNotEmpty) r['category'],
              if ((r['note'] as String? ?? '').isNotEmpty) r['note'],
            ].join(' · '), _m(r['amount'])),
        ]),
      ];

    case 'purchase_report':
      final bySupplier = await d.rawQuery(
          'SELECT p.name k, COUNT(*) c, SUM(u.total) t, SUM(u.paid) p FROM purchases u '
          'LEFT JOIN parties p ON p.id=u.party_id WHERE u.date>=? AND u.date<? GROUP BY u.party_id ORDER BY t DESC',
          a);
      final top = await d.rawQuery(
          'SELECT i.name, SUM(i.qty) q, SUM(i.qty*i.cost) t FROM purchase_items i JOIN purchases u ON u.id=i.purchase_id '
          'WHERE u.date>=? AND u.date<? GROUP BY i.name ORDER BY t DESC LIMIT 50',
          a);
      final total = bySupplier.fold(0.0, (s, r) => s + _n(r['t']));
      final paid = bySupplier.fold(0.0, (s, r) => s + _n(r['p']));
      return [
        (tr('purchases'), [
          (tr('invoices_count'), '${bySupplier.fold(0, (s, r) => s + ((r['c'] as int?) ?? 0))}'),
          (tr('total'), app.money(total)),
          (tr('paid'), app.money(paid)),
          (tr('due'), app.money(total - paid)),
        ]),
        (tr('by_supplier'), [
          for (final r in bySupplier) ('${(r['k'] as String?) ?? '-'} (${r['c']})', _m(r['t'])),
        ]),
        (tr('items'), [for (final r in top) ('${r['name']} (${app.number(_n(r['q']))})', _m(r['t']))]),
      ];

    case 'occupancy_report':
      // Room nights sold against nights to sell, and what they earned.
      final o = await Db.occupancy(from, to);
      return [
        (tr('occupancy'), [
          (tr('occupancy'), '${o.pct.toStringAsFixed(1)}%'),
          (tr('nights_available'), '${o.available}'),
          (tr('nights_sold'), '${o.sold}'),
          (tr('room_revenue'), app.money(o.roomRevenue)),
          (tr('adr'), app.money(o.adr)),
          (tr('revpar'), app.money(o.revpar)),
        ]),
        (tr('by_source'), [
          for (final (s, n, t) in o.bySource) ('${tr('src_$s')} ($n)', app.money(t) + _pct(t, o.roomRevenue)),
        ]),
        (tr('by_room_type'), [
          for (final (s, n, t) in o.byType) ('$s ($n)', app.money(t) + _pct(t, o.roomRevenue)),
        ]),
      ];

    case 'front_office_report':
      // Stays booked, arrived and left in the period, cancellations and no-shows.
      final ds = [dayKey(from), dayKey(to)];
      final made = await d.rawQuery(
          'SELECT status s, source src, COUNT(*) c FROM reservations WHERE voided=0 AND date>=? AND date<? GROUP BY status, source', a);
      final arr = (await d.rawQuery(
              "SELECT COUNT(*) c, SUM(adults+children) g FROM reservations WHERE voided=0 AND status IN ('checked_in','checked_out') "
              'AND arrival>=? AND arrival<?',
              ds))
          .first;
      final dep = (await d.rawQuery(
              "SELECT COUNT(*) c, AVG(julianday(departure)-julianday(arrival)) n FROM reservations WHERE voided=0 "
              "AND status='checked_out' AND departure>=? AND departure<?",
              ds))
          .first;
      final lead = (await d.rawQuery(
              'SELECT AVG(julianday(arrival)-julianday(substr(date,1,10))) l FROM reservations WHERE voided=0 AND date>=? AND date<?', a))
          .first;
      final upcoming = await Db.reservations(statuses: ['booked', 'confirmed'], from: from, to: to, limit: 60);
      final count = made.fold(0, (x, r) => x + (r['c'] as int));
      int st(String s) => made.where((r) => r['s'] == s).fold(0, (x, r) => x + (r['c'] as int));
      final bySrc = <String, int>{};
      for (final r in made) {
        bySrc[r['src'] as String] = (bySrc[r['src'] as String] ?? 0) + (r['c'] as int);
      }
      final srcs = bySrc.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
      return [
        (tr('front_office_report'), [
          (tr('bookings_made'), '$count'),
          (tr('rv_cancelled'), '${st('cancelled')}${_pct(st('cancelled').toDouble(), count.toDouble())}'),
          (tr('rv_no_show'), '${st('no_show')}${_pct(st('no_show').toDouble(), count.toDouble())}'),
          (tr('arrivals'), '${arr['c'] ?? 0}  ·  ${app.number(_n(arr['g']))} ${tr('guests')}'),
          (tr('departures'), '${dep['c'] ?? 0}'),
          (tr('avg_stay'), dep['n'] == null ? '-' : '${app.number((_n(dep['n']) * 10).roundToDouble() / 10)} ${tr('nights')}'),
          (tr('avg_lead'), lead['l'] == null ? '-' : '${app.number(_n(lead['l']).roundToDouble())} ${tr('days')}'),
        ]),
        (tr('by_source'), [for (final e in srcs) (tr('src_${e.key}'), '${e.value}')]),
        (tr('rv_booked'), [
          for (final r in upcoming)
            ('${resCode(r.id)}  ${r.partyName ?? ''}  ${r.roomNo ?? r.typeName ?? ''}', app.date(r.arrival)),
        ]),
      ];

    case 'revenue_report':
      // What the hotel sold by kind: rooms, food, minibar, laundry, services.
      final byKind = await d.rawQuery(
          "SELECT COALESCE(i.kind, 'other') k, COUNT(*) n, SUM(i.qty) q, SUM(${Db.netLine}) t, SUM(i.qty*i.cost) c "
          'FROM sale_items i JOIN sales s ON s.id=i.sale_id WHERE s.voided=0 AND s.date>=? AND s.date<? GROUP BY k',
          a);
      final top = await d.rawQuery(
          "SELECT i.name n, i.kind k, SUM(i.qty) q, SUM(${Db.netLine}) t FROM sale_items i JOIN sales s ON s.id=i.sale_id "
          "WHERE s.voided=0 AND i.kind<>'room' AND s.date>=? AND s.date<? GROUP BY i.name ORDER BY t DESC LIMIT 30",
          a);
      final billed = (await d.rawQuery(
              'SELECT COUNT(*) c, SUM(total) t FROM sales WHERE voided=0 AND res_id IS NOT NULL AND date>=? AND date<?', a))
          .first;
      final outlet = (await d.rawQuery(
              'SELECT COUNT(*) c, SUM(total) t FROM sales WHERE voided=0 AND res_id IS NULL AND date>=? AND date<?', a))
          .first;
      final total = byKind.fold(0.0, (x, r) => x + _n(r['t']));
      return [
        (tr('revenue_report'), [
          for (final k in itemKinds)
            for (final r in byKind.where((r) => r['k'] == k))
              ('${kindName(k)} (${app.number(_n(r['q']))})', _m(r['t']) + _pct(_n(r['t']), total)),
          (tr('total'), app.money(total)),
          (tr('stay_invoices'), '${billed['c'] ?? 0}  ·  ${_m(billed['t'])}'),
          (tr('outlet_invoices'), '${outlet['c'] ?? 0}  ·  ${_m(outlet['t'])}'),
        ]),
        (tr('top_items'), [
          for (final r in top) ('${r['n']} (${app.number(_n(r['q']))})', '${kindName(r['k'] as String)}  ·  ${_m(r['t'])}'),
        ]),
      ];

    case 'housekeeping_report':
      // Cleaning done in the period, by kind and by housekeeper, and rooms out of order.
      final hd = [dayKey(from), dayKey(to)];
      final byKind = await d.rawQuery(
          "SELECT kind k, COUNT(*) c, SUM(CASE WHEN status='done' THEN 1 ELSE 0 END) ok FROM hk_tasks "
          'WHERE date>=? AND date<? GROUP BY kind',
          hd);
      final byStaff = await d.rawQuery(
          "SELECT COALESCE(st.name, '-') n, COUNT(*) c FROM hk_tasks t "
          "LEFT JOIN staff st ON st.id=t.staff_id WHERE t.status='done' AND t.date>=? AND t.date<? GROUP BY t.staff_id ORDER BY c DESC",
          hd);
      final rooms = await Db.rooms();
      final ooo = rooms.where((r) => r.outOfOrder).toList();
      return [
        (tr('housekeeping'), [
          for (final r in byKind) ('${tr('hk_${r['k']}')} (${r['c']})', '${tr('hs_done')} ${r['ok']}'),
          for (final s in Room.statuses) (tr('rs_$s'), '${rooms.where((r) => r.status == s).length}'),
        ]),
        (tr('by_housekeeper'), [
          for (final r in byStaff)
            ('${r['n']}', '${r['c']}'),
        ]),
        (tr('rs_out_of_order'), [for (final r in ooo) (r.label, r.note ?? '')]),
      ];

    case 'laundry_report':
      final byStatus = await d.rawQuery(
          'SELECT status s, COUNT(*) c, SUM(express) x FROM laundry_orders WHERE date>=? AND date<? GROUP BY status', a);
      final byItem = await d.rawQuery(
          'SELECT i.name n, i.service sv, SUM(i.qty) q, SUM(i.qty*i.price) t FROM laundry_items i '
          'JOIN laundry_orders o ON o.id=i.order_id WHERE o.date>=? AND o.date<? GROUP BY i.name, i.service ORDER BY t DESC LIMIT 30',
          a);
      final total = byItem.fold(0.0, (x, r) => x + _n(r['t']));
      final pieces = byItem.fold(0.0, (x, r) => x + _n(r['q']));
      return [
        (tr('laundry'), [
          for (final s in LaundryOrder.statuses)
            for (final r in byStatus.where((r) => r['s'] == s)) (tr('ls_$s'), '${r['c']}'),
          (tr('express'), '${app.number(byStatus.fold(0.0, (x, r) => x + _n(r['x'])))}'),
          (tr('pieces'), app.number(pieces)),
          (tr('total'), app.money(total)),
        ]),
        (tr('items'), [
          for (final r in byItem) ('${r['n']} · ${tr('svc_${r['sv']}')} (${app.number(_n(r['q']))})', _m(r['t'])),
        ]),
      ];

    case 'bookings_report':
      final byStatus = await d.rawQuery(
          'SELECT kind k, status s, COUNT(*) c FROM appointments WHERE start>=? AND start<? GROUP BY kind, status', a);
      final byStaff = await d.rawQuery(
          "SELECT COALESCE(st.name, '-') n, COUNT(*) c, SUM(CASE WHEN a.status='done' THEN 1 ELSE 0 END) ok "
          'FROM appointments a LEFT JOIN staff st ON st.id=a.staff_id WHERE a.start>=? AND a.start<? '
          'GROUP BY a.staff_id ORDER BY ok DESC',
          a);
      int count(String k, String st) =>
          byStatus.where((r) => r['k'] == k && r['s'] == st).fold(0, (x, r) => x + (r['c'] as int));
      return [
        for (final k in Appointment.kinds)
          (tr('kind_$k'), [
            for (final st in Appointment.statuses)
              if (count(k, st) > 0) (tr('st_$st'), '${count(k, st)}'),
          ]),
        (tr('staff'), [
          for (final r in byStaff) ('${r['n']}', '${r['c']}  ·  ${tr('st_done')} ${r['ok']}'),
        ]),
      ];

    case 'staff_report':
      // Per staff member: invoices made and what they brought in.
      final money = await d.rawQuery(
          "SELECT COALESCE(st.name, '-') n, COUNT(*) c, SUM(s.total-s.tax) r "
          'FROM sales s LEFT JOIN staff st ON st.id=s.staff_id WHERE s.voided=0 AND s.date>=? AND s.date<? '
          'GROUP BY s.staff_id ORDER BY r DESC',
          a);
      final staff = await Db.staff();
      final com = await Db.commissions(from, to);
      return [
        (tr('advisor'), [
          for (final r in money) ('${r['n']} (${r['c']})', _m(r['r'])),
        ]),
        if (com.any((c) => c.commission > 0))
          (tr('commissions'), [for (final c in com) if (c.commission > 0) (c.name, app.money(c.commission))]),
        (tr('staff'), [
          for (final st in staff) ('${st.name} · ${tr('role_${st.role}')}', st.salary > 0 ? app.money(st.salary) : ''),
          if (staff.any((x) => x.salary > 0))
            (tr('salary'), app.money(staff.fold(0.0, (x, st) => x + st.salary))),
        ]),
      ];

    case 'clients_report':
      final top = await d.rawQuery(
          'SELECT p.name n, p.code f, COUNT(s.id) c, SUM(s.total) t, p.balance b FROM sales s '
          'JOIN parties p ON p.id=s.party_id WHERE s.voided=0 AND s.date>=? AND s.date<? '
          'GROUP BY s.party_id ORDER BY t DESC LIMIT 30',
          a);
      final all = (await d.rawQuery("SELECT COUNT(*) c FROM parties WHERE kind='C'")).first;
      final active = (await d.rawQuery(
              'SELECT COUNT(DISTINCT party_id) c FROM sales WHERE voided=0 AND party_id IS NOT NULL AND date>=? AND date<?', a))
          .first;
      final prepaid = (await d.rawQuery("SELECT SUM(-balance) t FROM parties WHERE kind='C' AND balance<0")).first;
      final topups = (await d.rawQuery(
              "SELECT SUM(CASE WHEN kind='topup' THEN amount ELSE 0 END) t, SUM(CASE WHEN kind='bonus' THEN amount ELSE 0 END) b "
              'FROM payments WHERE date>=? AND date<?',
              a))
          .first;
      return [
        (tr('clients'), [
          (tr('all_clients'), '${all['c'] ?? 0}'),
          (tr('active_clients'), '${active['c'] ?? 0}'),
          (tr('prepaid_total'), _m(prepaid['t'])),
          (tr('topups'), _m(topups['t'])),
          (tr('bonus_given'), _m(topups['b'])),
        ]),
        (tr('top_clients'), [
          for (final r in top)
            ('${r['n']}${r['f'] == null ? '' : ' #${r['f']}'} (${r['c']})', '${_m(r['t'])}  ·  ${tr('balance')} ${_m(r['b'])}'),
        ]),
      ];

    case 'receivables':
    case 'payables':
      final rows = await d.rawQuery(
          'SELECT name, phone, kind, balance FROM parties WHERE kind IN (${kind == 'receivables' ? "'C'" : "'S'"}) '
          'AND balance>0.004 ORDER BY balance DESC');
      final total = rows.fold(0.0, (s, r) => s + _n(r['balance']));
      return [
        (tr(kind), [
          (tr(kind == 'receivables' ? 'clients' : 'suppliers'), '${rows.length}'),
          (tr('total'), app.money(total)),
        ]),
        (tr('balance'), [
          for (final r in rows)
            ([
              r['name'],
              if ((r['phone'] as String? ?? '').isNotEmpty) r['phone'],
            ].join(' · '), _m(r['balance'])),
        ]),
      ];

    case 'inventory_report':
      final byCat = await d.rawQuery(
          "SELECT COALESCE(NULLIF(category,''),'-') c, COUNT(*) n, SUM(stock*cost) k, SUM(stock*price) v "
          'FROM products WHERE active=1 AND track_stock=1 AND stock>0 GROUP BY c ORDER BY k DESC');
      final low = await Db.products(lowOnly: true);
      final out = await d.rawQuery(
          'SELECT COUNT(*) c FROM products WHERE active=1 AND track_stock=1 AND stock<=0');
      final cost = byCat.fold(0.0, (s, r) => s + _n(r['k']));
      final value = byCat.fold(0.0, (s, r) => s + _n(r['v']));
      return [
        (tr('inventory'), [
          (tr('stock_cost'), app.money(cost)),
          (tr('stock_value'), app.money(value)),
          (tr('expected_profit'), app.money(value - cost)),
          (tr('out_of_stock'), '${out.first['c'] ?? 0}'),
        ]),
        (tr('stock_by_cat'), [
          for (final r in byCat) ('${r['c']} (${r['n']})', '${_m(r['k'])}  /  ${_m(r['v'])}'),
        ]),
        (tr('low_stock'), [
          for (final p in low) (p.name, '${app.number(p.stock)}${p.unit == null || p.unit!.isEmpty ? '' : ' ${p.unit}'}'),
        ]),
      ];
  }
  return const [];
}
