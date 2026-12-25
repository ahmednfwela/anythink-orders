import 'package:material_ui/material_ui.dart';

import '../anythink/client.dart';
import '../anythink/errors.dart';
import '../orders/order.dart';
import 'new_order_dialog.dart';

class OrdersPage extends StatefulWidget {
  const OrdersPage({required this.client, super.key});

  final AnythinkClient client;

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> {
  List<Order> _orders = const [];
  int _page = 0;
  int _total = 0;
  bool _hasMore = true;
  bool _loading = false;
  int _lastLoad = 0;
  String? _error;
  int _failedPage = 1;

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  Future<void> _load(int page) async {
    if (_loading && page > 1) return;
    // Page 1 replaces a load that is still running, so a new order shows up.
    final load = ++_lastLoad;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.client.list(
        'orders',
        Order.fromJson,
        page: page,
        descending: true,
      );
      if (!mounted || load != _lastLoad) return;
      setState(() {
        _orders = [if (page > 1) ..._orders, ...result.items];
        _page = result.page;
        _total = result.totalItems;
        _hasMore = result.hasNextPage;
      });
    } on AnythinkSignedOut {
      // The session listener in main.dart shows the sign-in page.
    } on AnythinkException catch (error) {
      if (!mounted || load != _lastLoad) return;
      setState(() {
        _error = error.message;
        _failedPage = page;
      });
    } finally {
      if (mounted && load == _lastLoad) setState(() => _loading = false);
    }
  }

  Future<void> _addOrder() async {
    await showDialog<void>(
      context: context,
      builder: (_) => NewOrderDialog(client: widget.client),
    );
    // After Cancel too: a save that got no answer may have worked.
    if (mounted) await _load(1);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_page == 0 ? 'My orders' : 'My orders ($_total)'),
      actions: [
        IconButton(
          tooltip: 'Sign out',
          onPressed: widget.client.signOut,
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _addOrder,
      icon: const Icon(Icons.add),
      label: const Text('New order'),
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(1),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          for (final order in _orders) _OrderTile(order),
          if (_error case final error?)
            ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(error),
              trailing: TextButton(
                onPressed: () => _load(_failedPage),
                child: const Text('Retry'),
              ),
            )
          else if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_orders.isEmpty && _page > 0)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: Text('No orders yet.')),
            )
          else if (_hasMore && _page > 0)
            TextButton(
              onPressed: () => _load(_page + 1),
              child: const Text('Load more'),
            ),
        ],
      ),
    ),
  );
}

class _OrderTile extends StatelessWidget {
  const _OrderTile(this.order);

  final Order order;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(order.item ?? 'No item'),
    subtitle: Text(
      [
        order.reference,
        if (order.quantity case final quantity?) 'Quantity $quantity',
        order.status,
      ].join(' · '),
    ),
    trailing: Text(
      order.total?.toStringAsFixed(2) ?? '',
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );
}
