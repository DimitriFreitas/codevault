import '../models/model_parsing.dart';

/// One page of a paginated backend listing.
///
/// The type of [items] is resolved by the caller through [itemFromJson], so
/// this model stays independent of `Project`, `Comment` or any other entity.
class PagedResult<T> {
  const PagedResult({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.hasMore,
  });

  final List<T> items;
  final int page;
  final int limit;
  final int total;
  final bool hasMore;

  /// Deserializes a `{items, page, limit, total, hasMore}` payload.
  ///
  /// Each element of `items` is converted with [itemFromJson]. Throws
  /// [DataParseException] when the payload does not match the expected shape.
  factory PagedResult.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic> json) itemFromJson,
  ) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const DataParseException('Campo "items" ausente ou inválido.');
    }

    final items = rawItems
        .map<T>((item) {
          if (item is Map<String, dynamic>) {
            return itemFromJson(item);
          }
          if (item is Map) {
            return itemFromJson(Map<String, dynamic>.from(item));
          }
          throw const DataParseException('Item inválido na lista "items".');
        })
        .toList(growable: false);

    return PagedResult<T>(
      items: items,
      page: _requireInt(json, 'page'),
      limit: _requireInt(json, 'limit'),
      total: _requireInt(json, 'total'),
      hasMore: _requireBool(json, 'hasMore'),
    );
  }

  static int _requireInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    throw DataParseException('Campo "$key" ausente ou inválido.');
  }

  static bool _requireBool(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is bool) {
      return value;
    }
    throw DataParseException('Campo "$key" ausente ou inválido.');
  }
}
