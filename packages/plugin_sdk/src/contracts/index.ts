// Result contracts: the app's validators for what each entry point returns, in TypeScript.
export { IssueLog, ObjectReader } from './reader.js';
export type { ContractContext } from './reader.js';
export { INVALID_DESCRIPTOR, INVALID_OUTPUT, UNSUPPORTED_CIPHER, issueMessage, reject, rejectionMessage } from './result.js';
export type {
  ContractAccepted,
  ContractIssue,
  ContractReason,
  ContractRejected,
  ContractRejection,
  ContractResult,
  FaultReason,
  IssueKind,
} from './result.js';
export { itemTagsAllowed } from './tags.js';
export { canonicalLanguageTag, isValidOpaqueId, parseContractTimestamp, sanitizeDisplayText } from './text.js';
export { checkContractUrl } from './url.js';
export {
  validateAccountSummary,
  validateAcquireResult,
  validateDetails,
  validateDownloadDescriptor,
  validateMetadataResult,
  validateProgressPull,
  validatePushResult,
  validateSearchResult,
  validateSignInResult,
  validateTextDownloadDescriptor,
  validateTextSearchResult,
} from './validators.js';
