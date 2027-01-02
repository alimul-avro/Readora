import 'dart:typed_data';

import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';

/// Short names for single bookmark changes in memory.
class OutlineWriter {
  const OutlineWriter();

  Uint8List addRootBookmark(Uint8List input, String title, int pageIndex) =>
      addBookmark(input, title, pageIndex);

  Uint8List addBookmark(
    Uint8List input,
    String title,
    int pageIndex, {
    List<int> parentPath = const [],
  }) =>
      applyOutlineSteps(input, [OutlineAddStep(parentPath, title, pageIndex)]);

  Uint8List rename(Uint8List input, List<int> path, String title) =>
      applyOutlineSteps(input, [OutlineRenameStep(path, title)]);

  Uint8List delete(Uint8List input, List<int> path) =>
      applyOutlineSteps(input, [OutlineDeleteStep(path)]);

  Uint8List changeDestination(Uint8List input, List<int> path, int pageIndex) =>
      applyOutlineSteps(input, const [], [
        (path: path, pageIndex: pageIndex, top: null),
      ]);

  Uint8List moveItem(
    Uint8List input,
    List<int> sourcePath, {
    List<int>? targetParentPath,
    required int targetIndex,
  }) => applyOutlineSteps(input, [
    OutlineMoveStep(
      sourcePath: sourcePath,
      targetParentPath: targetParentPath,
      targetIndex: targetIndex,
    ),
  ]);
}
