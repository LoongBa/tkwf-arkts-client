import { TkwfAuthState, TkwfAuthUnauthenticated, TkwfAuthUninitialized, TkwfAuthRestoring, TkwfExternalJwtAuth, TkwfSessionKeyAuth, isSameAuthState } from './auth_state';
import { TkwfContext, TkwfContextDelegate } from './contracts';
import { DomainClientUser, TkwfHostBridge } from './domain_client_user';
import { DomainClientError, TkwfErrorCodes } from './error';
import { RpcEventData, TkwfEventBus } from './events';
import { GraphQLTransport } from './graphql_transport';
import { RestTransport, TkwfRestOperationMeta, TkwfRestPrefixDiagnosticsMode, TkwfRestPrefixDrift, TkwfRestTransportOptions } from './rest_transport';
import { TkwfSession, TkwfSessionFormatError } from './session';
import { InMemoryStorage, TkwfStorage } from './storage';
import { TkwfAuthCredentials, TkwfHttpClient, TkwfRequestInterceptor, TkwfResponseContext, TkwfResponseInterceptor, TkwfSignHandler, TkwfTenantIdProvider, TkwfTransport, TkwfTransportOptions } from './transport';
import { TkwfRetryConfig } from './retry';

/** Transport selector for `TkwfHost` (GraphQL default; REST v4.10.188). */
export enum TkwfTransportType {
  Graphql = 'graphql',
  Rest = 'rest',
}

/**
 * Session heartbeat configuration.
 *
 * The timer only runs while `isActive()` returns true (bind it to the
 * ability's foreground state in ArkUI). Minimum interval is 1 minute; default
 * 5 minutes. Failures are always silent.
 */
export class TkwfHeartbeatConfig {
  intervalMs: number;
  handler: (() => Promise<void>) | null = null;
  isActive: (() => boolean) | null = null;

  constructor(intervalMs: number = 5 * 60 * 1000) {
    this.intervalMs = intervalMs;
  }
}

/**
 * Host options (mirrors Dart `TkwfOptions` with ArkTS-idiomatic mutable
 * fields; no object-literal options so the class stays a real type).
 */
export class TkwfOptions {
  endpoint: string;
  transportType: TkwfTransportType = TkwfTransportType.Graphql;
  storage: TkwfStorage | null = null;
  retry: TkwfRetryConfig | null = null;
  /** Test-only HTTP client override (ignored when `transport` is set). */
  httpClient: TkwfHttpClient | null = null;
  /** Injected custom transport (highest priority). */
  transport: TkwfTransport | null = null;
  useSecureLogin: boolean = true;
  onSign: TkwfSignHandler | null = null;
  onRequest: TkwfRequestInterceptor | null = null;
  onResponse: TkwfResponseInterceptor | null = null;
  onGlobalError: ((error: DomainClientError) => void) | null = null;
  /** Convenience alias invoked on session expiry (AUTH_REQUIRED/AUTH_EXPIRED). */
  onUnauthorized: (() => void) | null = null;
  onAuthRequired: (() => void) | null = null;
  onAuthFailed: (() => void) | null = null;
  onServiceError: ((error: DomainClientError) => void) | null = null;
  heartbeat: TkwfHeartbeatConfig | null = null;
  tenantId: string | null = null;
  tenantIdProvider: TkwfTenantIdProvider | null = null;
  // ── v4.10.188 (C-1): REST runtime options (endpoint must be host root URL) ──
  restPathPrefix: string = '/api';
  restUrlMap: Record<string, string> | null = null;
  restOperations: Record<string, TkwfRestOperationMeta> | null = null;
  restModulePrefixes: Record<string, string> | null = null;
  restPrefixDiagnostics: TkwfRestPrefixDiagnosticsMode = TkwfRestPrefixDiagnosticsMode.Warn;
  restPrefixManifestPath: string = '/_tk/rest-routing';
  onRestPrefixDrift: ((drifts: Array<TkwfRestPrefixDrift>) => void) | null = null;

  constructor(endpoint: string = '') {
    this.endpoint = endpoint;
  }
}

/**
 * Application-level host instance (not a global singleton). Multi-scenario =
 * multiple `TkwfHost` instances, each with its own storage key and transport.
 *
 * Construct synchronously without reading storage; call `bootstrap()` once on
 * cold start. Generated `MerchantApi` aggregates receive `host.context` so
 * every call resolves the *current* session at call time.
 */
export class TkwfHost implements TkwfContextDelegate, TkwfHostBridge {
  readonly storageKey: string;
  readonly context: TkwfContext;
  private readonly options: TkwfOptions;
  private readonly storage: TkwfStorage;
  private readonly transport: TkwfTransport;
  private readonly facade: DomainClientUser;
  private readonly eventBus: TkwfEventBus = new TkwfEventBus();
  private readonly authListeners: Array<(state: TkwfAuthState) => void> = [];

  private bootstrapped: boolean = false;
  private restoring: boolean = false;
  private disposed: boolean = false;
  private bootstrapFuture: Promise<void> | null = null;
  private heartbeatTimer: number = -1;
  private lastEmitted: TkwfAuthState = new TkwfAuthUninitialized();

