import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Gives [work] the content of a file without loading it into memory: the system reads only the
/// parts that are used. So a PDF of 500 MB costs about as much as a small one.
///
/// The bytes are gone when [work] returns, so its result must not contain views of them.
T withFileBytes<T>(String path, T Function(Uint8List bytes) work) {
  final length = File(path).lengthSync();
  if (length == 0) return work(Uint8List(0));
  if (!Platform.isWindows && length >= 1 << 30) {
    // Longer lists of bytes don't exist in Dart on phones.
    throw UnsupportedError('Android can only change PDFs up to 1 GB.');
  }
  final map = Platform.isWindows
      ? _mapWindows(path, length)
      : _mapPosix(path, length);
  if (map == null) return work(File(path).readAsBytesSync());
  try {
    return work(map.address.asTypedList(length));
  } finally {
    map.release();
  }
}

typedef _Map = ({Pointer<Uint8> address, void Function() release});

_Map? _mapWindows(String path, int length) {
  final k = DynamicLibrary.open('kernel32.dll');
  final createFile = k
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<Void>,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)
      >('CreateFileW');
  final createMapping = k
      .lookupFunction<
        IntPtr Function(
          IntPtr,
          Pointer<Void>,
          Uint32,
          Uint32,
          Uint32,
          Pointer<Utf16>,
        ),
        int Function(int, Pointer<Void>, int, int, int, Pointer<Utf16>)
      >('CreateFileMappingW');
  final mapView = k
      .lookupFunction<
        Pointer<Uint8> Function(IntPtr, Uint32, Uint32, Uint32, IntPtr),
        Pointer<Uint8> Function(int, int, int, int, int)
      >('MapViewOfFile');
  final unmapView = k
      .lookupFunction<
        Int32 Function(Pointer<Uint8>),
        int Function(Pointer<Uint8>)
      >('UnmapViewOfFile');
  final close = k.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
    'CloseHandle',
  );

  final absolute = File(path).absolute.path;
  final name =
      (absolute.length < 248 || absolute.startsWith(r'\\')
              ? absolute
              : '\\\\?\\${absolute.replaceAll('/', '\\')}')
          .toNativeUtf16();
  // GENERIC_READ, shared for reading, writing and deleting, OPEN_EXISTING.
  final file = createFile(name, 0x80000000, 7, nullptr, 3, 0x80, 0);
  malloc.free(name);
  if (file == -1) return null;
  final mapping = createMapping(file, nullptr, 2, 0, 0, nullptr);
  final address = mapping == 0
      ? nullptr.cast<Uint8>()
      : mapView(mapping, 4, 0, 0, length);
  if (mapping != 0) close(mapping);
  close(file);
  if (address == nullptr) return null;
  return (address: address, release: () => unmapView(address));
}

_Map? _mapPosix(String path, int length) {
  final c = DynamicLibrary.process();
  final open = c
      .lookupFunction<
        Int Function(Pointer<Utf8>, Int),
        int Function(Pointer<Utf8>, int)
      >('open');
  final close = c.lookupFunction<Int Function(Int), int Function(int)>('close');
  final mmap = c
      .lookupFunction<
        Pointer<Uint8> Function(Pointer<Void>, Size, Int, Int, Int, Long),
        Pointer<Uint8> Function(Pointer<Void>, int, int, int, int, int)
      >('mmap');
  final munmap = c
      .lookupFunction<
        Int Function(Pointer<Uint8>, Size),
        int Function(Pointer<Uint8>, int)
      >('munmap');

  final name = path.toNativeUtf8();
  final file = open(name, 0);
  malloc.free(name);
  if (file < 0) return null;
  final address = mmap(nullptr, length, 1, 2, file, 0); // Read only, private.
  close(file);
  // MAP_FAILED is -1, which is 32 or 64 bits wide.
  if (address == nullptr ||
      address.address == -1 ||
      address.address == 0xFFFFFFFF) {
    return null;
  }
  return (address: address, release: () => munmap(address, length));
}
