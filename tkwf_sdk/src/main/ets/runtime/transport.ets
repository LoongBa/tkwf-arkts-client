import { TkwfCancelToken } from './cancel';
import { RpcEventData } from './events';
import { WireObject } from './json_decode';
import { TkwfRetryConfig } from './retry';
import { TkwfOperationKind, TkwfRequest } from './types';

/** HTTP headers / GraphQL variable-type maps (ArkTS Record is the supported map). */
export type TkwfHeaders = Record<string, string>;

/** Credentials resolved fresh for every call. */
export class TkwfAuthCredentials {
  readonly sessionKey: string | null;
  readonly bearerToken: string | null;

  constructor(sessionKey: string | null, bearerToken: string | null) {
    this.sessionKey = sessionKey;
    this.bearerToken = bearerToken;
  }
}

/** Transport-neutral HTTP request value object. */
export class TkwfHttpRequest {
  readonly url: string;
  readonly method: string;
  readonly headers: TkwfHeaders;
  readonly body: string | null;

  constructor(url: string, method: string, headers: TkwfHeaders, body: string | null) {
    this.url = url;
    this.method = method;
    this.headers = headers;
    this.body = body;
  }
}

/** Transport-neutral HTTP response value object. */
export class TkwfHttpResponse {
  readonly statusCode: number;
  readonly headers: TkwfHeaders;
  readonly body: string;

  constructor(statusCode: number, headers: TkwfHeaders, body: string) {
    this.statusCode = statusCode;
    this.headers = headers;
    this.body = body;
  }
}

/**
 * Pluggable HTTP client used by BaseHttpTransport. The default implementation
 * wraps `@kit.NetworkKit` http (`HarmonyHttpClient`); tests inject a scripted
 * fake to drive the cross-SDK transport fixture.
 *
 * Error contract: network failures are reported as
 * `DomainClientError(NETWORK_ERROR)` and cancellation as
 * `DomainClientError(CANCELLED)` / `(TIMEOUT)`. Any other thrown value is a
 * programming error and is rethrown unchanged by the transport.
 */
export interface TkwfHttpClient {
  send(request: TkwfHttpRequest, cancelToken: TkwfCancelToken | null): Promise<TkwfHttpResponse>;
  close(): Promise<void>;
}

/** Request context handed to interceptors and retry logic. */
export class TkwfRequestContext {
  field: string;
  type: TkwfOperationKind;
  variables: WireObject | null;
  variableTypes: Record<string, string> | null;
  cancelToken: TkwfCancelToken | null;
  idempotencyKey: string | null;
  timestamp: string;

  constructor(
    field: string,
    type: TkwfOperationKind,
    variables: WireObject | null,
    variableTypes: Record<string, string> | null,
    cancelToken: TkwfCancelToken | null,
    timestamp: string,
    idempotencyKey: string | null = null,
  ) {
    this.field = field;
    this.type = type;
    this.variables = variables;
    this.variableTypes = variableTypes;
    this.cancelToken = cancelToken;
    this.timestamp = timestamp;
    this.idempotencyKey = idempotencyKey;
  }
}

/** Response context handed to `onResponse`. */
export class TkwfResponseContext {
  readonly data: WireObject;
  readonly durationMs: number;
  readonly request: TkwfRequestContext;
  readonly events: Array<RpcEventData> | null;

  constructor(
    data: WireObject,
    durationMs: number,
    request: TkwfRequestContext,
    events: Array<RpcEventData> | null,
  ) {
    this.data = data;
    this.durationMs = durationMs;
    this.request = request;
    this.events = events;
  }
}

/** Context handed to the request signing callback. */
export class TkwfSignContext {
  readonly url: string;
  readonly method: string;
  readonly headers: TkwfHeaders;
  readonly body: string | null;
  readonly timestamp: string;

  constructor(
    url: string,
    method: string,
    headers: TkwfHeaders,
    body: string | null,
    timestamp: string,
  ) {
    this.url = url;
    this.method = method;
    this.headers = headers;
    this.body = body;
    this.timestamp = timestamp;
  }
}

/** Request interceptor. May mutate the context in place or return a replacement. */
export type TkwfRequestInterceptor =
  (context: TkwfRequestContext) => Promise<TkwfRequestContext | null>;

/** Request signer; merges returned headers into the outgoing request. */
export type TkwfSignHandler =
  (context: TkwfSignContext) => Promise<Record<string, string>>;

/** Response observer (called once per successful transport call). */
export type TkwfResponseInterceptor = (context: TkwfResponseContext) => void;

export type TkwfTenantIdProvider = () => string | null;

/**
 * Options shared by HTTP-based transports.
 *
 * ArkTS has no named arguments; the class exposes mutable fields so callers
 * configure only what they need (`const o = new TkwfTransportOptions(url);
 * o.retry = ...;`).
 */
export class TkwfTransportOptions {
  url: string;
  retry: TkwfRetryConfig | null = null;
  tenantId: string | null = null;
  tenantIdProvider: TkwfTenantIdProvider | null = null;
  onRequest: TkwfRequestInterceptor | null = null;
  signHandler: TkwfSignHandler | null = null;
  onResponse: TkwfResponseInterceptor | null = null;
  httpClient: TkwfHttpClient | null = null;

  constructor(url: string) {
    this.url = url;
  }
}

/** Core transport contract: returns the full JSON response body. */
export abstract class TkwfTransport {
  abstract execute(request: TkwfRequest): Promise<WireObject>;

  /**
   * v4.10.188 (C-1 / R1 M-4): raw-result capability — true when execute() returns the flat
   * operation result (REST DTO) instead of a GraphQL `{data: {field: ...}}` envelope.
   * `TkwfService` uses this explicit flag to decode flat bodies directly.
   */
  isRawResult(): boolean {
    return false;
  }

  /** Releases resources; idempotent. */
  async close(): Promise<void> {
    // Default: nothing to release.
  }
}

/** Capability: raw GraphQL document execution (QueryBuilder). */
export abstract class TkwfRawGraphQLTransport extends TkwfTransport {
  abstract executeRawGraphQL(query: string, request: TkwfRequest): Promise<WireObject>;
}
