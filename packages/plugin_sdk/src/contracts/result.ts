// Outcomes of contract validation, as the app's validators report them
// (packages/golpo_core/lib/src/plugins/contracts/contract_result.dart): the validated value with the
// issues found on the way, or a whole-result rejection.

/** The `plugin-fault` reason a contract rejection maps to by default. */
export const INVALID_OUTPUT = 'invalid-output';
/** The `plugin-fault` reason of a refused download descriptor. */
export const INVALID_DESCRIPTOR = 'invalid-descriptor';
/** The `plugin-fault` reason of a content key whose scheme is not one of the host's ciphers. */
export const UNSUPPORTED_CIPHER = 'unsupported-cipher';

/** The machine-readable reasons of an issue or rejection (`ContractReason`). */
export type ContractReason =
  | 'not-an-object'
  | 'not-a-list'
  | 'missing-field'
  | 'wrong-type'
  | 'empty'
  | 'too-long'
  | 'out-of-range'
  | 'invalid-id'
  | 'duplicate-id'
  | 'id-mismatch'
  | 'invalid-url'
  | 'url-not-allowed'
  | 'unknown-value'
  | 'unsupported-availability'
  | 'invalid-date'
  | 'invalid-language'
  | 'future-timestamp'
  | 'too-many'
  | 'truncated'
  | 'invalid-encoding'
  | 'forbidden-header'
  | 'unexpected-field'
  | 'content-key-not-allowed'
  | 'format-mismatch'
  | 'needs-newer-api'
  | 'reserved-tag'
  | 'price-tag'
  | 'duplicate-tag';

export type FaultReason = typeof INVALID_OUTPUT | typeof INVALID_DESCRIPTOR | typeof UNSUPPORTED_CIPHER;

/** What happened to the data an issue is about. */
export type IssueKind = 'item-dropped' | 'field-dropped' | 'truncated';

/** One thing the app drops or cuts, for the plugin log. */
export interface ContractIssue {
  readonly kind: IssueKind;
  /** Field path, such as `items[3].title`. */
  readonly path: string;
  readonly reason: ContractReason;
  readonly index?: number;
}

/** `<kind> <path> <reason>`, the text the app logs. */
export const issueMessage = (i: ContractIssue): string => `${i.kind} ${i.path} ${i.reason}`;

/** Why a whole result was refused. */
export interface ContractRejection {
  readonly reason: ContractReason;
  /** Field path of the offending value, empty for the result itself. */
  readonly path: string;
  readonly faultReason: FaultReason;
}

/** The text the app logs for a rejection: `<faultReason> [<path> ]<reason>`. */
export const rejectionMessage = (r: ContractRejection): string => `${r.faultReason} ${r.path === '' ? '' : `${r.path} `}${r.reason}`;

export interface ContractAccepted<T> {
  readonly ok: true;
  readonly value: T;
  /** At most `maxReportedIssues`; `omitted` counts the rest. */
  readonly issues: readonly ContractIssue[];
  readonly omitted: number;
}

export interface ContractRejected {
  readonly ok: false;
  readonly rejection: ContractRejection;
}

export type ContractResult<T> = ContractAccepted<T> | ContractRejected;

export const reject = (reason: ContractReason, path: string, faultReason: FaultReason = INVALID_OUTPUT): ContractRejected => ({
  ok: false,
  rejection: { reason, path, faultReason },
});
