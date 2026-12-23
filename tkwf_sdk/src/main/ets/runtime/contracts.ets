import { TKW_TIMEOUT_CANCEL_REASON, TkwfCancelLink, TkwfCancelToken } from './cancel';
import { DomainClientError, TkwfErrorCodes } from './error';
import { WireObject } from './json_decode';
import {
  TkwfAuthCredentials,
  TkwfRawGraphQLTransport,
  TkwfTransport,
} from './transport';
import {
  TkwfCallOptions,
  TkwfOperation,
  TkwfOperationKind,
  TkwfRequest,
} from './types';

/** Host callbacks a TkwfContext needs (implemented by TkwfHost). */
export interface TkwfContextDelegate {
  getTransport(): TkwfTransport;
  /** Resolves the current credentials on every call (never cached). */
  resolveAuth(): TkwfAuthCredentials;
  /** Routes an error through handleError; implementations must not swallow it. */
  dispatchError(error: DomainClientError): Promise<void>;
}

/** Normalises any thrown value to a DomainClientError. */
export function normalizeClientError(err: Object): DomainClientError {
  if (err instanceof DomainClientError) {
    return err;
  }
  const message = err instanceof Error ? err.message : String(err);
  return new DomainClientError(message, TkwfErrorCodes.unknown, {
    causeError: err instanceof Error ? err : null,
  });
}

/** Effective call after merging auth, tenant override, cancellation and timeout. */
class TkwfEffectiveCall {
  readonly request: TkwfRequest;
  private readonly timerId: number;
  private readonly link: TkwfCancelLink | null;

  constructor(
    request: TkwfRequest,
    timerId: number,
    link: TkwfCancelLink | null,
  ) {
    this.request = request;
    this.timerId = timerId;
    this.link = link;
  }

  dispose(): void {
    if (this.timerId >= 0) {
      clearTimeout(this.timerId);
    }
    if (this.link !== null) {
      this.link.dispose();
    }
  }
}

/**
 * Per-call execution context handed to generated services, query builders and
 * the built-in login helpers.
 *
 * ArkTS has no Zone/AsyncLocalStorage, so every generated method accepts an
 * explicit optional `TkwfCallOptions` last parameter; this class turns those
 * options into the effective request (tenant header state, merged cancel/timeout
 * token, idempotency key) and resolves credentials at call time.
 */
export class TkwfContext {
  readonly delegate: TkwfContextDelegate;

  constructor(delegate: TkwfContextDelegate) {
    this.delegate = delegate;
  }

  get transport(): TkwfTransport {
    return this.delegate.getTransport();
  }

  private async buildEffective(
    base: TkwfRequest,
    options: TkwfCallOptions | null,
  ): Promise<TkwfEffectiveCall> {
    const auth = this.delegate.resolveAuth();

    // Three-state tenant override: undefined = inherit host default,
    // null or blank = suppress, string = explicit trimmed id.
    let tenantId: string | null = null;
    let tenantSpecified = false;
    if (options !== null && options.tenantId !== undefined) {
      tenantSpecified = true;
      const rawTenant = options.tenantId;
      if (rawTenant !== null) {
        const trimmed = rawTenant.trim();
        tenantId = trimmed.length === 0 ? null : trimmed;
      }
    }

    const callerToken: TkwfCancelToken | null =
      options !== null && options.cancelToken !== undefined
        ? options.cancelToken
        : null;
    const timeoutMs: number | null =
      options !== null && options.timeoutMs !== undefined
        ? options.timeoutMs
        : null;
    if (
      timeoutMs !== null &&
      (!Number.isFinite(timeoutMs) || timeoutMs <= 0)
    ) {
      throw new DomainClientError(
        'timeoutMs must be a positive finite number.',
        TkwfErrorCodes.invalidArgument,
      );
    }

    let effectiveToken: TkwfCancelToken | null = callerToken;
    let timerId = -1;
    let link: TkwfCancelLink | null = null;
    if (timeoutMs !== null) {
      const timeoutToken = new TkwfCancelToken();
      const combined = new TkwfCancelToken();
      link = new TkwfCancelLink(combined);
      link.link(callerToken);
      link.link(timeoutToken);
      timerId = setTimeout(() => {
        timeoutToken.cancel(TKW_TIMEOUT_CANCEL_REASON);
      }, timeoutMs);
      effectiveToken = combined;
    }

    const idempotencyKey: string | null =
      options !== null && options.idempotencyKey !== undefined
        ? options.idempotencyKey
        : null;
    const effective = base.withCallContext(
      auth.sessionKey,
      auth.bearerToken,
      tenantId,
      tenantSpecified,
      effectiveToken,
      timeoutMs,
      idempotencyKey,
    );
    return new TkwfEffectiveCall(effective, timerId, link);
  }

  /** Executes one operation; dispatches every failure once before rethrowing. */
  async executeRequest(
    request: TkwfRequest,
    options: TkwfCallOptions | null = null,
  ): Promise<WireObject> {
    let prepared: TkwfEffectiveCall | null = null;
    try {
      prepared = await this.buildEffective(request, options);
      return await this.delegate.getTransport().execute(prepared.request);
    } catch (err) {
      const error = normalizeClientError(err as Object);
      await this.delegate.dispatchError(error);
      throw error;
    } finally {
      if (prepared !== null) {
        prepared.dispose();
      }
    }
  }

