import { parseJsonText, stringifyJson, WireObject } from './json_decode';

/** Thrown when persisted session JSON is malformed (host clears the key). */
export class TkwfSessionFormatError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'TkwfSessionFormatError';
  }
}

/** External IdP JWT session (mutually exclusive with sessionKey session). */
export class ExternalSession {
  readonly accessToken: string;
  readonly refreshToken: string;
  /** Expiry as epoch milliseconds (null = unknown). */
  readonly expiresAt: number | null;

  constructor(
    accessToken: string,
    refreshToken: string = '',
    expiresAt: number | null = null,
  ) {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
    this.expiresAt = expiresAt;
  }

  toJson(): WireObject {
    const out: WireObject = {
      'accessToken': this.accessToken,
      'refreshToken': this.refreshToken,
    };
    if (this.expiresAt !== null) {
      out['expiresAt'] = this.expiresAt;
    }
    return out;
  }

  static fromJson(raw: Object | null | undefined): ExternalSession | null {
    if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
      return null;
    }
    const map = raw as WireObject;
    const accessToken = map['accessToken'];
    if (typeof accessToken !== 'string' || accessToken.length === 0) {
      return null;
    }
    const rawRefresh = map['refreshToken'];
    const refreshToken = typeof rawRefresh === 'string' ? rawRefresh : '';
    const rawExpires = map['expiresAt'];
    const expiresAt = typeof rawExpires === 'number' && Number.isFinite(rawExpires)
      ? Math.trunc(rawExpires)
      : null;
    return new ExternalSession(accessToken, refreshToken, expiresAt);
  }
}

/**
 * In-memory session snapshot. At most one of `sessionKey` and
 * `externalSession` is non-null (mutual exclusion invariant).
 */
export class TkwfSession {
  readonly sessionKey: string | null;
  readonly userName: string | null;
  readonly displayName: string | null;
  readonly externalSession: ExternalSession | null;

  constructor(
    sessionKey: string | null = null,
    userName: string | null = null,
    displayName: string | null = null,
    externalSession: ExternalSession | null = null,
  ) {
    if (sessionKey !== null && externalSession !== null) {
      throw new TkwfSessionFormatError(
        'sessionKey and externalSession are mutually exclusive',
      );
    }
    this.sessionKey = sessionKey;
    this.userName = userName;
    this.displayName = displayName;
    this.externalSession = externalSession;
  }

  get isAuthenticated(): boolean {
    return (this.sessionKey !== null && this.sessionKey.length > 0) ||
      this.externalSession !== null;
  }

  get isExternalJwt(): boolean {
    return this.externalSession !== null;
  }

  toJson(): WireObject {
    const out: WireObject = {
      'sessionKey': this.sessionKey,
      'userName': this.sessionKey !== null ? this.userName : null,
      'displayName': this.sessionKey !== null ? this.displayName : null,
      'externalSession': this.externalSession === null
        ? null
        : this.externalSession.toJson(),
    };
    return out;
  }

  /** Serialises this session for persistence. */
  toJsonString(): string {
    return stringifyJson(this.toJson());
  }

  /**
   * Parses persisted JSON. Returns null when the payload is valid JSON but
   * carries no usable session; throws `TkwfSessionFormatError` on malformed
   * data or when both sessionKey and externalSession are present.
   */
  static fromJsonString(raw: string): TkwfSession | null {
    let decoded: Object | null = null;
    try {
      decoded = parseJsonText(raw);
    } catch (err) {
      throw new TkwfSessionFormatError('Session JSON is malformed');
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      throw new TkwfSessionFormatError('Session JSON is not an object');
    }
    const json = decoded as WireObject;
    const rawSessionKey = json['sessionKey'];
    const external = ExternalSession.fromJson(json['externalSession']);
    if (typeof rawSessionKey === 'string' && rawSessionKey.length > 0) {
      if (external !== null) {
        throw new TkwfSessionFormatError(
          'Session contains both sessionKey and externalSession',
        );
      }
      const rawUserName = json['userName'];
      const rawDisplayName = json['displayName'];
      return new TkwfSession(
        rawSessionKey,
        typeof rawUserName === 'string' ? rawUserName : null,
        typeof rawDisplayName === 'string' ? rawDisplayName : null,
      );
    }
    if (external !== null) {
      return new TkwfSession(null, null, null, external);
    }
    return null;
  }
}
