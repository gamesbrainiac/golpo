// Contract security tests (task 4.12 of add-plugin-runtime; plugin-host-api
// spec, "Download descriptor contract", "Content-key descriptors",
// "Host-confirmed acquisition", "Search contract", "Error taxonomy",
// "Host-mediated sign-in flow"; design D5, D7, D8 and the threat model D12).
//
// Each case plays a hostile or buggy plugin against the host and proves the
// host refuses it, with three assertions: the typed error (or the value
// stripped exactly as the contract says), no side effect (no content key
// written, no spend, no acquire call, no audit record, no token or cookie
// stored) and no plugin text or host internals in what the host reports.
//
// The plugins are small inline JavaScript bundles run in real QuickJS worker
// isolates under the real [PluginScheduler], called through the real
// [PluginGateway], whose answers the real `golpo_core` validators check; the
// acquisition cases drive the real core `AcquisitionController` over the
// real `GatewayAcquirePort`, and the sign-in cases the real
// [SignInService] with a fake presenter playing the sheet.
//
// Threat tags: every group name starts with the D12 rows it covers
// (`T4 ...`, `T8 T9 ...`), so a traceability check can find them.
//
// | file | cases |
// | --- | --- |
// | `contract_abuse/descriptor_cases.dart` | 1 off-allowlist file URL, 2 custom cipher or function |
// | `contract_abuse/acquire_cases.dart` | 3 acquire without confirmation, 4 token reuse, 5 ownership from search, 6 price or non-credit method |
// | `contract_abuse/text_and_sign_in_cases.dart` | 7 markup in error messages and titles, 8 script injection during sign-in |
//
// Nothing is shortened. Run this file alone, never two `dart test`
// processes in this package at once.
@Timeout(Duration(minutes: 4))
library;

import 'package:test/test.dart';

import 'contract_abuse/acquire_cases.dart';
import 'contract_abuse/descriptor_cases.dart';
import 'contract_abuse/harness.dart';
import 'contract_abuse/text_and_sign_in_cases.dart';

void main() {
  late AbuseRig rig;

  setUpAll(() async => rig = await AbuseRig.create());
  tearDownAll(() => rig.dispose());

  descriptorCases(() => rig);
  acquireCases(() => rig);
  textAndSignInCases(() => rig);
}
