import 'package:flutter_test/flutter_test.dart';
import 'package:{{package}}/_core/utils/local_pagination.dart';

void main() {
  test('loads the items page by page', () {
    final pagination = LocalPagination<int>(items: <int>[1, 2, 3], itemsPerPage: 2);
    expect(pagination.items, <int>[1, 2]);
    expect(pagination.hasMore, isTrue);

    pagination.loadMore();

    expect(pagination.items, <int>[1, 2, 3]);
    expect(pagination.hasMore, isFalse);
  });

  group('resetAllItems', () {
    test('shows the first page of the new items', () {
      final pagination = LocalPagination<int>(items: <int>[1, 2, 3], itemsPerPage: 2)
        ..loadMore()
        ..resetAllItems(items: <int>[4, 5, 6]);

      expect(pagination.items, <int>[4, 5]);
      expect(pagination.totalItems, 3);
      expect(pagination.hasMore, isTrue);
    });

    test('without items shows none', () {
      final pagination = LocalPagination<int>(items: <int>[1])..resetAllItems();
      expect(pagination.items, isEmpty);
      expect(pagination.hasMore, isFalse);
    });

    test('leaves the lists it was given alone', () {
      final first = List<int>.unmodifiable(<int>[1, 2]);
      final second = <int>[3];
      LocalPagination<int>(items: first)
        ..resetAllItems(items: second)
        ..resetAllItems(items: <int>[4]);
      expect(first, <int>[1, 2]);
      expect(second, <int>[3]);
    });

    test('takes the list it already has', () {
      final items = <int>[1, 2];
      final pagination = LocalPagination<int>(items: items);
      items.add(3);

      pagination.resetAllItems(items: items);

      expect(pagination.items, <int>[1, 2, 3]);
    });

    test('tells its listeners once', () {
      final pagination = LocalPagination<int>(items: <int>[1]);
      var calls = 0;
      pagination
        ..addListener(() => calls++)
        ..resetAllItems(items: <int>[2]);
      expect(calls, 1);
    });
  });
}
