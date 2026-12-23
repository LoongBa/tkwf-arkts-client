import { cancellationError } from './cancel';
import { TkwfContext, normalizeClientError } from './contracts';
import { AuthCrypto, TkwfCryptoApi } from './crypto';
import { DomainClientError, TkwfErrorCodes } from './error';
import { WireObject } from './json_decode';
import {
  TkwfChallengeResponse,
  TkwfLoginPayload,
  TkwfPingResult,
  TkwfRegisterResult,
} from './payloads';
import { ExternalSession, TkwfSession } from './session';
import { TkwfStorage } from './storage';
import { TkwfCallOptions, TkwfOperationKind, TkwfRequest } from './types';

/** Host-side bridge implemented by TkwfHost (keeps authState in sync). */
export interface TkwfHostBridge {
  onSessionChanged(): void;
}

export const LOGIN_SELECTION =
  'success userName displayName sessionKey accessToken refreshToken expiresAt deviceId';
export const CHALLENGE_SELECTION = 'challengeToken salt iterations';
export const REGISTER_SELECTION = 'success message';
export const PING_SELECTION = 'success isAuthenticated userName sessionKey';

/** Options for `DomainClientUser.loginAs` (login-specific only; call semantics use `TkwfCallOptions`). */
export class TkwfLoginAsOptions {
  crypto: TkwfCryptoApi | null = null;
  iterations: number | null = null;
  onProgress: ((phase: string) => void) | null = null;
}

/** Optional context fields for `DomainClientUser.loginByContext` (login-specific only). */
export class TkwfLoginContextOptions {
  loginFrom: string = 'PC_WEB';
  authType: string = 'PASSWORD';
  authInfo: string | null = null;
  deviceId: string | null = null;
}

/**
 * Application-level user facade (port of Dart `DomainClientUser`).
 *
 * Holds the in-memory session, performs built-in auth operations
 * (`loginByPassword` / `loginSecure` / `loginByContext` / `registerSecure` /
 * `logout` / `ping`), dispatches errors to user/global handlers, and notifies
 * the owning host so `authState` / `onAuthStateChanged` stay in sync.
 *
 * Credentials are resolved at call time by the host delegate, so a facade
 * reference captured before login/logout remains valid.
 */
export class DomainClientUser {
  private readonly storage: TkwfStorage;
  private readonly storageKey: string;
  private readonly useSecureLogin: boolean;

  private context: TkwfContext | null = null;
  private bridge: TkwfHostBridge | null = null;

  private sessionKeyValue: string | null = null;
  private userNameValue: string | null = null;
  private displayNameValue: string | null = null;
  private externalSessionValue: ExternalSession | null = null;
  private authExpiredNotified: boolean = false;

  private globalErrorHandlers: Array<(error: DomainClientError) => void> = [];
  private sessionTail: Promise<void> = Promise.resolve();
  private pendingClear: Promise<void> | null = null;

  /** Called when the session expired / authentication is required. */
  onAuthRequired: (() => void) | null = null;

  /** Called when login credentials were rejected. */
  onAuthFailed: (() => void) | null = null;

  /** Called for other server / service errors. */
  onServiceError: ((error: DomainClientError) => void) | null = null;

  constructor(
    storage: TkwfStorage,
    storageKey: string,
    useSecureLogin: boolean,
  ) {
    this.storage = storage;
    this.storageKey = storageKey;
    this.useSecureLogin = useSecureLogin;
  }

  // ── Session accessors (synchronous, in-memory only) ──

  get sessionKey(): string | null {
    return this.sessionKeyValue;
  }

  get userName(): string | null {
    return this.userNameValue;
  }

  get displayName(): string | null {
    return this.displayNameValue;
  }

  get externalSession(): ExternalSession | null {
    return this.externalSessionValue;
  }

  get isAuthenticated(): boolean {
    return (this.sessionKeyValue !== null && this.sessionKeyValue.length > 0) ||
      this.externalSessionValue !== null;
  }

