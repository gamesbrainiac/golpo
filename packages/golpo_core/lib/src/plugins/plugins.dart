/// Plugin manifest, versions and package errors (pure Dart).
library;

    show
        ManifestParseResult,
        ManifestParsed,
        ManifestRejected,
        ManifestValidator,
        parseManifest,
        parseManifestJson;

export 'api_compatibility.dart';
export 'canonical_json.dart';
export 'manifest_parser.dart'
export 'manifest_validators.dart';
export 'package_error.dart';
export 'plugin_manifest.dart';
export 'strict_manifest_reader.dart';
export 'versions.dart';
