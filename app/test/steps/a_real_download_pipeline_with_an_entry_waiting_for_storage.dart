import 'package:flutter_test/flutter_test.dart';

import '../support/storage_recheck_world.dart';

/// Usage: a real download pipeline with an entry waiting for storage
Future<void> aRealDownloadPipelineWithAnEntryWaitingForStorage(
  WidgetTester tester,
) => startWaitingPipeline(tester);
