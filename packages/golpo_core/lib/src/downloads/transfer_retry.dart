/// When a transfer engine tries again (spec "Resumable range transfers",
/// scenario "Retry with backoff"): pure, so the schedule is tested without
/// a network or a clock.
library;

import 'download_limits.dart';

/// The wait before retry number [retry] (1 for the first retry) of one
/// file, or null when no retry is left and the transfer fails.
///
/// Exponential: [DownloadLimits.transferRetryBase] doubled per retry, never
/// above [DownloadLimits.transferRetryMaxDelay] (2, 4, 8, 16 and 32 s), at
/// most [DownloadLimits.maxTransferRetries] times. A server's [retryAfter]
/// (429 or 503) is honoured when it is longer than the backoff, up to
/// [DownloadLimits.maxRetryAfter]; a longer one is not waited for (null),
/// so a server cannot park a download for hours.
Duration? transferRetryDelay(int retry, {Duration? retryAfter}) {
  if (retry < 1 || retry > DownloadLimits.maxTransferRetries) return null;
  var backoff = DownloadLimits.transferRetryBase;
  for (var i = 1; i < retry; i++) {
    backoff *= 2;
    if (backoff >= DownloadLimits.transferRetryMaxDelay) {
      backoff = DownloadLimits.transferRetryMaxDelay;
      break;
    }
  }
  if (retryAfter == null || retryAfter <= backoff) return backoff;
  return retryAfter > DownloadLimits.maxRetryAfter ? null : retryAfter;
}
