import { DomainClientError } from 'tkwf_sdk';

/** UI-friendly projection of a `DomainClientError` (or any thrown value). */
export class DemoErrorInfo {
  readonly code: string;
  readonly message: string;
  readonly traceId: string;
  readonly retryAfterSeconds: number | null;

  constructor(
    code: string,
    message: string,
    traceId: string,
    retryAfterSeconds: number | null,
  ) {
    this.code = code;
    this.message = message;
    this.traceId = traceId;
    this.retryAfterSeconds = retryAfterSeconds;
  }
}

/** Never switch on `message`; always branch on `code` in real applications. */
export function describeDemoError(err: Object): DemoErrorInfo {
  if (err instanceof DomainClientError) {
    const traceId = err.traceId === null ? '' : err.traceId;
    return new DemoErrorInfo(err.code, err.message, traceId, err.retryAfterSeconds);
  }
  if (err instanceof Error) {
    return new DemoErrorInfo('UNKNOWN', err.message, '', null);
  }
  return new DemoErrorInfo('UNKNOWN', String(err), '', null);
}
