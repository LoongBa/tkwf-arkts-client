import { DomainClientError, TkwfErrorCodes } from './error';

/**
 * Cooperative cancellation token.
 *
 * ArkTS has no AbortSignal/AbortController and no Zone; the token is passed
 * explicitly through `TkwfCallOptions.cancelToken`. Listeners are isolated so
 * one throwing listener cannot prevent transport cleanup.
 */
export class TkwfCancelToken {
  private cancelledFlag: boolean = false;
  private cancelReason: string | null = null;
  private listeners: Array<() => void> = [];

  get cancelled(): boolean {
    return this.cancelledFlag;
  }

  get reason(): string | null {
    return this.cancelReason;
  }

  /** Registers a listener; returns an unsubscribe function. */
  onCancel(listener: () => void): () => void {
    if (this.cancelledFlag) {
      try {
        listener();
      } catch (err) {
        // Late listener failures are isolated.
      }
      return () => {
        // Already fired; nothing to remove.
      };
    }
    this.listeners.push(listener);
    let active = true;
    return () => {
      if (!active) {
        return;
      }
      active = false;
      const index = this.listeners.indexOf(listener);
      if (index >= 0) {
        this.listeners.splice(index, 1);
      }
    };
  }

  /**
   * Cancels the token. `reason` is an opaque label; the `tkwf:` prefix is
   * reserved for runtime-internal reasons (for example `tkwf:timeout`), and a
   * user-supplied reason `'timeout'` is NOT treated as a timeout.
   */
  cancel(reason: string = 'cancelled'): void {
    if (this.cancelledFlag) {
      return;
    }
    this.cancelledFlag = true;
    this.cancelReason = reason;
    const snapshot = this.listeners.slice();
    this.listeners = [];
    for (const listener of snapshot) {
      try {
        listener();
      } catch (err) {
        // Best-effort cleanup: never propagate listener failures.
      }
    }
  }

  throwIfCancelled(): void {
    if (this.cancelledFlag) {
      throw cancellationError(this);
    }
  }
}

/**
 * Reserved cancellation reason set by the runtime's internal timeout token.
 * Only this exact value maps to TIMEOUT; user reasons (including the literal
 * `'timeout'`) stay CANCELLED.
 */
export const TKW_TIMEOUT_CANCEL_REASON = 'tkwf:timeout';

/** Builds the canonical cancellation/timeout error for a token. */
export function cancellationError(token: TkwfCancelToken): DomainClientError {
  if (token.reason === TKW_TIMEOUT_CANCEL_REASON) {
    return new DomainClientError('Request timed out', TkwfErrorCodes.timeout);
  }
  return new DomainClientError('Request cancelled', TkwfErrorCodes.cancelled);
}

/**
 * Links source tokens into one target token so a call can observe the caller's
 * token and an internal timeout token at the same time. Call [dispose] in a
 * `finally` block to unsubscribe.
 */
export class TkwfCancelLink {
  private target: TkwfCancelToken;
  private unsubscribers: Array<() => void> = [];

  constructor(target: TkwfCancelToken) {
    this.target = target;
  }

  link(source: TkwfCancelToken | null): void {
    if (source === null) {
      return;
    }
    const unsubscribe = source.onCancel(() => {
      const reason = source.reason;
      this.target.cancel(reason === null ? 'cancelled' : reason);
    });
    this.unsubscribers.push(unsubscribe);
  }

  dispose(): void {
    for (const unsubscribe of this.unsubscribers) {
      unsubscribe();
    }
    this.unsubscribers = [];
  }
}
