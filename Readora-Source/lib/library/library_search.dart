import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../reader/page_reading.dart';
import '../reader/ready_pages.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// A PDF of the library to look in. [open] gives its path, and [close] is called afterwards.
typedef SearchSource = ({
  String id,
  String name,
  Future<String> Function() open,
  void Function(String path) close,
  String password,
});

typedef LibraryHit = ({String id, String name, int page, TextHit text});

/// Looks for a text in all [sources], one after the other, without keeping an index of them.
/// Returns the place that was chosen and the text.
Future<({LibraryHit hit, String query})?> showLibrarySearch(
  BuildContext context,
  List<SearchSource> sources,
) => showDialog(
  context: context,
  builder: (context) => _LibrarySearch(sources: sources),
);

class _LibrarySearch extends StatefulWidget {
  const _LibrarySearch({required this.sources});

  final List<SearchSource> sources;

  @override
  State<_LibrarySearch> createState() => _LibrarySearchState();
}

class _LibrarySearchState extends State<_LibrarySearch> {
  static const _mostInOne = 30, _most = 500;

  final _query = TextEditingController();
  final List<LibraryHit> _hits = [];
  String _searched = '';
  String _status = 'Looks at the text of every PDF in your library.';
  int _run = 0;
  bool _searching = false;

  @override
  void dispose() {
    _run++;
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.length < 2) {
      setState(() => _status = 'Type at least two letters.');
      return;
    }
    final run = ++_run;
    bool going() => mounted && run == _run;
    setState(() {
      _hits.clear();
      _searched = query;
      _searching = true;
    });
    var unread = 0;
    for (final (index, source) in widget.sources.indexed) {
      setState(
        () => _status =
            'Looking in ${source.name} (${index + 1} of ${widget.sources.length})…',
      );
      PdfDocument? document;
      PageReader? reader;
      String? path;
      try {
        path = await source.open();
        if (!going()) return;
        var asked = false;
        document = await PdfDocument.openFile(
          path,
          useProgressiveLoading: true,
          // Only a password that was typed before. Nothing is asked here.
          passwordProvider: () {
            if (asked || source.password.isEmpty) return null;
            asked = true;
            return source.password;
          },
        );
        var found = 0;
        reader = PageReader(document, path: path, password: source.password);
        for (var page = 1; page <= document.pages.length; page++) {
          final text = await reader.text(page);
          if (!going()) return;
          final hits = findText(text.fullText, query, most: _mostInOne - found);
          if (hits.isEmpty) continue;
          found += hits.length;
          setState(
            () => _hits.addAll([
              for (final hit in hits)
                (id: source.id, name: source.name, page: page, text: hit),
            ]),
          );
          if (found >= _mostInOne) break;
        }
      } catch (_) {
        unread++;
      } finally {
        await reader?.close();
        await document?.dispose();
        if (path != null) source.close(path);
      }
      if (!going()) return;
      if (_hits.length >= _most) break;
    }
    setState(() {
      _searching = false;
      _status = [
        _hits.isEmpty
            ? 'Nothing was found.'
            : '${_hits.length} place${_hits.length == 1 ? '' : 's'} found.',
        if (unread > 0)
          '$unread PDF${unread == 1 ? '' : 's'} could not be read '
              '(moved, or with a password).',
      ].join(' ');
    });
  }

  void _stop() => setState(() {
    _run++;
    _searching = false;
    _status = 'Stopped. ${_hits.length} found so far.';
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassDialog(
      maxWidth: 620,
      title: const Text('Search inside all PDFs'),
      content: SizedBox(
        height: MediaQuery.sizeOf(context).height * .6,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: tr('Text to look for'),
                  suffixIcon: IconButton(
                    icon: Icon(_searching ? Icons.stop : Icons.search),
                    tooltip: tr(_searching ? 'Stop' : 'Search'),
                    onPressed: _searching ? _stop : _search,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _hits.length,
                  itemBuilder: (context, index) {
                    final hit = _hits[index];
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      title: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: hit.text.before),
                            TextSpan(
                              text: hit.text.match,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                            TextSpan(text: hit.text.after),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${hit.name} · page ${hit.page}'),
                      onTap: () =>
                          Navigator.pop(context, (hit: hit, query: _searched)),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
