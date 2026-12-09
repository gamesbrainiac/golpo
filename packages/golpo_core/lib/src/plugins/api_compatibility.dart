/// Plugin API version negotiation (pure Dart).
library;

import 'package_error.dart';
import 'versions.dart';

/// The plugin API versions the host supports: one major and the highest minor
/// of that major.
class HostApiSupport {
  const HostApiSupport({required this.major, required this.minor});

  /// The single supported API major.
  final int major;

  /// The highest supported minor of [major].
  final int minor;
}

/// The plugin API the host supports. This is the only place the host version
/// is written.
const hostSupportedApi = HostApiSupport(major: 1, minor: 0);

/// Outcome of [checkApiCompatibility].
sealed class ApiCompatibilityResult {
  const ApiCompatibilityResult();
}

/// The plugin can run. [version] is the API version whose behaviour it
/// receives: the version it declared.
final class ApiCompatible extends ApiCompatibilityResult {
  const ApiCompatible(this.version);

  /// The plugin's declared API version.
  final ApiVersion version;
}

/// The plugin cannot run on this host. [error] is `package.api-too-new` or
/// `package.api-unsupported`.
final class ApiIncompatible extends ApiCompatibilityResult {
  const ApiIncompatible(this.error);

  /// Why the plugin is incompatible, with a message safe to show users.
  final PackageError error;
}

/// Checks a plugin's [declared] API version against [host].
///
/// A plugin is compatible when its major equals the host's major and its minor
/// is no greater than the host's minor. A newer major or minor reports
/// `package.api-too-new` (the app must be updated); an older major reports
/// `package.api-unsupported` (the plugin must be updated).
ApiCompatibilityResult checkApiCompatibility(
  ApiVersion declared, {
  HostApiSupport host = hostSupportedApi,
}) {
  final declaredText = 'plugin declares API $declared';
  final hostText = 'host supports API ${host.major}.${host.minor}';
  if (declared.major < host.major) {
    return ApiIncompatible(
      PackageError(
        PackageErrorCode.packageApiUnsupported,
        detail: '$declaredText, a retired major; $hostText',
      ),
    );
  }
  if (declared.major > host.major ||
      (declared.major == host.major && declared.minor > host.minor)) {
    return ApiIncompatible(
      PackageError(
        PackageErrorCode.packageApiTooNew,
        detail: '$declaredText, which is newer; $hostText',
      ),
    );
  }
  return ApiCompatible(declared);
}
