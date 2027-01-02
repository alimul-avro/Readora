import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/look.dart';
import 'ready_pages.dart';

/// Draws what makes a page look like paper: its grain, its corners and its edges.
abstract final class PageLook {
  static ui.Image? _grain;
  static bool _making = false;

  /// Everything that the pages have to be drawn again for.
  static Object get key => (
    Look.paper.value,
    Look.pageShadow.value,
    Look.canvas.value,
    Look.pageGap.value,
    Look.corners.value,
    Look.bookEdges.value,
    Look.pageLine.value,
    Look.joinPages.value,
    Look.backdrop.value,
    Look.sideways.value,
    Look.keepPictures.value,
    Look.keepDarkPages.value,
  );

  static double get gap =>
      Look.joinPages.value ? 0 : Look.pageGap.value.clamp(0, 60);

  static bool get shadow => Look.pageShadow.value && !Look.joinPages.value;

  static void paint(
    Canvas canvas,
    Rect rect,
    int page,
    Color around, {
    required VoidCallback redraw,
  }) {
    if (Look.paper.value) {
      if (_grain case final grain?) {
        canvas
          ..save()
          ..translate(rect.left, rect.top)
          ..drawRect(
            Offset.zero & rect.size,
            Paint()
              ..blendMode = BlendMode.multiply
              ..shader = ui.ImageShader(
                grain,
                TileMode.repeated,
                TileMode.repeated,
                Matrix4.identity().storage,
              ),
          )
          ..restore();
      } else {
        _makeGrain(redraw);
      }
    }
    if (Look.bookEdges.value) _paintBook(canvas, rect, page);
    if (Look.pageLine.value) {
      canvas.drawLine(
        rect.bottomLeft,
        rect.bottomRight,
        Paint()
          ..color = const Color(0x66808080)
          ..strokeWidth = 1,
      );
    }
    final corner = Look.corners.value;
    if (corner > 0 && !Look.joinPages.value && Look.backdrop.value.isEmpty) {
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(rect.inflate(.5)),
          Path()..addRRect(
            RRect.fromRectAndRadius(
              rect,
              Radius.circular(math.min(corner, rect.shortestSide / 4)),
            ),
          ),
        ),
        Paint()..color = around,
      );
    }
  }

  /// A shadow where the book is bound, and the pages below at the other side.
  static void _paintBook(Canvas canvas, Rect rect, int page) {
    final left = page.isOdd;
    final width = rect.width * .07;
    final inner = left
        ? Rect.fromLTWH(rect.left, rect.top, width, rect.height)
        : Rect.fromLTWH(rect.right - width, rect.top, width, rect.height);
    canvas.drawRect(
      inner,
      Paint()
        ..shader = LinearGradient(
          begin: left ? Alignment.centerLeft : Alignment.centerRight,
          end: left ? Alignment.centerRight : Alignment.centerLeft,
          colors: const [
            Color(0x40000000),
            Color(0x10000000),
            Color(0x00000000),
          ],
        ).createShader(inner),
    );
    final line = Paint()..strokeWidth = .8;
    for (var i = 0; i < 4; i++) {
      final x = left ? rect.right - 1 - i * 2.2 : rect.left + 1 + i * 2.2;
      canvas.drawLine(
        Offset(x, rect.top + i * 1.5),
        Offset(x, rect.bottom - i * 1.5),
        line..color = Color.fromARGB(70 - i * 14, 90, 80, 70),
      );
    }
  }

  static void _makeGrain(VoidCallback redraw) {
    if (_making) return;
    _making = true;
    const size = 128;
    final random = math.Random(7);
    final pixels = Uint8List(size * size * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      // Mostly light, with a few darker fibers.
      final value = 255 - random.nextInt(random.nextInt(14) == 0 ? 34 : 15);
      pixels[i] = value;
      pixels[i + 1] = value - 1;
      pixels[i + 2] = value - 5;
      pixels[i + 3] = 255;
    }
    ui.decodeImageFromPixels(pixels, size, size, ui.PixelFormat.rgba8888, (
      image,
    ) {
      _grain = image;
      redraw();
    });
  }
}

