import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../hotel.dart';
import '../models.dart';
import '../widgets.dart';
import 'scanner.dart';

/// The price list: the restaurant and room service menu, the minibar,
/// laundry prices per garment, services (spa, transfers, meeting rooms)
/// and supplies kept in stock.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, this.lowOnly = false, this.kind});
  final bool lowOnly;
  final String? kind;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _q = TextEditingController();
  List<Product> _items = [];
  List<String> _cats = [];
  String? _cat;
  late String? _kind = widget.kind;
  late bool _low = widget.lowOnly;

  @override
  void initState() {
    super.initState();
    Db.productsChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.productsChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final items = await Db.products(q: _q.text.trim(), category: _cat, lowOnly: _low, kind: _kind);
    final cats = await Db.categories();
    if (mounted) {
      setState(() {
        _items = items;
        _cats = cats;
      });
    }
  }

  Future<void> _edit([Product? p]) async {
    final saved = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => ProductForm(product: p ?? Product(name: '', kind: _kind ?? 'food'))));
    if (saved == true) _load();
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await Db.productByBarcode(code);
    if (!mounted) return;
    if (p != null) {
      _edit(p);
    } else {
      final saved = await Navigator.push<bool>(
          context, MaterialPageRoute(builder: (_) => ProductForm(product: Product(name: '', barcode: code))));
      if (saved == true) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr(_low ? 'low_stock' : 'products')),
        actions: [
          IconButton(
            tooltip: tr('low_stock'),
            icon: Icon(_low ? Icons.warning_rounded : Icons.warning_amber_rounded),
            onPressed: () {
              setState(() => _low = !_low);
              _load();
            },
          ),
          if (hasCameraScan)
            IconButton(tooltip: tr('scan'), icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: _scan),
        ],
      ),
      floatingActionButton: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add_rounded)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            controller: _q,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('search_item')),
            onChanged: (_) => _load(),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(children: [
            for (final k in [null, ...productKinds])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: ChoiceChip(
                  avatar: k == null ? null : Icon(kindIcons[k], size: 16),
                  label: Text(k == null ? tr('all') : kindName(k)),
                  selected: _kind == k,
                  onSelected: (_) {
                    setState(() => _kind = k);
                    _load();
                  },
                ),
              ),
          ]),
        ),
        if (_cats.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              for (final c in [null, ..._cats])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FilterChip(
                    label: Text(c ?? tr('categories')),
                    selected: _cat == c,
                    onSelected: (_) {
                      setState(() => _cat = c);
                      _load();
                    },
                  ),
                ),
            ]),
          ),
        Expanded(
          child: _items.isEmpty
              ? Empty(icon: Icons.restaurant_menu_rounded, message: tr('no_items'))
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _items[i];
                    return ListTile(
                      leading: CircleAvatar(child: Icon(productIcon(p), size: 20)),
                      title: Text(p.name),
                      subtitle: Text([
                        kindName(p.kind),
                        if ((p.category ?? '').isNotEmpty) p.category!,
                        if (p.isLaundry && p.dryPrice > 0) '${tr('svc_dry')} ${app.money(p.dryPrice)}',
                        if (p.isLaundry && p.pressPrice > 0) '${tr('svc_press')} ${app.money(p.pressPrice)}',
                        if (p.trackStock) '${tr('stock')}: ${app.number(p.stock)}${p.unit == null ? '' : ' ${p.unit}'}',
                      ].join(' • '), style: TextStyle(color: p.isLow ? cs.error : null)),
                      trailing: Text(app.money(p.price), style: const TextStyle(fontWeight: FontWeight.bold)),
                      onTap: () => _edit(p),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

class ProductForm extends StatefulWidget {
  const ProductForm({super.key, this.product});
  final Product? product;

  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final _form = GlobalKey<FormState>();
  late final Product p = widget.product ?? Product(name: '');
  late final _name = TextEditingController(text: p.name);
  late final _barcode = TextEditingController(text: p.barcode ?? '');
  late final _cat = TextEditingController(text: p.category ?? '');
  late final _price = TextEditingController(text: numText(p.price));
  late final _cost = TextEditingController(text: numText(p.cost));
  late final _dry = TextEditingController(text: numText(p.dryPrice));
  late final _press = TextEditingController(text: numText(p.pressPrice));
  late final _stock = TextEditingController(text: numText(p.stock));
  late final _unit = TextEditingController(text: p.unit ?? '');
  late final _low = TextEditingController(text: numText(p.lowStock));
  late String _kind = productKinds.contains(p.kind) ? p.kind : 'food';
  late bool _track = p.id == null ? p.kind == 'minibar' : p.trackStock;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    p
      ..name = _name.text.trim()
      ..barcode = _barcode.text.trim()
      ..category = _cat.text.trim()
      ..kind = _kind
      ..price = parseNum(_price.text) ?? 0
      ..cost = parseNum(_cost.text) ?? 0
      ..dryPrice = _kind == 'laundry' ? parseNum(_dry.text) ?? 0 : 0
      ..pressPrice = _kind == 'laundry' ? parseNum(_press.text) ?? 0 : 0
      ..trackStock = _track
      ..stock = parseNum(_stock.text) ?? 0
      ..unit = _unit.text.trim().isEmpty ? null : _unit.text.trim()
      ..lowStock = parseNum(_low.text) ?? 0;
    if (p.barcode!.isNotEmpty) {
      final other = await Db.productByBarcode(p.barcode!);
      if (other != null && other.id != p.id) {
        if (mounted) toast(context, '${tr('barcode')}: ${other.name}');
        return;
      }
    }
    await Db.saveProduct(p);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    if (!await confirm(context, tr('confirm_delete'))) return;
    await Db.deleteProduct(p.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12, width: 12);
    final laundry = _kind == 'laundry';
    return Scaffold(
      appBar: BlueBar(
        title: Text(p.id == null ? tr('add_product') : tr('edit_product')),
        actions: [
          if (p.id != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
          IconButton(onPressed: _save, icon: const Icon(Icons.check_rounded)),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in productKinds)
              ChoiceChip(
                avatar: Icon(kindIcons[k], size: 18),
                label: Text(kindName(k)),
                selected: _kind == k,
                onSelected: (_) => setState(() {
                  _kind = k;
                  if (p.id == null) _track = k == 'minibar';
                }),
              ),
          ]),
          gap,
          TextFormField(
            controller: _name,
            autofocus: p.name.isEmpty,
            decoration: InputDecoration(labelText: tr(laundry ? 'garment' : 'name')),
            validator: (v) => (v ?? '').trim().isEmpty ? tr('required') : null,
          ),
          gap,
          Row(children: [
            Expanded(child: TextFormField(controller: _cat, decoration: InputDecoration(labelText: tr('category')))),
            gap,
            Expanded(
              child: TextFormField(
                controller: _barcode,
                decoration: InputDecoration(
                  labelText: tr('barcode'),
                  suffixIcon: hasCameraScan
                      ? IconButton(
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          onPressed: () async {
                            final c = await scanBarcode(context);
                            if (c != null) setState(() => _barcode.text = c);
                          },
                        )
                      : null,
                ),
              ),
            ),
          ]),
          gap,
          Row(children: [
            Expanded(
                child: NumField(controller: _price, label: tr(laundry ? 'svc_wash' : 'unit_price'), required: true)),
            gap,
            Expanded(child: NumField(controller: _cost, label: tr('cost'))),
          ]),
          if (laundry) ...[
            gap,
            Row(children: [
              Expanded(child: NumField(controller: _dry, label: tr('svc_dry'))),
              gap,
              Expanded(child: NumField(controller: _press, label: tr('svc_press'))),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(tr('laundry_price_hint'),
                  style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline)),
            ),
          ],
          gap,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.inventory_2_rounded),
            title: Text(tr('track_stock')),
            value: _track,
            onChanged: (v) => setState(() => _track = v),
          ),
          if (_track) ...[
            Row(children: [
              Expanded(child: NumField(controller: _stock, label: tr('stock'))),
              gap,
              Expanded(child: TextFormField(controller: _unit, decoration: InputDecoration(labelText: tr('unit')))),
            ]),
            gap,
            NumField(controller: _low, label: tr('low_stock_alert')),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: Text(tr('save'))),
        ]),
      ),
    );
  }
}

