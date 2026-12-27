import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'admin_api.dart';

const _ink = Color(0xFF2C211C);
const _muted = Color(0xFF78685E);
const _line = Color(0xFFE7DDD0);
const _accent = Color(0xFF9A4E2C);
const _statuses = [
  'Processing',
  'Packed',
  'Shipped',
  'Delivered',
  'Cancelled',
];
const _storefrontUrl = String.fromEnvironment(
  'STOREFRONT_URL',
  defaultValue: 'http://localhost:3000',
);
final _currency = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key, this.api});

  final AdminApi? api;

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late final AdminApi _api;
  final TextEditingController _searchController = TextEditingController();
  final Map<String, TextEditingController> _stockControllers = {};
  final Map<String, TextEditingController> _priceControllers = {};
  Timer? _refreshTimer;
  String _tab = 'Overview';
  Map<String, dynamic>? _dashboard;
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _offers = [];
  List<Map<String, dynamic>> _customers = [];
  String _search = '';
  String _statusFilter = '';
  DateTime? _fromDate;
  DateTime? _toDate;
  String? _error;
  String? _notice;
  bool _loading = true;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? AdminApi();
    _refresh();
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 15),
          (_) => _refresh(),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchController.dispose();
    for (final controller in _stockControllers.values) {
      controller.dispose();
    }
    for (final controller in _priceControllers.values) {
      controller.dispose();
    }
    _api.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    if (mounted) {
      setState(() {
        _error = null;
        _loading = _dashboard == null;
      });
    }
    try {
      final values = await Future.wait<dynamic>([
        _api.getDashboard(),
        _api.getProducts(),
        _api.getOrders(),
        _api.getOffers(),
        _api.getCustomers().catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      final products = values[1] as List<Map<String, dynamic>>;
      for (final product in products) {
        final id = _string(product['id']);
        _stockControllers.putIfAbsent(
          id,
              () => TextEditingController(text: _string(product['stock'] ?? 0)),
        );
        _priceControllers.putIfAbsent(
          id,
          () => TextEditingController(text: _string(product['price'] ?? '')),
        );
      }
      setState(() {
        _dashboard = values[0] as Map<String, dynamic>;
        _products = products;
        _orders = values[2] as List<Map<String, dynamic>>;
        _offers = values[3] as List<Map<String, dynamic>>;
        _customers = values[4] as List<Map<String, dynamic>>;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveStock(Map<String, dynamic> product) async {
    final id = _string(product['id']);
    final rawValue = _stockControllers[id]?.text.trim() ?? '';
    final stock = int.tryParse(rawValue);
    if (stock == null || stock < 0) {
      setState(() => _error = 'Stock must be a whole number greater than or equal to zero.');
      return;
    }
    try {
      await _api.updateStock(id, stock);
      if (!mounted) return;
      setState(() {
        _notice = '${_string(product['name'])} stock updated.';
        _error = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _editProduct([Map<String, dynamic>? product]) async {
    final fields = {
      'name': TextEditingController(text: _string(product?['name'])),
      'category': TextEditingController(text: _string(product?['category'] ?? 'Perfume')),
      'price': TextEditingController(text: _string(product?['price'] ?? '')),
      'stock': TextEditingController(text: _string(product?['stock'] ?? 0)),
      'description': TextEditingController(text: _string(product?['description'])),
    };
    final key = GlobalKey<FormState>();
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(product == null ? 'Create product' : 'Edit product'),
        content: SizedBox(width: 420, child: Form(key: key, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final entry in fields.entries) Padding(padding: const EdgeInsets.only(bottom: 10), child: TextFormField(controller: entry.value, decoration: InputDecoration(labelText: entry.key[0].toUpperCase() + entry.key.substring(1)), keyboardType: {'price', 'stock'}.contains(entry.key) ? TextInputType.number : TextInputType.text, validator: (value) => value == null || value.trim().isEmpty ? 'Required' : null)),
        ])))),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')), FilledButton(onPressed: () { if (key.currentState!.validate()) Navigator.pop(dialogContext, fields.map((k, v) => MapEntry(k, v.text.trim()))); }, child: const Text('SAVE'))],
      ),
    );
    for (final controller in fields.values) { controller.dispose(); }
    if (values == null) return;
    final price = double.tryParse(values['price']!);
    final stock = int.tryParse(values['stock']!);
    if (price == null || price <= 0 || stock == null || stock < 0) {
      setState(() => _error = 'Enter a positive price and a non-negative whole stock quantity.');
      return;
    }
    final data = {'name': values['name'], 'category': values['category'], 'price': price, 'stock': stock, 'description': values['description'], 'image': product?['image'] ?? '', 'sizes': product?['sizes'] ?? ['Standard'], 'sizePrices': product?['sizePrices'] ?? {}};
    try {
      if (product == null) { await _api.createProduct(data); } else { await _api.saveProduct(_string(product['id']), data); }
      if (!mounted) return;
      setState(() { _notice = product == null ? 'Product created.' : 'Product updated.'; _error = null; });
      await _refresh();
    } catch (error) { if (mounted) setState(() => _error = _errorMessage(error)); }
  }

  Future<void> _deleteProduct(Map<String, dynamic> product) async {
    final confirmed = await _confirmDelete('Delete ${_string(product['name'])}?');
    if (!confirmed) return;
    try { await _api.deleteProduct(_string(product['id'])); if (mounted) { setState(() => _notice = 'Product deleted.'); await _refresh(); } }
    catch (error) { if (mounted) setState(() => _error = _errorMessage(error)); }
  }

  Future<void> _deleteOrder(Map<String, dynamic> order) async {
    final confirmed = await _confirmDelete('Delete order ${_string(order['id'])}?');
    if (!confirmed) return;
    try { await _api.deleteOrder(_string(order['id'])); if (mounted) { setState(() => _notice = 'Order deleted.'); await _refresh(); } }
    catch (error) { if (mounted) setState(() => _error = _errorMessage(error)); }
  }

  Future<void> _editOffer([Map<String, dynamic>? offer]) async {
    final description = TextEditingController(text: _string(offer?['description']));
    var id = _number(offer?['id'])?.toInt() ?? List.generate(6, (i) => i + 1).firstWhere((value) => !_offers.any((row) => _number(row['id'])?.toInt() == value), orElse: () => 1);
    var active = offer?['active'] != false;
    final result = await showDialog<Map<String, dynamic>>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(title: Text(offer == null ? 'Add or replace offer rule' : 'Edit offer'), content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [if (offer == null) DropdownButtonFormField<int>(initialValue: id, decoration: const InputDecoration(labelText: 'CHECKOUT RULE ID'), items: [for (var option = 1; option <= 6; option++) DropdownMenuItem(value: option, child: Text('Rule $option${_offers.any((row) => _number(row['id'])?.toInt() == option) ? ' (replace existing)' : ''}'))], onChanged: (value) { if (value != null) setDialogState(() => id = value); }), const SizedBox(height: 12), TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'Customer offer description')), SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active at checkout'), value: active, onChanged: (value) => setDialogState(() => active = value))])), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('CANCEL')), FilledButton(onPressed: () { if (description.text.trim().length >= 5) Navigator.pop(dialogContext, {'id': id, 'description': description.text.trim(), 'active': active}); }, child: const Text('SAVE'))])));
    description.dispose();
    if (result == null) return;
    try { await _api.saveOffer(result['id'] as int, result['description'] as String, result['active'] as bool); if (mounted) { setState(() => _notice = 'Offer rule ${result['id']} saved.'); await _refresh(); } }
    catch (error) { if (mounted) setState(() => _error = _errorMessage(error)); }
  }

  Future<void> _removeOffer(Map<String, dynamic> offer) async {
    final id = _number(offer['id'])?.toInt();
    if (id == null || !await _confirmDelete('Remove offer rule $id from the catalog?')) return;
    try { await _api.deleteOffer(id); if (mounted) { setState(() => _notice = 'Offer rule $id removed.'); await _refresh(); } }
    catch (error) { if (mounted) setState(() => _error = _errorMessage(error)); }
  }

  Future<bool> _confirmDelete(String message) async => await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(title: const Text('Confirm delete'), content: Text(message), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('CANCEL')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('DELETE'))])) ?? false;

  Future<void> _savePrice(Map<String, dynamic> product) async {
    final id = _string(product['id']);
    final rawValue = _priceControllers[id]?.text.trim() ?? '';
    final price = double.tryParse(rawValue);
    if (price == null || !price.isFinite || price <= 0) {
      setState(() => _error = 'Price must be a number greater than zero.');
      return;
    }
    try {
      await _api.updatePrice(id, price);
      if (!mounted) return;
      setState(() {
        _notice = '${_string(product['name'])} offer price updated.';
        _error = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _setOrderStatus(
      Map<String, dynamic> order,
      String status,
      ) async {
    try {
      await _api.updateOrderStatus(_string(order['id']), status);
      if (!mounted) return;
      setState(() {
        _notice = 'Order status changed to $status.';
        _error = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _editDeliveryLocation(Map<String, dynamic> order) async {
    final existing = _map(order['deliveryLocation']);
    final customer = _map(order['customer']);
    final controllers = <String, TextEditingController>{
      'address': TextEditingController(
        text: _string(existing['address'] ?? customer['address']),
      ),
      'landmark': TextEditingController(text: _string(existing['landmark'])),
      'city': TextEditingController(text: _string(existing['city'])),
      'state': TextEditingController(text: _string(existing['state'])),
      'postalCode': TextEditingController(
        text: _string(existing['postalCode']),
      ),
    };
    final formKey = GlobalKey<FormState>();
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit delivery location'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final field in const [
                    ('address', 'Address'),
                    ('landmark', 'Landmark (optional)'),
                    ('city', 'City'),
                    ('state', 'State'),
                    ('postalCode', 'Postal code'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextFormField(
                        controller: controllers[field.$1],
                        decoration: InputDecoration(labelText: field.$2),
                        validator: field.$1 == 'landmark'
                            ? null
                            : (value) => (value?.trim().length ?? 0) <
                                      (field.$1 == 'address'
                                          ? 5
                                          : field.$1 == 'postalCode'
                                          ? 3
                                          : 2)
                                ? 'Please enter a valid ${field.$2.toLowerCase()}.'
                                : null,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(
                dialogContext,
                controllers.map((key, value) => MapEntry(key, value.text.trim())),
              );
            },
            child: const Text('SAVE LOCATION'),
          ),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (values == null) return;
    try {
      await _api.updateDeliveryLocation(_string(order['id']), values);
      if (!mounted) return;
      setState(() {
        _notice = 'Delivery location updated.';
        _error = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _uploadCatalog() async {
    try {
      // file_picker 12+ uses the static pickFile() API for one file.
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );

      if (file == null) return;

      // Read the selected file using the current file_picker API.
      final bytes = await file.readAsBytes();
      final raw = jsonDecode(utf8.decode(bytes));

      final records = raw is List
          ? raw
          : raw is Map && raw['products'] is List
          ? raw['products'] as List
          : [raw];

      var saved = 0;
      for (final item in records) {
        if (item is! Map) continue;

        final sizePrices = item['sizePrices'] is Map
            ? Map<String, dynamic>.from(item['sizePrices'] as Map)
            : <String, dynamic>{};
        final sizes = item['sizes'] is List
            ? (item['sizes'] as List).map(_string).toList()
            : sizePrices.keys.toList();
        final firstPrice = sizePrices.isEmpty ? null : sizePrices.values.first;
        final price = _number(item['price']) ?? _number(firstPrice) ?? 1;
        final compareAtPrice = _number(item['compareAtPrice']);

        await _api.createProduct({
          'name': _string(item['name'] ?? 'Imported product'),
          'category': _string(item['category'] ?? 'Perfume'),
          'price': price,
          'compareAtPrice': compareAtPrice != null && compareAtPrice > price
              ? compareAtPrice
              : null,
          'description': _string(
            item['description'] ??
                item['notes'] ??
                'Imported from Avora catalog.',
          ),
          'image': _string(item['image'] ?? item['imageBase64'] ?? ''),
          'stock': _number(item['stock'])?.toInt() ?? 0,
          'badge': item['badge'] is String ? item['badge'] : null,
          'sizes': sizes.isNotEmpty ? sizes : ['Standard'],
          'sizePrices': sizePrices,
        });
        saved++;
      }

      if (!mounted) return;
      setState(() {
        _notice = '$saved product${saved == 1 ? '' : 's'} uploaded.';
        _error = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _chooseDate({required bool isFrom}) async {
    final initial = isFrom
        ? _fromDate ?? _toDate ?? DateTime.now()
        : _toDate ?? _fromDate ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _fromDate = date;
        if (_toDate != null && date.isAfter(_toDate!)) _toDate = null;
      } else {
        _toDate = date;
        if (_fromDate != null && date.isBefore(_fromDate!)) _fromDate = null;
      }
    });
  }

  Future<void> _exportOrders() async {
    final params = <String, String>{};
    if (_search.trim().isNotEmpty) params['search'] = _search.trim();
    if (_statusFilter.isNotEmpty) params['status'] = _statusFilter;
    if (_fromDate != null) params['from'] = _dateKey(_fromDate!);
    if (_toDate != null) params['to'] = _dateKey(_toDate!);
    final uri = _api.ordersExportUri.replace(
      queryParameters: params.isEmpty ? null : params,
    );
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Could not open the Excel export.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  List<Map<String, dynamic>> get _filteredOrders {
    final search = _search.trim().toLowerCase();
    return _orders.where((order) {
      final customer = _map(order['customer']);
      final searchable =
      '${_string(customer['name'])} ${_string(customer['email'])}'
          .toLowerCase();
      if (search.isNotEmpty && !searchable.contains(search)) return false;
      if (_statusFilter.isNotEmpty && order['status'] != _statusFilter) {
        return false;
      }
      if (_fromDate != null || _toDate != null) {
        final createdAt = DateTime.tryParse(_string(order['createdAt']));
        if (createdAt == null) return false;
        final day = DateTime.utc(
          createdAt.toUtc().year,
          createdAt.toUtc().month,
          createdAt.toUtc().day,
        );
        if (_fromDate != null && day.isBefore(_day(_fromDate!))) return false;
        if (_toDate != null && day.isAfter(_day(_toDate!))) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1220),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 56),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  if (_error != null) _message(_error!, isError: true),
                  if (_notice != null) _message(_notice!, isError: false),
                  const SizedBox(height: 20),
                  _navigation(),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    if (_dashboard == null && _error == null)
                      const _EmptyMessage('Dashboard data is unavailable.'),
                    if (_tab == 'Overview') _overview(),
                    if (_tab == 'Orders') _ordersSection(),
                    if (_tab == 'Stock maintenance') _inventorySection(),
                    if (_tab == 'Upload catalog') _catalogSection(),
                    if (_tab == 'Offers') _offersSection(),
                    if (_tab == 'Customers') _customersSection(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final heading = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Eyebrow('Avora · operations'),
              const Text(
                'Admin desk',
                style: TextStyle(fontSize: 44, height: 1.05),
              ),
              const SizedBox(height: 8),
              const Text(
                'Live data · refreshes every 15 seconds',
                style: TextStyle(color: _muted, fontSize: 14),
              ),
            ],
          );
          final storeButton = TextButton.icon(
            onPressed: () async {
              final uri = Uri.tryParse(_storefrontUrl);
              if (uri == null ||
                  !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                if (mounted) {
                  setState(() => _error = 'Could not open the storefront link.');
                }
              }
            },
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('VIEW STOREFRONT'),
            style: TextButton.styleFrom(foregroundColor: _accent),
          );
          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [heading, const SizedBox(height: 12), storeButton],
            );
          }
          return Row(
            children: [
              Expanded(child: heading),
              const SizedBox(width: 16),
              storeButton,
            ],
          );
        },
      ),
    );
  }

  Widget _navigation() {
    const tabs = [
      'Overview',
      'Orders',
      'Stock maintenance',
      'Upload catalog',
      'Offers',
      'Customers',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Wrap(
        spacing: 9,
        runSpacing: 8,
        children: [
          for (final tab in tabs)
            ChoiceChip(
              label: Text(tab.toUpperCase()),
              selected: _tab == tab,
              onSelected: (_) => setState(() => _tab = tab),
              labelStyle: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: _tab == tab ? Colors.white : _ink,
              ),
              selectedColor: _ink,
              backgroundColor: const Color(0xFFFFFDFA),
              shape: const RoundedRectangleBorder(
                side: BorderSide(color: _line),
                borderRadius: BorderRadius.zero,
              ),
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            ),
        ],
      ),
    );
  }

  Widget _overview() {
    final dashboard = _dashboard;
    if (dashboard == null) return const SizedBox.shrink();
    final metrics = [
      ('Revenue', _currency.format(_number(dashboard['revenue']) ?? 0)),
      ('Orders', _string(dashboard['orders'] ?? 0)),
      ('Customers', _string(dashboard['customers'] ?? 0)),
      ('Products', _string(dashboard['products'] ?? 0)),
    ];
    final statuses = _map(dashboard['statuses']);
    final lowStock = _products
        .where((product) => (_number(product['stock']) ?? 0) <= 5)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth < 440 ? 2 : 4;
            final width =
                (constraints.maxWidth - 14 * (columns - 1)) / columns;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                for (final (label, value) in metrics)
                  SizedBox(
                    width: width,
                    child: _Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Eyebrow(label),
                          const SizedBox(height: 18),
                          Text(value, style: const TextStyle(fontSize: 30)),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          final sales = (dashboard['sales'] as List? ?? const []).whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
          final topProducts = (dashboard['topProducts'] as List? ?? const []).whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
          final salesPanel = _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _SectionTitle('Revenue trend · last 30 days'), const SizedBox(height: 18), if (sales.isEmpty) const SizedBox(height: 160, child: Center(child: Text('No sales data yet.'))) else SizedBox(height: 190, child: _RevenueChart(sales: sales))]));
          final productPanel = _Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _SectionTitle('Top products by units sold'), const SizedBox(height: 8), if (topProducts.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No product sales yet.')) else for (final item in topProducts.take(6)) _TopProductRow(name: _string(item['name']), quantity: _number(item['quantity'])?.toInt() ?? 0, maximum: topProducts.map((row) => _number(row['quantity'])?.toInt() ?? 0).fold<int>(1, (a, b) => a > b ? a : b))]));
          if (constraints.maxWidth < 760) return Column(children: [salesPanel, const SizedBox(height: 14), productPanel]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 3, child: salesPanel), const SizedBox(width: 14), Expanded(flex: 2, child: productPanel)]);
        }),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 700;
            final statusCard = _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionTitle('Order status'),
                  for (final status in _statuses)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _StatusBadge(status),
                          Text(_string(statuses[status] ?? 0)),
                        ],
                      ),
                    ),
                ],
              ),
            );
            final stockCard = _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _SectionTitle('Low stock alerts'),
                  if (lowStock.isEmpty)
                    const Text(
                      'All products have more than 5 units.',
                      style: TextStyle(color: _muted),
                    )
                  else
                    for (final product in lowStock)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text(_string(product['name']))),
                            Text(
                              '${_string(product['stock'] ?? 0)} left',
                              style: const TextStyle(
                                color: Color(0xFFA53D2D),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            );
            if (stacked) {
              return Column(
                children: [
                  statusCard,
                  const SizedBox(height: 16),
                  stockCard,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: statusCard),
                const SizedBox(width: 16),
                Expanded(child: stockCard),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _ordersSection() {
    final orders = _filteredOrders;
    return _Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _Eyebrow('Fulfilment'),
                    const _SectionTitle('Orders'),
                    const SizedBox(height: 5),
                    Text(
                      '${orders.length} of ${_orders.length} shown',
                      style: const TextStyle(color: _muted, fontSize: 13),
                    ),
                  ],
                );
                final export = OutlinedButton.icon(
                  onPressed: _exportOrders,
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('DOWNLOAD EXCEL'),
                );
                if (constraints.maxWidth < 480) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [heading, const SizedBox(height: 12), export],
                  );
                }
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [heading, export],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: _orderFilters(),
          ),
          if (_orders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No orders yet.', style: TextStyle(color: _muted)),
            )
          else if (orders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No orders match these filters.',
                style: TextStyle(color: _muted),
              ),
            )
          else
            for (final order in orders) _orderCard(order),
        ],
      ),
    );
  }

  Widget _orderFilters() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 520
            ? 1
            : constraints.maxWidth < 850
            ? 2
            : 4;
        final gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: width,
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  labelText: 'CUSTOMER',
                  hintText: 'Name or email',
                ),
                onChanged: (value) => setState(() => _search = value),
              ),
            ),
            SizedBox(
              width: width,
              child: DropdownButtonFormField<String>(
                initialValue: _statusFilter,
                decoration: const InputDecoration(labelText: 'STATUS'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('All statuses')),
                  for (final status in _statuses)
                    DropdownMenuItem(value: status, child: Text(status)),
                ],
                onChanged: (value) =>
                    setState(() => _statusFilter = value ?? ''),
              ),
            ),
            SizedBox(
              width: width,
              child: _DateFilterButton(
                label: 'FROM',
                value: _fromDate,
                onPressed: () => _chooseDate(isFrom: true),
              ),
            ),
            SizedBox(
              width: width,
              child: _DateFilterButton(
                label: 'TO',
                value: _toDate,
                onPressed: () => _chooseDate(isFrom: false),
              ),
            ),
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _search = '';
                  _statusFilter = '';
                  _fromDate = null;
                  _toDate = null;
                });
              },
              child: const Text('CLEAR FILTERS'),
            ),
          ],
        );
      },
    );
  }

  Widget _orderCard(Map<String, dynamic> order) {
    final customer = _map(order['customer']);
    final location = _map(order['deliveryLocation']);
    final delivery =
    _string(location['formatted'] ?? customer['address'] ?? '—');
    final id = _string(order['id']);
    final status = _string(order['status'] ?? 'Processing');
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('#${id.length > 8 ? id.substring(id.length - 8) : id}'),
              const SizedBox(height: 5),
              Text(
                _formatDateTime(order['createdAt']),
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          );
          final buyer = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_string(customer['name'] ?? '—')),
              if (_string(customer['email']).isNotEmpty)
                Text(
                  _string(customer['email']),
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
            ],
          );
          final total = Text(_currency.format(_number(order['total']) ?? 0));
          final statusControl = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StatusBadge(status),
              const SizedBox(height: 8),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<String>(
                  initialValue: _statuses.contains(status)
                      ? status
                      : 'Processing',
                  isDense: true,
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  items: [
                    for (final option in _statuses)
                      DropdownMenuItem(value: option, child: Text(option)),
                  ],
                  onChanged: (value) {
                    if (value != null && value != status) {
                      _setOrderStatus(order, value);
                    }
                  },
                ),
              ),
            ],
          );
          if (constraints.maxWidth < 690) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [details, total, IconButton(tooltip: 'Delete order', onPressed: () => _deleteOrder(order), icon: const Icon(Icons.delete_outline))],
                ),
                const SizedBox(height: 12),
                buyer,
                const SizedBox(height: 8),
                Text(delivery, style: const TextStyle(color: _muted)),
                TextButton.icon(
                  onPressed: () => _editDeliveryLocation(order),
                  icon: const Icon(Icons.edit_location_alt_outlined, size: 16),
                  label: const Text('EDIT DELIVERY LOCATION'),
                ),
                const SizedBox(height: 12),
                statusControl,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: details),
              Expanded(flex: 2, child: buyer),
              Expanded(child: total),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(delivery),
                    TextButton.icon(
                      onPressed: () => _editDeliveryLocation(order),
                      icon: const Icon(
                        Icons.edit_location_alt_outlined,
                        size: 16,
                      ),
                      label: const Text('EDIT LOCATION'),
                    ),
                  ],
                ),
              ),
              Expanded(flex: 2, child: statusControl),
              IconButton(tooltip: 'Delete order', onPressed: () => _deleteOrder(order), icon: const Icon(Icons.delete_outline)),
            ],
          );
        },
      ),
    );
  }

  Widget _inventorySection() {
    return _Panel(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Eyebrow('Inventory'),
                    _SectionTitle('Stock maintenance'),
                  ],
                ),
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${_products.length} products', style: const TextStyle(color: _muted)),
                  FilledButton.icon(onPressed: () => _editProduct(), icon: const Icon(Icons.add, size: 16), label: const Text('ADD PRODUCT')),
                ]),
              ],
            ),
          ),
          if (_products.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No products in the catalog.',
                style: TextStyle(color: _muted),
              ),
            )
          else
            for (final product in _products) _inventoryCard(product),
        ],
      ),
    );
  }

  Widget _inventoryCard(Map<String, dynamic> product) {
    final id = _string(product['id']);
    final controller = _stockControllers.putIfAbsent(
      id,
          () => TextEditingController(text: _string(product['stock'] ?? 0)),
    );
    final priceController = _priceControllers.putIfAbsent(
      id,
      () => TextEditingController(text: _string(product['price'] ?? '')),
    );
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stock = _number(product['stock'])?.toInt() ?? 0;
          final editor = SizedBox(
            width: 125,
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'SET STOCK',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
              ),
            ),
          );
          final offerEditor = SizedBox(
            width: 150,
            child: TextField(
              controller: priceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'OFFER PRICE',
                prefixText: 'Rs. ',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
              ),
            ),
          );
          final savePrice = OutlinedButton(
            onPressed: () => _savePrice(product),
            style: OutlinedButton.styleFrom(
              foregroundColor: _ink,
              side: const BorderSide(color: _line),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
              ),
            ),
            child: const Text('SAVE OFFER'),
          );
          final save = FilledButton(
            onPressed: () => _saveStock(product),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
              ),
            ),
            child: const Text('SAVE STOCK'),
          );
          if (constraints.maxWidth < 820) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _string(product['name']),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  _string(product['category']),
                  style: const TextStyle(color: _muted, fontSize: 13),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _StockBadge(stock),
                    IconButton(tooltip: 'Edit product', onPressed: () => _editProduct(product), icon: const Icon(Icons.edit_outlined)),
                    IconButton(tooltip: 'Delete product', onPressed: () => _deleteProduct(product), icon: const Icon(Icons.delete_outline)),
                    editor,
                    save,
                    offerEditor,
                    savePrice,
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(flex: 2, child: Text(_string(product['name']))),
              Expanded(child: Text(_string(product['category']))),
              Expanded(child: _StockBadge(stock)),
              IconButton(tooltip: 'Edit product', onPressed: () => _editProduct(product), icon: const Icon(Icons.edit_outlined)),
              IconButton(tooltip: 'Delete product', onPressed: () => _deleteProduct(product), icon: const Icon(Icons.delete_outline)),
              editor,
              const SizedBox(width: 10),
              save,
              const SizedBox(width: 16),
              offerEditor,
              const SizedBox(width: 8),
              savePrice,
            ],
          );
        },
      ),
    );
  }

  Widget _catalogSection() {
    return _Panel(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Eyebrow('Catalog importer'),
          const _SectionTitle('Upload products'),
          const SizedBox(height: 12),
          const Text(
            'Upload a JSON file containing one product, an array of products, '
                'or an object with a products array.',
            style: TextStyle(color: _muted, height: 1.5),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _uploadCatalog,
            icon: const Icon(Icons.upload_file),
            label: const Text('CHOOSE CATALOG JSON'),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _offersSection() {
    return _Panel(padding: EdgeInsets.zero, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Padding(padding: const EdgeInsets.all(20), child: Row(children: [const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Eyebrow('Checkout rules'), _SectionTitle('Automatic offers')])), FilledButton.icon(onPressed: () => _editOffer(), icon: const Icon(Icons.add, size: 16), label: const Text('ADD RULE'))])), const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Checkout supports six rule IDs. Add rule lets you create a missing ID or replace the description and active state of an existing rule.', style: TextStyle(color: _muted, height: 1.5))), const SizedBox(height: 12), if (_offers.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No variant offers found. Add a rule to configure the catalog.')) else for (final offer in _offers) Container(decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))), padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14), child: Row(children: [SizedBox(width: 80, child: Text('Rule ${_string(offer['id'])}', style: const TextStyle(fontWeight: FontWeight.w700))), Expanded(child: Text(_string(offer['description']))), const SizedBox(width: 12), _StatusBadge(offer['active'] == true ? 'Active' : 'Cancelled'), IconButton(tooltip: 'Edit rule', onPressed: () => _editOffer(offer), icon: const Icon(Icons.edit_outlined)), IconButton(tooltip: 'Remove rule', onPressed: () => _removeOffer(offer), icon: const Icon(Icons.delete_outline))]))]));
  }

  Widget _customersSection() {
    return _Panel(padding: EdgeInsets.zero, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Padding(padding: const EdgeInsets.all(20), child: Row(children: [const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Eyebrow('Accounts'), _SectionTitle('Customer details')])), Text('${_customers.length} accounts', style: const TextStyle(color: _muted))])), if (_customers.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No customer account details are available from the API.', style: TextStyle(color: _muted))) else for (final customer in _customers) Container(decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))), padding: const EdgeInsets.all(18), child: LayoutBuilder(builder: (context, constraints) { final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_string(customer['name']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)), const SizedBox(height: 4), Text(_string(customer['email']), style: const TextStyle(color: _muted)), const SizedBox(height: 7), Text('Account created · ${_formatDateTime(customer['createdAt'])}', style: const TextStyle(color: _muted, fontSize: 12)), Text('Last login · ${customer['lastLoginAt'] == null ? 'No recorded login' : _formatDateTime(customer['lastLoginAt'])}', style: const TextStyle(color: _muted, fontSize: 12))]); final totals = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [Text('${_string(customer['orderCount'] ?? 0)} orders', style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 5), Text(_currency.format(_number(customer['totalSpend']) ?? 0), style: const TextStyle(color: _accent, fontWeight: FontWeight.w700))]); return constraints.maxWidth < 520 ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [details, const SizedBox(height: 12), totals]) : Row(children: [Expanded(child: details), totals]); }))]));
  }

  Widget _message(String text, {required bool isError}) {
    final color = isError
        ? const Color(0xFF8D3024)
        : const Color(0xFF24653B);
    final background = isError
        ? const Color(0xFFFFF0ED)
        : const Color(0xFFEFF8F1);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(
            color: isError
                ? const Color(0xFFE5B7B0)
                : const Color(0xFFB6D6C1),
          ),
        ),
        child: Row(
          children: [
            Expanded(child: Text(text, style: TextStyle(color: color))),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: () => setState(() {
                if (isError) {
                  _error = null;
                } else {
                  _notice = null;
                }
              }),
              icon: Icon(Icons.close, color: color, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopProductRow extends StatelessWidget {
  const _TopProductRow({required this.name, required this.quantity, required this.maximum});
  final String name;
  final int quantity;
  final int maximum;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis)), Text('$quantity')]), const SizedBox(height: 5), LinearProgressIndicator(value: quantity / maximum, minHeight: 5, color: _accent, backgroundColor: _line)]));
}