/// Finds the pictures in a small image of a page. [text] has the places of the letters. All
/// places go from 0 to 1. The whole page comes back when it is dark as a whole.
List<Rect> picturesIn(
  Uint8List pixels,
  int width,
  int height,
  Iterable<Rect> text, {
  bool darkPage = false,
}) {
  int light(int x, int y) {
    final i = (y * width + x) * 4;
    return pixels[i] + pixels[i + 1] + pixels[i + 2];
  }

  if (darkPage) {
    var sum = 0;
    for (var i = 0; i + 2 < pixels.length; i += 4) {
      sum += pixels[i] + pixels[i + 1] + pixels[i + 2];
    }
    if (sum / (width * height * 3) < 88) {
      return const [Rect.fromLTWH(0, 0, 1, 1)];
    }
  }
  const cell = 6;
  final columns = width ~/ cell, rows = height ~/ cell;
  if (columns < 2 || rows < 2) return const [];
  final paper = light(1, 1);
  final used = List.filled(columns * rows, false);
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      var other = 0;
      for (var y = 0; y < cell; y++) {
        for (var x = 0; x < cell; x++) {
          if ((light(column * cell + x, row * cell + y) - paper).abs() > 60) {
            other++;
          }
        }
      }
      // Lines of letters leave more of the paper than pictures do.
      used[row * columns + column] = other > cell * cell * .55;
    }
  }
  for (final rect in text) {
    final right = math.min(columns - 1, (rect.right * columns).floor());
    final bottom = math.min(rows - 1, (rect.bottom * rows).floor());
    for (var y = math.max(0, (rect.top * rows).floor()); y <= bottom; y++) {
      for (
        var x = math.max(0, (rect.left * columns).floor());
        x <= right;
        x++
      ) {
        used[y * columns + x] = false;
      }
    }
  }
  final found = <Rect>[];
  for (var start = 0; start < used.length; start++) {
    if (!used[start]) continue;
    var left = columns, top = rows, right = 0, bottom = 0, size = 0;
    final open = [start];
    used[start] = false;
    while (open.isNotEmpty) {
      final at = open.removeLast();
      final x = at % columns, y = at ~/ columns;
      size++;
      left = math.min(left, x);
      right = math.max(right, x + 1);
      top = math.min(top, y);
      bottom = math.max(bottom, y + 1);
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        final nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= columns || ny >= rows) continue;
        final next = ny * columns + nx;
        if (!used[next]) continue;
        used[next] = false;
        open.add(next);
      }
    }
    final area = (right - left) * (bottom - top);
    if (area < columns * rows * .02 || size < area * .35) continue;
    found.add(
      Rect.fromLTRB(left / columns, top / rows, right / columns, bottom / rows),
    );
  }
  return found;
}

/// Where the pictures of [page] are, from 0 to 1.
Future<List<Rect>> findPictures(PdfPage page, {bool darkPage = false}) async {
  final target = await page.document.readyPage(page.pageNumber);
  final text = await target.loadStructuredText();
  const width = 180;
  final image = await target.render(
    fullWidth: width.toDouble(),
    fullHeight: width * target.height / target.width,
    backgroundColor: 0xFFFFFFFF,
  );
  if (image == null) return const [];
  try {
    return picturesIn(image.pixels, image.width, image.height, [
      for (final rect in text.charRects)
        if (rect.isNotEmpty)
          Rect.fromLTRB(
            rect.left / target.width,
            1 - rect.top / target.height,
            rect.right / target.width,
            1 - rect.bottom / target.height,
          ),
    ], darkPage: darkPage);
  } finally {
    image.dispose();
  }
}

