import 'dart:collection';

/// Fixed-capacity in-memory ring buffer for rolling telemetry history.
///
/// Invalid or unavailable samples are preserved as-is (typically with null
/// values / non-valid statuses) so graphs represent them as gaps rather than
/// coercing them to zero.
class BoundedHistory<T> {
  BoundedHistory({required int maxSamples})
    : assert(maxSamples > 0, 'maxSamples must be positive'),
      _maxSamples = maxSamples;

  int _maxSamples;
  final Queue<T> _items = Queue<T>();

  int get maxSamples => _maxSamples;
  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  /// Adjusts buffer capacity in-place without discarding retained recent samples.
  void setMaxSamples(int newMax) {
    assert(newMax > 0, 'maxSamples must be positive');
    _maxSamples = newMax;
    while (_items.length > _maxSamples) {
      _items.removeFirst();
    }
  }

  void add(T item) {
    if (_items.length >= _maxSamples) {
      _items.removeFirst();
    }
    _items.addLast(item);
  }

  /// Drops leading entries matching [shouldRemove] (used for time-window
  /// trimming while keeping [_maxSamples] as an independent memory bound).
  void trimLeadingWhile(bool Function(T item) shouldRemove) {
    while (_items.isNotEmpty && shouldRemove(_items.first)) {
      _items.removeFirst();
    }
  }

  void clear() => _items.clear();

  List<T> toUnmodifiableList() => List<T>.unmodifiable(_items);
}
