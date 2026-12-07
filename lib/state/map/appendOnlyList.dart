import 'dart:collection';

/// Unveränderliche Liste, an die in amortisiert O(1) angehängt werden kann.
///
/// Statt bei jedem GPS-Update die komplette Punkteliste zu kopieren
/// (`[...alt, ...neu]`), teilen sich alle Versionen denselben Speicher. Jede
/// Version kennt nur ihre Länge und sieht dadurch genau ihren Stand, auch wenn
/// später weitere Punkte angehängt werden. Eine neue Version ist immer ein
/// neues Objekt, `identical`-Vergleiche (z. B. in `buildWhen`) funktionieren
/// also weiter.
class AppendOnlyList<T> extends ListBase<T> {
  AppendOnlyList._(this._store, this._length);

  /// Kopiert [items] einmalig in einen neuen, anhängbaren Speicher.
  factory AppendOnlyList.from(Iterable<T> items) {
    final store = List<T>.of(items, growable: true);
    return AppendOnlyList<T>._(store, store.length);
  }

  final List<T> _store;
  final int _length;

  @override
  int get length => _length;

  @override
  set length(int value) =>
      throw UnsupportedError('AppendOnlyList ist unveränderlich');

  @override
  T operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _store[index];
  }

  @override
  void operator []=(int index, T value) =>
      throw UnsupportedError('AppendOnlyList ist unveränderlich');

  /// Neue Version mit [items] am Ende. Diese Version bleibt unverändert.
  AppendOnlyList<T> appended(List<T> items) {
    if (items.isEmpty) return this;
    // Hat schon jemand auf diesen Stand aufgebaut (Verzweigung), wird kopiert.
    final store = _length == _store.length
        ? _store
        : List<T>.of(_store.sublist(0, _length), growable: true);
    store.addAll(items);
    return AppendOnlyList<T>._(store, store.length);
  }
}

/// Hängt [items] an [base] an. Beim ersten Aufruf wird [base] einmal kopiert,
/// danach ist jedes Anhängen O(Anzahl neuer Elemente).
List<T> appendTo<T>(List<T> base, List<T> items) {
  if (items.isEmpty) return base;
  final list = base is AppendOnlyList<T> ? base : AppendOnlyList<T>.from(base);
  return list.appended(items);
}

/// Sicht auf eine Liste ab einem Startindex, ohne Kopie.
class SublistView<T> extends ListBase<T> {
  SublistView._(this._base, this._start);

  final List<T> _base;
  final int _start;

  @override
  int get length => _base.length - _start;

  @override
  set length(int value) =>
      throw UnsupportedError('SublistView ist unveränderlich');

  @override
  T operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _base[_start + index];
  }

  @override
  void operator []=(int index, T value) =>
      throw UnsupportedError('SublistView ist unveränderlich');
}

/// Wie `list.skip(count).toList()`, aber in O(1) und ohne Kopie.
/// Die Basisliste darf danach nicht mehr verändert werden.
List<T> skipView<T>(List<T> list, int count) {
  if (count <= 0) return list;
  if (count >= list.length) return List<T>.empty();
  if (list is SublistView<T>) {
    return SublistView<T>._(list._base, list._start + count);
  }
  return SublistView<T>._(list, count);
}