class _RevenueChart extends StatelessWidget {
  const _RevenueChart({required this.sales});
  final List<Map<String, dynamic>> sales;
  @override
  Widget build(BuildContext context) {
    final rows = sales.length > 14 ? sales.sublist(sales.length - 14) : sales;
    final maxValue = rows.map((row) => (_number(row['revenue']) ?? 0).toDouble()).fold<double>(0, (a, b) => a > b ? a : b);
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [for (var i = 0; i < rows.length; i++) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [Expanded(child: Align(alignment: Alignment.bottomCenter, child: FractionallySizedBox(heightFactor: maxValue == 0 ? 0 : ((_number(rows[i]['revenue']) ?? 0) / maxValue).clamp(.04, 1), widthFactor: .72, child: DecoratedBox(decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(2)))))), const SizedBox(height: 7), Text(i == 0 || i == rows.length - 1 ? _string(rows[i]['date']).substring(5) : '', style: const TextStyle(fontSize: 9, color: _muted))])))]);
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(20)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(padding: padding, child: child),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: _accent,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          fontFamily: 'Arial',
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(fontSize: 25));
  }
}

class _EmptyMessage extends StatelessWidget {
  const _EmptyMessage(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Text(text, style: const TextStyle(color: _muted)),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);

  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = switch (status.toLowerCase()) {
      'packed' => (const Color(0xFFE9E1FF), const Color(0xFF5B3B9B)),
      'shipped' => (const Color(0xFFDCEcff), const Color(0xFF245C99)),
      'delivered' => (const Color(0xFFDFF3E5), const Color(0xFF24653B)),
      'cancelled' => (const Color(0xFFFBE1DF), const Color(0xFF99372E)),
      _ => (const Color(0xFFFFF0CB), const Color(0xFF895B00)),
    };
    return Container(
      decoration: BoxDecoration(
        color: colors.$1,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text(
        status.isEmpty ? 'Processing' : status,
        style: TextStyle(
          color: colors.$2,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          fontFamily: 'Arial',
        ),
      ),
    );
  }
}

