/// Chats that opt into paced texting, and the delay range for incoming texts.
/// Neither belongs to a conversation's transcript or a saved look.
class TextingPrefs {
  const TextingPrefs() : this._(800, 2000, const {});

  const TextingPrefs._(this.minMs, this.maxMs, this._enabledIds);

  static const limitMs = 10000;
  final int minMs;
  final int maxMs;
  final Set<String> _enabledIds;

  bool enabledFor(String id) => _enabledIds.contains(id);

  TextingPrefs withMode(String id, bool enabled) {
    if (id.isEmpty || enabledFor(id) == enabled) return this;
    final ids = {..._enabledIds};
    if (enabled) {
      ids.add(id);
    } else {
      ids.remove(id);
    }
    return TextingPrefs._(minMs, maxMs, ids);
  }

  TextingPrefs withRange(int firstMs, int secondMs) {
    final a = firstMs.clamp(0, limitMs);
    final b = secondMs.clamp(0, limitMs);
    final (low, high) = a <= b ? (a, b) : (b, a);
    if (minMs == low && maxMs == high) return this;
    return TextingPrefs._(low, high, _enabledIds);
  }

  TextingPrefs retainingChats(bool Function(String) keep) {
    final ids = _enabledIds.where(keep).toSet();
    return ids.length == _enabledIds.length
        ? this
        : TextingPrefs._(minMs, maxMs, ids);
  }

  Map<String, dynamic> toJson() => {
    'minMs': minMs,
    'maxMs': maxMs,
    'enabled': _enabledIds.toList(),
  };

  factory TextingPrefs.fromJson(Object? json) {
    const defaults = TextingPrefs();
    if (json is! Map) return defaults;
    final raw = json['enabled'];
    final ids = raw is List
        ? raw.whereType<String>().where((id) => id.isNotEmpty).toSet()
        : <String>{};
    final min = json['minMs'];
    final max = json['maxMs'];
    return TextingPrefs._(defaults.minMs, defaults.maxMs, ids).withRange(
      min is int ? min : defaults.minMs,
      max is int ? max : defaults.maxMs,
    );
  }
}
