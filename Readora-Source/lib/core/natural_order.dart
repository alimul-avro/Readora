/// Sorts names as people do, with "Chapter 2" before "Chapter 10".
int naturalOrder(String a, String b) {
  final parts = RegExp(r'\d+|\D+');
  final left = [for (final m in parts.allMatches(a.toLowerCase())) m[0]!];
  final right = [for (final m in parts.allMatches(b.toLowerCase())) m[0]!];
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]), y = BigInt.tryParse(right[i]);
    final order = x != null && y != null
        ? x.compareTo(y)
        : left[i].compareTo(right[i]);
    if (order != 0) return order;
  }
  final order = left.length.compareTo(right.length);
  return order != 0 ? order : a.compareTo(b);
}

/// The name without its numbers and its ending, which the parts of one book often share.
String nameWithoutNumbers(String name) => name
    .toLowerCase()
    .replaceFirst(RegExp(r'\.\w{1,5}$'), '')
    .replaceAll(RegExp(r'\d+'), '#');
