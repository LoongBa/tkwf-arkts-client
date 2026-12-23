import { TkwfServerErrorCodes } from '../generated/server_error_codes';
import { parseJsonText, WireObject } from './json_decode';

export interface DomainClientErrorOptions {
  causeError?: Error | null;
  httpStatus?: number | null;
  retryAfterSeconds?: number | null;
  translationKey?: string | null;
  messageArgs?: Array<Object | null> | null;
  traceId?: string | null;
  details?: Object | null;
}

/**
 * Normalised client error thrown by every SDK operation.
 *
 * Envelope fields inherit from `causeError` when it is itself a
 * DomainClientError and the caller did not supply an explicit value (mirrors
 * Dart/TS). `retryAfterSeconds` may be fractional or zero.
 */
export class DomainClientError extends Error {
  readonly code: string;
  readonly causeError: Error | null;
  readonly httpStatus: number | null;
  readonly retryAfterSeconds: number | null;
  readonly translationKey: string | null;
  readonly messageArgs: Array<Object | null> | null;
  readonly traceId: string | null;
  readonly details: Object | null;

  constructor(
    message: string,
    code: string,
    options: DomainClientErrorOptions = {},
  ) {
    super(message);
    this.name = 'DomainClientError';
    this.code = code;
    const causeError = options.causeError ?? null;
    this.causeError = causeError;
    const inherited =
      causeError instanceof DomainClientError ? causeError : null;
    this.httpStatus = options.httpStatus !== undefined
      ? options.httpStatus
      : (inherited === null ? null : inherited.httpStatus);
    this.retryAfterSeconds = options.retryAfterSeconds !== undefined
      ? options.retryAfterSeconds
      : (inherited === null ? null : inherited.retryAfterSeconds);
    this.translationKey = options.translationKey !== undefined
      ? options.translationKey
      : (inherited === null ? null : inherited.translationKey);
    this.messageArgs = options.messageArgs !== undefined
      ? options.messageArgs
      : (inherited === null ? null : inherited.messageArgs);
    this.traceId = options.traceId !== undefined
      ? options.traceId
      : (inherited === null ? null : inherited.traceId);
    this.details = options.details !== undefined
      ? options.details
      : (inherited === null ? null : inherited.details);
  }

  toString(): string {
    return `DomainClientError(${this.code}): ${this.message}`;
  }
}

/** Canonical error code constants: server 17 from error-codes.json + client-only codes. */
export class TkwfErrorCodes {
  // Server codes: aliases of generated constants (single source: error-codes.json).
  static readonly authRequired: string = TkwfServerErrorCodes.authRequired;
  static readonly authFailed: string = TkwfServerErrorCodes.authFailed;
  static readonly forbidden: string = TkwfServerErrorCodes.forbidden;
  static readonly notFound: string = TkwfServerErrorCodes.notFound;
  static readonly validationError: string = TkwfServerErrorCodes.validationError;
  static readonly invalidArgument: string = TkwfServerErrorCodes.invalidArgument;
  static readonly conflict: string = TkwfServerErrorCodes.conflict;
  static readonly domainError: string = TkwfServerErrorCodes.domainError;
  static readonly internalError: string = TkwfServerErrorCodes.internalError;
  static readonly networkError: string = TkwfServerErrorCodes.networkError;
  static readonly domainInitError: string = TkwfServerErrorCodes.domainInitError;
  static readonly systemSetupRequired: string =
    TkwfServerErrorCodes.systemSetupRequired;
  static readonly infrastructureOffline: string =
    TkwfServerErrorCodes.infrastructureOffline;
  static readonly rateLimited: string = TkwfServerErrorCodes.rateLimited;
  static readonly invalidCredentials: string =
    TkwfServerErrorCodes.invalidCredentials;
  static readonly serviceNotConfigured: string =
    TkwfServerErrorCodes.serviceNotConfigured;
  static readonly upstreamServiceError: string =
    TkwfServerErrorCodes.upstreamServiceError;

