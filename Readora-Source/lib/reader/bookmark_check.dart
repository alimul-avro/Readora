import 'package:material_ui/material_ui.dart' hide Text;

import '../bookmarks/outline_diff.dart';
import '../core/fold_text.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

enum BookmarkProblem {
  double('Same title and page as another one'),
  noPage('Opens nothing'),
  outside('Its page is not in this PDF');

  const BookmarkProblem(this.label);

  final String label;
}

typedef BookmarkFault = ({
  String id,
  String title,
  String trail,
  int? page,
  BookmarkProblem problem,
});

/// Bookmarks that are there twice or that open nothing. One with others inside is left alone, as
/// it may only be a heading.
List<BookmarkFault> findBookmarkFaults(
  List<BookmarkNode> tree,
  int pageCount,
  int? Function(BookmarkNode node) pageOf,
) {
  final result = <BookmarkFault>[];
  final seen = <(String, int)>{};
  void look(List<BookmarkNode> nodes, String trail) {
    for (final node in nodes) {
      final page = pageOf(node);
      final problem = page == null
          ? BookmarkProblem.noPage
          : page < 1 || page > pageCount
          ? BookmarkProblem.outside
          : !seen.add((foldText(node.title).text.trim(), page))
          ? BookmarkProblem.double
          : null;
      if (problem != null && node.children.isEmpty) {
        result.add((
          id: node.id,
          title: node.title,
          trail: trail,
          page: page,
          problem: problem,
        ));
      }
      look(
        node.children,
        trail.isEmpty ? node.title : '$trail › ${node.title}',
      );
    }
  }

  look(tree, '');
  return result;
}

/// [nodes] with those inside each in the order of their pages. Those without a page stay behind
/// the one that they follow.
List<BookmarkNode> sortedByPage(
  List<BookmarkNode> nodes,
  int? Function(BookmarkNode node) pageOf,
) {
  final keyed = <(int, int, BookmarkNode)>[];
  var last = 0;
  for (final (index, node) in nodes.indexed) {
    last = pageOf(node) ?? last;
    keyed.add((last, index, node));
  }
  keyed.sort(
    (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
  );
  return [for (final (_, _, node) in keyed) node];
}

/// Shows [faults] and returns the ids of those to delete, or null.
Future<Set<String>?> showBookmarkCheck(
  BuildContext context,
  List<BookmarkFault> faults,
) {
  final chosen = {
    for (final fault in faults)
      if (fault.problem == BookmarkProblem.double) fault.id,
  };
  return showDialog<Set<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => GlassDialog(
        title: Text('${faults.length} bookmarks to check'),
        content: SizedBox(
          width: 460,
          height: 360,
          child: ListView.builder(
            itemCount: faults.length,
            itemBuilder: (context, index) {
              final fault = faults[index];
              return CheckboxListTile(
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: chosen.contains(fault.id),
                title: Text.own(fault.title, maxLines: 2),
                subtitle: Text(
                  [
                    tr(fault.problem.label),
                    if (fault.page != null) tr('page ${fault.page}'),
                    if (fault.trail.isNotEmpty) tr('in ${fault.trail}'),
                  ].join(' · '),
                ),
                onChanged: (on) => setState(
                  () => on! ? chosen.add(fault.id) : chosen.remove(fault.id),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: chosen.isEmpty
                ? null
                : () => Navigator.pop(context, chosen),
            child: Text('Delete ${chosen.length}'),
          ),
        ],
      ),
    ),
  );
}

/// [nodes] without those of [ids]. What is inside them goes too.
List<BookmarkNode> withoutBookmarks(
  List<BookmarkNode> nodes,
  Set<String> ids,
) => [
  for (final node in nodes)
    if (!ids.contains(node.id))
      node.copyWith(children: withoutBookmarks(node.children, ids)),
];
