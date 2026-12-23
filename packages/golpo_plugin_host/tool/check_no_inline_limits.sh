#!/usr/bin/env bash
# Fails when a limit literal appears in lib/src outside policy.dart (task 2.17,
# design D17: every limit is a named constant in policy.dart, or in one of
# golpo_core's limit files that policy.dart references).
#
# Flagged, per line (comments and string contents are ignored first):
#   1. an integer literal of 3 or more digits (1000, 4096; not 0x hex, not
#      decimals, not part of an identifier such as sha256);
#   2. a `1 << n` size;
#   3. a `Duration(...)` constructor whose arguments contain a digit;
#   4. a declaration of a constant named max*/min* (or ending in Limit,
#      Timeout, Grace, Backoff, Deadline, Budget, Quota) whose value contains a
#      digit, even with fewer than 3 digits (`const maxKeys = 4;`).
#
# A line that is genuinely not a limit (protocol constant, bit mask, HTTP
# status, port, hash size, format version) carries
#     // not-a-limit: <reason>
# on the same line or on the line directly above (for a declaration or call
# spread over lines: on its first line). The reason is mandatory.
#
# Files never checked: policy.dart, policy_table.dart (it only names
# constants), *.g.dart (generated), src/testing/ (test support, never
# shipped: `package:golpo_plugin_host/testing.dart`).
#
# usage: tool/check_no_inline_limits.sh [dir]     (default: ../lib/src)
# exit 0: clean; exit 1: violations listed as file:line: text.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$here/.."
root="${1:-lib/src}"

# GNU xargs (Linux) returns 123 when the command it ran exited 1..125, BSD xargs (macOS) passes the
# status through; the perl program exits 1 for violations, so 123 is mapped back to the documented 1.
set +e
find "$root" -name '*.dart' ! -name '*.g.dart' ! -name policy.dart \
  ! -name policy_table.dart ! -path '*/src/testing/*' -print0 | sort -z |
  xargs -0 perl -e '
use strict; use warnings;
my ($bad, $optouts) = (0, 0);
my $name_re = qr/(?:\b(?:max|min)[A-Z_]\w*|\w*(?:Limit|Timeout|Grace|Backoff|Deadline|Budget|Quota))/;
for my $file (@ARGV) {
  open(my $fh, "<", $file) or die "$file: $!";
  my @raw = <$fh>; close $fh; chomp @raw;
  # Code view: comments and string contents blanked, line structure kept.
  my $text = join("\n", @raw);
  my @code;
  my $i = 0; my $n = length $text; my $out = "";
  while ($i < $n) {
    my $c = substr($text, $i, 1); my $d = substr($text, $i, 2);
    if ($d eq "//") { $i++ while $i < $n && substr($text, $i, 1) ne "\n"; next; }
    if ($d eq "/*") { my $e = index($text, "*/", $i + 2); $e = $n - 2 if $e < 0;
      $out .= join("", map { $_ eq "\n" ? "\n" : " " } split //, substr($text, $i, $e + 2 - $i)); $i = $e + 2; next; }
    if ($c eq "\x27" || $c eq "\"") {
      my $raw = $i > 0 && substr($text, $i - 1, 1) eq "r";
      my $q = $c; $out .= $q; $i++;
      while ($i < $n) {
        my $ch = substr($text, $i, 1);
        if (!$raw && $ch eq "\\") { $i += 2; next; }
        if ($ch eq $q) { last; }
        $out .= "\n" if $ch eq "\n";
        $i++;
      }
      $out .= $q; $i++; next;
    }
    $out .= $c; $i++;
  }
  @code = split(/\n/, $out, -1);
  my $joined = join("\n", @code);
  my %hit;
  for my $ln (0 .. $#code) {
    my $l = $code[$ln];
    $hit{$ln} = 1 if $l =~ /(?:^|[^A-Za-z0-9_.])[0-9]{3,}(?![0-9.]|[xX])/ && $l !~ /0[xX][0-9a-fA-F]*[0-9]{3,}/;
    $hit{$ln} = 1 if $l =~ /\b1\s*<<\s*\w/;
    $hit{$ln} = 1 if $l =~ /\b(?:const|final)\s+(?:(?:int|double|num|Duration)\s+)?_?$name_re\s*=[^;]*[0-9]/;
  }
  # Duration( ... ) with a digit in its arguments, possibly over lines.
  my $pos = 0;
  while ($joined =~ /Duration\(([^()]*)\)/g) {
    my $args = $1; my $start = $-[0];
    next unless $args =~ /[0-9]/;
    my $ln = () = substr($joined, 0, $start) =~ /\n/g;
    $hit{$ln} = 1;
  }
  for my $ln (sort { $a <=> $b } keys %hit) {
    my $here = $raw[$ln]; my $prev = $ln > 0 ? $raw[$ln - 1] : "";
    my $marker = qr{//\s*not-a-limit:\s*(\S.*)$};
    if ($here =~ $marker || $prev =~ /^\s*$marker/) { $optouts++; next; }
    my $text = $here; $text =~ s/^\s+//;
    print "$file:" . ($ln + 1) . ": limit literal outside policy.dart: $text\n";
    $bad++;
  }
}
print STDERR "check_no_inline_limits: $bad violation(s), $optouts opt-out(s)\n";
exit($bad ? 1 : 0);
'
status=$?
set -e
[ "$status" -ne 123 ] || status=1
exit "$status"
