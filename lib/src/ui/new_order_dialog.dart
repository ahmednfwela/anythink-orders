import 'package:material_ui/material_ui.dart';

import '../anythink/client.dart';
import '../anythink/errors.dart';
import '../orders/order.dart';

class NewOrderDialog extends StatefulWidget {
  const NewOrderDialog({required this.client, super.key});

  final AnythinkClient client;

  @override
  State<NewOrderDialog> createState() => _NewOrderDialogState();
}

class _NewOrderDialogState extends State<NewOrderDialog> {
  final _form = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _item = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _total = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    _item.dispose();
    _quantity.dispose();
    _total.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final order = await widget.client.create('orders', {
        'reference': _reference.text.trim(),
        'item': _item.text.trim(),
        'quantity': int.parse(_quantity.text.trim()),
        'total': ?_parseAmount(_total.text),
      }, Order.fromJson);
      if (mounted) Navigator.pop(context, order);
    } on AnythinkSignedOut {
      if (mounted) Navigator.pop(context);
    } on AnythinkException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // Checked here because the API stores a bad or missing value as null.
  String? _required(String? value) =>
      (value ?? '').trim().isEmpty ? 'Required' : null;

  String? _wholeNumber(String? value) =>
      (int.tryParse((value ?? '').trim()) ?? 0) < 1
      ? 'Enter a whole number, 1 or more'
      : null;

  String? _amount(String? value) {
    final text = (value ?? '').trim();
    return text.isEmpty || _parseAmount(text) != null
        ? null
        : 'Enter an amount like 39.90';
  }

  /// Some keyboards only offer a comma. "1,234" is refused because it could mean
  /// two different amounts.
  static double? _parseAmount(String text) =>
      RegExp(r'^\d{1,9}([.,]\d{1,2})?$').hasMatch(text.trim())
      ? double.parse(text.trim().replaceFirst(',', '.'))
      : null;

  @override
  Widget build(BuildContext context) => PopScope(
    // Closing while saving would hide whether the order was created.
    canPop: !_busy,
    child: AlertDialog(
      title: const Text('New order'),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              TextFormField(
                controller: _reference,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Reference'),
                textInputAction: TextInputAction.next,
                validator: _required,
              ),
              TextFormField(
                controller: _item,
                decoration: const InputDecoration(labelText: 'Item'),
                textInputAction: TextInputAction.next,
                validator: _required,
              ),
              TextFormField(
                controller: _quantity,
                decoration: const InputDecoration(labelText: 'Quantity'),
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                validator: _wholeNumber,
              ),
              TextFormField(
                controller: _total,
                decoration: const InputDecoration(
                  labelText: 'Total (optional)',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onFieldSubmitted: (_) => _save(),
                validator: _amount,
              ),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving…' : 'Save'),
        ),
      ],
    ),
  );
}