class _StockBadge extends StatelessWidget {
  const _StockBadge(this.stock);

  final int stock;

  @override
  Widget build(BuildContext context) {
    final colors = stock == 0
        ? (const Color(0xFFFBE1DF), const Color(0xFF99372E))
        : stock <= 5
        ? (const Color(0xFFFFF0CB), const Color(0xFF895B00))
        : (const Color(0xFFDFF3E5), const Color(0xFF24653B));
    return Container(
      decoration: BoxDecoration(
        color: colors.$1,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text(
        '$stock units',
        style: TextStyle(
          color: colors.$2,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          fontFamily: 'Arial',
        ),
      ),
    );
  }
}

class _DateFilterButton extends StatelessWidget {
  const _DateFilterButton({
    required this.label,
    required this.value,
    required this.onPressed,
  });

  final String label;
  final DateTime? value;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        foregroundColor: _ink,
        side: const BorderSide(color: _line),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      child: Text(
        '$label  ${value == null ? 'Any date' : _dateKey(value!)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const {};
}

String _string(dynamic value) => value?.toString() ?? '';

num? _number(dynamic value) {
  if (value is num) return value;
  return num.tryParse(_string(value));
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';

DateTime _day(DateTime date) => DateTime.utc(date.year, date.month, date.day);

String _formatDateTime(dynamic value) {
  final parsed = DateTime.tryParse(_string(value));
  if (parsed == null) return '';
  return DateFormat('y-MM-dd HH:mm').format(parsed.toLocal());
}

String _errorMessage(Object error) {
  if (error is AdminApiException) return error.message;
  if (error is FormatException) return error.message;
  return error.toString().replaceFirst('Exception: ', '');
}

