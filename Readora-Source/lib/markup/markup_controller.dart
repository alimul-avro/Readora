import 'package:flutter/foundation.dart';

import 'markup_models.dart';

/// Manages lightweight vector markup shapes, tool state, selection, undo/redo,
/// and persistence callbacks for the currently open PDF document.
class MarkupController extends ChangeNotifier {
  static const int _maxHistory = 100;

  final List<MarkupShape> _shapes = <MarkupShape>[];
  final List<List<MarkupShape>> _undoStack = <List<MarkupShape>>[];
  final List<List<MarkupShape>> _redoStack = <List<MarkupShape>>[];

  bool _active = false;
  MarkupTool _tool = MarkupTool.rectangle;
  int _colorValue = MarkupPalette.defaults.first.argb;
  double _strokeWidth = MarkupPalette.defaultStrokeWidth;
  bool _filled = false;
  String? _selectedId;
  MarkupShape? _draft;
  int _idCounter = 0;

  /// Optional callback invoked whenever the persisted shape list changes.
  VoidCallback? onShapesChanged;

  bool get active => _active;
  MarkupTool get tool => _tool;
  int get colorValue => _colorValue;
  double get strokeWidth => _strokeWidth;
  bool get filled => _filled;
  String? get selectedId => _selectedId;
  MarkupShape? get draft => _draft;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get hasShapes => _shapes.isNotEmpty;
  bool get isDrawingToolActive => _active && _tool.isDrawingTool;

  List<MarkupShape> get allShapes => List<MarkupShape>.unmodifiable(_shapes);

  List<MarkupShape> shapesForPage(int page) =>
      _shapes.where((s) => s.page == page).toList(growable: false);

  String _nextId() {
    _idCounter++;
    return 'm-${DateTime.now().microsecondsSinceEpoch}-$_idCounter';
  }

  void toggleActive() {
    setActive(!_active);
  }

  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    if (!_active) {
      _draft = null;
      _selectedId = null;
    } else if (_tool == MarkupTool.none) {
      _tool = MarkupTool.rectangle;
    }
    notifyListeners();
  }

  void setTool(MarkupTool next) {
    if (_tool == next && _active) return;
    _tool = next;
    _draft = null;
    if (next == MarkupTool.none) {
      _active = false;
      _selectedId = null;
    } else {
      _active = true;
      if (next != MarkupTool.select) {
        _selectedId = null;
      }
    }
    notifyListeners();
  }

  void setColor(int argb) {
    if (_colorValue == argb) return;
    _colorValue = argb;
    notifyListeners();
  }

  void setStrokeWidth(double width) {
    final clamped = width.clamp(
      MarkupPalette.minStrokeWidth,
      MarkupPalette.maxStrokeWidth,
    );
    if (_strokeWidth == clamped) return;
    _strokeWidth = clamped;
    notifyListeners();
  }

  void setFilled(bool value) {
    if (_filled == value) return;
    _filled = value;
    notifyListeners();
  }

  void clearSelection() {
    if (_selectedId == null) return;
    _selectedId = null;
    notifyListeners();
  }

  /// Replaces in-memory shapes when loading a document from storage.
  void loadShapes(List<MarkupShape> loaded) {
    _shapes
      ..clear()
      ..addAll(loaded);
    _undoStack.clear();
    _redoStack.clear();
    _draft = null;
    _selectedId = null;
    notifyListeners();
  }

  /// Takes over shapes that another device changed. A shape that is being drawn goes on.
  void mergeShapes(List<MarkupShape> shapes) {
    String text(List<MarkupShape> all) =>
        (all.map((s) => s.encode()).toList()..sort()).join('\n');
    if (text(shapes) == text(_shapes)) return;
    final draft = _draft, selected = _selectedId;
    loadShapes(shapes);
    _draft = draft;
    if (_shapes.any((s) => s.id == selected)) _selectedId = selected;
    notifyListeners();
  }

  /// Clears all document-specific state when closing a PDF.
  void clearDocument() {
    _shapes.clear();
    _undoStack.clear();
    _redoStack.clear();
    _draft = null;
    _selectedId = null;
    _active = false;
    notifyListeners();
  }

  void _pushUndoSnapshot() {
    _undoStack.add(List<MarkupShape>.from(_shapes));
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
  }

  /// Begins an interactive shape drag preview on [page] at PDF coordinates.
  void beginDraft(int page, double x, double y) {
    if (!_active || !_tool.isDrawingTool) return;
    _selectedId = null;
    _draft = MarkupShape(
      id: _nextId(),
      page: page,
      type: _tool,
      x1: x,
      y1: y,
      x2: x,
      y2: y,
      colorValue: _colorValue,
      strokeWidth: _strokeWidth,
      filled: _tool != MarkupTool.line && _filled,
    );
    notifyListeners();
  }

  /// Updates the end point of the active drag preview.
  void updateDraft(double x, double y) {
    final current = _draft;
    if (current == null) return;
    _draft = current.copyWith(x2: x, y2: y);
    notifyListeners();
  }

  /// Commits the active drag preview if it is large enough to be intentional.
  void commitDraft() {
    final current = _draft;
    if (current == null) return;
    _draft = null;
    if (current.isSignificant) {
      _pushUndoSnapshot();
      _shapes.add(current);
      onShapesChanged?.call();
    }
    notifyListeners();
  }

  void cancelDraft() {
    if (_draft == null) return;
    _draft = null;
    notifyListeners();
  }

  /// Adds a shape programmatically (useful for tests).
  void addShape(MarkupShape shape) {
    _pushUndoSnapshot();
    _shapes.add(shape);
    onShapesChanged?.call();
    notifyListeners();
  }

  /// Selects the topmost shape on [page] hit by PDF coordinate `(px, py)`.
  String? selectAt(int page, double px, double py, {double tolerance = 10.0}) {
    String? hit;
    for (var i = _shapes.length - 1; i >= 0; i--) {
      final shape = _shapes[i];
      if (shape.page == page && shape.hitTest(px, py, tolerance: tolerance)) {
        hit = shape.id;
        break;
      }
    }
    if (_selectedId != hit) {
      _selectedId = hit;
      notifyListeners();
    }
    return hit;
  }

  bool deleteSelected() {
    final id = _selectedId;
    if (id == null) return false;
    return deleteById(id);
  }

  bool deleteById(String id) {
    final index = _shapes.indexWhere((s) => s.id == id);
    if (index < 0) return false;
    _pushUndoSnapshot();
    _shapes.removeAt(index);
    if (_selectedId == id) _selectedId = null;
    onShapesChanged?.call();
    notifyListeners();
    return true;
  }

  bool undo() {
    if (_undoStack.isEmpty) return false;
    _redoStack.add(List<MarkupShape>.from(_shapes));
    final previous = _undoStack.removeLast();
    _shapes
      ..clear()
      ..addAll(previous);
    if (_selectedId != null && !_shapes.any((s) => s.id == _selectedId)) {
      _selectedId = null;
    }
    onShapesChanged?.call();
    notifyListeners();
    return true;
  }

  bool redo() {
    if (_redoStack.isEmpty) return false;
    _undoStack.add(List<MarkupShape>.from(_shapes));
    final next = _redoStack.removeLast();
    _shapes
      ..clear()
      ..addAll(next);
    if (_selectedId != null && !_shapes.any((s) => s.id == _selectedId)) {
      _selectedId = null;
    }
    onShapesChanged?.call();
    notifyListeners();
    return true;
  }
}
