import { ExternalSession } from './session';

/** Discriminator for the ArkTS auth state hierarchy (no sealed classes). */
export enum TkwfAuthStateKind {
  Uninitialized = 'uninitialized',
  Restoring = 'restoring',
  Unauthenticated = 'unauthenticated',
  SessionKey = 'sessionKey',
  ExternalJwt = 'externalJwt',
}

/**
 * Immutable authentication state snapshot exposed by `TkwfHost.authState` and
 * delivered to `onAuthStateChanged` listeners.
 */
export class TkwfAuthState {
  readonly kind: TkwfAuthStateKind;

  constructor(kind: TkwfAuthStateKind) {
    this.kind = kind;
  }

  get isAuthenticated(): boolean {
    return false;
  }

  get isExternalJwt(): boolean {
    return false;
  }

  get sessionKey(): string | null {
    return null;
  }

  get externalSession(): ExternalSession | null {
    return null;
  }

  get userName(): string | null {
    return null;
  }

  get displayName(): string | null {
    return null;
  }
}

/** Host constructed, `bootstrap()` not called yet. */
export class TkwfAuthUninitialized extends TkwfAuthState {
  constructor() {
    super(TkwfAuthStateKind.Uninitialized);
  }
}

/** `bootstrap()` is reading persisted storage. */
export class TkwfAuthRestoring extends TkwfAuthState {
  constructor() {
    super(TkwfAuthStateKind.Restoring);
  }
}

/** No session (bootstrap found none, logout, or session expired). */
export class TkwfAuthUnauthenticated extends TkwfAuthState {
  constructor() {
    super(TkwfAuthStateKind.Unauthenticated);
  }
}

/** Authenticated via GraphQL `sessionKey`. */
export class TkwfSessionKeyAuth extends TkwfAuthState {
  private readonly key: string;
  private readonly userNameValue: string | null;
  private readonly displayNameValue: string | null;

  constructor(
    sessionKey: string,
    userName: string | null = null,
    displayName: string | null = null,
  ) {
    super(TkwfAuthStateKind.SessionKey);
    this.key = sessionKey;
    this.userNameValue = userName;
    this.displayNameValue = displayName;
  }

  get isAuthenticated(): boolean {
    return true;
  }

  get sessionKey(): string | null {
    return this.key;
  }

  get userName(): string | null {
    return this.userNameValue;
  }

  get displayName(): string | null {
    return this.displayNameValue;
  }
}

/** Authenticated via external IdP JWT session. */
export class TkwfExternalJwtAuth extends TkwfAuthState {
  private readonly session: ExternalSession;

  constructor(externalSession: ExternalSession) {
    super(TkwfAuthStateKind.ExternalJwt);
    this.session = externalSession;
  }

  get isAuthenticated(): boolean {
    return true;
  }

  get isExternalJwt(): boolean {
    return true;
  }

  get externalSession(): ExternalSession | null {
    return this.session;
  }
}

/** Structural equality used by hosts to de-duplicate state notifications. */
export function isSameAuthState(a: TkwfAuthState, b: TkwfAuthState): boolean {
  if (a.kind !== b.kind) {
    return false;
  }
  if (a.kind === TkwfAuthStateKind.SessionKey) {
    return a.sessionKey === b.sessionKey &&
      a.userName === b.userName &&
      a.displayName === b.displayName;
  }
  if (a.kind === TkwfAuthStateKind.ExternalJwt) {
    const ea = a.externalSession;
    const eb = b.externalSession;
    if (ea === null || eb === null) {
      return ea === eb;
    }
    return ea.accessToken === eb.accessToken &&
      ea.refreshToken === eb.refreshToken &&
      ea.expiresAt === eb.expiresAt;
  }
  return true;
}
