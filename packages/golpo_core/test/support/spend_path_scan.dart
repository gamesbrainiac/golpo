/// The structural half of "No spend path skips the confirmation" (task 4.4 of
/// add-search-and-downloads): every step between a tap and a plugin's
/// `acquire`, with the only places in the shipped Dart code that may take it.
///
/// The types already make most shortcuts impossible: `PluginGateway.acquire`
/// takes a `SpendConfirmation`, `AcquirePort.acquire` an `ApprovalRedeemed`
/// and `AcquisitionController.acquire` a `SpendApproval`, and each of the three
/// has one private constructor. What Dart cannot forbid is a new caller of a
/// public step (a second `confirm()` without the sheet, a call of the
/// scheduler that names `acquire` itself, another `AcquirePort`). This scan
/// pins those: a new caller, tear-off or implementation anywhere in
/// `app/lib` or `packages/*/lib` is a violation until it is listed here,
/// which a reviewer sees.
library;

import 'dart:io';

/// One step of the spend chain and who may take it.
final class SpendPathRule {
  SpendPathRule(this.name, String pattern, this.allowed)
    : pattern = RegExp(pattern);

  final String name;
  final RegExp pattern;

  /// How often [pattern] may match, by path from the repository root.
  final Map<String, int> allowed;
}

const _controller =
    'packages/golpo_core/lib/acquisition/acquisition_controller.dart';
const _gateway =
    'packages/golpo_plugin_host/lib/src/gateway/plugin_gateway.dart';
const _port =
    'packages/golpo_plugin_host/lib/src/gateway/gateway_acquire_port.dart';
const _confirmation =
    'packages/golpo_plugin_host/lib/src/gateway/spend_confirmation.dart';
const _runtime = 'packages/golpo_plugin_host/lib/src/runtime';
const _spend = 'app/lib/features/book_detail/plugin_book_spend.dart';
const _providers = 'app/lib/features/book_detail/plugin_book_providers.dart';
const _ports = 'app/lib/features/book_detail/plugin_book_ports.dart';

/// The chain, from the user's tap down to the sandbox.
final spendPathRules = [
  SpendPathRule(
    'opens the confirmation sheet',
    r'\bshowSpendConfirmationSheet\b',
    {
      'app/lib/features/plugins/confirm/spend_confirmation_sheet.dart': 1,
      _spend: 1,
    },
  ),
  // `confirm()` means "the user tapped Confirm": only the sheet's flow.
  SpendPathRule(
    'confirms for the user',
    r'(?<!ActionGate)\.\s*confirm\b(?=\s*(\(\s*\)|;))',
    {_spend: 1},
  ),
  SpendPathRule('makes an approval', r'\bSpendApproval\s*\.\s*(_|new)\b', {
    // The constructor and the one call, in confirm().
    _controller: 2,
  }),
  SpendPathRule('redeems an approval', r'\bredeemApproval\b', {_controller: 2}),
  SpendPathRule(
    'makes a redeemed approval',
    r'\bApprovalRedeemed\s*\.\s*(_|new)\b',
    {_controller: 2},
  ),
  // Any receiver, call or tear-off.
  SpendPathRule('calls acquire', r'\.\s*acquire\b', {
    _spend: 1, // controller.acquire(approval)
    _controller: 1, // the port, with the redeemed approval
    _port: 1, // the gateway, with the confirmation
    _providers: 1, // hands the port to the controller
  }),
  SpendPathRule(
    'implements the acquire port',
    r'\b(implements|extends|with|on)\b[^{;()]*\bAcquirePort\b',
    {
      _port: 1,
      _ports: 1, // answers "unavailable" while no host runs
      'packages/golpo_core/lib/acquisition/testing.dart': 1,
    },
  ),
  SpendPathRule(
    'makes the acquire port',
    r'\bGatewayAcquirePort\s*(\(|\.new\b)',
    {_port: 1, _ports: 1},
  ),
  SpendPathRule(
    'makes a confirmation issuer',
    r'\bSpendConfirmationIssuer\s*(\(|\.new\b)',
    {_confirmation: 1, _providers: 1},
  ),
  SpendPathRule(
    'mints a confirmation',
    r'\b(issueForRedeemedApproval|issueAfterUserConfirmed)\b',
    // Both definitions, and the port's one call.
    {_confirmation: 2, _port: 1},
  ),
  SpendPathRule('redeems a confirmation', r'\bredeemForAcquire\b', {
    _confirmation: 1,
    _gateway: 1,
  }),
  SpendPathRule(
    'names the acquire entry point',
    r'''['"]acquire['"]''',
    {
      'packages/golpo_core/lib/src/plugins/entry_points.dart': 1, // the list
      'packages/golpo_plugin_host/lib/src/policy.dart': 1, // its deadline
      // Refuses a sign-in during a spend: compares the name, never calls.
      'packages/golpo_plugin_host/lib/src/services/sign_in_service.dart': 1,
      _gateway: 1,
    },
  ),
  // A call on any receiver, or a tear-off from a scheduler, runtime or
  // sandbox. The runtime takes any entry point name, so nobody but the gateway may
  // call it, whatever the name looks like at the call.
  SpendPathRule(
    'calls into a plugin',
    r'(?<!\?)\.\s*call\s*\(|\w*(cheduler|untime|andbox)\s*\.\s*call\b',
    {
      _gateway: 1, // scheduler.call, in _runCall
      '$_runtime/plugin_scheduler.dart': 1, // the runtime
      '$_runtime/plugin_worker.dart': 2, // the worker, the sandbox
    },
  ),
  // A name taken from the entry-point lists would hide the literal.
  SpendPathRule('reads the entry-point lists', r'\.\s*entryPoints\b', {
    'packages/golpo_core/lib/src/plugins/entry_points.dart': 1,
    _gateway: 1, // the capability gate
    '$_runtime/plugin_scheduler.dart': 1,
    '$_runtime/plugin_worker.dart': 1,
    '$_runtime/worker_protocol.dart': 1,
  }),
];

