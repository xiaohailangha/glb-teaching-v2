/// Only explicitly marked fixed feedback/IPA can survive a course handoff.
/// Lesson speech and nickname recordings never enter this bounded cache.
class StepSharedMediaPool<T> {
  StepSharedMediaPool({
    this.maximumBytes = 12 * 1024 * 1024,
    this.maximumEntries,
  });
  final int maximumBytes;
  final int? maximumEntries;
  final _entries = <String, (T, int)>{};
  int bytes = 0;
  int get length => _entries.length;
  T? get(String hash) {
    final entry = _entries.remove(hash);
    if (entry == null) return null;
    _entries[hash] = entry;
    return entry.$1;
  }

  void put(String hash, T buffer, int size) {
    if (size <= 0 || size > maximumBytes) return;
    final old = _entries.remove(hash);
    if (old != null) bytes -= old.$2;
    while (_entries.isNotEmpty &&
        (bytes + size > maximumBytes ||
            (maximumEntries != null && _entries.length >= maximumEntries!))) {
      final removed = _entries.remove(_entries.keys.first)!;
      bytes -= removed.$2;
    }
    _entries[hash] = (buffer, size);
    bytes += size;
  }

  void clear() {
    _entries.clear();
    bytes = 0;
  }
}
