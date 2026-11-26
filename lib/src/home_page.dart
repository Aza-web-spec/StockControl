import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'login_page.dart';
import 'operation_id.dart';

import 'package:intl/intl.dart';

typedef MenuEntry = ({String title, IconData icon, String table, String? rpc});

const _managerMenu = <MenuEntry>[
  (
    title: 'Dashboard',
    icon: Icons.space_dashboard_outlined,
    table: 'dashboard',
    rpc: null,
  ),
  (
    title: 'Products & balances',
    icon: Icons.inventory_2_outlined,
    table: 'products',
    rpc: null,
  ),
  (
    title: 'Stock operations',
    icon: Icons.swap_horiz,
    table: 'stock_movements',
    rpc: 'perform_stock_operation',
  ),
  (
    title: 'Purchase orders',
    icon: Icons.shopping_cart_outlined,
    table: 'purchase_orders',
    rpc: null,
  ),
  (
    title: 'Purchase recommendations',
    icon: Icons.trending_up,
    table: 'recommendations',
    rpc: null,
  ),
  (
    title: 'Requests',
    icon: Icons.assignment_outlined,
    table: 'requests',
    rpc: null,
  ),
  (
    title: 'Inventory',
    icon: Icons.fact_check_outlined,
    table: 'inventory_sessions',
    rpc: null,
  ),
  (
    title: 'Suppliers',
    icon: Icons.local_shipping_outlined,
    table: 'suppliers',
    rpc: null,
  ),
  (
    title: 'Team & warehouses',
    icon: Icons.groups_outlined,
    table: 'profiles',
    rpc: null,
  ),
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _client = Supabase.instance.client;
  RealtimeChannel? _channel;
  List<Map<String, dynamic>> _warehouses = [];
  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic> _profile = {};
  Map<String, dynamic> _metrics = {};
  int _selected = 0;
  String? _warehouseId;
  bool _loading = true;
  bool _offline = false;
  String? _error;
  List<MenuEntry> _menu = _managerMenu;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uid = _client.auth.currentUser!.id;
      final results = await Future.wait([
        _client
            .from('profiles')
            .select('display_name,role')
            .eq('id', uid)
            .single(),
        _client.from('warehouses').select('id,name').order('name'),
      ]);
      _profile = Map<String, dynamic>.from(results[0] as Map);
      _warehouses = (results[1] as List).cast<Map<String, dynamic>>();
      final role = _profile['role'] as String? ?? 'employee';
      _menu = _menuFor(role);
      await _loadPage();
      _channel ??= _client.channel('stockcontrol-live')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_balances',
          callback: (_) => _refresh(),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'requests',
          callback: (_) => _refresh(),
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'stock_movements',
          callback: (_) => _refresh(),
        )
        ..subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) {
            _refresh();
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut ||
              status == RealtimeSubscribeStatus.closed) {
            if (mounted) setState(() => _offline = true);
          }
        });
    } catch (e) {
      _error = _friendlyError(e);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _offline = _error != null;
        });
      }
    }
  }

  List<MenuEntry> _menuFor(String role) => switch (role) {
    'warehouse_keeper' => [
      _managerMenu[1],
      _managerMenu[2],
      (
        title: 'Inventory',
        icon: Icons.fact_check_outlined,
        table: 'inventory_sessions',
        rpc: 'create_inventory_session',
      ),
      _managerMenu[5],
    ],
    'procurement' => [
      _managerMenu[1],
      (
        title: 'Purchase orders',
        icon: Icons.shopping_cart_outlined,
        table: 'purchase_orders',
        rpc: 'create_purchase_order',
      ),
      _managerMenu[4],
      _managerMenu[7],
    ],
    'employee' => [
      (
        title: 'My requests',
        icon: Icons.assignment_outlined,
        table: 'requests',
        rpc: 'create_request',
      ),
    ],
    _ => _managerMenu,
  };

  Future<void> _loadPage() async {
    final selected = _menu[_selected.clamp(0, _menu.length - 1)];
    if (selected.table == 'dashboard') {
      _metrics = Map<String, dynamic>.from(
        await _client.rpc(
          'dashboard_metrics',
          params: {'p_warehouse_id': _warehouseId},
        ) as Map,
      );
      var movements = _client
          .from('stock_movements')
          .select(
            'id,movement_type,quantity,created_at,products(name,sku),warehouses(name)',
          )
          .gte(
            'created_at',
            DateTime.now().subtract(const Duration(days: 7)).toIso8601String(),
          );
      if (_warehouseId != null) {
        movements = movements.eq('warehouse_id', _warehouseId!);
      }
      _rows = (await movements.order('created_at', ascending: false).limit(500))
          .cast<Map<String, dynamic>>();
    } else if (selected.table == 'products') {
      final baseQuery = _client
          .from('stock_balances')
          .select(
            'quantity,min_quantity,location,products(id,name,sku,barcode,unit,image_path,categories(name)),warehouses(id,name)',
          );
      final query = _warehouseId == null
          ? baseQuery.order('quantity')
          : baseQuery.eq('warehouse_id', _warehouseId!).order('quantity');
      _rows = (await query).cast<Map<String, dynamic>>();
    } else if (selected.table == 'recommendations') {
      _rows = (await _client.rpc(
        'purchase_recommendations',
        params: {'p_warehouse_id': _warehouseId},
      )).cast<Map<String, dynamic>>();
    } else {
      var query = _client
          .from(selected.table)
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      _rows = (await query).cast<Map<String, dynamic>>();
    }
    _error = null;
    _offline = false;
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    try {
      await _loadPage();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _friendlyError(e);
          _offline = true;
        });
      }
    }
  }

  String _friendlyError(Object e) => e is PostgrestException
      ? e.message
      : 'Unable to reach Supabase. Check your connection, then retry.';

  Future<void> _handleRequestAction(
    Map<String, dynamic> row,
    String action,
  ) async {
    try {
      if (action == 'issue') {
        await _client.rpc(
          'issue_request',
          params: {
            'p_request_id': row['id'],
            'p_operation_id': newOperationId(),
          },
        );
      } else {
        await _client.rpc(
          'review_request',
          params: {'p_request_id': row['id'], 'p_approve': action == 'approve'},
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Request action failed: ${_friendlyError(e)}'),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    if (_channel != null) _client.removeChannel(_channel!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 850;
    return Scaffold(
      appBar: AppBar(
        title: Text(_menu[_selected.clamp(0, _menu.length - 1)].title),
        actions: [
          if (_warehouses.isNotEmpty)
            SizedBox(
              width: 220,
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: _warehouseId,
                  hint: const Text('All warehouses'),
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All warehouses'),
                    ),
                    ..._warehouses.map(
                      (w) => DropdownMenuItem(
                        value: w['id'] as String,
                        child: Text(w['name'] as String),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _warehouseId = v;
                      _loading = true;
                    });
                    _refresh().whenComplete(
                      () => setState(() => _loading = false),
                    );
                  },
                ),
              ),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async {
              final navigator = Navigator.of(context);
              await _client.auth.signOut();
              if (mounted) {
                navigator.pushReplacement(
                  MaterialPageRoute<void>(builder: (_) => const LoginPage()),
                );
              }
            },
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  labelType: NavigationRailLabelType.all,
                  selectedIndex: _selected,
                  onDestinationSelected: (v) => _select(v),
                  destinations: [
                    for (final e in _menu)
                      NavigationRailDestination(
                        icon: Icon(e.icon),
                        label: Text(e.title),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _content()),
              ],
            )
          : _content(),
      bottomNavigationBar: wide ? null : _mobileNavigation(),
      floatingActionButton: _menu[_selected].rpc == null
          ? null
          : FloatingActionButton.extended(
              onPressed: switch (_menu[_selected].rpc) {
                'create_request' => _openRequest,
                'create_purchase_order' => _openPurchaseOrder,
                'create_inventory_session' => _openInventory,
                _ => _openOperation,
              },
              icon: const Icon(Icons.add),
              label: Text(switch (_menu[_selected].rpc) {
                'create_request' => 'New request',
                'create_purchase_order' => 'New purchase order',
                'create_inventory_session' => 'Start inventory',
                _ => 'New operation',
              }),
            ),
    );
  }

  Widget _mobileNavigation() {
    final hasMore = _menu.length > 5;
    final entries = hasMore ? _menu.take(4).toList() : _menu;
    final selected = _selected < entries.length ? _selected : entries.length;
    return NavigationBar(
      selectedIndex: selected,
      onDestinationSelected: (index) {
        if (hasMore && index == entries.length) {
          showModalBottomSheet<void>(
            context: context,
            builder: (sheetContext) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (var i = entries.length; i < _menu.length; i++)
                    ListTile(
                      leading: Icon(_menu[i].icon),
                      title: Text(_menu[i].title),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _select(i);
                      },
                    ),
                ],
              ),
            ),
          );
        } else {
          _select(index);
        }
      },
      destinations: [
        for (final entry in entries)
          NavigationDestination(icon: Icon(entry.icon), label: entry.title),
        if (hasMore)
          const NavigationDestination(
            icon: Icon(Icons.more_horiz),
            label: 'More',
          ),
      ],
    );
  }

  Future<void> _select(int index) async {
    setState(() {
      _selected = index;
      _loading = true;
      _error = null;
    });
    try {
      await _loadPage();
    } catch (e) {
      _error = _friendlyError(e);
      _offline = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _content() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_offline ? Icons.cloud_off : Icons.error_outline, size: 42),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _initialize,
                icon: const Icon(Icons.sync),
                label: const Text('Reconnect and sync'),
              ),
            ],
          ),
        ),
      );
    }
    if (_menu[_selected].table == 'dashboard') return _dashboard();
    if (_rows.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_outlined, size: 48),
            const SizedBox(height: 8),
            Text('No ${_menu[_selected].title.toLowerCase()} found'),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: const EdgeInsets.all(20),
        itemCount: _rows.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _dataCard(_rows[i]),
      ),
    );
  }

  Widget _dashboard() => LayoutBuilder(
    builder: (context, constraints) {
      final values = [
        (
          'Inventory value',
          _money(_metrics['inventory_value']),
          Icons.payments_outlined,
        ),
        (
          'Stock positions',
          '${_metrics['position_count'] ?? 0}',
          Icons.inventory_2_outlined,
        ),
        (
          'To purchase',
          '${_metrics['purchase_recommendations'] ?? 0}',
          Icons.shopping_cart_outlined,
        ),
        (
          'Out of stock',
          '${_metrics['out_of_stock'] ?? 0}',
          Icons.remove_shopping_cart_outlined,
        ),
      ];
      return RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Welcome, ${_profile['display_name'] ?? 'User'}',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text('Live inventory overview · ${_profile['role'] ?? ''}'),
            const SizedBox(height: 18),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: values
                  .map(
                    (v) => SizedBox(
                      width:
                          (constraints.maxWidth < 700
                                  ? (constraints.maxWidth - 12) / 2
                                  : (constraints.maxWidth - 36) / 4)
                              .clamp(140, 300),
                      child: _metric(v.$1, v.$2, v.$3),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Stock movement · last 7 days',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 20),
                    SizedBox(height: 210, child: _weekChart()),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Recent activity',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            ..._rows.map(_dataCard),
          ],
        ),
      );
    },
  );

  Widget _metric(String label, String value, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            value,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(label),
        ],
      ),
    ),
  );
  String _money(dynamic value) =>
      '${(double.tryParse('$value') ?? 0).toStringAsFixed(2)} ₸';

  Widget _weekChart() {
    final byDay = List<double>.filled(7, 0);
    for (final r in _rows) {
      final d = DateTime.tryParse('${r['created_at']}');
      if (d != null) {
        final daysAgo = DateTime.now().difference(d).inDays;
        if (daysAgo >= 0 && daysAgo < 7) {
          byDay[6 - daysAgo] += (double.tryParse('${r['quantity']}') ?? 0);
        }
      }
    }
    return BarChart(
      BarChartData(
        barGroups: [
          for (var i = 0; i < 7; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: byDay[i],
                  color: Theme.of(context).colorScheme.primary,
                  width: 18,
                  borderRadius: BorderRadius.circular(5),
                ),
              ],
            ),
        ],
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 40),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (x, _) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  DateFormat('E').format(
                    DateTime.now().subtract(
                      Duration(days: 6 - x.toInt().clamp(0, 6)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        borderData: FlBorderData(show: false),
        gridData: const FlGridData(show: true, drawVerticalLine: false),
      ),
    );
  }

  Widget _dataCard(Map<String, dynamic> row) {
    final product = row['products'];
    final warehouse = row['warehouses'];
    final title =
        (product is Map ? product['name'] : null) ??
        row['product_name'] ??
        row['display_name'] ??
        row['name'] ??
        row['request_number'] ??
        row['po_number'] ??
        row['movement_type'] ??
        row['status'] ??
        row['id'] ??
        'Record';
    final detail = <String>[];
    for (final key in [
      'sku',
      'quantity',
      'unit',
      'status',
      'created_at',
      'role',
      'barcode',
      'email',
    ]) {
      if (row[key] != null) detail.add('$key: ${row[key]}');
    }
    if (product is Map && product['sku'] != null) {
      detail.insert(0, 'SKU ${product['sku']}');
    }
    if (warehouse is Map && warehouse['name'] != null) {
      detail.add(warehouse['name'] as String);
    }
    return Card(
      child: ListTile(
        leading: _productAvatar(product),
        title: Text('$title'),
        subtitle: Text(
          detail.join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: _rowAction(row),
      ),
    );
  }

  Widget _rowAction(Map<String, dynamic> row) {
    if (_menu[_selected].table == 'requests' &&
        _profile['role'] != 'employee' &&
        (row['status'] == 'new' || row['status'] == 'approved')) {
      return PopupMenuButton<String>(
        onSelected: (action) => _handleRequestAction(row, action),
        itemBuilder: (_) => [
          if (row['status'] == 'new') ...[
            const PopupMenuItem(value: 'approve', child: Text('Approve')),
            const PopupMenuItem(value: 'reject', child: Text('Reject')),
          ],
          if (row['status'] == 'approved')
            const PopupMenuItem(value: 'issue', child: Text('Issue materials')),
        ],
      );
    }
    if (_menu[_selected].table == 'purchase_orders' &&
        (row['status'] == 'ordered' || row['status'] == 'partially_received')) {
      return IconButton(
        tooltip: 'Receive items',
        onPressed: () => _receivePurchaseOrder(row),
        icon: const Icon(Icons.move_to_inbox_outlined),
      );
    }
    if (_menu[_selected].table == 'inventory_sessions' &&
        _profile['role'] == 'manager' &&
        row['status'] == 'pending_approval') {
      return IconButton(
        tooltip: 'Approve inventory adjustments',
        onPressed: () => _approveInventory(row),
        icon: const Icon(Icons.check_circle_outline),
      );
    }
    return Text('${row['recommended_qty'] ?? row['quantity'] ?? ''}');
  }

  Widget _productAvatar(dynamic product) {
    final imagePath = product is Map ? product['image_path'] as String? : null;
    if (imagePath == null) {
      return CircleAvatar(child: Icon(_menu[_selected].icon));
    }
    return FutureBuilder<String>(
      future: _client.storage
          .from('product-images')
          .createSignedUrl(imagePath, 900),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return CircleAvatar(child: Icon(_menu[_selected].icon));
        }
        return CircleAvatar(
          child: ClipOval(
            child: SvgPicture.network(
              snapshot.data!,
              width: 42,
              height: 42,
              fit: BoxFit.cover,
              placeholderBuilder: (_) => Icon(_menu[_selected].icon),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openOperation() async {
    final products =
        (await _client
                .from('products')
                .select('id,name,sku,barcode')
                .eq('active', true)
                .order('name'))
            .cast<Map<String, dynamic>>();
    if (!mounted) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          OperationDialog(warehouses: _warehouses, products: products),
    );
    if (result == null) return;
    setState(() => _loading = true);
    String? uploadedPath;
    try {
      final bytes = result.remove('_attachment_bytes');
      if (bytes is Uint8List) {
        final operationId = result['p_operation_id'] as String;
        final name = (result.remove('_attachment_name') as String).replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'),
          '_',
        );
        uploadedPath = '$operationId/$name';
        final extension = name.split('.').last.toLowerCase();
        final mimeType = switch (extension) {
          'png' => 'image/png',
          'jpg' || 'jpeg' => 'image/jpeg',
          'webp' => 'image/webp',
          'gif' => 'image/gif',
          _ => 'application/octet-stream',
        };
        await _client.storage
            .from('receipts')
            .uploadBinary(
              uploadedPath,
              bytes,
              fileOptions: FileOptions(contentType: mimeType),
            );
      }
      result['p_attachment_path'] = uploadedPath;
      await _client.rpc('perform_stock_operation', params: result);
      await _refresh();
    } catch (e) {
      if (uploadedPath != null) {
        try {
          await _client.storage.from('receipts').remove([uploadedPath]);
        } catch (_) {
          // Keep the original RPC failure visible; the object path is operation-scoped.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Operation was not confirmed: ${_friendlyError(e)}'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openRequest() async {
    final products =
        (await _client
                .from('products')
                .select('id,name,sku,barcode')
                .eq('active', true)
                .order('name'))
            .cast<Map<String, dynamic>>();
    if (!mounted) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          RequestDialog(warehouses: _warehouses, products: products),
    );
    if (result == null) return;
    try {
      await _client.rpc('create_request', params: result);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Request not submitted: ${_friendlyError(e)}'),
          ),
        );
      }
    }
  }

  Future<void> _openPurchaseOrder() async {
    final results = await Future.wait([
      _client
          .from('products')
          .select('id,name,sku')
          .eq('active', true)
          .order('name'),
      _client.from('suppliers').select('id,name').order('name'),
    ]);
    if (!mounted) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => PurchaseOrderDialog(
        products: (results[0] as List).cast<Map<String, dynamic>>(),
        suppliers: (results[1] as List).cast<Map<String, dynamic>>(),
        warehouses: _warehouses,
      ),
    );
    if (result == null) return;
    try {
      await _client.rpc('create_purchase_order', params: result);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Order not created: ${_friendlyError(e)}')),
        );
      }
    }
  }

  Future<void> _openInventory() async {
    final products =
        (await _client
                .from('products')
                .select('id,name,sku')
                .eq('active', true)
                .order('name'))
            .cast<Map<String, dynamic>>();
    if (!mounted) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) =>
          InventoryCountDialog(products: products, warehouses: _warehouses),
    );
    if (result == null) return;
    try {
      final sessionId = await _client.rpc(
        'create_inventory_session',
        params: {
          'p_warehouse_id': result['warehouse_id'],
          'p_product_ids': [result['product_id']],
        },
      ) as String;
      await _client.rpc(
        'set_inventory_count',
        params: {
          'p_session_id': sessionId,
          'p_product_id': result['product_id'],
          'p_counted': result['counted_qty'],
        },
      );
      await _client.rpc(
        'submit_inventory',
        params: {'p_session_id': sessionId},
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Inventory submitted for manager approval.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Inventory not submitted: ${_friendlyError(e)}'),
          ),
        );
      }
    }
  }

  Future<void> _receivePurchaseOrder(Map<String, dynamic> order) async {
    final items =
        (await _client
                .from('purchase_items')
                .select(
                  'product_id,ordered_qty,received_qty,products(name,sku)',
                )
                .eq('purchase_order_id', order['id']))
            .cast<Map<String, dynamic>>();
    if (!mounted) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => ReceivePurchaseDialog(items: items),
    );
    if (result == null) return;
    try {
      await _client.rpc(
        'receive_purchase_item',
        params: {
          'p_purchase_order_id': order['id'],
          'p_product_id': result['product_id'],
          'p_quantity': result['quantity'],
          'p_operation_id': newOperationId(),
          'p_attachment_path': null,
        },
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Receipt not confirmed: ${_friendlyError(e)}'),
          ),
        );
      }
    }
  }

  Future<void> _approveInventory(Map<String, dynamic> session) async {
    try {
      await _client.rpc(
        'approve_inventory',
        params: {'p_session_id': session['id']},
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Inventory approval failed: ${_friendlyError(e)}'),
          ),
        );
      }
    }
  }
}

