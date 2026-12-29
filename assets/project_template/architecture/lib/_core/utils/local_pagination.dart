import 'package:flutter/foundation.dart';

/// Shows a list that is already loaded page by page.
class LocalPagination<T> with ChangeNotifier {
  LocalPagination({required List<T> items, this.itemsPerPage = 20})
    : _allItems = List<T>.of(items) {
    _loadNextPage();
  }

  /// A copy: the list of the caller stays its own.
  List<T> _allItems;
  final int itemsPerPage;

  final List<T> _currentItems = [];
  int _currentPage = 0;
  bool _hasMore = true;

  /// Get currently loaded items
  List<T> get items => _currentItems;

  /// Check if more items are available
  bool get hasMore => _hasMore;

  /// Get total number of items
  int get totalItems => _allItems.length;

  /// Get current loaded items count
  int get loadedItems => _currentItems.length;

  /// Load next page of items
  void loadMore() {
    if (!_hasMore) return;
    _loadNextPage();
  }

  /// Reset pagination to start
  void reset() {
    _currentItems.clear();
    _currentPage = 0;
    _hasMore = true;
    _loadNextPage();
  }

  /// Replaces every item with [items] (with none, removes them) and starts from the first page.
  void resetAllItems({List<T>? items}) {
    _allItems = <T>[...?items];
    reset();
  }

  void _loadNextPage() {
    final startIndex = _currentPage * itemsPerPage;
    final endIndex = startIndex + itemsPerPage;

    if (startIndex >= _allItems.length) {
      _hasMore = false;
      notifyListeners();
      return;
    }

    final nextItems = _allItems.sublist(
      startIndex,
      endIndex > _allItems.length ? _allItems.length : endIndex,
    );

    _currentItems.addAll(nextItems);
    _currentPage++;

    if (_currentItems.length >= _allItems.length) {
      _hasMore = false;
    }
    notifyListeners();
  }
}