  // Client-only codes.
  static readonly authExpired: string = 'AUTH_EXPIRED';
  static readonly serverError: string = 'SERVER_ERROR';
  static readonly timeout: string = 'TIMEOUT';
  static readonly cancelled: string = 'CANCELLED';
  static readonly unknown: string = 'UNKNOWN';
  static readonly externalLoginFailed: string = 'EXTERNAL_LOGIN_FAILED';
  static readonly jwtSessionInvalid: string = 'JWT_SESSION_INVALID';

  static readonly all: Array<string> = [
    TkwfServerErrorCodes.authRequired,
    TkwfServerErrorCodes.authFailed,
    TkwfServerErrorCodes.forbidden,
    TkwfServerErrorCodes.notFound,
    TkwfServerErrorCodes.validationError,
    TkwfServerErrorCodes.invalidArgument,
    TkwfServerErrorCodes.conflict,
    TkwfServerErrorCodes.domainError,
    TkwfServerErrorCodes.internalError,
    TkwfServerErrorCodes.networkError,
    TkwfServerErrorCodes.domainInitError,
    TkwfServerErrorCodes.systemSetupRequired,
    TkwfServerErrorCodes.infrastructureOffline,
    TkwfServerErrorCodes.rateLimited,
    TkwfServerErrorCodes.invalidCredentials,
    TkwfServerErrorCodes.serviceNotConfigured,
    TkwfServerErrorCodes.upstreamServiceError,
    'AUTH_EXPIRED',
    'SERVER_ERROR',
    'TIMEOUT',
    'CANCELLED',
    'UNKNOWN',
    'EXTERNAL_LOGIN_FAILED',
    'JWT_SESSION_INVALID',
  ];
}

/** Maps GraphQL `extensions.code`; adds runtime TIMEOUT to generated server map. */
export function mapServerErrorCode(code: string): string | null {
  if (code === TkwfErrorCodes.timeout) {
    return TkwfErrorCodes.timeout;
  }
  const mapped = TkwfServerErrorCodes.serverCodeMap[code];
  return mapped === undefined ? null : mapped;
}

export interface TkwfToErrorCodeInput {
  status: number;
  responseBody?: string | null;
  graphqlErrors?: Array<Object | null> | null;
}

function parseBodyOrNull(responseBody: string | null | undefined): WireObject | null {
  if (responseBody === null || responseBody === undefined || responseBody.length === 0) {
    return null;
  }
  return tryParseBody(responseBody);
}

function tryParseBody(text: string): WireObject | null {
  try {
    const parsed = parseJsonText(text);
    if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as WireObject;
    }
  } catch (err) {
    // Ignore parse failures; mapping falls back to other sources.
  }
  return null;
}

function nonEmptyString(value: Object | null | undefined): string | null {
  return typeof value === 'string' && value.length > 0 ? value : null;
}

/**
 * Maps HTTP status + optional GraphQL errors/body to a canonical error code.
 *
 * Order is byte-for-byte aligned with Dart `toErrorCode` (cross-sdk fixture):
 * 401 / 400 body errorCode -> fixed status codes -> GraphQL errors (code map
 * then message keywords) -> body errorCode -> body error -> UNKNOWN.
 */
