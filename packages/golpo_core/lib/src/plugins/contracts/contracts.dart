/// Plugin entry-point result contracts: value types and validators
/// (plugin-host-api spec, tasks 4.2 and 4.3).
library;

export 'account_summary.dart';
export 'acquire_result.dart';
export 'book_details.dart';
export 'book_item.dart'
    show
        CreditAvailability,
        FreeAvailability,
        OwnedAvailability,
        PluginAvailability,
        PluginBookItem,
        PluginSearchPage,
        validateSearchResult;
export 'contract_limits.dart';
export 'contract_reader.dart' show ContractContext, IssueLog;
export 'contract_result.dart';
export 'contract_text.dart'
    show
        PluginReleaseDate,
        canonicalLanguageTag,
        isValidOpaqueId,
        parseContractTimestamp,
        sanitizeDisplayText,
        TextShape;
export 'contract_url.dart' show checkContractUrl;
export 'download_descriptor.dart';
export 'item_tags.dart' show itemTagsAllowedFor, itemTagsSince;
export 'progress_entry.dart';
export 'text_download_descriptor.dart';
export 'text_item.dart';
