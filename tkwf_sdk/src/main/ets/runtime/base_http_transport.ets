import { TkwfCancelToken, cancellationError } from './cancel';
import {
  createDomainErrorWithMeta,
  DomainClientError,
  parseErrorMeta,
  parseRetryAfterSeconds,
  TkwfErrorCodes,
  TkwfParsedErrorMeta,
  TkwfRetryAfterInput,
  TkwfToErrorCodeInput,
  toErrorCode,
} from './error';
import { RpcEventData } from './events';
import { HarmonyHttpClient } from './http_network_client';
import { parseJsonText, stringifyJson, tryParseJsonObject, WireObject } from './json_decode';
import {
  calculateBackoffMs,
  delayWithCancel,
  isOperationRetryable,
  TkwfRetryConfig,
} from './retry';
import {
  TkwfHeaders,
  TkwfHttpClient,
  TkwfHttpRequest,
  TkwfHttpResponse,
  TkwfRawGraphQLTransport,
  TkwfRequestContext,
  TkwfResponseContext,
  TkwfSignContext,
  TkwfTransportOptions,
} from './transport';
import { TkwfRequest } from './types';

/** Combined payload returned by one HTTP send (before event extraction). */
class TkwfSendOutcome {
  readonly data: WireObject;
  readonly json: Object | null;
  readonly headers: TkwfHeaders;

  constructor(data: WireObject, json: Object | null, headers: TkwfHeaders) {
    this.data = data;
    this.json = json;
    this.headers = headers;
  }
}

/**
 * Common HTTP lifecycle: onRequest -> tenant header -> sign -> send+retry ->
 * parseResponse -> onResponse. Subclasses implement parseResponse (GraphQL or
 * REST) and may override extractEvents.
 */
export abstract class BaseHttpTransport extends TkwfRawGraphQLTransport {
  protected readonly options: TkwfTransportOptions;
  protected readonly retryConfig: TkwfRetryConfig;
  protected readonly client: TkwfHttpClient;
  private readonly ownsClient: boolean;

  constructor(options: TkwfTransportOptions) {
    super();
    this.options = options;
    this.retryConfig = options.retry ?? new TkwfRetryConfig();
    const injected = options.httpClient;
    if (injected !== null) {
      this.client = injected;
      this.ownsClient = false;
    } else {
      this.client = new HarmonyHttpClient();
      this.ownsClient = true;
    }
  }

  /** Parses the protocol response JSON; returns the full body object. */
  protected abstract parseResponse(json: Object | null, status: number): WireObject;

  /** Extracts RPC event payloads from a successful response (optional). */
  protected extractEvents(
    json: Object | null,
    headers: TkwfHeaders,
  ): Array<RpcEventData> | null {
    return null;
  }

  /** Raw GraphQL document execution (QueryBuilder) shares the HTTP lifecycle. */
  async executeRawGraphQL(query: string, request: TkwfRequest): Promise<WireObject> {
    const headers = this.authHeaders(request.sessionKey, request.bearerToken);
    const payload: WireObject = { 'query': query };
    const body = stringifyJson(payload);
    const ctx = new TkwfRequestContext(
      'raw',
      request.kind,
      null,
      null,
      request.cancelToken,
      new Date().toISOString(),
      request.idempotencyKey,
    );
    return this.executeHttp(
      new TkwfHttpRequest(this.options.url, 'POST', headers, body),
      ctx,
      request,
    );
  }

  /** Builds authentication headers; blank / conflicting credentials fail loud. */
  protected authHeaders(
    rawSessionKey: string | null,
    rawBearerToken: string | null,
  ): TkwfHeaders {
    const rawSession = rawSessionKey ?? '';
    const rawBearer = rawBearerToken ?? '';
    const sessionKey = rawSession.trim();
    const bearerToken = rawBearer.trim();
    if (rawSession.length > 0 && sessionKey.length === 0) {
      throw new DomainClientError(
        'X-Session-Key 凭据不能为空白。',
        TkwfErrorCodes.invalidArgument,
      );
    }
    if (rawBearer.length > 0 && bearerToken.length === 0) {
      throw new DomainClientError(
        'Authorization Bearer 凭据不能为空白。',
        TkwfErrorCodes.invalidArgument,
      );
    }
    if (sessionKey.length > 0 && bearerToken.length > 0) {
      throw new DomainClientError(
        'X-Session-Key 与 Authorization Bearer 互斥，不能同时提供。',
        TkwfErrorCodes.invalidArgument,
      );
    }
    const headers: TkwfHeaders = { 'Content-Type': 'application/json' };
    if (sessionKey.length > 0) {
      headers['X-Session-Key'] = sessionKey;
    }
    if (bearerToken.length > 0) {
      headers['Authorization'] = 'Bearer ' + bearerToken;
    }
    return headers;
  }

