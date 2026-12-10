/// Plugin entry-point result contracts: value types and validators
/// (plugin-host-api spec, task 4.2).
library;

export 'account_summary.dart';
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
export 'progress_entry.dart';