  get contextValue(): TkwfContext {
    const ctx = this.context;
    if (ctx === null) {
      throw new Error('DomainClientUser is not attached to a TkwfContext.');
    }
    return ctx;
  }

  /** Internal wiring by TkwfHost; not for application code. */
  attach(context: TkwfContext, bridge: TkwfHostBridge): void {
    this.context = context;
    this.bridge = bridge;
  }

  /** Internal: applies a session restored by host bootstrap. */
  applyRestoredSession(session: TkwfSession | null): void {
    if (session === null) {
      return;
    }
    this.sessionKeyValue = session.sessionKey;
    this.userNameValue = session.sessionKey !== null ? session.userName : null;
    this.displayNameValue = session.sessionKey !== null ? session.displayName : null;
    this.externalSessionValue = session.externalSession;
    this.authExpiredNotified = false;
  }

  // ── Auth helpers ──

  private applySessionKeyPayload(payload: TkwfLoginPayload): Promise<void> {
    const key = payload.sessionKey;
    const next = new TkwfSession(
      key !== null && key.length > 0 ? key : null,
      payload.userName,
      payload.displayName,
    );
    return this.commitSession(next, true);
  }

  private commitSession(
    next: TkwfSession,
    resetAuthExpiredNotified: boolean,
  ): Promise<void> {
    return this.serialize(async (): Promise<void> => {
      await this.persistSession(next);
      this.applySessionFields(next);
      if (resetAuthExpiredNotified) {
        this.authExpiredNotified = false;
      }
      this.notifySessionChanged();
    });
  }

  private serialize<T>(action: () => Promise<T>): Promise<T> {
    const run: Promise<T> = this.sessionTail.then((): Promise<T> => action());
    this.sessionTail = run.then(
      (_value: T): void => {
        // Keep the tail healthy after success.
      },
      (_err: Object): void => {
        // Errors stay with the individual caller and never poison the chain.
      },
    );
    return run;
  }

  private async persistSession(session: TkwfSession): Promise<void> {
    if (session.isAuthenticated) {
      await this.storage.write(this.storageKey, session.toJsonString());
    } else {
      await this.storage.delete(this.storageKey);
    }
  }

  private applySessionFields(session: TkwfSession): void {
    this.sessionKeyValue = session.sessionKey;
    this.userNameValue = session.sessionKey !== null ? session.userName : null;
    this.displayNameValue = session.sessionKey !== null ? session.displayName : null;
    this.externalSessionValue = session.externalSession;
  }

  private notifySessionChanged(): void {
    const bridge = this.bridge;
    if (bridge !== null) {
      bridge.onSessionChanged();
    }
  }

  private send(
    request: TkwfRequest,
    options: TkwfCallOptions | null = null,
  ): Promise<WireObject> {
    return this.contextValue.executeRequest(request, options);
  }

  /** Raw send bypassing `handleError` (best-effort logout / silent ping) — single-source effective pipeline. */
  private sendRaw(
    request: TkwfRequest,
    options: TkwfCallOptions | null = null,
  ): Promise<WireObject> {
    return this.contextValue.executeRequestRaw(request, options);
  }