  /**
   * v4.10.185 (C-33, R1-C2): executes one operation through the single
   * effective-call pipeline (buildEffective: auth/tenant/cancel/timeout/
   * idempotency + timer/link cleanup) WITHOUT dispatching errors to user /
   * global handlers. Used by best-effort logout / silent ping (`sendRaw`).
   */
  async executeRequestRaw(
    request: TkwfRequest,
    options: TkwfCallOptions | null = null,
  ): Promise<WireObject> {
    let prepared: TkwfEffectiveCall | null = null;
    try {
      prepared = await this.buildEffective(request, options);
      return await this.delegate.getTransport().execute(prepared.request);
    } finally {
      if (prepared !== null) {
        prepared.dispose();
      }
    }
  }

  /** Executes a raw GraphQL document (QueryBuilder). */
  async executeRawGraphQL(
    query: string,
    options: TkwfCallOptions | null = null,
  ): Promise<WireObject> {
    const tx = this.delegate.getTransport();
    if (!(tx instanceof TkwfRawGraphQLTransport)) {
      const error = new DomainClientError(
        'Transport does not support raw GraphQL execution.',
        TkwfErrorCodes.invalidArgument,
      );
      await this.delegate.dispatchError(error);
      throw error;
    }
    let prepared: TkwfEffectiveCall | null = null;
    try {
      const base = new TkwfRequest(
        'raw',
        TkwfOperationKind.Query,
        null,
        null,
        null,
      );
      prepared = await this.buildEffective(base, options);
      return await tx.executeRawGraphQL(query, prepared.request);
    } catch (err) {
      const error = normalizeClientError(err as Object);
      await this.delegate.dispatchError(error);
      throw error;
    } finally {
      if (prepared !== null) {
        prepared.dispose();
      }
    }
  }

  /** Routes a local decode/shape failure through handleError before rethrow. */
  async dispatchError(error: DomainClientError): Promise<void> {
    await this.delegate.dispatchError(error);
  }
}

/**
 * Base class for generated service facades (AuthService, StoreInfoService...).
 * Callers always pass the explicit generated Args object plus optional
 * TkwfCallOptions; variables are encoded explicitly (no reflection).
 */
export abstract class TkwfService {
  readonly context: TkwfContext;

  constructor(context: TkwfContext) {
    this.context = context;
  }

  protected async callOperation<T>(
    operation: TkwfOperation,
    variables: WireObject | null,
    decode: (data: Object | null) => T,
    options: TkwfCallOptions | null = null,
  ): Promise<T> {
    const request = new TkwfRequest(
      operation.field,
      operation.kind,
      variables,
      operation.variableTypes,
      operation.selection,
    );
    const body = await this.context.executeRequest(request, options);
    try {
      // v4.10.188 (C-1 / R1 M-4): raw-result transports (REST) return the flat DTO directly.
      if (this.context.transport.isRawResult()) {
        return decode(body);
      }
      return decodeOperationField<T>(body, operation.field, decode);
    } catch (err) {
      if (err instanceof DomainClientError) {
        await this.context.dispatchError(err);
        throw err;
      }
      const message = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        'Invalid "' + operation.field + '" response: ' + message,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.context.dispatchError(wrapped);
      throw wrapped;
    }
  }

  /**
   * Builds variables inside a guarded encoder: any validation/encoding failure
   * (e.g. encodeDecimal/encodeDateTime/enum toWire) is normalised to
   * DomainClientError(INVALID_ARGUMENT) at the service boundary (P14).
   */
  protected async callOperationWithEncoder<T>(
    operation: TkwfOperation,
    encodeVariables: () => WireObject,
    decode: (data: Object | null) => T,
    options: TkwfCallOptions | null = null,
  ): Promise<T> {
    let variables: WireObject;
    try {
      variables = encodeVariables();
    } catch (err) {
      const message = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        'Invalid "' + operation.field + '" arguments: ' + message,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.context.dispatchError(wrapped);
      throw wrapped;
    }
    return this.callOperation<T>(operation, variables, decode, options);
  }
}

/** Extracts `data[field]` from a GraphQL response body and decodes it. */
export function decodeOperationField<T>(
  body: WireObject,
  field: string,
  decode: (data: Object | null) => T,
): T {
  const rawData = body['data'];
  if (
    rawData === null ||
    rawData === undefined ||
    typeof rawData !== 'object' ||
    Array.isArray(rawData)
  ) {
    throw new DomainClientError(
      'Malformed GraphQL response: missing "data" object.',
      TkwfErrorCodes.invalidArgument,
    );
  }
  const data = rawData as WireObject;
  let present = false;
  const keys = Object.keys(data);
  for (const key of keys) {
    if (key === field) {
      present = true;
      break;
    }
  }
  if (!present) {
    throw new DomainClientError(
      'GraphQL response is missing field "' + field + '".',
      TkwfErrorCodes.invalidArgument,
    );
  }
  const raw = data[field];
  return decode(raw === undefined ? null : raw);
}
