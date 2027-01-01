import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// Small pictures of all pages. Only those in view are drawn. Returns the page that was chosen.
Future<int?> showPageThumbnails(
  BuildContext context,
  PdfDocument document,
  int current,
) => showDialog<int>(
  context: context,
  builder: (context) => GlassDialog(
    maxWidth: 760,
    title: const Text('Pages'),
    content: SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = (constraints.maxWidth / 130).floor().clamp(2, 6);
          final width = constraints.maxWidth / columns;
          final height = width * 1.35 + 20;
          return GridView.builder(
            controller: ScrollController(
              initialScrollOffset: (current - 1) ~/ columns * height,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: height,
            ),
            itemCount: document.pages.length,
            itemBuilder: (context, index) => _Thumbnail(
              document: document,
              page: index + 1,
              current: index + 1 == current,
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  ),
);

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.document,
    required this.page,
    required this.current,
  });

  final PdfDocument document;
  final int page;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tr('Page $page'),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.pop(context, page),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            children: [
              Expanded(
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: current ? scheme.primary : scheme.outlineVariant,
                      width: current ? 2.5 : 1,
                    ),
                  ),
                  child: PdfPageView(
                    document: document,
                    pageNumber: page,
                    maximumDpi: 72,
                    decoration: const BoxDecoration(color: Colors.white),
                  ),
                ),
              ),
              SizedBox(
                height: 18,
                child: Text(
                  '$page',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: current ? FontWeight.w700 : FontWeight.w400,
                    color: current ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
