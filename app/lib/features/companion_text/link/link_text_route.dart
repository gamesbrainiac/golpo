/// The route of the Link a text screen (add-companion-texts task 1.17): a
/// child of the library book route, so going back returns to the book.
library;

import 'package:golpo/features/book_detail/library_book_route.dart';

/// Path under the book route.
const linkTextRoutePath = 'link-text';

/// Route name; the path parameter is `id`, the library book id.
const linkTextRouteName = 'linkText';

/// The route location of the Link a text screen of book [id].
String linkTextLocation(String id) =>
    '${libraryBookLocation(id)}/$linkTextRoutePath';
