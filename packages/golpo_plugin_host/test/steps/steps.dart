/// Entry point for the domain step definitions of `golpo_plugin_host`: the
/// plugin runtime capabilities (`pluginHostCapabilities` in `golpo_bdd`).
///
/// Add a function `void registerXxxSteps(StepRegistry registry)` in a file
/// next to this one and call it from [buildHostDomainRegistry].
library;

import 'package:golpo_bdd/golpo_bdd.dart';

import 'account_steps.dart';
import 'any_website_choice_steps.dart';
import 'app_wiring_steps.dart';
import 'book_details_steps.dart';
import 'cookie_jar_steps.dart';
import 'crypto_steps.dart';
import 'enrichment_steps.dart';
import 'host_object_steps.dart';
import 'leftover_secrets_steps.dart';
import 'link_update_steps.dart';
import 'management_lifecycle_steps.dart';
import 'management_update_steps.dart';
import 'manifest_link_steps.dart';
import 'open_edition_only_steps.dart';
import 'open_library_steps.dart';
import 'plugin_host_api_entry_points_steps.dart';
import 'plugin_host_api_steps.dart';
import 'plugin_package_steps.dart';
import 'plugin_sandbox_steps.dart';
import 'preparing_detail_steps.dart';
import 'release_server_steps.dart';
import 'request_log_steps.dart';
import 'reserved_id_steps.dart';
import 'revocation_steps.dart';
import 'same_id_install_steps.dart';
import 'secret_settings_steps.dart';
import 'secure_fetch_steps.dart';
import 'secure_storage_steps.dart';
import 'settings_log_steps.dart';
import 'storage_steps.dart';
import 'store_edition_steps.dart';
import 'texts_steps.dart';
import 'update_source_steps.dart';

/// Builds the registry used to run this package's `@domain` features.
StepRegistry buildHostDomainRegistry() {
  final registry = StepRegistry();
  registerAccountSteps(registry);
  registerAnyWebsiteChoiceSteps(registry);
  registerAppWiringSteps(registry);
  registerBookDetailsSteps(registry);
  registerCookieJarSteps(registry);
  registerCryptoSteps(registry);
  registerEnrichmentSteps(registry);
  registerHostObjectSteps(registry);
  registerLeftoverSecretsSteps(registry);
  registerLinkUpdateSteps(registry);
  registerManagementLifecycleSteps(registry);
  registerManagementUpdateSteps(registry);
  registerManifestLinkSteps(registry);
  registerOpenEditionOnlySteps(registry);
  registerOpenLibrarySteps(registry);
  registerPluginHostApiEntryPointSteps(registry);
  registerPluginHostApiSteps(registry);
  registerPluginPackageSteps(registry);
  registerPluginSandboxSteps(registry);
  registerPreparingDetailSteps(registry);
  registerReleaseServerSteps(registry);
  registerRequestLogSteps(registry);
  registerReservedIdSteps(registry);
  registerRevocationSteps(registry);
  registerSameIdInstallSteps(registry);
  registerSecretSettingsSteps(registry);
  registerSecureFetchSteps(registry);
  registerSecureStorageSteps(registry);
  registerSettingsLogSteps(registry);
  registerStorageSteps(registry);
  registerStoreEditionSteps(registry);
  registerTextsSteps(registry);
  registerUpdateSourceSteps(registry);
  return registry;
}
