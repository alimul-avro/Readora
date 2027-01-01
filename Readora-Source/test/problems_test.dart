import 'package:flutter_test/flutter_test.dart';
import 'package:readora/core/problems.dart';

void main() {
  test('a report names no files and repeats nothing', () {
    for (final (text, shown) in [
      (
        r"Cannot open file, path = 'C:\Users\Ann Lee\My book.pdf' (OS Error: 2)",
        "Cannot open file, path = '<file>' (OS Error: 2)",
      ),
      ('No file:///D:/My%20books/a.pdf here', 'No <file> here'),
      ("path '/storage/emulated/0/Ann/a b.pdf'", "path '<file>'"),
      ('Nothing to hide', 'Nothing to hide'),
    ]) {
      expect(Problems.withoutPlaces(text), shown);
    }
    final problems = Problems.instance
      ..add(StateError('one'))
      ..add(StateError('one'))
      ..add(StateError('two'));
    expect('one'.allMatches(problems.report()), hasLength(1));
    expect(problems.report(), contains('two'));
    problems.clear();
  });
}