  /** v4.10.185 (C-33): fail-loud timeout validation before pre-cancel / I/O (ADR158). */
  private async validateCallOptionsTimeout(options: TkwfCallOptions | null): Promise<void> {
    if (options !== null && options.timeoutMs !== undefined) {
      const timeoutMs = options.timeoutMs;
      if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
        const err = new DomainClientError(
          'timeoutMs must be a positive finite number.',
          TkwfErrorCodes.invalidArgument,
        );
        await this.dispatchError(err);
        throw err;
      }
    }
  }

  /** v4.10.185 (C-33, R1-C3): derives a child call budget from the compound-call deadline.
   * Caller cancellation wins over timeout (first-wins, matching transport semantics). */
  private async stepCallOptions(
    options: TkwfCallOptions | null,
    deadline: number | null,
    operation: string,
  ): Promise<TkwfCallOptions | null> {
    const callerToken = options === null ? undefined : options.cancelToken;
    if (callerToken !== undefined && callerToken.cancelled) {
      const err = cancellationError(callerToken);
      await this.dispatchError(err);
      throw err;
    }
    if (deadline === null) {
      return options;
    }
    const remaining = deadline - Date.now();
    if (remaining <= 0) {
      const err = new DomainClientError(
        operation + ' timed out before completing all steps.',
        TkwfErrorCodes.timeout,
      );
      await this.dispatchError(err);
      throw err;
    }
    const next: TkwfCallOptions = { timeoutMs: remaining };
    if (options !== null) {
      if (options.tenantId !== undefined) {
        next.tenantId = options.tenantId;
      }
      if (options.cancelToken !== undefined) {
        next.cancelToken = options.cancelToken;
      }
      if (options.idempotencyKey !== undefined) {
        next.idempotencyKey = options.idempotencyKey;
      }
    }
    return next;
  }

  private decodeObject(data: Object | null, field: string): WireObject {
    if (data !== null && typeof data === 'object' && !Array.isArray(data)) {
      return data as WireObject;
    }
    throw new DomainClientError(
      'Malformed response for "' + field + '".',
      TkwfErrorCodes.invalidArgument,
    );
  }

  private async runDecode<T>(
    operation: string,
    action: () => T,
  ): Promise<T> {
    try {
      return action();
    } catch (err) {
      if (err instanceof DomainClientError) {
        await this.dispatchError(err);
        throw err;
      }
      const detail = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        'Invalid "' + operation + '" response: ' + detail,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.dispatchError(wrapped);
      throw wrapped;
    }
  }

  private async runCrypto<T>(
    operation: string,
    action: () => Promise<T>,
  ): Promise<T> {
    try {
      return await action();
    } catch (err) {
      const detail = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        'Secure auth computation failed for "' + operation + '": ' + detail,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.dispatchError(wrapped);
      throw wrapped;
    }
  }

  private async failInvalidArgument(operation: string, message: string): Promise<never> {
    const err = new DomainClientError(
      operation + ': ' + message,
      TkwfErrorCodes.invalidArgument,
    );
    await this.dispatchError(err);
    throw err;
  }

  private decodeOperationResult<T>(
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
    const keys = Object.keys(data);
    for (const key of keys) {
      if (key === field) {
        const value = data[field];
        return decode(value === undefined ? null : value);
      }
    }
    throw new DomainClientError(
      'GraphQL response is missing field "' + field + '".',
      TkwfErrorCodes.invalidArgument,
    );
  }

  // ── Login ──

  /** Login — uses `loginSecure` by default or `loginByPassword` when disabled. */
  loginAs(
    userName: string,
    password: string,
    options: TkwfLoginAsOptions | null = null,
    callOptions: TkwfCallOptions | null = null,
  ): Promise<TkwfLoginPayload> {
    const opts = options === null ? new TkwfLoginAsOptions() : options;
    if (this.useSecureLogin) {
      return this.loginSecure(
        userName,
        password,
        callOptions,
        opts.crypto,
        opts.iterations,
        opts.onProgress,
      );
    }
    return this.loginByPassword(userName, password, callOptions);
  }

  /** Plaintext password login (only over TLS / when secure login is disabled). */
  async loginByPassword(
    userName: string,
    password: string,
    callOptions: TkwfCallOptions | null = null,
  ): Promise<TkwfLoginPayload> {
    const variables: WireObject = {
      'userName': userName,
      'password': password,
    };
    const variableTypes: Record<string, string> = {
      'userName': 'String!',
      'password': 'String!',
    };
    const request = new TkwfRequest(
      'loginByPassword',
      TkwfOperationKind.Mutation,
      variables,
      variableTypes,
      LOGIN_SELECTION,
    );
    const body = await this.send(request, callOptions);
    const payload = await this.runDecode(
      'loginByPassword',
      (): TkwfLoginPayload => this.decodeOperationResult<TkwfLoginPayload>(
        body,
        'loginByPassword',
        (data: Object | null): TkwfLoginPayload =>
          TkwfLoginPayload.fromJson(this.decodeObject(data, 'loginByPassword')),
      ),
    );
    if (payload.success) {
      await this.applySessionKeyPayload(payload);
    }
    return payload;
  }

  /** Login with an explicit auth context (`PASSWORD` / `SECURE_PASSWORD` / ...). */
  async loginByContext(
    userName: string,
    credential: string,
    options: TkwfLoginContextOptions | null = null,
    callOptions: TkwfCallOptions | null = null,
  ): Promise<TkwfLoginPayload> {
    const opts = options === null ? new TkwfLoginContextOptions() : options;
    const input: WireObject = {
      'userName': userName,
      'credential': credential,
      'loginFrom': opts.loginFrom,
      'authType': opts.authType,
    };
    if (opts.authInfo !== null) {
      input['authInfo'] = opts.authInfo;
    }
    if (opts.deviceId !== null) {
      input['deviceId'] = opts.deviceId;
    }
    const variables: WireObject = { 'input': input };
    const variableTypes: Record<string, string> = { 'input': 'LoginContextInput!' };
    const request = new TkwfRequest(
      'loginByContext',
      TkwfOperationKind.Mutation,
      variables,
      variableTypes,
      LOGIN_SELECTION,
    );
    const body = await this.send(request, callOptions);
    const payload = await this.runDecode(
      'loginByContext',
      (): TkwfLoginPayload => this.decodeOperationResult<TkwfLoginPayload>(
        body,
        'loginByContext',
        (data: Object | null): TkwfLoginPayload =>
          TkwfLoginPayload.fromJson(this.decodeObject(data, 'loginByContext')),
      ),
    );
    if (payload.success) {
      await this.applySessionKeyPayload(payload);
    }
    return payload;
  }

  /**
   * Challenge-Response secure login: `requestChallenge` -> PBKDF2 -> HMAC ->
   * `loginByContext(authType: SECURE_PASSWORD)`. The plaintext password never
   * leaves the device.
   */
  async loginSecure(
    userName: string,
    password: string,
    callOptions: TkwfCallOptions | null = null,
    cryptoApi: TkwfCryptoApi | null = null,
    iterations: number | null = null,
    onProgress: ((phase: string) => void) | null = null,
  ): Promise<TkwfLoginPayload> {
    await this.validateCallOptionsTimeout(callOptions);
    const deadline: number | null = callOptions !== null && callOptions.timeoutMs !== undefined
      ? Date.now() + callOptions.timeoutMs
      : null;
    const cryptoImpl = cryptoApi === null ? AuthCrypto.instance : cryptoApi;

    const challengeOptions =
      await this.stepCallOptions(callOptions, deadline, 'loginSecure');
    if (onProgress !== null) {
      onProgress('hashing');
    }
    const chVars: WireObject = { 'userName': userName };
    const chTypes: Record<string, string> = { 'userName': 'String!' };
    const chRequest = new TkwfRequest(
      'requestChallenge',
      TkwfOperationKind.Query,
      chVars,
      chTypes,
      CHALLENGE_SELECTION,
    );
    const challengeBody = await this.send(chRequest, challengeOptions);
    const challenge = await this.runDecode(
      'requestChallenge',
      (): TkwfChallengeResponse => this.decodeOperationResult<TkwfChallengeResponse>(
        challengeBody,
        'requestChallenge',
        (data: Object | null): TkwfChallengeResponse =>
          TkwfChallengeResponse.fromJson(this.decodeObject(data, 'requestChallenge')),
      ),
    );
    const iters = iterations === null ? challenge.iterations : iterations;
    await this.stepCallOptions(callOptions, deadline, 'loginSecure');
    const clientHash = await this.runCrypto(
      'loginSecure',
      (): Promise<Uint8Array> => cryptoImpl.pbkdf2(password, challenge.salt, iters),
    );

    await this.stepCallOptions(callOptions, deadline, 'loginSecure');
    if (onProgress !== null) {
      onProgress('signing');
    }
    const response = await this.runCrypto(
      'loginSecure',
      (): Promise<string> => cryptoImpl.hmac(clientHash, challenge.challengeToken),
    );

    const submitOptions =
      await this.stepCallOptions(callOptions, deadline, 'loginSecure');
    if (onProgress !== null) {
      onProgress('submitting');
    }
    const ctxOptions = new TkwfLoginContextOptions();
    ctxOptions.authType = 'SECURE_PASSWORD';
    ctxOptions.authInfo = challenge.challengeToken;
    return this.loginByContext(userName, response, ctxOptions, submitOptions);
  }

  /** Secure registration: random salt -> PBKDF2 -> submit `clientHash` + `salt`. */
  async registerSecure(
    userName: string,
    password: string,
    callOptions: TkwfCallOptions | null = null,
    cryptoApi: TkwfCryptoApi | null = null,
    iterations: number | null = null,
  ): Promise<TkwfRegisterResult> {
    await this.validateCallOptionsTimeout(callOptions);
    const deadline: number | null = callOptions !== null && callOptions.timeoutMs !== undefined
      ? Date.now() + callOptions.timeoutMs
      : null;
    const cryptoImpl = cryptoApi === null ? AuthCrypto.instance : cryptoApi;
    const iters = iterations === null ? 600000 : iterations;
    await this.stepCallOptions(callOptions, deadline, 'registerSecure');
    const salt = await this.runCrypto(
      'registerSecure',
      (): Promise<string> => Promise.resolve(cryptoImpl.randomSalt()),
    );
    const clientHashBytes = await this.runCrypto(
      'registerSecure',
      (): Promise<Uint8Array> => cryptoImpl.pbkdf2(password, salt, iters),
    );
    const clientHash = cryptoImpl.bytesToHex(clientHashBytes);
    const input: WireObject = {
      'userName': userName,
      'clientHash': clientHash,
      'salt': salt,
    };
    const variables: WireObject = { 'input': input };
    const variableTypes: Record<string, string> = { 'input': 'RegisterSecureInput!' };
    const request = new TkwfRequest(
      'registerSecure',
      TkwfOperationKind.Query,
      variables,
      variableTypes,
      REGISTER_SELECTION,
    );
    const submitOptions =
      await this.stepCallOptions(callOptions, deadline, 'registerSecure');
    const body = await this.send(request, submitOptions);
    return this.runDecode(
      'registerSecure',
      (): TkwfRegisterResult => this.decodeOperationResult<TkwfRegisterResult>(
        body,
        'registerSecure',
        (data: Object | null): TkwfRegisterResult =>
          TkwfRegisterResult.fromJson(this.decodeObject(data, 'registerSecure')),
      ),
    );
  }

  // ── Logout / heartbeat ──

  /** Logout: best-effort remote broadcast, then clear local state + storage. */
  async logout(
    broadcast: boolean = false,
    callOptions: TkwfCallOptions | null = null,
  ): Promise<void> {
    if (this.isAuthenticated) {
      try {
        const variables: WireObject = { 'broadcast': broadcast };
        const variableTypes: Record<string, string> = { 'broadcast': 'Boolean!' };
        const request = new TkwfRequest(
          'logout',
          TkwfOperationKind.Mutation,
          variables,
          variableTypes,
          'success',
        );
        await this.sendRaw(request, callOptions);
      } catch (err) {
        // Best-effort: local state is cleared regardless.
      }
    }
    await this.clearLocalState();
  }

  /** Session heartbeat: sends `ping`; returns null on failure (always silent). */
  async ping(callOptions: TkwfCallOptions | null = null): Promise<TkwfPingResult | null> {
    try {
      const request = new TkwfRequest(
        'ping',
        TkwfOperationKind.Mutation,
        null,
        null,
        PING_SELECTION,
      );
      const body = await this.sendRaw(request, callOptions);
      return this.decodeOperationResult<TkwfPingResult>(
        body,
        'ping',
        (data: Object | null): TkwfPingResult =>
          TkwfPingResult.fromJson(this.decodeObject(data, 'ping')),
      );
    } catch (err) {
      return null;
    }
  }

  /** Clears in-memory session and persisted storage (single-flight). */
  clearLocalState(): Promise<void> {
    const inFlight = this.pendingClear;
    if (inFlight !== null) {
      return inFlight;
    }
    const promise: Promise<void> = this.serialize(async (): Promise<void> => {
      const empty = new TkwfSession();
      await this.persistSession(empty);
      this.applySessionFields(empty);
      this.notifySessionChanged();
    });
    this.pendingClear = promise;
    promise.then(
      (): void => {
        if (this.pendingClear === promise) {
          this.pendingClear = null;
        }
      },
      (): void => {
        if (this.pendingClear === promise) {
          this.pendingClear = null;
        }
      },
    );
    return promise;
  }

  // ── Error dispatch ──

  /** Registers a global error handler (multi-subscriber). */
  onGlobalError(handler: (error: DomainClientError) => void): void {
    this.globalErrorHandlers.push(handler);
  }

  offGlobalError(handler: (error: DomainClientError) => void): void {
    const index = this.globalErrorHandlers.indexOf(handler);
    if (index >= 0) {
      this.globalErrorHandlers.splice(index, 1);
    }
  }

  /**
   * Dispatches a DomainClientError to user/global handlers.
   *
   * For AUTH_REQUIRED/AUTH_EXPIRED the sessionKey session is cleared from
   * memory and storage (awaited) before callbacks run; external JWT sessions
   * are preserved. onAuthRequired is deduplicated across concurrent 401s.
   */
  async handleError(error: DomainClientError): Promise<void> {
    let cleanupError: Error | null = null;
    if (
      error.code === TkwfErrorCodes.authRequired ||
      error.code === TkwfErrorCodes.authExpired
    ) {
      try {
        await this.clearSessionOnAuthExpired();
      } catch (err) {
        cleanupError = err instanceof Error ? err : new Error(String(err));
      }
    } else if (
      error.code === TkwfErrorCodes.authFailed ||
      error.code === TkwfErrorCodes.invalidCredentials
    ) {
      this.safeInvoke(this.onAuthFailed);
    } else {
      const handler = this.onServiceError;
      if (handler !== null) {
        try {
          handler(error);
        } catch (err) {
          // Callback exceptions are isolated.
        }
      }
    }

    const snapshot = this.globalErrorHandlers.slice();
    for (const handler of snapshot) {
      try {
        handler(error);
      } catch (err) {
        // Global handler exceptions are isolated.
      }
    }

    if (cleanupError !== null) {
      throw cleanupError;
    }
  }

  private async clearSessionOnAuthExpired(): Promise<void> {
    if (this.externalSessionValue === null &&
      (this.sessionKeyValue !== null || this.isAuthenticated)) {
      await this.clearLocalState();
    }
    if (!this.authExpiredNotified) {
      this.authExpiredNotified = true;
      this.safeInvoke(this.onAuthRequired);
    }
  }

  private safeInvoke(callback: (() => void) | null): void {
    if (callback === null) {
      return;
    }
    try {
      callback();
    } catch (err) {
      // Callback exceptions are isolated.
    }
  }

  /** Dispatches any thrown value (normalised to DomainClientError). */
  async dispatchError(err: Object): Promise<void> {
    await this.handleError(normalizeClientError(err));
  }
}
