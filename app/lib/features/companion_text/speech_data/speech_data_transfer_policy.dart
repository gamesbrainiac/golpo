import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';

/// The connection rules of the speech data: those of every download
/// ([SecureTransferPolicy]: https only, no credentials, port 443, public
/// addresses, the certificate checked against the name), for each hop.
///
/// The first hop must be on the request's allowlist, which names one host.
/// That host sends on to a file server whose name changes with the region and
/// over time, so a redirect may lead to any public https host, each checked
/// with a list of exactly that host. Plugin packages are fetched by the same
/// rule (`PackageFetcher`), and for the same reason it is safe: what arrives
/// is trusted for its SHA-256, never for where it came from.
final class SpeechDataTransferPolicy implements TransferConnectionPolicy {
  const SpeechDataTransferPolicy([this._rules = const SecureTransferPolicy()]);

  final TransferConnectionPolicy _rules;

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    if (hop == 0) return _rules.check(request, target, hop: hop);
    final DomainAllowlist onlyThisHost;
    try {
      onlyThisHost = DomainAllowlist.parse([target.host]);
    } on DomainPatternException {
      return const ConnectionRefused('a redirect to an unusable host');
    }
    return _rules.check(
      TransferRequest(
        entryId: request.entryId,
        ordinal: request.ordinal,
        url: request.url,
        partFile: request.partFile,
        expectedBytes: request.expectedBytes,
        allowlist: onlyThisHost,
      ),
      target,
      hop: hop,
    );
  }
}
