import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dashboard_math.dart';
import 'login_page.dart';
import 'operation_id.dart';
import 'workflow_validation.dart';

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
    rpc: 'manage_suppliers',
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
  int _activityRangeDays = 7;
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
      final today = DateTime.now();
      final periodStart = DateTime(
        today.year,
        today.month,
        today.day,
      ).subtract(Duration(days: _activityRangeDays - 1));
      final tomorrow = DateTime(today.year, today.month, today.day + 1);
      var movements = _client
          .from('stock_movements')
          .select(
            'id,movement_type,quantity,created_at,products(name,sku),warehouses(name)',
          )
          .gte('created_at', periodStart.toIso8601String());
      movements = movements.lt('created_at', tomorrow.toIso8601String());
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
                'manage_suppliers' => () => _openSupplier(),
                _ => _openOperation,
              },
              icon: const Icon(Icons.add),
              label: Text(switch (_menu[_selected].rpc) {
                'create_request' => 'New request',
                'create_purchase_order' => 'New purchase order',
                'create_inventory_session' => 'Start inventory',
                'manage_suppliers' => 'New supplier',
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
                      'Stock movement · last $_activityRangeDays days',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    DropdownButton<int>(
                      value: _activityRangeDays,
                      items: const [7, 30, 90]
                          .map(
                            (days) => DropdownMenuItem(
                              value: days,
                              child: Text('Last $days days'),
                            ),
                          )
                          .toList(),
                      onChanged: (days) {
                        if (days == null) return;
                        setState(() {
                          _activityRangeDays = days;
                          _loading = true;
                        });
                        _refresh().whenComplete(() {
                          if (mounted) setState(() => _loading = false);
                        });
                      },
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
    final now = DateTime.now();
    final start = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: _activityRangeDays - 1));
    final byDay = groupMovementQuantities(
      _rows,
      startDate: start,
      rangeDays: _activityRangeDays,
    );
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
                  DateFormat('M/d').format(
                    start.add(
                      Duration(
                        days: x.toInt().clamp(0, 6) * _activityRangeDays ~/ 7,
                      ),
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
      'contact_name',
      'phone',
      'address',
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
    if (_menu[_selected].table == 'suppliers') {
      return IconButton(
        tooltip: 'Edit supplier',
        onPressed: () => _openSupplier(row),
        icon: const Icon(Icons.edit_outlined),
      );
    }
    if (_menu[_selected].table == 'profiles' &&
        _profile['role'] == 'manager' &&
        row['id'] != _client.auth.currentUser?.id) {
      return IconButton(
        tooltip: 'Manage staff role and warehouse access',
        onPressed: () => _manageStaff(row),
        icon: const Icon(Icons.manage_accounts_outlined),
      );
    }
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

  Future<void> _openSupplier([Map<String, dynamic>? supplier]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => SupplierDialog(supplier: supplier),
    );
    if (result == null) return;
    try {
      final id = supplier?['id'];
      if (id == null) {
        await _client.from('suppliers').insert(result);
      } else {
        await _client.from('suppliers').update(result).eq('id', id);
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Supplier not saved: ${_friendlyError(e)}')),
        );
      }
    }
  }

  Future<void> _manageStaff(Map<String, dynamic> profile) async {
    try {
      final access =
          (await _client
                  .from('warehouse_access')
                  .select('warehouse_id,can_operate')
                  .eq('user_id', profile['id']))
              .cast<Map<String, dynamic>>();
      if (!mounted) return;
      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => StaffAccessDialog(
          profile: profile,
          warehouses: _warehouses,
          access: access,
        ),
      );
      if (result == null) return;
      await _client.rpc(
        'manager_update_staff',
        params: {
          'p_user_id': profile['id'],
          'p_role': result['role'],
          'p_active': result['active'],
          'p_access': result['access'],
        },
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Staff changes not saved: ${_friendlyError(e)}'),
          ),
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
      await _client.rpc(
        'submit_inventory_counts',
        params: {
          'p_warehouse_id': result['warehouse_id'],
          'p_counts': result['counts'],
        },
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

class _PurchaseLineDraft {
  _PurchaseLineDraft(this.productId)
    : quantity = TextEditingController(text: '10'),
      unitCost = TextEditingController(text: '0');

  final String productId;
  final TextEditingController quantity;
  final TextEditingController unitCost;

  void dispose() {
    quantity.dispose();
    unitCost.dispose();
  }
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
  String? _candidateProduct;
  String? _supplier;
  String? _warehouse;
  final List<_PurchaseLineDraft> _lines = [];
  String? _error;

  void _addLine() {
    final id = _candidateProduct;
    if (id == null) {
      setState(() => _error = 'Choose a product before adding a line.');
      return;
    }
    if (_lines.any((line) => line.productId == id)) {
      setState(() => _error = 'That product is already in this order.');
      return;
    }
    setState(() {
      _lines.add(_PurchaseLineDraft(id));
      _error = null;
    });
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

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
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _candidateProduct,
                    decoration: const InputDecoration(labelText: 'Product'),
                    items: widget.products
                        .map(
                          (p) => DropdownMenuItem(
                            value: p['id'] as String,
                            child: Text(
                              '${p['sku']} · ${p['name']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _candidateProduct = v),
                  ),
                ),
                IconButton(
                  tooltip: 'Add order line',
                  onPressed: _addLine,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            for (final line in _lines)
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.products.firstWhere(
                                (p) => p['id'] == line.productId,
                              )['name']
                              as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(
                        width: 88,
                        child: TextField(
                          controller: line.quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(labelText: 'Qty'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: line.unitCost,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Cost ₸',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove line',
                        onPressed: () => setState(() {
                          _lines.remove(line);
                          line.dispose();
                        }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ),
              ),
            if (_lines.isEmpty)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Add at least one product line.'),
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
          if (_supplier == null ||
              _warehouse == null ||
              _lines.isEmpty ||
              _lines.any((line) {
                return parsePositiveFinite(line.quantity.text) == null ||
                    parseNonNegativeFinite(line.unitCost.text) == null;
              })) {
            setState(
              () => _error = 'Select a supplier and warehouse, add product lines, and enter positive quantities and valid costs.',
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
            'p_items': _lines
                .map(
                  (line) => {
                    'product_id': line.productId,
                    'quantity': parsePositiveFinite(line.quantity.text),
                    'unit_cost': parseNonNegativeFinite(line.unitCost.text),
                  },
                )
                .toList(),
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

class SupplierDialog extends StatefulWidget {
  const SupplierDialog({this.supplier, super.key});
  final Map<String, dynamic>? supplier;

  @override
  State<SupplierDialog> createState() => _SupplierDialogState();
}

class _SupplierDialogState extends State<SupplierDialog> {
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  String? _error;

  @override
  void initState() {
    super.initState();
    final supplier = widget.supplier ?? const <String, dynamic>{};
    _name = TextEditingController(text: '${supplier['name'] ?? ''}');
    _contact = TextEditingController(text: '${supplier['contact_name'] ?? ''}');
    _email = TextEditingController(text: '${supplier['email'] ?? ''}');
    _phone = TextEditingController(text: '${supplier['phone'] ?? ''}');
    _address = TextEditingController(text: '${supplier['address'] ?? ''}');
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _email.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.supplier == null ? 'New supplier' : 'Edit supplier'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Company name'),
            ),
            TextField(
              controller: _contact,
              decoration: const InputDecoration(labelText: 'Contact person'),
            ),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            TextField(
              controller: _address,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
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
          final name = _name.text.trim();
          final contact = _contact.text.trim();
          final email = _email.text.trim();
          final phone = _phone.text.trim();
          final address = _address.text.trim();
          if (!isValidSupplierDraft(
            name: name,
            contact: contact,
            email: email,
            phone: phone,
            address: address,
          )) {
            setState(
              () => _error = 'Enter the company, contact, valid email, phone, and address.',
            );
            return;
          }
          Navigator.pop(context, {
            'name': name,
            'contact_name': contact,
            'email': email,
            'phone': phone,
            'address': address,
          });
        },
        child: Text(
          widget.supplier == null ? 'Create supplier' : 'Save changes',
        ),
      ),
    ],
  );
}

class StaffAccessDialog extends StatefulWidget {
  const StaffAccessDialog({
    required this.profile,
    required this.warehouses,
    required this.access,
    super.key,
  });

  final Map<String, dynamic> profile;
  final List<Map<String, dynamic>> warehouses;
  final List<Map<String, dynamic>> access;

  @override
  State<StaffAccessDialog> createState() => _StaffAccessDialogState();
}

class _StaffAccessDialogState extends State<StaffAccessDialog> {
  late String _role;
  late bool _active;
  late final Map<String, bool> _assigned;
  late final Map<String, bool> _canOperate;

  @override
  void initState() {
    super.initState();
    _role = '${widget.profile['role'] ?? 'employee'}';
    _active = widget.profile['active'] as bool? ?? true;
    _assigned = {
      for (final warehouse in widget.warehouses)
        warehouse['id'] as String: false,
    };
    _canOperate = {
      for (final warehouse in widget.warehouses)
        warehouse['id'] as String: false,
    };
    for (final grant in widget.access) {
      final id = grant['warehouse_id'] as String;
      _assigned[id] = true;
      _canOperate[id] = grant['can_operate'] as bool? ?? false;
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Manage ${widget.profile['display_name'] ?? 'staff member'}'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: const [
                DropdownMenuItem(value: 'manager', child: Text('Manager')),
                DropdownMenuItem(
                  value: 'warehouse_keeper',
                  child: Text('Warehouse keeper'),
                ),
                DropdownMenuItem(
                  value: 'procurement',
                  child: Text('Procurement'),
                ),
                DropdownMenuItem(value: 'employee', child: Text('Employee')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _role = value);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Account active'),
              value: _active,
              onChanged: (value) => setState(() => _active = value),
            ),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Warehouse access'),
            ),
            for (final warehouse in widget.warehouses)
              Card(
                child: Column(
                  children: [
                    CheckboxListTile(
                      title: Text(warehouse['name'] as String),
                      subtitle: const Text(
                        'Allow viewing stock in this warehouse',
                      ),
                      value: _assigned[warehouse['id'] as String],
                      onChanged: (value) => setState(() {
                        final id = warehouse['id'] as String;
                        _assigned[id] = value ?? false;
                        if (!(_assigned[id] ?? false)) _canOperate[id] = false;
                      }),
                    ),
                    if (_assigned[warehouse['id'] as String] == true)
                      CheckboxListTile(
                        title: const Text('Allow stock operations'),
                        value: _canOperate[warehouse['id'] as String],
                        onChanged: (value) => setState(
                          () => _canOperate[warehouse['id'] as String] =
                              value ?? false,
                        ),
                      ),
                  ],
                ),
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
        onPressed: () => Navigator.pop(context, {
          'role': _role,
          'active': _active,
          'access': [
            for (final warehouse in widget.warehouses)
              if (_assigned[warehouse['id'] as String] == true)
                {
                  'warehouse_id': warehouse['id'],
                  'can_operate': _canOperate[warehouse['id'] as String] == true,
                },
          ],
        }),
        child: const Text('Save access'),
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
  String? _warehouse;
  String? _candidateProduct;
  final List<({String productId, TextEditingController count})> _lines = [];
  String? _error;

  void _addProduct() {
    final id = _candidateProduct;
    if (id == null) {
      setState(
        () => _error = 'Choose a product before adding it to the count.',
      );
      return;
    }
    if (!hasUniqueIds([..._lines.map((line) => line.productId), id])) {
      setState(() => _error = 'That product is already in this count.');
      return;
    }
    setState(() {
      _lines.add((productId: id, count: TextEditingController(text: '0')));
      _error = null;
    });
  }

  @override
  void dispose() {
    for (final line in _lines) {
      line.count.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Inventory count'),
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
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _candidateProduct,
                  decoration: const InputDecoration(labelText: 'Product'),
                  items: widget.products
                      .map(
                        (p) => DropdownMenuItem(
                          value: p['id'] as String,
                          child: Text(
                            '${p['sku']} · ${p['name']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _candidateProduct = v),
                ),
              ),
              IconButton(
                tooltip: 'Add product',
                onPressed: _addProduct,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
          for (final line in _lines)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                widget.products.firstWhere(
                      (p) => p['id'] == line.productId,
                    )['name']
                    as String,
              ),
              trailing: SizedBox(
                width: 140,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: line.count,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: 'Count'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove product',
                      onPressed: () => setState(() {
                        _lines.remove(line);
                        line.count.dispose();
                      }),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          if (_lines.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Add the products to count.'),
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
          final invalidCount = _lines.any(
            (line) => parseNonNegativeFinite(line.count.text) == null,
          );
          if (_warehouse == null || _lines.isEmpty || invalidCount) {
            setState(
              () => _error = 'Select a warehouse and product and enter a valid non-negative count.',
            );
            return;
          }
          Navigator.pop(context, {
            'warehouse_id': _warehouse,
            'counts': _lines
                .map(
                  (line) => {
                    'product_id': line.productId,
                    'counted_qty': parseNonNegativeFinite(line.count.text),
                  },
                )
                .toList(),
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
