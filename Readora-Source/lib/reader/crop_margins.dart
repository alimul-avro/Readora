import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

/// Where the content of a page begins and ends, from 0 at its left to 1 at its right edge.
typedef ContentWidth = ({double left, double right});

/// Finds the columns of a small picture of a page that aren't empty. [pixels] has 4 bytes for
/// each pixel. Returns null for an empty page.
ContentWidth? contentWidth(Uint8List pixels, int width, int height) {
  int difference(int a, int b) {
    var most = 0;
    for (var i = 0; i < 3; i++) {
      most = math.max(most, (pixels[a + i] - pixels[b + i]).abs());
    }
    return most;
  }

  bool used(int x) {
    // A line of dust from a scanner is not content.
    var count = 0;
    for (var y = 0; y < height; y++) {
      if (difference((y * width + x) * 4, 0) > 48 && ++count > 2) return true;
    }
    return false;
  }

  var left = 0;
  while (left < width && !used(left)) {
    left++;
  }
  if (left == width) return null;
  var right = width - 1;
  while (right > left && !used(right)) {
    right--;
  }
  return (left: left / width, right: (right + 1) / width);
}

/// The width that the content of pages near [page] needs. Left and right pages often have
/// different margins, so some of both are looked at. Null when there is nothing to crop.
Future<ContentWidth?> measureContent(PdfDocument document, int page) async {
  var left = 1.0, right = 0.0;
  for (var number = page - 2; number <= page + 3; number++) {
    if (number < 1 || number > document.pages.length) continue;
    final target = document.pages[number - 1];
    if (!target.isLoaded) continue;
    final image = await target.render(
      fullWidth: 240,
      fullHeight: 240 * target.height / target.width,
      backgroundColor: 0xFFFFFFFF,
    );
    if (image == null) continue;
    final content = contentWidth(image.pixels, image.width, image.height);
    image.dispose();
    if (content == null) continue;
    left = math.min(left, content.left);
    right = math.max(right, content.right);
  }
  left = math.max(0, left - .015);
  right = math.min(1, right + .015);
  // Less than a tenth isn't worth it, and a narrow strip would be far too large.
  if (right - left > .9 || right - left < .25) return null;
  return (left: left, right: right);
}
