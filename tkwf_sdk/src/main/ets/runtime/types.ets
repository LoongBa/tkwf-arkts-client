import { TkwfCancelToken } from './cancel';
import { WireObject } from './json_decode';

/**
 * Wire-level JSON object lives in `json_decode.ets` (single definition);
 * `Record` is the only supported map-like container for decoded JSON because
 * ArkTS has no index signatures and forbids `any` / `unknown`.
 */

export enum TkwfOperationKind {
  Query = 'query',
  Mutation = 'mutation',
}

/**
 * Explicit per-call context. ArkTS has no AsyncLocalStorage / Zone equivalent,
 * so tenant override, cancellation and timeout are passed as the optional last
 * parameter of every generated service method instead of ambient state.
 *
 * - `tenantId === undefined`: inherit host default / tenantIdProvider.
 * - `tenantId === null`: suppress `X-Tenant-Id` for this call.
 * - `tenantId === string`: send the trimmed id (blank string suppresses).
 */
export interface TkwfCallOptions {
  tenantId?: string | null;
  cancelToken?: TkwfCancelToken;
  timeoutMs?: number;
  /** Only used for retry eligibility of mutations and schema-declared variables. */
  idempotencyKey?: string;
}

export class TkwfRequest {
  field: string;
  kind: TkwfOperationKind;
  variables: WireObject | null;
  variableTypes: Record<string, string> | null;
  selection: string | null;
  sessionKey: string | null = null;
  bearerToken: string | null = null;
  tenantId: string | null = null;
  tenantSpecified: boolean = false;
  cancelToken: TkwfCancelToken | null = null;
  timeoutMs: number | null = null;
  idempotencyKey: string | null = null;

  constructor(
    field: string,
    kind: TkwfOperationKind,
    variables: WireObject | null = null,
    variableTypes: Record<string, string> | null = null,
    selection: string | null = null,
  ) {
    this.field = field;
    this.kind = kind;
    this.variables = variables;
    this.variableTypes = variableTypes;
    this.selection = selection;
  }

  withCallContext(
    sessionKey: string | null,
    bearerToken: string | null,
    tenantId: string | null,
    tenantSpecified: boolean,
    cancelToken: TkwfCancelToken | null,
    timeoutMs: number | null,
    idempotencyKey: string | null,
  ): TkwfRequest {
    const copy = new TkwfRequest(
      this.field,
      this.kind,
      this.variables,
      this.variableTypes,
      this.selection,
    );
    copy.sessionKey = sessionKey;
    copy.bearerToken = bearerToken;
    copy.tenantId = tenantId;
    copy.tenantSpecified = tenantSpecified;
    copy.cancelToken = cancelToken;
    copy.timeoutMs = timeoutMs;
    copy.idempotencyKey = idempotencyKey;
    return copy;
  }
}

/** Static operation metadata emitted by the ArkTS emitter. */
export class TkwfOperation {
  readonly field: string;
  readonly kind: TkwfOperationKind;
  readonly selection: string | null;
  readonly variableTypes: Record<string, string>;

  constructor(
    field: string,
    kind: TkwfOperationKind,
    selection: string | null = null,
    variableTypes: Record<string, string> | null = null,
  ) {
    this.field = field;
    this.kind = kind;
    this.selection = selection;
    this.variableTypes = variableTypes === null ? {} : variableTypes;
  }
}

