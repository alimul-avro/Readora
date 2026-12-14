import 'dart:convert';

class ReadingDestination {
  const ReadingDestination({
    required this.page,
    required this.x,
    required this.y,
    required this.zoom,
  });
  final int page;
  final double x;
  final double y;
  final double zoom;

  bool get isValid =>
      page >= 1 && x.isFinite && y.isFinite && zoom.isFinite && zoom > 0;

  Map<String, Object> toJson() => {'page': page, 'x': x, 'y': y, 'zoom': zoom};

  factory ReadingDestination.fromJson(Map<String, dynamic> value) =>
      ReadingDestination(
        page: (value['page'] as num).toInt(),
        x: (value['x'] as num).toDouble(),
        y: (value['y'] as num).toDouble(),
        zoom: (value['zoom'] as num).toDouble(),
      );

  static ReadingDestination? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final pageRaw = raw['page'];
    final xRaw = raw['x'];
    final yRaw = raw['y'];
    final zoomRaw = raw['zoom'];
    if (pageRaw is! num || xRaw is! num || yRaw is! num || zoomRaw is! num) {
      return null;
    }
    final dest = ReadingDestination(
      page: pageRaw.toInt(),
      x: xRaw.toDouble(),
      y: yRaw.toDouble(),
      zoom: zoomRaw.toDouble(),
    );
    return dest.isValid ? dest : null;
  }

  bool near(ReadingDestination other) =>
      page == other.page &&
      (x - other.x).abs() < 1 &&
      (y - other.y).abs() < 1 &&
      (zoom - other.zoom).abs() < .01;
}

class ReadingHistory {
  ReadingHistory({
    List<ReadingDestination>? back,
    List<ReadingDestination>? forward,
  }) : back = (back ?? const <ReadingDestination>[])
           .where((d) => d.isValid)
           .toList(),
       forward = (forward ?? const <ReadingDestination>[])
           .where((d) => d.isValid)
           .toList();

  final List<ReadingDestination> back;
  final List<ReadingDestination> forward;
  static const limit = 100;

  bool get canGoBack => back.isNotEmpty;
  bool get canGoForward => forward.isNotEmpty;

  void record(ReadingDestination current) {
    if (!current.isValid) return;
    if (back.isNotEmpty &&
        (back.last.near(current) || back.last.page == current.page)) {
      back[back.length - 1] = current;
    } else {
      back.add(current);
      if (back.length > limit) back.removeAt(0);
    }
    forward.clear();
  }

  ReadingDestination? goBack(ReadingDestination current) {
    while (back.isNotEmpty &&
        (!back.last.isValid ||
            (current.isValid &&
                (back.last.near(current) || back.last.page == current.page)))) {
      back.removeLast();
    }
    if (back.isEmpty) return null;
    if (current.isValid) {
      if (forward.isNotEmpty &&
          (forward.last.near(current) || forward.last.page == current.page)) {
        forward[forward.length - 1] = current;
      } else {
        forward.add(current);
        if (forward.length > limit) forward.removeAt(0);
      }
    }
    return back.removeLast();
  }

  ReadingDestination? goForward(ReadingDestination current) {
    while (forward.isNotEmpty &&
        (!forward.last.isValid ||
            (current.isValid &&
                (forward.last.near(current) ||
                    forward.last.page == current.page)))) {
      forward.removeLast();
    }
    if (forward.isEmpty) return null;
    if (current.isValid) {
      if (back.isNotEmpty &&
          (back.last.near(current) || back.last.page == current.page)) {
        back[back.length - 1] = current;
      } else {
        back.add(current);
        if (back.length > limit) back.removeAt(0);
      }
    }
    return forward.removeLast();
  }

  String encode() => jsonEncode({
    'back': back.where((d) => d.isValid).map((d) => d.toJson()).toList(),
    'forward': forward.where((d) => d.isValid).map((d) => d.toJson()).toList(),
  });

  factory ReadingHistory.decode(String? value) {
    if (value == null || value.trim().isEmpty) return ReadingHistory();
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map) return ReadingHistory();
      List<ReadingDestination> parse(String key) {
        final rawList = decoded[key];
        if (rawList is! List) return <ReadingDestination>[];
        final items = <ReadingDestination>[];
        for (final entry in rawList) {
          final parsed = ReadingDestination.tryFromJson(entry);
          if (parsed != null) items.add(parsed);
        }
        if (items.length > limit) {
          return items.sublist(items.length - limit);
        }
        return items;
      }

      return ReadingHistory(back: parse('back'), forward: parse('forward'));
    } catch (_) {
      return ReadingHistory();
    }
  }
}
