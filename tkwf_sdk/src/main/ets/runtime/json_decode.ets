import { JSON } from '@kit.ArkTS';

/** Wire-level JSON object type (Record is the only permitted map form in ArkTS). */
export type WireValue = Object | null;
export type WireObject = Record<string, WireValue>;

/**
 * Decode failure carrying the exact field path. Generated DTO decoders throw
 * this; SDK boundaries (`TkwfService` / `QueryBuilderBase`) normalise it to
 * `DomainClientError(INVALID_ARGUMENT)` and dispatch it once.
 */
export class TkwfDecodeError extends Error {
  readonly path: string;

  constructor(path: string, message: string) {
    super(`${path}: ${message}`);
    this.name = 'TkwfDecodeError';
    this.path = path;
  }
}

const DECIMAL_PATTERN = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$/;
const DATE_TIME_PATTERN =
  /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(?:Z|[+-](\d{2}):(\d{2}))?$/;
const LOCAL_DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;

/**
 * Parses JSON with `@kit.ArkTS` BigInt mode so integer literals outside
 * `±(2^53-1)` arrive as `bigint` instead of silently losing precision.
 */
export function parseJsonText(text: string): Object | null {
  const options: JSON.ParseOptions = {
    bigIntMode: JSON.BigIntMode.PARSE_AS_BIGINT,
  };
  return JSON.parse(text, null, options);
}

/** Parses JSON and returns a Record only when the root is an object. */
export function tryParseJsonObject(text: string): WireObject | null {
  try {
    const parsed = parseJsonText(text);
    if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as WireObject;
    }
  } catch (err) {
    // Callers decide whether invalid JSON is tolerable (error envelope parsing)
    // or fatal (successful response decoding).
  }
  return null;
}

/** Serialises a wire object using the ArkTS JSON extension (supports BigInt). */
export function stringifyJson(value: WireObject): string {
  return JSON.stringify(value as Object);
}

function typeNameOf(value: Object | null | undefined): string {
  if (value === null) {
    return 'null';
  }
  if (value === undefined) {
    return 'undefined';
  }
  if (Array.isArray(value)) {
    return 'array';
  }
  if (typeof value === 'bigint') {
    return 'bigint';
  }
  return typeof value;
}

export function decodeWireObject(
  value: Object | null | undefined,
  path: string,
): WireObject {
  if (value === null || value === undefined) {
    throw new TkwfDecodeError(path, 'expected object, got null');
  }
  if (typeof value !== 'object' || Array.isArray(value)) {
    throw new TkwfDecodeError(path, `expected object, got ${typeNameOf(value)}`);
  }
  return value as WireObject;
}

export function decodeWireList(
  value: Object | null | undefined,
  path: string,
): Array<Object | null> {
  if (!Array.isArray(value)) {
    throw new TkwfDecodeError(path, `expected list, got ${typeNameOf(value)}`);
  }
  return value as Array<Object | null>;
}

export function readArray<T>(
  value: Object | null | undefined,
  path: string,
  decode: (item: Object | null, itemPath: string) => T,
): Array<T> {
  const list = decodeWireList(value, path);
  const out: Array<T> = [];
  for (let i = 0; i < list.length; i++) {
    const raw = list[i];
    const item: Object | null = raw === undefined ? null : raw;
    out.push(decode(item, `${path}[${i}]`));
  }
  return out;
}

export function readString(value: Object | null | undefined, path: string): string {
  if (typeof value !== 'string') {
    throw new TkwfDecodeError(path, `expected String, got ${typeNameOf(value)}`);
  }
  return value;
}

export function readNullableString(
  value: Object | null | undefined,
  path: string,
): string | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readString(value, path);
}

export function readBoolean(
  value: Object | null | undefined,
  path: string,
): boolean {
  if (typeof value !== 'boolean') {
    throw new TkwfDecodeError(path, `expected Boolean, got ${typeNameOf(value)}`);
  }
  return value;
}

export function readNullableBoolean(
  value: Object | null | undefined,
  path: string,
): boolean | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readBoolean(value, path);
}

export function readNumber(
  value: Object | null | undefined,
  path: string,
): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new TkwfDecodeError(path, `expected finite number, got ${typeNameOf(value)}`);
  }
  return value;
}

export function readNullableNumber(
  value: Object | null | undefined,
  path: string,
): number | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readNumber(value, path);
}

/** GraphQL Int is a signed 32-bit integer. */
export function readInt(value: Object | null | undefined, path: string): number {
  const num = readNumber(value, path);
  if (
    !Number.isInteger(num) ||
    num < -2147483648 ||
    num > 2147483647
  ) {
    throw new TkwfDecodeError(path, `expected 32-bit Int, got ${num}`);
  }
  return num;
}