export function toErrorCode(input: TkwfToErrorCodeInput): string {
  const parsedBody = parseBodyOrNull(input.responseBody);

  if (input.status === 401) {
    const errorCode = nonEmptyString(parsedBody === null ? null : parsedBody['errorCode']);
    if (errorCode !== null) {
      return errorCode;
    }
    return TkwfErrorCodes.authExpired;
  }

  if (input.status === 400) {
    const errorCode = nonEmptyString(parsedBody === null ? null : parsedBody['errorCode']);
    if (errorCode !== null) {
      return errorCode;
    }
  }

  if (input.status === 403) {
    return TkwfErrorCodes.forbidden;
  }
  if (input.status === 409) {
    return TkwfErrorCodes.conflict;
  }
  if (input.status === 429) {
    return TkwfErrorCodes.rateLimited;
  }
  if (input.status === 408 || input.status === 504) {
    return TkwfErrorCodes.timeout;
  }
  if (input.status >= 500) {
    return TkwfErrorCodes.serverError;
  }
  if (input.status === 404) {
    return TkwfErrorCodes.notFound;
  }

  const graphqlErrors = input.graphqlErrors ?? null;
  if (graphqlErrors !== null && graphqlErrors.length > 0) {
    for (const rawError of graphqlErrors) {
      if (
        rawError === null ||
        typeof rawError !== 'object' ||
        Array.isArray(rawError)
      ) {
        continue;
      }
      const err = rawError as WireObject;
      const rawExtensions = err['extensions'];
      if (
        rawExtensions !== null &&
        rawExtensions !== undefined &&
        typeof rawExtensions === 'object' &&
        !Array.isArray(rawExtensions)
      ) {
        const extensions = rawExtensions as WireObject;
        const rawCode = extensions['code'];
        if (typeof rawCode === 'string') {
          const mapped = mapServerErrorCode(rawCode);
          if (mapped !== null) {
            return mapped;
          }
        }
      }
      const rawMessage = err['message'];
      if (typeof rawMessage === 'string') {
        const lower = rawMessage.toLowerCase();
        if (lower.indexOf('not found') >= 0) {
          return TkwfErrorCodes.notFound;
        }
        if (lower.indexOf('forbidden') >= 0) {
          return TkwfErrorCodes.forbidden;
        }
        if (lower.indexOf('unauthorized') >= 0) {
          return TkwfErrorCodes.authExpired;
        }
        if (lower.indexOf('validation') >= 0) {
          return TkwfErrorCodes.validationError;
        }
      }
    }
  }

  const bodyErrorCode = nonEmptyString(parsedBody === null ? null : parsedBody['errorCode']);
  if (bodyErrorCode !== null) {
    return bodyErrorCode;
  }

  const bodyError = nonEmptyString(parsedBody === null ? null : parsedBody['error']);
  if (bodyError !== null) {
    return bodyError;
  }

  return TkwfErrorCodes.unknown;
}

export interface TkwfRetryAfterInput {
  body?: WireObject | null;
  retryAfterHeader?: string | null;
  now?: Date | null;
}

function parseNonNegativeDecimal(text: string): number | null {
  const trimmed = text.trim();
  if (trimmed.length === 0) {
    return null;
  }
  if (!/^[+-]?(?:\d+\.?\d*|\.\d+)$/.test(trimmed)) {
    return null;
  }
  const parsed = Number(trimmed);
  if (!Number.isFinite(parsed) || parsed < 0) {
    return null;
  }
  return parsed;
}

const HTTP_MONTHS: Record<string, number> = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

function buildHttpDate(
  yearText: string,
  monthText: string,
  dayText: string,
  hourText: string,
  minuteText: string,
  secondText: string,
): Date | null {
  const month = HTTP_MONTHS[monthText];
  if (month === undefined) {
    return null;
  }
  const year = Number.parseInt(yearText, 10);
  const day = Number.parseInt(dayText, 10);
  const hour = Number.parseInt(hourText, 10);
  const minute = Number.parseInt(minuteText, 10);
  const second = Number.parseInt(secondText, 10);
  if (
    Number.isNaN(year) ||
    Number.isNaN(day) ||
    Number.isNaN(hour) ||
    Number.isNaN(minute) ||
    Number.isNaN(second) ||
    day < 1 ||
    day > 31 ||
    hour > 23 ||
    minute > 59 ||
    second > 60
  ) {
    return null;
  }
  const millis = Date.UTC(year, month - 1, day, hour, minute, second);
  if (Number.isNaN(millis)) {
    return null;
  }
  return new Date(millis);
}