/// Draws pictures, and pages that are dark already, so that they look as they are in a dark mode.
class KeptPictures {
  KeptPictures(this.redraw);

  final VoidCallback redraw;
  final Map<int, List<(Rect, ui.Image)>?> _pages = {};
  Object? _document;
  bool _busy = false;

  void paint(Canvas canvas, Rect rect, PdfPage page, List<double> matrix) {
    if (!identical(_document, page.document)) {
      clear();
      _document = page.document;
    }
    if (!_pages.containsKey(page.pageNumber)) {
      unawaited(_load(page));
      return;
    }
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.matrix(matrix);
    for (final (place, image)
        in _pages[page.pageNumber] ?? const <(Rect, ui.Image)>[]) {
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTRB(
          rect.left + place.left * rect.width,
          rect.top + place.top * rect.height,
          rect.left + place.right * rect.width,
          rect.top + place.bottom * rect.height,
        ),
        paint,
      );
    }
  }

  Future<void> _load(PdfPage page) async {
    // One after the other, so that scrolling stays smooth.
    if (_busy || !page.isLoaded) return;
    _busy = true;
    final document = _document;
    final images = <(Rect, ui.Image)>[];
    try {
      final places = await findPictures(
        page,
        darkPage: Look.keepDarkPages.value,
      );
      const width = 1300.0;
      final height = width * page.height / page.width;
      for (final place in places.take(12)) {
        final whole = place.width == 1 && place.height == 1;
        if (!whole && !Look.keepPictures.value) continue;
        final image = await page.render(
          x: (place.left * width).round(),
          y: (place.top * height).round(),
          width: math.max(1, (place.width * width).round()),
          height: math.max(1, (place.height * height).round()),
          fullWidth: width,
          fullHeight: height,
          backgroundColor: 0xFFFFFFFF,
        );
        if (image == null) continue;
        images.add((place, await image.createImage()));
        image.dispose();
      }
    } catch (_) {
      // The page then looks like the others.
    }
    _busy = false;
    if (!identical(document, _document)) {
      _free(images);
      return;
    }
    _pages[page.pageNumber] = images;
    while (_pages.length > 6) {
      final far = _pages.keys.reduce(
        (a, b) =>
            (a - page.pageNumber).abs() > (b - page.pageNumber).abs() ? a : b,
      );
      _free(_pages.remove(far));
    }
    redraw();
  }

  static void _free(List<(Rect, ui.Image)>? images) {
    for (final (_, image) in images ?? const <(Rect, ui.Image)>[]) {
      image.dispose();
    }
  }

  void clear() {
    _pages.values.forEach(_free);
    _pages.clear();
    _document = null;
  }
}

/// A page that turns over like paper, above the page that comes next.
class PaperTurn extends StatefulWidget {
  const PaperTurn({
    super.key,
    required this.image,
    required this.forward,
    required this.onDone,
  });

  final ui.Image image;
  final bool forward;
  final VoidCallback onDone;

  @override
  State<PaperTurn> createState() => _PaperTurnState();
}

class _PaperTurnState extends State<PaperTurn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _way = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    unawaited(
      _way.forward().then((_) {
        if (mounted) widget.onDone();
      }),
    );
  }

  @override
  void dispose() {
    _way.dispose();
    widget.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _way,
    child: RawImage(image: widget.image, fit: BoxFit.fill),
    builder: (context, child) {
      final way = Curves.easeIn.transform(_way.value);
      final side = widget.forward
          ? Alignment.centerLeft
          : Alignment.centerRight;
      return Transform(
        alignment: side,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0009)
          ..rotateY((widget.forward ? 1 : -1) * way * math.pi / 2),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: side,
              end: -side,
              colors: [
                Colors.black.withValues(alpha: .05 * way),
                Colors.black.withValues(alpha: .45 * way),
              ],
            ),
          ),
          child: child,
        ),
      );
    },
  );
}
