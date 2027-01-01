import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:pdfrx/pdfrx.dart';

// Printing with what Windows has, so that Readora stays small.

/// A printer that is ready, and the pages that were chosen.
class PrintJob {
  const PrintJob(this.printer, this.from, this.to, this.copies);

  /// A device context. [printPages] frees it.
  final int printer;
  final int from;
  final int to;

  /// More than 1 only when the printer can't make the copies itself.
  final int copies;
}

final class _PrintDialog extends Struct {
  @Uint32()
  external int size;
  @IntPtr()
  external int owner;
  @IntPtr()
  external int devMode;
  @IntPtr()
  external int devNames;
  @IntPtr()
  external int dc;
  @Uint32()
  external int flags;
  @Uint16()
  external int fromPage;
  @Uint16()
  external int toPage;
  @Uint16()
  external int minPage;
  @Uint16()
  external int maxPage;
  @Uint16()
  external int copies;
  @IntPtr()
  external int instance;
  @IntPtr()
  external int data;
  external Pointer<Void> printHook;
  external Pointer<Void> setupHook;
  external Pointer<Utf16> printTemplate;
  external Pointer<Utf16> setupTemplate;
  @IntPtr()
  external int printTemplateHandle;
  @IntPtr()
  external int setupTemplateHandle;
}

final class _DocInfo extends Struct {
  @Int32()
  external int size;
  external Pointer<Utf16> name;
  external Pointer<Utf16> output;
  external Pointer<Utf16> dataType;
  @Uint32()
  external int type;
}

final _gdi = DynamicLibrary.open('gdi32.dll');
final _deleteDC = _gdi
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('DeleteDC');
final _getDeviceCaps = _gdi
    .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
      'GetDeviceCaps',
    );
int _call(String name, int dc) =>
    _gdi.lookupFunction<Int32 Function(IntPtr), int Function(int)>(name)(dc);

/// Shows the print dialog of Windows above the window [owner]. Null when it was cancelled.
Future<PrintJob?> askPrinter(int owner, int pageCount) =>
    // In an isolate, because the dialog blocks until it is closed.
    Isolate.run(() {
      final dialogs = DynamicLibrary.open('comdlg32.dll');
      final printDialog = dialogs
          .lookupFunction<
            Int32 Function(Pointer<_PrintDialog>),
            int Function(Pointer<_PrintDialog>)
          >('PrintDlgW');
      final free = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
            'GlobalFree',
          );
      final options = calloc<_PrintDialog>();
      try {
        final last = math.min(pageCount, 0xFFFF);
        options.ref
          ..size = sizeOf<_PrintDialog>()
          ..owner = owner
          // Return a device context, no "selection", copies by the printer, no "print to file".
          ..flags = 0x100 | 0x4 | 0x40000 | 0x100000
          ..fromPage = 1
          ..toPage = last
          ..minPage = 1
          ..maxPage = last
          ..copies = 1;
        final chosen = printDialog(options) != 0;
        final result = options.ref;
        if (result.devMode != 0) free(result.devMode);
        if (result.devNames != 0) free(result.devNames);
        if (!chosen) {
          final error = dialogs
              .lookupFunction<Uint32 Function(), int Function()>(
                'CommDlgExtendedError',
              )();
          if (error == 0) return null;
          throw StateError('No printer is available (code $error).');
        }
        final some = result.flags & 0x2 != 0;
        return PrintJob(
          result.dc,
          some ? result.fromPage : 1,
          some ? result.toPage : pageCount,
          math.max(1, result.copies),
        );
      } finally {
        calloc.free(options);
      }
    });

