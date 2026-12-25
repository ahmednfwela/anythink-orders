class Order {
  const Order({
    required this.id,
    required this.reference,
    required this.item,
    required this.quantity,
    required this.total,
    required this.status,
    required this.createdAt,
  });

  /// `item` and `quantity` are required in the data model, but the API accepts
  /// a record without them, so they can still come back as null.
  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as int,
    reference: json['reference'] as String? ?? '',
    item: json['item'] as String?,
    quantity: (json['quantity'] as num?)?.toInt(),
    total: json['total'] as num?,
    status: json['status'] as String? ?? 'new',
    createdAt: DateTime.parse(json['created_at'] as String),
  );

  final int id;
  final String reference;
  final String? item;
  final int? quantity;
  final num? total;
  final String status;
  final DateTime createdAt;
}