export function readNullableInt(
  value: Object | null | undefined,
  path: string,
): number | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readInt(value, path);
}

export function readFloat(
  value: Object | null | undefined,
  path: string,
): number {
  return readNumber(value, path);
}

export function readNullableFloat(
  value: Object | null | undefined,
  path: string,
): number | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readFloat(value, path);
}

/**
 * Decodes GraphQL `Long` to `bigint` without loss.
 *
 * `@kit.ArkTS` JSON.parse with `PARSE_AS_BIGINT` yields `bigint` only for
 * integers outside `±(2^53-1)`; safe integers arrive as `number` and are
 * widened here. Unsafe numbers are rejected (fail-loud rather than rounding).
 */
export function readBigInt(
  value: Object | null | undefined,
  path: string,
): bigint {
  if (typeof value === 'bigint') {
    return value;
  }
  if (typeof value === 'number' && Number.isSafeInteger(value)) {
    return BigInt(value);
  }
  throw new TkwfDecodeError(
    path,
    `expected Long (bigint or safe integer), got ${typeNameOf(value)}`,
  );
}

export function readNullableBigInt(
  value: Object | null | undefined,
  path: string,
): bigint | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readBigInt(value, path);
}

/**
 * Decodes GraphQL `Decimal` as an exact decimal string.
 *
 * Wire may be a string or a JSON number; we normalise to the trimmed string
 * form and never run binary floating point arithmetic on it. Boundary: if a
 * server emits an unscaled JSON number, precision was already lost before the
 * SDK receives it; the first slice must verify the server emits decimal text
 * or restrict numbers to the safe range.
 */
export function readDecimal(
  value: Object | null | undefined,
  path: string,
): string {
  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (trimmed.length > 0 && DECIMAL_PATTERN.test(trimmed)) {
      return trimmed;
    }
    throw new TkwfDecodeError(path, `expected Decimal string, got "${value}"`);
  }
  if (typeof value === 'number' && Number.isFinite(value)) {
    const text = String(value);
    if (DECIMAL_PATTERN.test(text)) {
      return text;
    }
  }
  if (typeof value === 'bigint') {
    return value.toString();
  }
  throw new TkwfDecodeError(path, `expected Decimal, got ${typeNameOf(value)}`);
}

export function readNullableDecimal(
  value: Object | null | undefined,
  path: string,
): string | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readDecimal(value, path);
}

/**
 * DateTime is kept as ISO-8601 text (no implicit local-time conversion).
 *
 * Calendar fields are validated explicitly: `Date.parse` on V8-derived runtimes
 * (including the ArkTS Previewer) normalises impossible dates such as
 * `2026-02-30T00:00:00Z` instead of returning NaN.
 */
export function readDateTime(
  value: Object | null | undefined,
  path: string,
): string {
  const text = readString(value, path);
  if (!isValidDateTime(text)) {
    throw new TkwfDecodeError(path, `expected ISO-8601 DateTime, got "${text}"`);
  }
  return text;
}

function isValidDateTime(text: string): boolean {
  const match = DATE_TIME_PATTERN.exec(text);
  if (match === null) {
    return false;
  }
  const year = Number.parseInt(match[1], 10);
  const month = Number.parseInt(match[2], 10);
  const day = Number.parseInt(match[3], 10);
  const hour = Number.parseInt(match[4], 10);
  const minute = Number.parseInt(match[5], 10);
  const second = Number.parseInt(match[6], 10);
  if (month < 1 || month > 12 || day < 1 || day > daysInMonth(year, month)) {
    return false;
  }
  if (hour > 23 || minute > 59 || second > 59) {
    return false;
  }
  const offsetHourText: string | undefined = match[7];
  const offsetMinuteText: string | undefined = match[8];
  if (offsetHourText !== undefined && offsetMinuteText !== undefined) {
    const offsetHour = Number.parseInt(offsetHourText, 10);
    const offsetMinute = Number.parseInt(offsetMinuteText, 10);
    if (offsetHour > 23 || offsetMinute > 59) {
      return false;
    }
  }
  return !Number.isNaN(Date.parse(text));
}

export function readNullableDateTime(
  value: Object | null | undefined,
  path: string,
): string | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readDateTime(value, path);
}

