import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo_core/golpo_core.dart';

import 'method_channel_document_access.dart';

/// Read-only access to the documents the user granted (add-library design
/// L1): the real method channel; tests override it with a fake.
final documentAccessProvider = Provider<DocumentAccess>(
  (ref) => MethodChannelDocumentAccess(),
);
