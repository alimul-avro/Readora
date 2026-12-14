// One-off tooling: extracts the supplied logo artwork into brand assets.
// Run with `flutter test test/branding_extract_test.dart` from Readora-Source.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _decode(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  return (await codec.getNextFrame()).image;
}

({int x, int y, int w, int h}) _blueBox(
  ByteData rgba,
  int width,
  int height,
  double x0f,
  double y0f,
  double x1f,
  double y1f,
) {
  final p = rgba.buffer.asUint8List();
  final x0 = (width * x0f).floor(), x1 = (width * x1f).ceil();
  final y0 = (height * y0f).floor(), y1 = (height * y1f).ceil();
  var minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = (y * width + x) * 4;
      final r = p[i], g = p[i + 1], b = p[i + 2];
      if (b - r > 35 && b > 110 && g < b) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) throw StateError('No blue region found.');
  return (x: minX, y: minY, w: maxX - minX + 1, h: maxY - minY + 1);
}

Future<Uint8List> _cropSquarePng(
  ui.Image src,
  ({int x, int y, int w, int h}) box,
  int size, {
  double pad = 0.0,
}) async {
  final side = (box.w > box.h ? box.w : box.h) * (1 + pad * 2);
  final cx = box.x + box.w / 2, cy = box.y + box.h / 2;
  final rect = Rect.fromCenter(
    center: Offset(cx, cy),
    width: side,
    height: side,
  );
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  // The supplied tile has rounded corners drawn on a white page. Masking the
  // same radius keeps the artwork untouched while giving clean transparency so
  // the icon sits on light and dark surfaces alike.
  final radius = Radius.circular(size * 0.215);
  canvas.clipRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(0.5, 0.5, size - 1.0, size - 1.0),
      radius,
    ),
  );
  canvas.drawImageRect(
    src,
    rect,
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return png!.buffer.asUint8List();
}

Uint8List _ico(Map<int, Uint8List> pngs) {
  final sizes = pngs.keys.toList()..sort((a, b) => b.compareTo(a));
  final header = ByteData(6)
    ..setUint16(0, 0, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, sizes.length, Endian.little);
  var offset = 6 + 16 * sizes.length;
  final entries = <Uint8List>[];
  for (final s in sizes) {
    final e = ByteData(16)
      ..setUint8(0, s >= 256 ? 0 : s)
      ..setUint8(1, s >= 256 ? 0 : s)
      ..setUint8(2, 0)
      ..setUint8(3, 0)
      ..setUint16(4, 1, Endian.little)
      ..setUint16(6, 32, Endian.little)
      ..setUint32(8, pngs[s]!.length, Endian.little)
      ..setUint32(12, offset, Endian.little);
    entries.add(e.buffer.asUint8List());
    offset += pngs[s]!.length;
  }
  final out = BytesBuilder();
  out.add(header.buffer.asUint8List());
  for (final e in entries) {
    out.add(e);
  }
  for (final s in sizes) {
    out.add(pngs[s]!);
  }
  return out.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('extract brand assets from the supplied artwork', () async {
    final image = await _decode('.branding-work/lockup.webp');
    // ignore: avoid_print
    print('SOURCE ${image.width}x${image.height}');
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final box = _blueBox(
      rgba!,
      image.width,
      image.height,
      0.0,
      0.15,
      0.45,
      0.85,
    );
    // ignore: avoid_print
    print('ICON BOX x=${box.x} y=${box.y} w=${box.w} h=${box.h}');

    final branding = Directory('assets/branding')..createSync(recursive: true);
    final icon1024 = await _cropSquarePng(image, box, 1024);
    File('${branding.path}/app-icon.png').writeAsBytesSync(icon1024);
    for (final size in [512, 256, 128, 96, 64, 48]) {
      File('${branding.path}/app-icon-$size.png')
          .writeAsBytesSync(await _cropSquarePng(image, box, size));
    }

    const mipmap = {
      'mipmap-mdpi': 48,
      'mipmap-hdpi': 72,
      'mipmap-xhdpi': 96,
      'mipmap-xxhdpi': 144,
      'mipmap-xxxhdpi': 192,
    };
    for (final entry in mipmap.entries) {
      final dir = Directory('android/app/src/main/res/${entry.key}');
      if (!dir.existsSync()) continue;
      File('${dir.path}/ic_launcher.png')
          .writeAsBytesSync(await _cropSquarePng(image, box, entry.value));
    }

    final ico = <int, Uint8List>{};
    for (final size in [256, 128, 64, 48, 32, 16]) {
      ico[size] = await _cropSquarePng(image, box, size);
    }
    File('windows/runner/resources/app_icon.ico').writeAsBytesSync(_ico(ico));
    // ignore: avoid_print
    print('WROTE assets/branding + mipmaps + app_icon.ico');

    // Sample the palette straight from the artwork for the record.
    final p = rgba.buffer.asUint8List();
    String hex(int x, int y) {
      final i = (y * image.width + x) * 4;
      return '#${p[i].toRadixString(16).padLeft(2, '0')}'
          '${p[i + 1].toRadixString(16).padLeft(2, '0')}'
          '${p[i + 2].toRadixString(16).padLeft(2, '0')}';
    }

    // ignore: avoid_print
    print('ICON TOP ${hex(box.x + box.w ~/ 2, box.y + (box.h * 0.08).round())}');
    // ignore: avoid_print
    print('ICON BOTTOM ${hex(box.x + box.w ~/ 2, box.y + (box.h * 0.92).round())}');
    image.dispose();
  });
}