/// Prints pages of [document] as [name]. [onPage] is told each page before it is printed, and
/// returns false to stop. [output] is a file for printers that write one.
Future<void> printPages(
  PdfDocument document,
  PrintJob job,
  String name, {
  required bool Function(int page) onPage,
  String? output,
}) async {
  final dc = job.printer;
  var started = false;
  var done = false;
  try {
    final info = calloc<_DocInfo>();
    final title = name.toNativeUtf16();
    final file = output?.toNativeUtf16() ?? nullptr;
    info.ref
      ..size = sizeOf<_DocInfo>()
      ..name = title
      ..output = file;
    final startDoc = _gdi
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<_DocInfo>),
          int Function(int, Pointer<_DocInfo>)
        >('StartDocW');
    started = startDoc(dc, info) > 0;
    calloc.free(info);
    malloc.free(title);
    if (file != nullptr) malloc.free(file);
    if (!started) throw StateError('The printer did not start.');

    final width = _getDeviceCaps(dc, 8);
    final height = _getDeviceCaps(dc, 10);
    // More than 300 dots for each inch only makes the job larger.
    final scale = math.min(1.0, 300 / math.max(1, _getDeviceCaps(dc, 88)));
    for (var copy = 0; copy < job.copies; copy++) {
      for (var number = job.from; number <= job.to; number++) {
        if (number < 1 || number > document.pages.length) continue;
        if (!onPage(number)) return;
        final page = await document.pages[number - 1].ensureLoaded();
        // A wide page on tall paper is turned.
        final turn = (page.width > page.height) != (width > height);
        final pageWidth = turn ? page.height : page.width;
        final pageHeight = turn ? page.width : page.height;
        final fit = math.min(width / pageWidth, height / pageHeight);
        final w = (pageWidth * fit).floor(), h = (pageHeight * fit).floor();
        final image = await page.render(
          fullWidth: w * scale,
          fullHeight: h * scale,
          backgroundColor: 0xFFFFFFFF,
          rotationOverride: turn
              ? PdfPageRotation.values[(page.rotation.index + 1) % 4]
              : null,
        );
        if (image == null) throw StateError('Page $number could not be drawn.');
        final pixels = TransferableTypedData.fromList([image.pixels]);
        final imageWidth = image.width, imageHeight = image.height;
        image.dispose();
        await _printImage(
          dc,
          pixels,
          imageWidth,
          imageHeight,
          (width - w) ~/ 2,
          (height - h) ~/ 2,
          w,
          h,
        );
      }
    }
    if (_call('EndDoc', dc) <= 0) {
      throw StateError('The printer did not finish.');
    }
    done = true;
  } finally {
    if (started && !done) _call('AbortDoc', dc);
    _deleteDC(dc);
  }
}

Future<void> _printImage(
  int dc,
  TransferableTypedData image,
  int imageWidth,
  int imageHeight,
  int x,
  int y,
  int width,
  int height,
) => Isolate.run(() {
  final stretch = _gdi
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Int32,
          Pointer<Uint8>,
          Pointer<Int32>,
          Uint32,
          Uint32,
        ),
        int Function(
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          int,
          Pointer<Uint8>,
          Pointer<Int32>,
          int,
          int,
        )
      >('StretchDIBits');
  final bytes = image.materialize().asUint8List();
  final pixels = malloc<Uint8>(bytes.length);
  final header = calloc<Int32>(10); // BITMAPINFOHEADER
  try {
    pixels.asTypedList(bytes.length).setAll(0, bytes);
    header[0] = 40;
    header[1] = imageWidth;
    header[2] = -imageHeight; // From top to bottom.
    header[3] = 1 | 32 << 16; // One plane, 32 bits for each pixel.
    if (_call('StartPage', dc) <= 0) {
      throw StateError('The printer did not take the page.');
    }
    _gdi.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
      'SetStretchBltMode',
    )(dc, 4);
    final lines = stretch(
      dc,
      x,
      y,
      width,
      height,
      0,
      0,
      imageWidth,
      imageHeight,
      pixels,
      header,
      0,
      0x00CC0020,
    );
    if (_call('EndPage', dc) <= 0 || lines <= 0) {
      throw StateError('The printer did not take the page.');
    }
  } finally {
    malloc.free(pixels);
    calloc.free(header);
  }
});