class OperationDialog extends StatefulWidget {
  const OperationDialog({
    required this.warehouses,
    required this.products,
    super.key,
  });
  final List<Map<String, dynamic>> warehouses;
  final List<Map<String, dynamic>> products;
  @override
  State<OperationDialog> createState() => _OperationDialogState();
}

class _OperationDialogState extends State<OperationDialog> {
  String? _productId;
  final _quantity = TextEditingController(text: '1');
  final _note = TextEditingController();
  String _type = 'receipt';
  String? _warehouse;
  String? _destination;
  String? _error;
  PlatformFile? _attachment;

  Future<void> _chooseAttachment() async {
    final selection = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (selection == null || !mounted) return;
    final file = selection.files.single;
    if (file.bytes == null) {
      setState(
        () => _error = 'This image could not be read. Choose another file.',
      );
      return;
    }
    setState(() {
      _attachment = file;
      _error = null;
    });
  }

  Future<void> _scanBarcode() async {
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.android) return;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const BarcodeScannerDialog(),
    );
    if (code == null || !mounted) return;
    final matches = widget.products.where(
      (p) => p['barcode'] == code || p['sku'] == code,
    );
    final product = matches.isEmpty ? null : matches.first;
    setState(() {
      _productId = product?['id'] as String?;
      _error = product == null
          ? 'Barcode $code is not in the catalogue. Select a product manually.'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New stock operation'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Operation'),
              items: const [
                DropdownMenuItem(value: 'receipt', child: Text('Receipt')),
                DropdownMenuItem(value: 'issue', child: Text('Issue')),
                DropdownMenuItem(value: 'write_off', child: Text('Write-off')),
                DropdownMenuItem(value: 'return', child: Text('Return')),
                DropdownMenuItem(value: 'transfer', child: Text('Transfer')),
              ],
              onChanged: (v) => setState(() => _type = v ?? 'receipt'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _productId,
              decoration: const InputDecoration(labelText: 'Product'),
              items: widget.products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p['id'] as String,
                      child: Text('${p['sku']} · ${p['name']}'),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _productId = v),
            ),
            if (kIsWeb || defaultTargetPlatform == TargetPlatform.android)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _scanBarcode,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Scan barcode'),
                ),
              ),
            TextField(
              controller: _quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Quantity'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _warehouse,
              decoration: const InputDecoration(labelText: 'Warehouse'),
              items: widget.warehouses
                  .map(
                    (w) => DropdownMenuItem(
                      value: w['id'] as String,
                      child: Text(w['name'] as String),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _warehouse = v),
            ),
            if (_type == 'transfer')
              DropdownButtonFormField<String>(
                initialValue: _destination,
                decoration: const InputDecoration(
                  labelText: 'Destination warehouse',
                ),
                items: widget.warehouses
                    .map(
                      (w) => DropdownMenuItem(
                        value: w['id'] as String,
                        child: Text(w['name'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _destination = v),
              ),
            TextField(
              controller: _note,
              decoration: InputDecoration(
                labelText: _type == 'write_off'
                    ? 'Required reason'
                    : 'Recipient / reason',
              ),
            ),
            if (_type == 'receipt')
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _chooseAttachment,
                  icon: const Icon(Icons.attach_file),
                  label: Text(
                    _attachment?.name ?? 'Attach receipt image (optional)',
                  ),
                ),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final q = double.tryParse(_quantity.text);
          if (_productId == null ||
              q == null ||
              q <= 0 ||
              _warehouse == null ||
              (_type == 'write_off' && _note.text.trim().isEmpty) ||
              (_type == 'transfer' &&
                  (_destination == null || _destination == _warehouse))) {
            setState(
              () => _error = 'Select a product, positive quantity, valid warehouse and required details.',
            );
            return;
          }
          Navigator.pop(context, {
            'p_operation_id': newOperationId(),
            'p_type': _type,
            'p_product_id': _productId,
            'p_quantity': q,
            'p_warehouse_id': _warehouse,
            'p_destination_warehouse_id': _type == 'transfer'
                ? _destination
                : null,
            'p_note': _note.text.trim().isEmpty ? null : _note.text.trim(),
            if (_type == 'receipt' && _attachment?.bytes != null) ...{
              '_attachment_bytes': _attachment!.bytes,
              '_attachment_name': _attachment!.name,
            },
          });
        },
        child: const Text('Submit'),
      ),
    ],
  );
}

