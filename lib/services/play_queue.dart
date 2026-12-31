import 'dart:math';

enum Repeat { off, all, one }

/// Tracks playing order. Holds positions only, so it is easy to test.
class PlayQueue {
  int index = -1;
  bool shuffle = false;
  Repeat repeat = Repeat.off;
  int _length = 0;
  List<int> _order = [];

  void start(int length, int first) {
    _length = length;
    index = first;
    _reorder();
  }

  /// Adds [count] tracks after the existing ones, keeping the current order.
  void extend(int count) {
    final added = List.generate(count, (i) => _length + i);
    if (shuffle) added.shuffle(Random());
    _order.addAll(added);
    _length += count;
  }

  /// Adds one track, to be played right after the current one.
  void insertNext() {
    extend(1);
    final added = _length - 1;
    _order.remove(added);
    _order.insert(_order.indexOf(index) + 1, added);
  }

  /// Forgets the track at [position], which must not be the current one.
  void removeAt(int position) {
    if (position == index || position < 0 || position >= _length) return;
    int moved(int i) => i > position ? i - 1 : i;
    _order = [for (final i in _order) if (i != position) moved(i)];
    index = moved(index);
    _length--;
  }

  /// Positions still to be played, in playing order.
  List<int> get upcoming => _length == 0 ? [] : _order.sublist(_order.indexOf(index) + 1);

  void toggleShuffle() {
    shuffle = !shuffle;
    _reorder();
  }

  void cycleRepeat() => repeat = Repeat.values[(repeat.index + 1) % 3];

  void _reorder() {
    _order = List.generate(_length, (i) => i);
    if (shuffle && _length > 0) {
      _order.shuffle(Random());
      _order.remove(index);
      _order.insert(0, index);
    }
  }

  int? _step(int by) {
    if (_length == 0) return null;
    final at = _order.indexOf(index) + by;
    if (at >= 0 && at < _length) return _order[at];
    return repeat == Repeat.all ? _order[at % _length] : null;
  }

  int? get next => _step(1);
  int? get previous => _step(-1);
  int? get afterEnd => repeat == Repeat.one ? index : next;
}
