import { TkwfCancelToken, cancellationError } from './cancel';
import { DomainClientError, TkwfErrorCodes } from './error';
import { WireObject } from './json_decode';
import { TkwfOperationKind, TkwfRequest } from './types';

/**
 * Retry policy. Queries retry on `retryOn` by default; mutations retry only
 * when `retryMutations` is true AND the operation carries a non-empty
 * idempotency key.
 *
 * Never retried: RATE_LIMITED (server throttle), INVALID_ARGUMENT
 * (deterministic local failure), CANCELLED, and TIMEOUT. TIMEOUT is excluded
 * because the caller's `timeoutMs` budget has already been consumed; retrying
 * would silently double the timeout budget of one logical call.
 *
 * Jitter: Dart models jitter as a boolean; ArkTS keeps a numeric ratio (0..1)
 * so the downward jitter window is configurable (0.2 keeps 80%..100% of the
 * delay). Retry exclusion lists also differ across SDKs (TS baseline excludes
 * only RATE_LIMITED; Dart additionally excludes INVALID_ARGUMENT/CANCELLED;
 * ArkTS additionally excludes TIMEOUT) — registered in D07E §8.3 / G32.
 */
export class TkwfRetryConfig {
  maxAttempts: number;
  baseDelayMs: number;
  maxDelayMs: number;
  jitter: number;
  retryOn: Array<string>;
  retryMutations: boolean;

  constructor(
    maxAttempts: number = 3,
    baseDelayMs: number = 1000,
    maxDelayMs: number = 10000,
    jitter: number = 0.2,
    retryOn: Array<string> | null = null,
    retryMutations: boolean = false,
  ) {
    this.maxAttempts = maxAttempts < 1 ? 1 : maxAttempts;
    this.baseDelayMs = baseDelayMs < 0 ? 0 : baseDelayMs;
    this.maxDelayMs = maxDelayMs < 0 ? 0 : maxDelayMs;
    this.jitter = jitter < 0 ? 0 : (jitter > 1 ? 1 : jitter);
    this.retryOn = retryOn === null
      ? [TkwfErrorCodes.networkError, TkwfErrorCodes.serverError]
      : retryOn;
    this.retryMutations = retryMutations;
  }
}

function hasIdempotencyKey(
  variables: WireObject | null,
  directKey: string | null,
): boolean {
  if (directKey !== null && directKey.trim().length > 0) {
    return true;
  }
  if (variables === null) {
    return false;
  }
  const keys: Array<string> = ['idempotencyKey', 'idempotency_key'];
  for (const key of keys) {
    const value = variables[key];
    if (typeof value === 'string' && value.trim().length > 0) {
      return true;
    }
  }
  return false;
}

export function isOperationRetryable(
  error: DomainClientError,
  kind: TkwfOperationKind,
  variables: WireObject | null,
  retryMutations: boolean,
  idempotencyKey: string | null = null,
): boolean {
  if (
    error.code === TkwfErrorCodes.rateLimited ||
    error.code === TkwfErrorCodes.invalidArgument ||
    error.code === TkwfErrorCodes.cancelled ||
    error.code === TkwfErrorCodes.timeout
  ) {
    return false;
  }
  if (kind === TkwfOperationKind.Query) {
    return true;
  }
  if (!retryMutations) {
    return false;
  }
  return hasIdempotencyKey(variables, idempotencyKey);
}

/** Convenience overload for callers holding a TkwfRequest. */
export function isRequestRetryable(
  error: DomainClientError,
  request: TkwfRequest,
  retryMutations: boolean,
): boolean {
  return isOperationRetryable(
    error,
    request.kind,
    request.variables,
    retryMutations,
    request.idempotencyKey,
  );
}

/** Exponential backoff in milliseconds with optional downward jitter. */
export function calculateBackoffMs(attempt: number, config: TkwfRetryConfig): number {
  const exponent = attempt < 1 ? 0 : attempt - 1;
  const raw = config.baseDelayMs * Math.pow(2, exponent);
  let delay = Math.min(raw, config.maxDelayMs);
  if (config.jitter > 0) {
    delay = delay * (1 - config.jitter * Math.random());
  }
  return Math.max(0, Math.round(delay));
}

/** Delay interruptible by cancellation/timeout. */
export function delayWithCancel(
  delayMs: number,
  token: TkwfCancelToken | null,
): Promise<void> {
  if (token !== null && token.cancelled) {
    return Promise.reject(cancellationError(token));
  }
  return new Promise<void>((resolve, reject) => {
    let settled = false;
    let timerId = -1;
    let unsubscribe: (() => void) | null = null;
    const cleanup = (): void => {
      if (timerId >= 0) {
        clearTimeout(timerId);
        timerId = -1;
      }
      if (unsubscribe !== null) {
        unsubscribe();
        unsubscribe = null;
      }
    };
    timerId = setTimeout(() => {
      if (settled) {
        return;
      }
      settled = true;
      cleanup();
      resolve();
    }, delayMs);
    if (token !== null) {
      unsubscribe = token.onCancel(() => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        reject(cancellationError(token));
      });
    }
  });
}