function daysInMonth(year: number, month: number): number {
  if (month === 2) {
    const leap = (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
    return leap ? 29 : 28;
  }
  if (month === 4 || month === 6 || month === 9 || month === 11) {
    return 30;
  }
  return 31;
}

/** LocalDate is `YYYY-MM-DD` with real calendar validation (no timezone). */
export function readLocalDate(
  value: Object | null | undefined,
  path: string,
): string {
  const text = readString(value, path);
  const match = LOCAL_DATE_PATTERN.exec(text);
  if (match === null) {
    throw new TkwfDecodeError(path, `expected LocalDate YYYY-MM-DD, got "${text}"`);
  }
  const year = Number.parseInt(match[1], 10);
  const month = Number.parseInt(match[2], 10);
  const day = Number.parseInt(match[3], 10);
  if (month < 1 || month > 12 || day < 1 || day > daysInMonth(year, month)) {
    throw new TkwfDecodeError(path, `invalid LocalDate "${text}"`);
  }
  return text;
}

export function readNullableLocalDate(
  value: Object | null | undefined,
  path: string,
): string | null {
  if (value === null || value === undefined) {
    return null;
  }
  return readLocalDate(value, path);
}

function validateAnyJson(
  value: Object | null | undefined,
  path: string,
  depth: number,
): Object | null {
  if (depth > 64) {
    throw new TkwfDecodeError(path, 'JSON value nesting exceeds 64');
  }
  if (value === null || value === undefined) {
    return null;
  }
  if (
    typeof value === 'string' ||
    typeof value === 'boolean'
  ) {
    return value;
  }
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) {
      throw new TkwfDecodeError(path, 'JSON number must be finite');
    }
    return value;
  }
  if (Array.isArray(value)) {
    const list = value as Array<Object | null>;
    for (let i = 0; i < list.length; i++) {
      const raw = list[i];
      validateAnyJson(raw === undefined ? null : raw, `${path}[${i}]`, depth + 1);
    }
    return value;
  }
  if (typeof value === 'object') {
    const record = value as WireObject;
    const keys = Object.keys(record);
    for (const key of keys) {
      validateAnyJson(record[key], `${path}.${key}`, depth + 1);
    }
    return value;
  }
  throw new TkwfDecodeError(path, `expected JSON value, got ${typeNameOf(value)}`);
}

/**
 * Explicit escape hatch for GraphQL `Any` / `JSON` scalars: validates the full
 * JSON value shape (no reflection, finite numbers only, bigint rejected).
 */
export function readAnyJson(
  value: Object | null | undefined,
  path: string,
): Object | null {
  return validateAnyJson(value, path, 0);
}

/**
 * Encodes GraphQL `Any` / `JSON` input values with the same validation as
 * decoding: finite numbers only, no bigint, nesting depth <= 64.
 */
export function encodeAnyJson(
  value: Object | null | undefined,
  path: string,
): Object | null {
  return readAnyJson(value, path);
}

/** Encodes DateTime text as-is after validation. */
export function encodeDateTime(value: string, path: string = 'DateTime'): string {
  if (!DATE_TIME_PATTERN.test(value) || Number.isNaN(Date.parse(value))) {
    throw new TkwfDecodeError(path, `expected ISO-8601 DateTime, got "${value}"`);
  }
  return value;
}

export function encodeLocalDate(value: string, path: string = 'LocalDate'): string {
  return readLocalDate(value, path);
}

export function encodeDecimal(value: string, path: string = 'Decimal'): string {
  const trimmed = value.trim();
  if (trimmed.length === 0 || !DECIMAL_PATTERN.test(trimmed)) {
    throw new TkwfDecodeError(path, `expected Decimal string, got "${value}"`);
  }
  return trimmed;
}

function hex4(code: number): string {
  const digits = '0123456789abcdef';
  const n = code & 0xffff;
  return (
    digits.charAt((n >> 12) & 0xf) +
    digits.charAt((n >> 8) & 0xf) +
    digits.charAt((n >> 4) & 0xf) +
    digits.charAt(n & 0xf)
  );
}

/** JSON-compatible GraphQL string literal quoting (used by QueryBuilder). */
export function quoteGraphQLString(value: string): string {
  let out = '"';
  for (let i = 0; i < value.length; i++) {
    const ch = value.charAt(i);
    const code = value.charCodeAt(i);
    if (ch === '"') {
      out += '\\"';
    } else if (ch === '\\') {
      out += '\\\\';
    } else if (code === 8) {
      out += '\\b';
    } else if (code === 9) {
      out += '\\t';
    } else if (code === 10) {
      out += '\\n';
    } else if (code === 12) {
      out += '\\f';
    } else if (code === 13) {
      out += '\\r';
    } else if (code < 0x20) {
      out += '\\u' + hex4(code);
    } else {
      out += ch;
    }
  }
  out += '"';
  return out;
}
