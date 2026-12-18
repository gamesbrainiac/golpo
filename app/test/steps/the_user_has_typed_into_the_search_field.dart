import 'package:flutter_test/flutter_test.dart';

import 'the_user_types_into_the_search_field.dart';

/// Usage: the user has typed {'dun'} into the search field
Future<void> theUserHasTypedIntoTheSearchField(
  WidgetTester tester,
  String param1,
) => theUserTypesIntoTheSearchField(tester, param1);