/// [source] without `//` comments.
String withoutComments(String source) => source.replaceAll(RegExp('//.*'), '');

/// What breaks the chain in [sources] (code by path from the repository
/// root), one line each; empty when every step is taken only where allowed.
List<String> spendPathViolations(Map<String, String> sources) {
  final code = {
    for (final MapEntry(:key, :value) in sources.entries)
      key: withoutComments(value),
  };
  return [
    for (final rule in spendPathRules)
      for (final path in {...code.keys, ...rule.allowed.keys})
        if (rule.pattern.allMatches(code[path] ?? '').length case final found
            when found != (rule.allowed[path] ?? 0))
          '$path ${rule.name} $found time(s), '
              '${rule.allowed[path] ?? 0} allowed',
  ];
}

/// Steps of the chain in [sources] that would let a spend through without the
/// plugin's generation (its version and account), one line each: a maker of an
/// approval or a confirmation that leaves it out, a gateway or runtime call
/// that does not compare it.
List<String> unboundSpends(Map<String, String> sources) {
  String code(String path) => withoutComments(sources[path] ?? '');
  final out = <String>[];
  for (final (path, type) in [
    (_controller, 'SpendApproval'),
    (_controller, 'ApprovalRedeemed'),
    (_confirmation, 'SpendConfirmation'),
  ]) {
    final source = code(path);
    final makers = RegExp('\\b$type\\s*\\._\\(').allMatches(source);
    if (makers.length < 2) out.add('$path no longer makes $type');
    for (final m in makers) {
      final arguments = _balanced(source, m.end - 1);
      // The declaration requires it; a call passes it.
      if (!RegExp(r'\brequired this\.pluginGeneration\b|\bpluginGeneration:')
          .hasMatch(arguments)) {
        out.add('$path makes $type without pluginGeneration');
      }
    }
  }
  if (!RegExp(r'generation:\s*confirmation\.pluginGeneration\b')
      .hasMatch(code(_gateway))) {
    out.add('$_gateway calls acquire without the generation');
  }
  // The comparison, then the call, with nothing awaited in between.
  final compared = RegExp(
    r'pending\.generation\s*!=\s*now\.number\s*\)\s*\{\s*throw\b'
    r'(?:(?!\bawait\b)[\s\S])*?\brt\s*\.\s*call\(',
  );
  if (!compared.hasMatch(code('$_runtime/plugin_scheduler.dart'))) {
    out.add('the scheduler hands a call over without comparing');
  }
  return out;
}

/// The text from the bracket at [open] to its partner.
String _balanced(String source, int open) {
  var depth = 0;
  for (var i = open; i < source.length; i++) {
    if (source[i] == '(') depth++;
    if (source[i] == ')' && --depth == 0) return source.substring(open, i);
  }
  return source.substring(open);
}

/// Every Dart file under `app/lib` and every package's `lib`, by path from
/// [repoRoot].
Map<String, String> shippedSources(Directory repoRoot) {
  final root = repoRoot.path;
  final libs = [
    Directory('$root/app/lib'),
    for (final p in Directory('$root/packages').listSync())
      if (p is Directory) Directory('${p.path}/lib'),
  ];
  return {
    for (final lib in libs)
      if (lib.existsSync())
        for (final f in lib.listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart'))
            f.path.substring(root.length + 1).replaceAll(r'\', '/'): f
                .readAsStringSync(),
  };
}