class RequestDialog extends StatefulWidget {
  const RequestDialog({
    required this.warehouses,
    required this.products,
    super.key,
  });
  final List<Map<String, dynamic>> warehouses;
  final List<Map<String, dynamic>> products;
  @override
  State<RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<RequestDialog> {
  String? _product;
  String? _warehouse;
  final _quantity = TextEditingController(text: '1');
  final _note = TextEditingController();
  String? _error;

  Future<void> _scanBarcode() async {
    if (!kIsWeb && defaultTargetPlatform != TargetPlatform.android) return;
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const BarcodeScannerDialog(),
    );
    if (code == null || !mounted) return;
    final product = widget.products
        .where((p) => p['barcode'] == code || p['sku'] == code)
        .firstOrNull;
    setState(() {
      _product = product?['id'] as String?;
      _error = product == null
          ? 'Barcode $code is not in the catalogue. Select a product manually.'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Request materials'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _product,
            decoration: const InputDecoration(labelText: 'Product'),
            items: widget.products
                .map(
                  (p) => DropdownMenuItem(
                    value: p['id'] as String,
                    child: Text('${p['sku']} · ${p['name']}'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _product = v),
          ),
          if (kIsWeb || defaultTargetPlatform == TargetPlatform.android)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _scanBarcode,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan barcode'),
              ),
            ),
          DropdownButtonFormField<String>(
            initialValue: _warehouse,
            decoration: const InputDecoration(labelText: 'Warehouse'),
            items: widget.warehouses
                .map(
                  (w) => DropdownMenuItem(
                    value: w['id'] as String,
                    child: Text(w['name'] as String),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _warehouse = v),
          ),
          TextField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Quantity'),
          ),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Reason or project'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final quantity = double.tryParse(_quantity.text);
          if (_product == null ||
              _warehouse == null ||
              quantity == null ||
              quantity <= 0) {
            setState(
              () => _error = 'Choose a product and warehouse and enter a positive quantity.',
            );
            return;
          }
          Navigator.pop(context, {
            'p_request_number':
                'REQ-${newOperationId().substring(0, 8).toUpperCase()}',
            'p_warehouse_id': _warehouse,
            'p_note': _note.text.trim(),
            'p_items': [
              {'product_id': _product, 'quantity': quantity},
            ],
          });
        },
        child: const Text('Submit request'),
      ),
    ],
  );
}

