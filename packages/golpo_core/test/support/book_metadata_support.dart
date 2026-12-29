import 'package:golpo_core/golpo_core.dart';

/// Every known or cleared detail as `value @ source`, to compare.
Map<String, String> describeMetadata(BookMetadata? metadata) => {
  if (metadata != null)
    for (final field in MissingDetail.values)
      if (metadata[field] case final detail
          when detail.value != null || detail.isCleared)
        field.name:
            '${detail.isCleared ? 'cleared' : detail.value} '
            '@ ${detail.source}',
};
