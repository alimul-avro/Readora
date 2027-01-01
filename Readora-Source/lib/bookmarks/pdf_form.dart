import 'dart:isolate';

import 'package:pdf_cos/pdf_cos.dart' show CosString;
import 'package:pdf_document/pdf_document.dart';

import '../markup/text_marks.dart' show MarkRect;
import 'mapped_file.dart';
import 'outline_change.dart';
import 'pdf_append.dart';

enum FormKind { text, check, radio, choice }

/// A field of a form that can be filled in.
class FormEntry {
  const FormEntry({
    required this.name,
    required this.label,
    required this.kind,
    required this.places,
    this.text = '',
    this.checked = false,
    this.options = const [],
    this.selected = const [],
    this.multiline = false,
    this.secret = false,
    this.required = false,
    this.several = false,
    this.free = false,
    this.maxLength,
  });

  final String name;
  final String label;
  final FormKind kind;

  /// The one-based pages and the places there, as the viewer counts them.
  final List<({int page, MarkRect rect})> places;
  final String text;
  final bool checked;

  /// The stored and the shown text of each choice.
  final List<(String, String)> options;
  final List<String> selected;
  final bool multiline;
  final bool secret;
  final bool required;

  /// Whether several choices may be taken.
  final bool several;

  /// Whether another text than the choices may be typed.
  final bool free;
  final int? maxLength;
}

/// The fields of the PDF at [path] in the order of its pages.
Future<List<FormEntry>> readForm(String path, {String password = ''}) =>
    Isolate.run(() => readFormSync(path, password: password));

List<FormEntry> readFormSync(String path, {String password = ''}) =>
    withFileBytes(path, (bytes) {
      final document = PdfDocument.open(bytes, password: password);
      final form = PdfAcroForm.of(document);
      if (form == null) return const [];
      if (form.isDynamicXfa) {
        throw UnsupportedError('This kind of form only works in Adobe Reader.');
      }
      final entries = <FormEntry>[];
      for (final field in form.fields) {
        final kind = switch (field.type) {
          PdfFieldType.text => FormKind.text,
          PdfFieldType.checkBox => FormKind.check,
          PdfFieldType.radioGroup => FormKind.radio,
          PdfFieldType.comboBox || PdfFieldType.listBox => FormKind.choice,
          _ => null,
        };
        if (kind == null || field.isReadOnly) continue;
        final places = <({int page, MarkRect rect})>[];
        for (var i = 0; i < field.widgets.length; i++) {
          final page = field.widgetPageIndex(i);
          final rect = field.widgetRect(i);
          if (page < 0 || page >= document.pageCount || rect == null) continue;
          final box = document.page(page).cropBox;
          places.add((
            page: page + 1,
            rect: (
              rect.left - box.left,
              rect.bottom - box.bottom,
              rect.right - box.left,
              rect.top - box.bottom,
            ),
          ));
        }
        if (places.isEmpty) continue;
        final value = field.value ?? '';
        entries.add(
          FormEntry(
            name: field.name,
            label: _label(document, field),
            kind: kind,
            places: places,
            text: kind == FormKind.text && field.isPassword ? '' : value,
            checked: kind == FormKind.check && field.isChecked,
            options: kind == FormKind.radio
                ? [for (final state in field.onStates) (state, state)]
                : kind == FormKind.choice
                ? field.options
                : const [],
            selected: switch (kind) {
              FormKind.choice => field.values,
              FormKind.radio when value.isNotEmpty && value != 'Off' => [value],
              _ => const [],
            },
            multiline: field.isMultiline,
            secret: field.isPassword,
            required: field.isRequired,
            several: field.isMultiSelect,
            free:
                field.type == PdfFieldType.comboBox &&
                field.flags & PdfFormField.editFlag != 0,
            maxLength: field.maxLength,
          ),
        );
      }
      entries.sort((a, b) {
        final one = a.places.first, other = b.places.first;
        if (one.page != other.page) return one.page.compareTo(other.page);
        final (left, _, _, top) = one.rect;
        final (otherLeft, _, _, otherTop) = other.rect;
        return (top - otherTop).abs() > 6
            ? otherTop.compareTo(top)
            : left.compareTo(otherLeft);
      });
      return entries;
    });

/// What the author wrote for readers, or the last part of the technical name.
String _label(PdfDocument document, PdfFormField field) {
  final described = document.cos.resolve(field.dict['TU']);
  final text = described is CosString ? described.text.trim() : '';
  if (text.isNotEmpty) return text;
  final name = field.name.split('.').last.replaceAll(RegExp(r'\[\d+\]$'), '');
  return name
      .replaceAll('_', ' ')
      .replaceAllMapped(
        RegExp(r'([a-z])([A-Z])'),
        (match) => '${match[1]} ${match[2]}',
      )
      .trim();
}

/// Fills in fields by name: a text, whether a box is checked, or a list of choices. The option of
/// a radio group is a list with one item.
class FormChange extends PdfChange {
  const FormChange(this.values);

  final Map<String, Object> values;

  @override
  void apply(PdfDocument document, PdfEditor editor, OutlineSnapshot outline) {
    final form = editor.acroForm;
    for (final MapEntry(key: name, :value) in values.entries) {
      final field = form?.fieldNamed(name);
      if (field == null) throw StateError('The field "$name" is gone.');
      switch (value) {
        case final bool checked:
          editor.setCheckBoxValue(field, checked);
        case final String text when field.type == PdfFieldType.comboBox:
          editor.setChoiceValue(field, text);
        case final String text when field.isPassword:
          editor.setPasswordValue(field, text, storeValue: true);
        case final String text:
          editor.setTextValue(field, text);
        case final List<String> chosen
            when field.type == PdfFieldType.radioGroup:
          editor.setRadioValue(field, chosen.firstOrNull ?? 'Off');
        case final List<String> chosen:
          editor.setChoiceValues(field, chosen);
        default:
          throw ArgumentError('Unknown value of "$name".');
      }
    }
  }
}
