import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookup, BookLookupOutcome;

import '../support/candidate_harness.dart';
import '../support/library_harness.dart';

/// Usage: a source needs a sign-in the user has not made
Future<void> aSourceNeedsASigninTheUserHasNotMade(WidgetTester tester) async {
  final book = await testLibrary.addBook('Dune');
  await testLibrary.addBook('Emma');
  fakeDetails.sourcePlugins = [
    (id: 'open-library', name: 'Open Library'),
    (id: 'example-club', name: 'Example Club'),
  ];
  fakeDetails.missingBy[book.id] = [
    const BookLookup(BookLookupOutcome.filled, signInNeeded: {'example-club'}),
  ];
  await searchWholeLibrary(tester);
}