  constructor(storageKey: string, options: TkwfOptions | null = null) {
    const opts = options === null ? new TkwfOptions() : options;
    this.storageKey = storageKey;
    this.options = opts;
    this.storage = opts.storage === null ? new InMemoryStorage() : opts.storage;
    this.context = new TkwfContext(this);
    this.transport = this.buildTransport(opts);
    this.facade = new DomainClientUser(
      this.storage,
      this.storageKey,
      opts.useSecureLogin,
    );
    this.facade.attach(this.context, this);
    this.facade.onAuthRequired = opts.onAuthRequired === null
      ? opts.onUnauthorized
      : opts.onAuthRequired;
    this.facade.onAuthFailed = opts.onAuthFailed;
    this.facade.onServiceError = opts.onServiceError;
    if (opts.onGlobalError !== null) {
      this.facade.onGlobalError(opts.onGlobalError);
    }
  }

  private buildTransport(options: TkwfOptions): TkwfTransport {
    const injected = options.transport;
    if (injected !== null) {
      return injected;
    }
    const transportOptions = new TkwfTransportOptions(options.endpoint);
    transportOptions.retry = options.retry;
    transportOptions.tenantId = options.tenantId;
    transportOptions.tenantIdProvider = options.tenantIdProvider;
    transportOptions.httpClient = options.httpClient;
    transportOptions.signHandler = options.onSign;
    transportOptions.onRequest = options.onRequest;
    const userOnResponse = options.onResponse;
    transportOptions.onResponse = (res: TkwfResponseContext): void => {
      if (userOnResponse !== null) {
        userOnResponse(res);
      }
      const events = res.events;
      if (events !== null && events.length > 0) {
        this.eventBus.dispatch(events);
      }
    };
    if (options.transportType === TkwfTransportType.Rest) {
      const restOptions = new TkwfRestTransportOptions(options.endpoint);
      restOptions.retry = options.retry;
      restOptions.tenantId = options.tenantId;
      restOptions.tenantIdProvider = options.tenantIdProvider;
      restOptions.httpClient = options.httpClient;
      restOptions.signHandler = options.onSign;
      restOptions.onRequest = options.onRequest;
      restOptions.onResponse = transportOptions.onResponse;
      restOptions.pathPrefix = options.restPathPrefix;
      restOptions.urlMap = options.restUrlMap;
      restOptions.restOperations = options.restOperations;
      restOptions.restModulePrefixes = options.restModulePrefixes;
      restOptions.restPrefixDiagnostics = options.restPrefixDiagnostics;
      restOptions.restPrefixManifestPath = options.restPrefixManifestPath;
      restOptions.onRestPrefixDrift = options.onRestPrefixDrift;
      return new RestTransport(restOptions);
    }
    return new GraphQLTransport(transportOptions);
  }

  // ── TkwfContextDelegate ──

  getTransport(): TkwfTransport {
    return this.transport;
  }

  resolveAuth(): TkwfAuthCredentials {
    const external = this.facade.externalSession;
    if (external !== null) {
      return new TkwfAuthCredentials(null, external.accessToken);
    }
    const key = this.facade.sessionKey;
    return new TkwfAuthCredentials(
      key !== null && key.length > 0 ? key : null,
      null,
    );
  }

  dispatchError(error: DomainClientError): Promise<void> {
    return this.facade.handleError(error);
  }

  // ── TkwfHostBridge ──

  onSessionChanged(): void {
    if (this.disposed) {
      return;
    }
    this.emitState();
    this.syncHeartbeat();
  }

  // ── Lifecycle ──

  /**
   * Restores the persisted session once (single-flight, idempotent).
   *
   * Reads storage exactly once; corrupted or empty session clears the key and
   * reports a diagnostic through `onGlobalError`; storage read exceptions
   * propagate and keep `bootstrap()` retryable.
   */
  bootstrap(): Promise<void> {
    if (this.bootstrapped) {
      return Promise.resolve();
    }
    const existing = this.bootstrapFuture;
    if (existing !== null) {
      return existing;
    }
    const future = this.doBootstrap();
    this.bootstrapFuture = future;
    return future;
  }

  private async doBootstrap(): Promise<void> {
    this.restoring = true;
    this.emitState();
    try {
      const raw = await this.storage.read(this.storageKey);
      if (raw !== null) {
        if (raw.trim().length === 0) {
          await this.storage.delete(this.storageKey);
          this.reportDiagnostic(new DomainClientError(
            'Stored session is empty or has no usable session and was cleared.',
            TkwfErrorCodes.unknown,
          ));
        } else {
          try {
            const session = TkwfSession.fromJsonString(raw);
            if (session !== null) {
              this.facade.applyRestoredSession(session);
            } else {
              await this.storage.delete(this.storageKey);
              this.reportDiagnostic(new DomainClientError(
                'Stored session JSON has no usable session and was cleared.',
                TkwfErrorCodes.unknown,
              ));
            }
          } catch (err) {
            if (!(err instanceof TkwfSessionFormatError)) {
              throw err as Error;
            }
            const cause: Error = err as Error;
            await this.storage.delete(this.storageKey);
            this.reportDiagnostic(new DomainClientError(
              'Stored session is corrupted and was cleared.',
              TkwfErrorCodes.unknown,
              { causeError: cause },
            ));
          }
        }
      }
    } catch (err) {
      this.restoring = false;
      this.bootstrapFuture = null;
      this.emitState();
      throw err as Error;
    }
    this.restoring = false;
    this.bootstrapped = true;
    this.emitState();
    this.syncHeartbeat();
  }