class PurchaseOrderDialog extends StatefulWidget {
  const PurchaseOrderDialog({
    required this.products,
    required this.suppliers,
    required this.warehouses,
    super.key,
  });
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> suppliers;
  final List<Map<String, dynamic>> warehouses;
  @override
  State<PurchaseOrderDialog> createState() => _PurchaseOrderDialogState();
}

class _PurchaseOrderDialogState extends State<PurchaseOrderDialog> {
  String? _product;
  String? _supplier;
  String? _warehouse;
  final _quantity = TextEditingController(text: '10');
  final _unitCost = TextEditingController(text: '0');
  String? _error;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create purchase order'),
    content: SizedBox(
      width: 430,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _supplier,
              decoration: const InputDecoration(labelText: 'Supplier'),
              items: widget.suppliers
                  .map(
                    (s) => DropdownMenuItem(
                      value: s['id'] as String,
                      child: Text(s['name'] as String),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _supplier = v),
            ),
            DropdownButtonFormField<String>(
              initialValue: _warehouse,
              decoration: const InputDecoration(
                labelText: 'Receiving warehouse',
              ),
              items: widget.warehouses
                  .map(
                    (w) => DropdownMenuItem(
                      value: w['id'] as String,
                      child: Text(w['name'] as String),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _warehouse = v),
            ),
            DropdownButtonFormField<String>(
              initialValue: _product,
              decoration: const InputDecoration(labelText: 'Product'),
              items: widget.products
                  .map(
                    (p) => DropdownMenuItem(
                      value: p['id'] as String,
                      child: Text('${p['sku']} · ${p['name']}'),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _product = v),
            ),
            TextField(
              controller: _quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Quantity'),
            ),
            TextField(
              controller: _unitCost,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Unit cost (₸)'),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final quantity = double.tryParse(_quantity.text);
          final cost = double.tryParse(_unitCost.text);
          if (_supplier == null ||
              _warehouse == null ||
              _product == null ||
              quantity == null ||
              quantity <= 0 ||
              cost == null ||
              cost < 0) {
            setState(
              () => _error = 'Select supplier, warehouse and product; enter valid quantity and unit cost.',
            );
            return;
          }
          final delivery = DateTime.now().add(const Duration(days: 14));
          Navigator.pop(context, {
            'p_po_number':
                'PO-${newOperationId().substring(0, 8).toUpperCase()}',
            'p_supplier_id': _supplier,
            'p_warehouse_id': _warehouse,
            'p_expected_at':
                '${delivery.year.toString().padLeft(4, '0')}-${delivery.month.toString().padLeft(2, '0')}-${delivery.day.toString().padLeft(2, '0')}',
            'p_items': [
              {'product_id': _product, 'quantity': quantity, 'unit_cost': cost},
            ],
          });
        },
        child: const Text('Create order'),
      ),
    ],
  );
}