/// Chooses an item from the price list: search by name or code, filter by
/// kind, or scan a barcode. Returns null when dismissed.
Future<Product?> pickProduct(BuildContext context, {String? kind}) => showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: _ProductPicker(kind: kind)),
    );

class _ProductPicker extends StatefulWidget {
  const _ProductPicker({this.kind});
  final String? kind;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  final _q = TextEditingController();
  late String? _kind = widget.kind;
  List<Product> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await Db.products(q: _q.text.trim(), kind: _kind);
    if (mounted) setState(() => _items = items);
  }

  Future<void> _byCode(String code) async {
    final p = await Db.productByBarcode(code.trim());
    if (!mounted) return;
    if (p == null) {
      toast(context, tr('not_found'));
    } else {
      Navigator.pop(context, p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: tr('search_item'),
                suffixIcon: hasCameraScan
                    ? IconButton(
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        onPressed: () async {
                          final c = await scanBarcode(context);
                          if (c != null) _byCode(c);
                        },
                      )
                    : null,
              ),
              onChanged: (_) => _load(),
              onSubmitted: _byCode,
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: tr('add_product'),
            icon: const Icon(Icons.add_rounded),
            onPressed: () async {
              final p = Product(name: _q.text.trim(), kind: _kind ?? 'food');
              final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)));
              if (saved == true && p.id != null && context.mounted) Navigator.pop(context, p);
            },
          ),
        ]),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Row(children: [
          for (final k in [null, ...productKinds])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                avatar: k == null ? null : Icon(kindIcons[k], size: 16),
                label: Text(k == null ? tr('all') : kindName(k)),
                selected: _kind == k,
                onSelected: (_) {
                  setState(() => _kind = k);
                  _load();
                },
              ),
            ),
        ]),
      ),
      Expanded(
        child: _items.isEmpty
            ? const Empty(icon: Icons.restaurant_menu_rounded)
            : ListView.separated(
                itemCount: _items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final p = _items[i];
                  final out = p.trackStock && p.stock <= 0;
                  return ListTile(
                    leading: CircleAvatar(child: Icon(productIcon(p), size: 20)),
                    title: Text(p.name),
                    subtitle: Text([
                      kindName(p.kind),
                      if ((p.category ?? '').isNotEmpty) p.category!,
                      if (p.trackStock) '${tr('stock')}: ${app.number(p.stock)}',
                    ].join(' • '), style: TextStyle(color: out ? cs.error : null)),
                    trailing: Text(app.money(p.price), style: const TextStyle(fontWeight: FontWeight.bold)),
                    onTap: () => Navigator.pop(context, p),
                  );
                },
              ),
      ),
    ]);
  }
}

/// A bill line for [p]: its name, price and cost.
ResItem chargeFrom(Product p, {double qty = 1, String? service}) {
  final price = switch (service) {
    'dry' => p.dryPrice > 0 ? p.dryPrice : p.price,
    'press' => p.pressPrice > 0 ? p.pressPrice : p.price,
    _ => p.price,
  };
  return ResItem(
    productId: p.id,
    name: service == null || service == 'wash' ? p.name : '${p.name} (${tr('svc_$service')})',
    kind: p.kind,
    qty: qty,
    price: price,
    cost: p.cost,
  );
}