  /** Executes the HTTP lifecycle for an already-built request. */
  protected async executeHttp(
    request: TkwfHttpRequest,
    ctx: TkwfRequestContext,
    origin: TkwfRequest,
  ): Promise<WireObject> {
    const startMs = Date.now();

    // 1. onRequest interceptor (mutate in place or return a replacement).
    const onRequest = this.options.onRequest;
    if (onRequest !== null) {
      const modified = await onRequest(ctx);
      if (modified !== null && modified !== ctx) {
        ctx.field = modified.field;
        ctx.type = modified.type;
        if (modified.variables !== null) {
          ctx.variables = modified.variables;
        }
        if (modified.variableTypes !== null) {
          ctx.variableTypes = modified.variableTypes;
        }
        if (modified.cancelToken !== null) {
          ctx.cancelToken = modified.cancelToken;
        }
      }
    }

    // 1b. Tenant propagation: X-Tenant-Id (three-state; explicit header wins).
    const tenantId = this.resolveTenantId(origin);
    const hasTenantHeader = headerValue(request.headers, 'x-tenant-id') !== null;
    if (tenantId !== null && !hasTenantHeader) {
      request.headers['X-Tenant-Id'] = tenantId;
    }

    // 2. signHandler merges extra headers.
    const signHandler = this.options.signHandler;
    if (signHandler !== null) {
      const extra = await signHandler(new TkwfSignContext(
        request.url,
        request.method,
        request.headers,
        request.body,
        ctx.timestamp,
      ));
      const keys = Object.keys(extra);
      for (const key of keys) {
        request.headers[key] = extra[key];
      }
    }

    // 3. HTTP send + retry.
    const result = await this.executeWithRetry(request, ctx);

    // 4. onResponse callback + events on the response side-channel.
    const durationMs = Date.now() - startMs;
    const events = this.extractEvents(result.json, result.headers);
    const onResponse = this.options.onResponse;
    if (onResponse !== null) {
      onResponse(new TkwfResponseContext(
        result.data,
        durationMs,
        ctx,
        events === null || events.length === 0 ? null : events,
      ));
    }
    return result.data;
  }

  /** Resolves X-Tenant-Id: explicit call option > provider > static option. */
  protected resolveTenantId(request: TkwfRequest): string | null {
    if (request.tenantSpecified) {
      return request.tenantId;
    }
    const provider = this.options.tenantIdProvider;
    if (provider !== null) {
      const raw = provider();
      if (raw === null) {
        return null;
      }
      const trimmed = raw.trim();
      return trimmed.length === 0 ? null : trimmed;
    }
    const configured = this.options.tenantId;
    if (configured === null) {
      return null;
    }
    const trimmed = configured.trim();
    return trimmed.length === 0 ? null : trimmed;
  }

  private async executeWithRetry(
    request: TkwfHttpRequest,
    ctx: TkwfRequestContext,
    attempt: number = 0,
  ): Promise<TkwfSendOutcome> {
    try {
      return await this.sendOnce(request, ctx);
    } catch (err) {
      if (!(err instanceof DomainClientError)) {
        throw err as Error;
      }
      const listed = this.retryConfig.retryOn.indexOf(err.code) >= 0;
      const canRetry = listed &&
        attempt + 1 < this.retryConfig.maxAttempts &&
        isOperationRetryable(
          err,
          ctx.type,
          ctx.variables,
          this.retryConfig.retryMutations,
          ctx.idempotencyKey,
        );
      if (!canRetry) {
        throw err;
      }
      const delayMs = calculateBackoffMs(attempt + 1, this.retryConfig);
      await delayWithCancel(delayMs, ctx.cancelToken);
      return this.executeWithRetry(request, ctx, attempt + 1);
    }
  }

