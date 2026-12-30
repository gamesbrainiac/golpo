/// Golpo plugin host: installs plugin packages and (in later tasks) runs
/// plugins in the QuickJS sandbox behind the capability-gated host API.
library;

export 'package:golpo_core/net_io.dart';

export 'src/enrichment/book_enrichment_service.dart';
export 'src/enrichment/book_metadata_store.dart';
export 'src/enrichment/candidate_details.dart'
    show authorLineOf, detailValuesOf;
export 'src/enrichment/enrichment_cover_fetcher.dart';
export 'src/gateway/account_service.dart';
export 'src/gateway/content_key_store.dart';
export 'src/gateway/content_key_vault.dart';
export 'src/gateway/credit_ledger.dart';
export 'src/gateway/error_mapping.dart';
export 'src/gateway/gateway_acquire_port.dart';
export 'src/gateway/gateway_arguments.dart'
    show
        ArgumentProblem,
        PluginMetadataQuery,
        PluginSearchQuery,
        PluginTextQuery;
export 'src/gateway/gateway_descriptor_source.dart';
export 'src/gateway/gateway_plugins.dart';
export 'src/gateway/gateway_result.dart';
export 'src/gateway/gateway_search_port.dart';
export 'src/gateway/library_account_cache.dart';
export 'src/gateway/plugin_gateway.dart';
export 'src/gateway/preparing_detail_rules.dart';
export 'src/gateway/progress_sync.dart';
export 'src/gateway/spend_confirmation.dart';
export 'src/install/archive_reader.dart';
export 'src/install/bundled_plugins.dart';
export 'src/install/consent_request.dart';
export 'src/install/ed25519_strict.dart';
export 'src/install/install_layout.dart';
export 'src/install/install_outcome.dart';
export 'src/install/install_source.dart';
export 'src/install/installed_plugins.dart';
export 'src/install/installer.dart';
export 'src/install/link_updates.dart';
export 'src/install/manifest_file.dart';
export 'src/install/manifest_link.dart';
export 'src/install/never_released.dart';
export 'src/install/open_edition_only.dart';
export 'src/install/package_fetch.dart';
export 'src/install/package_integrity.dart';
export 'src/install/package_verifier.dart';
export 'src/install/permission_diff.dart';
export 'src/install/plugin_state.dart';
export 'src/install/publisher_keys.dart';
export 'src/install/remove.dart';
export 'src/install/repo_resolver.dart';
export 'src/install/rotation_source.dart';
export 'src/install/secret_settings_update.dart';
export 'src/install/signature_file.dart';
export 'src/install/unpacked_source.dart';
export 'src/install/unpacked_validation.dart';
export 'src/install/update.dart';
export 'src/install/update_check_store.dart';
export 'src/logging/log_store.dart';
export 'src/logging/logged_transfer_engine.dart'
    show LoggedTransferEngine, LoggedTransferRecovery;
export 'src/logging/plugin_library_feature.dart';
export 'src/logging/redaction.dart';
export 'src/logging/request_log.dart'
    show
        PluginRequestInfo,
        PluginRequestLog,
        PluginRequestTrace,
        RequestCause,
        RequestPurpose,
        RequestStage;
export 'src/logging/request_log_detail.dart'
    show RequestBodyNote, RequestLogDetail;
export 'src/logging/secret_registry.dart'
    show InMemorySecretRegistry, SecretMatcher, SecretRegistry, redactionMarker;
export 'src/plugin_host.dart';
export 'src/policy.dart';
export 'src/runtime/host_bridge.dart';
export 'src/runtime/library_suspension_store.dart';
export 'src/runtime/plugin_runtime.dart' hide PluginRuntimeTesting;
export 'src/runtime/plugin_scheduler.dart' hide PluginSchedulerTesting;
export 'src/runtime/runtime_errors.dart';
export 'src/runtime/runtime_state.dart';
export 'src/runtime/watchdog.dart';
export 'src/runtime/worker_protocol.dart' show SandboxLimits;
export 'src/samples/sample_fetcher.dart';
export 'src/services/dev_hosts.dart'
    show
        DevHostOverrides,
        DevHostsForPlatform,
        devHostsForPlatform,
        normalizeDevCaPem;
export 'src/services/host_api.dart';
export 'src/services/host_service_router.dart';
export 'src/services/host_services_directory.dart';
export 'src/services/library_plugin_settings_store.dart';
export 'src/services/plugin_cookie_jar.dart'
    show
        CapturedCookie,
        CookieLimits,
        JarCookie,
        PluginCookieJar,
        PluginCookieStore;
export 'src/services/plugin_crypto_service.dart';
export 'src/services/plugin_errors.dart';
export 'src/services/plugin_fetch_service.dart'
    hide EncodedBody, prepareFetchArguments;
export 'src/services/plugin_settings_service.dart';
export 'src/services/plugin_storage_service.dart'
    hide EncodedStorageValue, prepareStorageSet;
export 'src/services/secret_settings_store.dart';
export 'src/services/secure_http_client.dart';
export 'src/services/secure_key_value_store.dart';
export 'src/services/secure_storage_service.dart';
export 'src/services/sign_in_callback.dart';
export 'src/services/sign_in_presenter.dart';
export 'src/services/sign_in_service.dart';
export 'src/trust/first_party_keys.dart';
export 'src/trust/key_rotation.dart';
export 'src/trust/plugin_locks.dart';
export 'src/trust/revocation_enforcer.dart';
export 'src/trust/revocation_list.dart';
export 'src/trust/revocation_service.dart';
export 'src/trust/trust_store.dart';