function parseHttpDate(raw: string): Date | null {
  // IMF-fixdate: "Wed, 21 Oct 2015 07:28:00 GMT"
  const imf = /^[A-Za-z]{3},\s+(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$/.exec(raw);
  if (imf !== null) {
    return buildHttpDate(imf[3], imf[2], imf[1], imf[4], imf[5], imf[6]);
  }
  // RFC 850: "Sunday, 06-Nov-94 08:49:37 GMT"
  const rfc850 = /^[A-Za-z]+,\s+(\d{1,2})-([A-Za-z]{3})-(\d{2})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$/.exec(raw);
  if (rfc850 !== null) {
    const twoDigitYear = Number.parseInt(rfc850[3], 10);
    const year = twoDigitYear >= 70 ? 1900 + twoDigitYear : 2000 + twoDigitYear;
    return buildHttpDate(
      year.toString(),
      rfc850[2],
      rfc850[1],
      rfc850[4],
      rfc850[5],
      rfc850[6],
    );
  }
  // asctime: "Sun Nov  6 08:49:37 1994"
  const asctime = /^[A-Za-z]{3}\s+([A-Za-z]{3})\s+(\d{1,2})\s+(\d{2}):(\d{2}):(\d{2})\s+(\d{4})$/.exec(raw);
  if (asctime !== null) {
    return buildHttpDate(
      asctime[6],
      asctime[1],
      asctime[2],
      asctime[3],
      asctime[4],
      asctime[5],
    );
  }
  return null;
}

/**
 * Parses `retryAfterSeconds` from body (`retryAfterSeconds` then `retryAfter`,
 * number or numeric string, >= 0) or `Retry-After` header (seconds or HTTP-date).
 */
export function parseRetryAfterSeconds(input: TkwfRetryAfterInput): number | null {
  const body = input.body ?? null;
  if (body !== null) {
    const keys: Array<string> = ['retryAfterSeconds', 'retryAfter'];
    for (const key of keys) {
      const value = body[key];
      if (typeof value === 'number') {
        if (Number.isFinite(value) && value >= 0) {
          return value;
        }
      } else if (typeof value === 'string') {
        const parsed = parseNonNegativeDecimal(value);
        if (parsed !== null) {
          return parsed;
        }
      }
    }
  }
  const rawHeader = input.retryAfterHeader ?? null;
  if (rawHeader !== null) {
    const header = rawHeader.trim();
    if (header.length > 0) {
      const seconds = parseNonNegativeDecimal(header);
      if (seconds !== null) {
        return seconds;
      }
      const date = parseHttpDate(header);
      if (date !== null) {
        const now = input.now ?? new Date();
        const diffMs = date.getTime() - now.getTime();
        const secs = Math.ceil(diffMs / 1000);
        return secs < 0 ? 0 : secs;
      }
    }
  }
  return null;
}

export interface TkwfParsedErrorMeta {
  translationKey: string | null;
  messageArgs: Array<Object | null> | null;
  traceId: string | null;
  details: Object | null;
}

export const EMPTY_ERROR_META: TkwfParsedErrorMeta = {
  translationKey: null,
  messageArgs: null,
  traceId: null,
  details: null,
};

/** Parses ProblemDetails / GraphQL error envelope metadata from a JSON body. */
export function parseErrorMeta(bodyText: string): TkwfParsedErrorMeta {
  if (bodyText.length === 0) {
    return EMPTY_ERROR_META;
  }
  const body = tryParseBody(bodyText);
  if (body === null) {
    return EMPTY_ERROR_META;
  }
  const translationKey = nonEmptyString(body['translationKey']);
  const rawArgs = body['messageArgs'];
  const messageArgs: Array<Object | null> | null = Array.isArray(rawArgs)
    ? (rawArgs as Array<Object | null>)
    : null;
  const traceId = nonEmptyString(body['traceId']);
  return {
    translationKey: translationKey,
    messageArgs: messageArgs,
    traceId: traceId,
    details: body,
  };
}

export function createDomainErrorWithMeta(
  message: string,
  code: string,
  httpStatus: number,
  meta: TkwfParsedErrorMeta,
  retryAfterSeconds: number | null = null,
  causeError: Error | null = null,
): DomainClientError {
  return new DomainClientError(message, code, {
    causeError: causeError,
    httpStatus: httpStatus,
    retryAfterSeconds: retryAfterSeconds,
    translationKey: meta.translationKey,
    messageArgs: meta.messageArgs,
    traceId: meta.traceId,
    details: meta.details,
  });
}