  private reportDiagnostic(error: DomainClientError): void {
    const handler = this.options.onGlobalError;
    if (handler === null) {
      return;
    }
    try {
      handler(error);
    } catch (err) {
      // Diagnostic handlers are isolated.
    }
  }

  // ── Synchronous accessors ──

  /** Current authentication state snapshot. */
  get authState(): TkwfAuthState {
    if (!this.bootstrapped) {
      return this.restoring
        ? new TkwfAuthRestoring()
        : new TkwfAuthUninitialized();
    }
    const external = this.facade.externalSession;
    if (external !== null) {
      return new TkwfExternalJwtAuth(external);
    }
    const key = this.facade.sessionKey;
    if (key !== null && key.length > 0) {
      return new TkwfSessionKeyAuth(
        key,
        this.facade.userName,
        this.facade.displayName,
      );
    }
    return new TkwfAuthUnauthenticated();
  }

  /** Subscribes to auth state changes; returns an unsubscribe function. */
  onAuthStateChanged(listener: (state: TkwfAuthState) => void): () => void {
    this.authListeners.push(listener);
    let active = true;
    return () => {
      if (!active) {
        return;
      }
      active = false;
      const index = this.authListeners.indexOf(listener);
      if (index >= 0) {
        this.authListeners.splice(index, 1);
      }
    };
  }

  get isAuthenticated(): boolean {
    return this.facade.isAuthenticated;
  }

  /** Authenticated user facade, or null when not authenticated. */
  get currentUser(): DomainClientUser | null {
    return this.bootstrapped && this.facade.isAuthenticated ? this.facade : null;
  }

  /**
   * Synchronous user facade. Throws before `bootstrap()`; throws
   * `DomainClientError(AUTH_REQUIRED)` when not authenticated.
   */
  get user(): DomainClientUser {
    if (!this.bootstrapped) {
      throw new Error(
        'TkwfHost.user accessed before bootstrap(). Await host.bootstrap() first.',
      );
    }
    if (!this.facade.isAuthenticated) {
      throw new DomainClientError(
        'No session found. User is not authenticated.',
        TkwfErrorCodes.authRequired,
      );
    }
    return this.facade;
  }

  /** Anonymous entry facade (does not read storage). */
  get guest(): DomainClientUser {
    return this.facade;
  }

  getEventBus(): TkwfEventBus {
    return this.eventBus;
  }

  /** Subscribes to one RPC event name; returns an unsubscribe function. */
  onEvent(eventName: string, handler: (event: RpcEventData) => void): () => void {
    return this.eventBus.on(eventName, handler);
  }

  // ── Auth state emission ──

  private emitState(): void {
    if (this.disposed) {
      return;
    }
    const state = this.authState;
    if (isSameAuthState(state, this.lastEmitted)) {
      return;
    }
    this.lastEmitted = state;
    const snapshot = this.authListeners.slice();
    for (const listener of snapshot) {
      try {
        listener(state);
      } catch (err) {
        // Listener exceptions are isolated.
      }
    }
  }

  // ── Heartbeat ──

  private syncHeartbeat(): void {
    const cfg = this.options.heartbeat;
    if (cfg === null || this.disposed) {
      return;
    }
    if (this.facade.isAuthenticated) {
      if (this.heartbeatTimer < 0) {
        this.heartbeatTimer = this.createHeartbeatTimer(cfg);
      }
    } else if (this.heartbeatTimer >= 0) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = -1;
    }
  }

  private createHeartbeatTimer(cfg: TkwfHeartbeatConfig): number {
    const minimumMs = 60 * 1000;
    const intervalMs = cfg.intervalMs < minimumMs ? minimumMs : cfg.intervalMs;
    return setInterval((): void => {
      if (this.disposed) {
        return;
      }
      const active = cfg.isActive === null ? true : cfg.isActive();
      if (!active) {
        return;
      }
      this.runHeartbeat(cfg);
    }, intervalMs);
  }

  private async runHeartbeat(cfg: TkwfHeartbeatConfig): Promise<void> {
    try {
      const handler = cfg.handler;
      if (handler !== null) {
        await handler();
      } else {
        await this.facade.ping();
      }
    } catch (err) {
      // Heartbeat failures are always silent.
    }
  }

  // ── Dispose ──

  /** Stops heartbeat, clears event bus and releases the transport. */
  async dispose(): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    if (this.heartbeatTimer >= 0) {
      clearInterval(this.heartbeatTimer);
      this.heartbeatTimer = -1;
    }
    this.eventBus.clear();
    this.authListeners.splice(0, this.authListeners.length);
    await this.transport.close();
  }
}