  private async sendOnce(
    request: TkwfHttpRequest,
    ctx: TkwfRequestContext,
  ): Promise<TkwfSendOutcome> {
    const cancel: TkwfCancelToken | null = ctx.cancelToken;
    if (cancel !== null && cancel.cancelled) {
      throw cancellationError(cancel);
    }

    validateEndpoint(request.url);

    let response: TkwfHttpResponse;
    try {
      response = await this.client.send(request, cancel);
    } catch (err) {
      if (cancel !== null && cancel.cancelled) {
        const ce = cancellationError(cancel);
        throw new DomainClientError(ce.message, ce.code, {
          causeError: err as Error,
        });
      }
      // TkwfHttpClient implementations map network failures to
      // DomainClientError(NETWORK_ERROR) (HarmonyHttpClient does this for
      // BusinessError 2300001..2300999). Unknown/programming errors are
      // rethrown unchanged so they are never silently classified as a
      // retryable network failure (aligned with Dart/TS transports).
      throw err as Error;
    }

    const bodyText = response.body;
    const status = response.statusCode;

    if (status === 401) {
      const input: TkwfToErrorCodeInput = { status: 401, responseBody: bodyText };
      const errCode = toErrorCode(input);
      const message = errCode === TkwfErrorCodes.authRequired
        ? '未登录或会话已过期'
        : (errCode === TkwfErrorCodes.authFailed ||
            errCode === TkwfErrorCodes.invalidCredentials)
          ? '登录失败，用户名或密码错误'
          : 'Session expired';
      throw createDomainErrorWithMeta(
        message,
        errCode,
        401,
        parseErrorMeta(bodyText),
      );
    }

    if (status === 429) {
      let bodyMap: WireObject | null = null;
      if (bodyText.length > 0) {
        bodyMap = tryParseJsonObject(bodyText);
      }
      const retryInput: TkwfRetryAfterInput = {
        body: bodyMap,
        retryAfterHeader: headerValue(response.headers, 'retry-after'),
      };
      const retryAfterSeconds = parseRetryAfterSeconds(retryInput);
      throw createDomainErrorWithMeta(
        'Rate limited',
        TkwfErrorCodes.rateLimited,
        429,
        parseErrorMeta(bodyText),
        retryAfterSeconds,
      );
    }

    if (status < 200 || status >= 300) {
      const input: TkwfToErrorCodeInput = { status: status, responseBody: bodyText };
      const errCode = toErrorCode(input);
      throw createDomainErrorWithMeta(
        'HTTP ' + status.toString(),
        errCode,
        status,
        parseErrorMeta(bodyText),
      );
    }

    let json: Object | null;
    try {
      if (bodyText.length === 0) {
        const empty: WireObject = {};
        json = empty;
      } else {
        json = parseJsonText(bodyText);
      }
    } catch (err) {
      throw new DomainClientError('Invalid JSON response', TkwfErrorCodes.unknown, {
        causeError: err as Error,
        httpStatus: status,
      });
    }

    const data = this.parseResponse(json, status);
    return new TkwfSendOutcome(data, json, response.headers);
  }

  async close(): Promise<void> {
    if (this.ownsClient) {
      await this.client.close();
    }
  }
}

/** Validates an absolute http(s) endpoint URL (fail loud, never retried). */
export function validateEndpoint(url: string): void {
  if (url.length === 0 || /\s/.test(url) || !/^https?:\/\/[^/?#\s]+/i.test(url)) {
    throw new DomainClientError(
      'Invalid transport URL "' + url + '": expected an absolute http(s) URL with a host.',
      TkwfErrorCodes.invalidArgument,
    );
  }
}

/** Case-insensitive header lookup. */
export function headerValue(headers: TkwfHeaders, name: string): string | null {
  const lower = name.toLowerCase();
  const keys = Object.keys(headers);
  for (const key of keys) {
    if (key.toLowerCase() === lower) {
      return headers[key];
    }
  }
  return null;
}

/** Exposed for tests that assert metadata parsing stays in sync with errors. */
export function parseMetaForTest(bodyText: string): TkwfParsedErrorMeta {
  return parseErrorMeta(bodyText);
}
