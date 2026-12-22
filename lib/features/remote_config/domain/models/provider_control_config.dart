/// Live remote provider & scraper cluster configuration stored at
/// `app_config/provider_control` in Firebase RTDB.
class ProviderControlConfig {
  final Set<String> disabledProviders;
  final List<String> priorityOrder;
  final String primaryScraperUrlOverride;
  final String fallbackScraperUrlOverride;

  const ProviderControlConfig({
    this.disabledProviders = const {},
    this.priorityOrder = const [],
    this.primaryScraperUrlOverride = '',
    this.fallbackScraperUrlOverride = '',
  });

  static const ProviderControlConfig empty = ProviderControlConfig();

  bool isDisabled(String providerId) {
    final clean = normalizeProviderKey(providerId);
    return disabledProviders.contains(clean);
  }

  /// Normalizes `scraper:movy`, `vixsrc`, `Movy` into canonical lowercase key (`movy`, `vixsrc`).
  static String normalizeProviderKey(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.startsWith('scraper:')) {
      return lower.substring('scraper:'.length).trim();
    }
    return lower;
  }

  /// Applies kill-switch filtering and priority sorting to any list of items
  /// keyed by [keySelector].
  List<T> filterAndSort<T>(
    List<T> items,
    String Function(T item) keySelector,
  ) {
    final enabled = items
        .where((item) => !isDisabled(keySelector(item)))
        .toList();
    if (priorityOrder.isEmpty) return enabled;

    final rank = <String, int>{};
    for (int i = 0; i < priorityOrder.length; i++) {
      rank[normalizeProviderKey(priorityOrder[i])] = i;
    }

    final indexed = enabled.asMap().entries.toList();
    indexed.sort((a, b) {
      final rA = rank[normalizeProviderKey(keySelector(a.value))] ?? 10000;
      final rB = rank[normalizeProviderKey(keySelector(b.value))] ?? 10000;
      if (rA != rB) return rA.compareTo(rB);
      return a.key.compareTo(b.key);
    });
    return indexed.map((e) => e.value).toList();
  }

  static String _sanitizeHttpsUrl(dynamic raw) {
    final s = (raw ?? '').toString().trim().replaceAll(RegExp(r'/+$'), '');
    if (!s.startsWith('https://')) return '';
    return s;
  }

  static ProviderControlConfig fromRemoteJson(Map<dynamic, dynamic>? raw) {
    if (raw == null) return ProviderControlConfig.empty;

    final disabled = <String>{};
    final rawDisabled = raw['disabledProviders'];
    if (rawDisabled is List) {
      for (final item in rawDisabled) {
        final k = normalizeProviderKey(item.toString());
        if (k.isNotEmpty) disabled.add(k);
      }
    } else if (rawDisabled is Map) {
      for (final entry in rawDisabled.entries) {
        if (entry.value == true) {
          final k = normalizeProviderKey(entry.key.toString());
          if (k.isNotEmpty) disabled.add(k);
        }
      }
    }

    final order = <String>[];
    final rawOrder = raw['priorityOrder'];
    if (rawOrder is List) {
      for (final item in rawOrder) {
        final k = normalizeProviderKey(item.toString());
        if (k.isNotEmpty && !order.contains(k)) order.add(k);
      }
    }

    return ProviderControlConfig(
      disabledProviders: disabled,
      priorityOrder: order,
      primaryScraperUrlOverride: _sanitizeHttpsUrl(raw['primaryScraperUrl']),
      fallbackScraperUrlOverride: _sanitizeHttpsUrl(raw['fallbackScraperUrl']),
    );
  }
}