class ReceivePurchaseDialog extends StatefulWidget {
  const ReceivePurchaseDialog({required this.items, super.key});
  final List<Map<String, dynamic>> items;
  @override
  State<ReceivePurchaseDialog> createState() => _ReceivePurchaseDialogState();
}

class _ReceivePurchaseDialogState extends State<ReceivePurchaseDialog> {
  String? _product;
  final _quantity = TextEditingController(text: '1');
  String? _error;
  List<Map<String, dynamic>> get _openItems => widget.items
      .where(
        (i) =>
            (double.tryParse('${i['received_qty']}') ?? 0) <
            (double.tryParse('${i['ordered_qty']}') ?? 0),
      )
      .toList();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Receive purchase items'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _product,
            decoration: const InputDecoration(labelText: 'Order line'),
            items: _openItems.map((i) {
              final p = i['products'] as Map?;
              return DropdownMenuItem(
                value: i['product_id'] as String,
                child: Text(
                  '${p?['sku']} · ${p?['name']} (remaining ${double.parse('${i['ordered_qty']}') - double.parse('${i['received_qty']}')})',
                ),
              );
            }).toList(),
            onChanged: (v) => setState(() => _product = v),
          ),
          TextField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Quantity received'),
          ),
          if (_openItems.isEmpty)
            const Text('Every order line has been received.'),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _openItems.isEmpty
            ? null
            : () {
                final quantity = double.tryParse(_quantity.text);
                if (_product == null || quantity == null || quantity <= 0) {
                  setState(
                    () => _error =
                        'Choose an order line and enter a positive quantity.',
                  );
                  return;
                }
                Navigator.pop(context, {
                  'product_id': _product,
                  'quantity': quantity,
                });
              },
        child: const Text('Confirm receipt'),
      ),
    ],
  );
}

