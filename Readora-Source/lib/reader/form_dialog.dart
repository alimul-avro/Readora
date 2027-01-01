import 'package:material_ui/material_ui.dart' hide Text;

import '../bookmarks/pdf_form.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// Shows the fields of a form as a list, which also works on small screens. [first] is the field
/// that was tapped. Returns what was changed.
Future<Map<String, Object>?> showForm(
  BuildContext context,
  List<FormEntry> fields, {
  FormEntry? first,
}) => showDialog<Map<String, Object>>(
  context: context,
  barrierDismissible: false,
  builder: (context) => _FormDialog(fields: fields, first: first),
);

class _FormDialog extends StatefulWidget {
  const _FormDialog({required this.fields, this.first});

  final List<FormEntry> fields;
  final FormEntry? first;

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  final Map<String, Object> _values = {};
  final Map<String, TextEditingController> _texts = {};
  final _first = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.first == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _first.currentContext;
      if (context != null) Scrollable.ensureVisible(context, alignment: .2);
    });
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  void _set(FormEntry field, Object value, Object before) => setState(() {
    final same = value is List<String> && before is List<String>
        ? value.join('\n') == before.join('\n')
        : value == before;
    if (same) {
      _values.remove(field.name);
    } else {
      _values[field.name] = value;
    }
  });

  List<String> _selected(FormEntry field) => switch (_values[field.name]) {
    final List<String> list => list,
    final String text => [text],
    _ => field.selected,
  };

  Widget _field(FormEntry field) {
    final label = '${field.label}${field.required ? ' *' : ''}';
    final selected = _selected(field);
    switch (field.kind) {
      case FormKind.check:
        return CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label),
          value: _values[field.name] as bool? ?? field.checked,
          onChanged: (value) => _set(field, value ?? false, field.checked),
        );
      case FormKind.radio:
      case FormKind.choice when !field.free:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final (value, text) in field.options)
                  ChoiceChip(
                    label: Text(text.trim().isEmpty ? 'None' : text),
                    selected:
                        selected.contains(value) || selected.contains(text),
                    onSelected: (on) => _set(
                      field,
                      field.several
                          ? [
                              for (final (other, name) in field.options)
                                if (other == value
                                    ? on
                                    : selected.contains(other) ||
                                          selected.contains(name))
                                  other,
                            ]
                          : [value],
                      field.selected,
                    ),
                  ),
              ],
            ),
          ],
        );
      case FormKind.text:
      case FormKind.choice:
        final before = field.kind == FormKind.choice
            ? field.selected.firstOrNull ?? ''
            : field.text;
        return TextField(
          controller: _texts[field.name] ??= TextEditingController(
            text: before,
          ),
          autofocus: identical(field, widget.first),
          obscureText: field.secret,
          maxLength: field.maxLength,
          minLines: field.multiline ? 2 : 1,
          maxLines: field.multiline ? 6 : 1,
          decoration: InputDecoration(labelText: tr(label)),
          onChanged: (text) => _set(field, text, before),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    var page = 0;
    for (final field in widget.fields) {
      if (field.places.first.page != page) {
        page = field.places.first.page;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Page $page',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        );
      }
      children.add(
        Padding(
          key: identical(field, widget.first) ? _first : null,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _field(field),
        ),
      );
    }
    return GlassDialog(
      maxWidth: 560,
      title: const Text('Fill in the form'),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _values.isEmpty
              ? null
              : () => Navigator.pop(context, _values),
          child: const Text('Save in the PDF'),
        ),
      ],
    );
  }
}