class InventoryCountDialog extends StatefulWidget {
  const InventoryCountDialog({
    required this.products,
    required this.warehouses,
    super.key,
  });
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> warehouses;
  @override
  State<InventoryCountDialog> createState() => _InventoryCountDialogState();
}

class _InventoryCountDialogState extends State<InventoryCountDialog> {
  String? _product;
  String? _warehouse;
  final _count = TextEditingController(text: '0');
  String? _error;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Count a product'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _warehouse,
            decoration: const InputDecoration(labelText: 'Warehouse'),
            items: widget.warehouses
                .map(
                  (w) => DropdownMenuItem(
                    value: w['id'] as String,
                    child: Text(w['name'] as String),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _warehouse = v),
          ),
          DropdownButtonFormField<String>(
            initialValue: _product,
            decoration: const InputDecoration(labelText: 'Product'),
            items: widget.products
                .map(
                  (p) => DropdownMenuItem(
                    value: p['id'] as String,
                    child: Text('${p['sku']} · ${p['name']}'),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _product = v),
          ),
          TextField(
            controller: _count,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Counted quantity'),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final value = double.tryParse(_count.text);
          if (_warehouse == null ||
              _product == null ||
              value == null ||
              value < 0 ||
              !value.isFinite) {
            setState(
              () => _error = 'Select a warehouse and product and enter a valid non-negative count.',
            );
            return;
          }
          Navigator.pop(context, {
            'warehouse_id': _warehouse,
            'product_id': _product,
            'counted_qty': value,
          });
        },
        child: const Text('Submit count'),
      ),
    ],
  );
}

class BarcodeScannerDialog extends StatelessWidget {
  const BarcodeScannerDialog({super.key});

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Scan product barcode'),
    content: SizedBox(
      width: 420,
      height: 320,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: MobileScanner(
          onDetect: (capture) {
            for (final barcode in capture.barcodes) {
              final value = barcode.rawValue;
              if (value != null && value.isNotEmpty) {
                Navigator.of(context).pop(value);
                return;
              }
            }
          },
          errorBuilder: (context, error) => const Center(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Camera unavailable. Close this window and select the product manually.',
              ),
            ),
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
