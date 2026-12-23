// Host lifecycle, session persistence, auth flows and secure storage
// boundaries. No device storage is required: hardware-backed implementations
// are validated up to their fail-loud argument checks only.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  AssetSessionStorage,
  DomainClientError,
  ExternalSession,
  InMemoryStorage,
  TkwfAuthState,
  TkwfAuthStateKind,
  TkwfCallOptions,
  TkwfCancelLink,
  TkwfCancelToken,
  TkwfCryptoApi,
  TkwfErrorCodes,
  AuthCrypto,
  cancellationError,
  hmac,
  pbkdf2,
  randomCodeVerifier,
  randomSalt,
  TkwfHost,
  TkwfLoginAsOptions,
  TkwfOptions,
  TkwfRequest,
  TkwfSession,
  TkwfSessionFormatError,
  TkwfStorage,
  WireObject,
  decodeWireObject,
} from 'tkwf_sdk';
import {
  createCryptoCapabilityProbe,
  CryptoCapabilityProbe,
} from 'tkwf_sdk/src/main/ets/runtime/crypto';
import {
  FakeTransport,
  captureSyncThrow,
  expectDomainError,
} from '../support/FixtureSupport';

class FakeCrypto implements TkwfCryptoApi {
  lastIterations: number = -1;
  lastSaltHex: string = '';
  lastPassword: string = '';
  lastHmacToken: string = '';

  async pbkdf2(
    password: string,
    saltHex: string,
    iterations: number,
  ): Promise<Uint8Array> {
    this.lastPassword = password;
    this.lastSaltHex = saltHex;
    this.lastIterations = iterations;
    const bytes = new Uint8Array(4);
    bytes[0] = 1;
    bytes[1] = 2;
    bytes[2] = 3;
    bytes[3] = 4;
    return bytes;
  }

  async hmac(keyBytes: Uint8Array, tokenBase64: string): Promise<string> {
    this.lastHmacToken = tokenBase64;
    return 'deadbeef';
  }

  randomSalt(): string {
    return 'aabbccdd';
  }

  randomCodeVerifier(): string {
    return 'fixed-verifier';
  }

  bytesToHex(bytes: Uint8Array): string {
    return '01020304';
  }

  hexToBytes(hex: string): Uint8Array {
    return new Uint8Array(0);
  }

  base64ToBytes(base64: string): Uint8Array {
    return new Uint8Array(0);
  }
}

class FlakyStorage implements TkwfStorage {
  readCount: number = 0;
  private failedOnce: boolean = false;

  async read(key: string): Promise<string | null> {
    this.readCount++;
    if (!this.failedOnce) {
      this.failedOnce = true;
      throw new Error('storage temporarily unavailable');
    }
    return null;
  }

  async write(key: string, value: string): Promise<void> {
    // unused in this test
  }

  async delete(key: string): Promise<void> {
    // unused in this test
  }
}

function emptyResponse(): WireObject {
  const body: WireObject = {};
  return body;
}

function optionsWithTransport(transport: FakeTransport): TkwfOptions {
  const options = new TkwfOptions('https://example.test/graphql');
  options.transport = transport;
  options.useSecureLogin = false;
  return options;
}

export default function hostAndSessionTest(): void {
  describe('host: bootstrap and auth state', () => {
    it('restores a persisted session key exactly once', Level.LEVEL1, async () => {
      const seed: Map<string, string> = new Map();
      seed.set('app', new TkwfSession('sess-1', 'alice', 'Alice').toJsonString());
      const storage = new InMemoryStorage(seed);
      const transport = new FakeTransport(emptyResponse);
      const options = optionsWithTransport(transport);
      options.storage = storage;
      const host = new TkwfHost('app', options);

      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Uninitialized);
      expect(host.isAuthenticated).assertFalse();
      const beforeBootstrap = captureSyncThrow((): void => {
        const user = host.user;
        expect(user.userName).assertEqual('alice');
      });
      expect(beforeBootstrap instanceof Error).assertTrue();

      const states: Array<TkwfAuthStateKind> = [];
      const unsubscribe = host.onAuthStateChanged((state: TkwfAuthState): void => {
        states.push(state.kind);
      });
      await host.bootstrap();
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.SessionKey);
      expect(host.authState.sessionKey).assertEqual('sess-1');
      expect(host.authState.userName).assertEqual('alice');
      expect(host.authState.displayName).assertEqual('Alice');
      expect(host.isAuthenticated).assertTrue();
      expect(host.user.userName).assertEqual('alice');
      expect(storage.readCount).assertEqual(1);

      await host.bootstrap();
      expect(storage.readCount).assertEqual(1);
      expect(states.indexOf(TkwfAuthStateKind.Restoring) >= 0).assertTrue();
      expect(states.indexOf(TkwfAuthStateKind.SessionKey) >= 0).assertTrue();
      unsubscribe();
      await host.dispose();
      await host.dispose();
      expect(transport.closeCount).assertEqual(1);
    });

    it('clears a corrupted persisted session and reports a diagnostic', Level.LEVEL1, async () => {
      const seed: Map<string, string> = new Map();
      seed.set(
        'app',
        '{"sessionKey":"x","externalSession":{"accessToken":"t"}}',
      );
      const storage = new InMemoryStorage(seed);
      const options = optionsWithTransport(new FakeTransport(emptyResponse));
      options.storage = storage;
      const diagnostics: Array<DomainClientError> = [];
      options.onGlobalError = (error: DomainClientError): void => {
        diagnostics.push(error);
      };
      const host = new TkwfHost('app', options);
      await host.bootstrap();
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Unauthenticated);
      expect(host.isAuthenticated).assertFalse();
      expect(storage.peek('app')).assertEqual(null);
      expect(storage.deleteCount).assertEqual(1);
      expect(diagnostics.length).assertEqual(1);
      expect(diagnostics[0].message.indexOf('corrupted') >= 0).assertTrue();
      await host.dispose();
    });

    it('propagates storage read failures and allows retrying bootstrap', Level.LEVEL1, async () => {
      const flaky = new FlakyStorage();
      const options = optionsWithTransport(new FakeTransport(emptyResponse));
      options.storage = flaky;
      const host = new TkwfHost('app', options);
      let failed = false;
      try {
        await host.bootstrap();
      } catch (err) {
        failed = err instanceof Error;
      }
      expect(failed).assertTrue();
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Uninitialized);
      await host.bootstrap();
      expect(flaky.readCount).assertEqual(2);
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Unauthenticated);
      await host.dispose();
    });

    it('restores an external JWT session and resolves its bearer token', Level.LEVEL1, async () => {
      const external = new ExternalSession('jwt-token', 'refresh-token', 1700000000000);
      const seed: Map<string, string> = new Map();
      seed.set('app', new TkwfSession(null, null, null, external).toJsonString());
      const storage = new InMemoryStorage(seed);
      const options = optionsWithTransport(new FakeTransport(emptyResponse));
      options.storage = storage;
      const host = new TkwfHost('app', options);
      await host.bootstrap();
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.ExternalJwt);
      expect(host.authState.isExternalJwt).assertTrue();
      expect(host.isAuthenticated).assertTrue();
      const resolved = host.context.delegate.resolveAuth();
      expect(resolved.sessionKey).assertEqual(null);
      expect(resolved.bearerToken).assertEqual('jwt-token');
      await host.dispose();
    });
  });

  describe('host: login / ping / logout flows', () => {
    it('plaintext login persists the session, ping works and logout clears storage', Level.LEVEL1, async () => {
      const transport = new FakeTransport((request: TkwfRequest): WireObject => {
        const data: WireObject = {};
        if (request.field === 'loginByPassword') {
          const payload: WireObject = {
            'success': true,
            'userName': 'bob',
            'displayName': 'Bob',
            'sessionKey': 'sess-bob',
          };
          data['loginByPassword'] = payload;
        } else if (request.field === 'logout') {
          data['logout'] = true;
        } else if (request.field === 'ping') {
          const payload: WireObject = {
            'success': true,
            'isAuthenticated': true,
            'userName': 'bob',
            'sessionKey': 'sess-bob',
          };
          data['ping'] = payload;
        } else {
          data[request.field] = null;
        }
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const storage = new InMemoryStorage();
      const options = optionsWithTransport(transport);
      options.storage = storage;
      const host = new TkwfHost('app', options);
      await host.bootstrap();

      const payload = await host.guest.loginAs('bob', 'secret');
      expect(payload.success).assertTrue();
      expect(payload.sessionKey).assertEqual('sess-bob');
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.SessionKey);
      expect(host.authState.userName).assertEqual('bob');
      expect(host.user.userName).assertEqual('bob');
      expect(storage.writeCount).assertEqual(1);
      expect(storage.peek('app') !== null).assertTrue();

      const loginRequest = transport.requests[0];
      expect(loginRequest.field).assertEqual('loginByPassword');
      expect(loginRequest.variableTypes !== null).assertTrue();
      if (loginRequest.variableTypes !== null) {
        expect(loginRequest.variableTypes['userName'] ?? '').assertEqual('String!');
        expect(loginRequest.variableTypes['password'] ?? '').assertEqual('String!');
      }
      expect(loginRequest.variables !== null).assertTrue();
      if (loginRequest.variables !== null) {
        expect(loginRequest.variables['userName'] ?? '').assertEqual('bob');
      }

      const ping = await host.guest.ping();
      expect(ping !== null).assertTrue();
      if (ping !== null) {
        expect(ping.isAuthenticated).assertTrue();
        expect(ping.userName).assertEqual('bob');
      }

      await host.guest.logout(false);
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Unauthenticated);
      expect(host.isAuthenticated).assertFalse();
      expect(storage.peek('app')).assertEqual(null);
      await host.dispose();
    });

    it('unsuccessful login leaves the host unauthenticated', Level.LEVEL1, async () => {
      const transport = new FakeTransport((request: TkwfRequest): WireObject => {
        const data: WireObject = {};
        const payload: WireObject = { 'success': false };
        data['loginByPassword'] = payload;
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const options = optionsWithTransport(transport);
      const host = new TkwfHost('app', options);
      await host.bootstrap();
      const payload = await host.guest.loginAs('bob', 'wrong');
      expect(payload.success).assertFalse();
      expect(host.isAuthenticated).assertFalse();
      expect(host.authState.kind).assertEqual(TkwfAuthStateKind.Unauthenticated);
      await host.dispose();
    });

    it('secure login runs challenge -> PBKDF2 -> HMAC -> loginByContext', Level.LEVEL1, async () => {
      const transport = new FakeTransport((request: TkwfRequest): WireObject => {
        const data: WireObject = {};
        if (request.field === 'requestChallenge') {
          const challenge: WireObject = {
            'challengeToken': 'challenge-b64',
            'salt': '00ff',
            'iterations': 1000,
          };
          data['requestChallenge'] = challenge;
        } else if (request.field === 'loginByContext') {
          const payload: WireObject = {
            'success': true,
            'userName': 'carol',
            'displayName': 'Carol',
            'sessionKey': 'sess-carol',
          };
          data['loginByContext'] = payload;
        } else {
          data[request.field] = null;
        }
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const options = new TkwfOptions('https://example.test/graphql');
      options.transport = transport;
      options.useSecureLogin = true;
      const host = new TkwfHost('app', options);
      await host.bootstrap();

      const crypto = new FakeCrypto();
      const loginOptions = new TkwfLoginAsOptions();
      loginOptions.crypto = crypto;
      loginOptions.iterations = 5;
      const phases: Array<string> = [];
      loginOptions.onProgress = (phase: string): void => {
        phases.push(phase);
      };
      const payload = await host.guest.loginAs('carol', 'pw', loginOptions);
      expect(payload.success).assertTrue();
      expect(host.authState.userName).assertEqual('carol');
      expect(crypto.lastIterations).assertEqual(5);
      expect(crypto.lastSaltHex).assertEqual('00ff');
      expect(crypto.lastHmacToken).assertEqual('challenge-b64');
      expect(phases.join(',')).assertEqual('hashing,signing,submitting');

      expect(transport.requests.length).assertEqual(2);
      const contextRequest = transport.requests[1];
      expect(contextRequest.field).assertEqual('loginByContext');
      expect(contextRequest.variables !== null).assertTrue();
      if (contextRequest.variables !== null) {
        const input = contextRequest.variables['input'];
        const inputMap = decodeWireObject(input, 'loginByContext.input');
        expect(inputMap['authType'] ?? '').assertEqual('SECURE_PASSWORD');
        expect(inputMap['authInfo'] ?? '').assertEqual('challenge-b64');
        expect(inputMap['credential'] ?? '').assertEqual('deadbeef');
        expect(inputMap['loginFrom'] ?? '').assertEqual('PC_WEB');
      }
      await host.dispose();
    });

    it('v4.10.185 C-33: login/ping/logout consume TkwfCallOptions and sendRaw reuses effective pipeline', Level.LEVEL1, async () => {
      const transport = new FakeTransport((request: TkwfRequest): WireObject => {
        const data: WireObject = {};
        if (request.field === 'loginByPassword') {
          const loginPayload: WireObject = {
            'success': true,
            'userName': 'bob',
            'displayName': 'Bob',
            'sessionKey': 'sess-bob',
          };
          data['loginByPassword'] = loginPayload;
        } else if (request.field === 'ping') {
          const pingPayload: WireObject = {
            'success': true,
            'isAuthenticated': true,
            'userName': 'bob',
            'sessionKey': 'sess-bob',
          };
          data['ping'] = pingPayload;
        } else if (request.field === 'logout') {
          data['logout'] = true;
        } else {
          data[request.field] = null;
        }
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const options = optionsWithTransport(transport);
      options.useSecureLogin = false;
      const host = new TkwfHost('call-options-app', options);
      await host.bootstrap();

      const loginCallOptions: TkwfCallOptions = {
        timeoutMs: 5000,
        tenantId: 'tenant-a',
        idempotencyKey: 'login-key',
      };
      await host.guest.loginAs('bob', 'secret', null, loginCallOptions);
      const loginRequest = transport.requests[0];
      expect(loginRequest.field).assertEqual('loginByPassword');
      expect(loginRequest.tenantId).assertEqual('tenant-a');
      expect(loginRequest.tenantSpecified).assertTrue();
      expect(loginRequest.timeoutMs).assertEqual(5000);
      expect(loginRequest.idempotencyKey).assertEqual('login-key');

      const pingCallOptions: TkwfCallOptions = {
        timeoutMs: 1200,
        tenantId: null,
        idempotencyKey: 'ping-key',
      };
      const ping = await host.guest.ping(pingCallOptions);
      expect(ping !== null).assertTrue();
      const pingRequest = transport.requests[transport.requests.length - 1];
      expect(pingRequest.field).assertEqual('ping');
      expect(pingRequest.tenantSpecified).assertTrue();
      expect(pingRequest.tenantId).assertEqual(null);
      expect(pingRequest.timeoutMs).assertEqual(1200);
      expect(pingRequest.idempotencyKey).assertEqual('ping-key');

      const logoutCallOptions: TkwfCallOptions = {
        timeoutMs: 900,
        tenantId: 'logout-tenant',
        idempotencyKey: 'logout-key',
      };
      await host.guest.logout(false, logoutCallOptions);
      const logoutRequest = transport.requests[transport.requests.length - 1];
      expect(logoutRequest.field).assertEqual('logout');
      expect(logoutRequest.tenantId).assertEqual('logout-tenant');
      expect(logoutRequest.tenantSpecified).assertTrue();
      expect(logoutRequest.timeoutMs).assertEqual(900);
      expect(logoutRequest.idempotencyKey).assertEqual('logout-key');
      await host.dispose();
    });
  });

  describe('AuthCrypto: CryptoFramework capability check (v4.10.180 F4)', () => {
    it('fails loud with service_not_configured when capability probe returns false; normal path works when true', Level.LEVEL1, async () => {
      const original = AuthCrypto.capabilityProbe;
      try {
        AuthCrypto.capabilityProbe = (_syscap: string): boolean => false;
        await expectDomainError(async (): Promise<Object | null> => {
          await pbkdf2('pw', '0011', 2);
          return null;
        }, TkwfErrorCodes.serviceNotConfigured);
        await expectDomainError(async (): Promise<Object | null> => {
          await hmac(new Uint8Array([1, 2]), 'dG9r');
          return null;
        }, TkwfErrorCodes.serviceNotConfigured);
        const saltError = captureSyncThrow((): void => {
          randomSalt();
        });
        expect(saltError instanceof DomainClientError).assertTrue();
        if (saltError instanceof DomainClientError) {
          expect(saltError.code).assertEqual(TkwfErrorCodes.serviceNotConfigured);
        }
        const verifierError = captureSyncThrow((): void => {
          randomCodeVerifier();
        });
        expect(verifierError instanceof DomainClientError).assertTrue();
        if (verifierError instanceof DomainClientError) {
          expect(verifierError.code).assertEqual(TkwfErrorCodes.serviceNotConfigured);
        }

        AuthCrypto.capabilityProbe = (_syscap: string): boolean => true;
        // Local unit tests run in Previewer where native Kit calls are
        // automocked; assert the capability gate passed and ordinary argument
        // validation still runs. Injected TkwfCryptoApi (HostAndSession
        // FakeCrypto test above) bypasses AuthCrypto entirely.
        await expectDomainError(async (): Promise<Object | null> => {
          await pbkdf2('pw', '0011', 0);
          return null;
        }, TkwfErrorCodes.invalidArgument);
        await expectDomainError(async (): Promise<Object | null> => {
          await hmac(new Uint8Array(0), 'dG9r');
          return null;
        }, TkwfErrorCodes.invalidArgument);
      } finally {
        AuthCrypto.capabilityProbe = original;
      }
    });

    it('v4.10.181: createCryptoCapabilityProbe handles missing/throwing canIUse with warn-once and false gate', Level.LEVEL1, () => {
      const missingWarnings: string[] = [];
      const missingProbe: CryptoCapabilityProbe = createCryptoCapabilityProbe(
        (): CryptoCapabilityProbe | undefined => undefined,
        (message: string): void => {
          missingWarnings.push(message);
        },
      );
      expect(missingProbe('SystemCapability.Security.CryptoFramework')).assertTrue();
      expect(missingProbe('SystemCapability.Security.CryptoFramework')).assertTrue();
      expect(missingWarnings.length).assertEqual(1);
      expect(missingWarnings[0].indexOf('SystemCapability.Security.CryptoFramework') >= 0).assertTrue();

      const throwingWarnings: string[] = [];
      const throwingProbe: CryptoCapabilityProbe = createCryptoCapabilityProbe(
        (): CryptoCapabilityProbe | undefined => {
          throw new Error('canIUse unavailable');
        },
        (message: string): void => {
          throwingWarnings.push(message);
        },
      );
      expect(throwingProbe('SystemCapability.Security.CryptoFramework')).assertTrue();
      expect(throwingProbe('SystemCapability.Security.CryptoFramework')).assertTrue();
      expect(throwingWarnings.length).assertEqual(1);
      expect(throwingWarnings[0].indexOf('SystemCapability.Security.CryptoFramework') >= 0).assertTrue();

      const falseProbe: CryptoCapabilityProbe = createCryptoCapabilityProbe(
        (): CryptoCapabilityProbe | undefined => {
          return (syscap: string): boolean => false;
        },
        (_message: string): void => {
        },
      );
      expect(falseProbe('SystemCapability.Security.CryptoFramework')).assertFalse();
      const trueProbe: CryptoCapabilityProbe = createCryptoCapabilityProbe(
        (): CryptoCapabilityProbe | undefined => {
          return (syscap: string): boolean => true;
        },
        (_message: string): void => {
        },
      );
      expect(trueProbe('SystemCapability.Security.CryptoFramework')).assertTrue();
    });
  });

  describe('cancellation: reserved timeout reason', () => {
    it('a user reason "timeout" stays CANCELLED; the runtime timeout token yields TIMEOUT', Level.LEVEL1, () => {
      const userToken = new TkwfCancelToken();
      userToken.cancel('timeout');
      expect(cancellationError(userToken).code).assertEqual(TkwfErrorCodes.cancelled);

      const timeoutToken = new TkwfCancelToken();
      timeoutToken.cancel('tkwf:timeout');
      expect(cancellationError(timeoutToken).code).assertEqual(TkwfErrorCodes.timeout);

      const combined = new TkwfCancelToken();
      const link = new TkwfCancelLink(combined);
      link.link(timeoutToken);
      expect(cancellationError(combined).code).assertEqual(TkwfErrorCodes.timeout);
      link.dispose();
    });
  });

  describe('session serialization', () => {
    it('round-trips a session key session', Level.LEVEL1, () => {
      const session = new TkwfSession('key-1', 'alice', 'Alice');
      const restored = TkwfSession.fromJsonString(session.toJsonString());
      expect(restored !== null).assertTrue();
      if (restored !== null) {
        expect(restored.sessionKey).assertEqual('key-1');
        expect(restored.userName).assertEqual('alice');
        expect(restored.displayName).assertEqual('Alice');
        expect(restored.isAuthenticated).assertTrue();
        expect(restored.isExternalJwt).assertFalse();
      }
    });

    it('round-trips an external JWT session', Level.LEVEL1, () => {
      const external = new ExternalSession('token', 'refresh', 1234567890);
      const session = new TkwfSession(null, null, null, external);
      const restored = TkwfSession.fromJsonString(session.toJsonString());
      expect(restored !== null).assertTrue();
      if (restored !== null) {
        expect(restored.sessionKey).assertEqual(null);
        expect(restored.isExternalJwt).assertTrue();
        const restoredExternal = restored.externalSession;
        expect(restoredExternal !== null).assertTrue();
        if (restoredExternal !== null) {
          expect(restoredExternal.accessToken).assertEqual('token');
          expect(restoredExternal.refreshToken).assertEqual('refresh');
          expect(restoredExternal.expiresAt).assertEqual(1234567890);
        }
      }
    });

    it('rejects malformed JSON with TkwfSessionFormatError', Level.LEVEL1, () => {
      const thrown = captureSyncThrow((): void => {
        TkwfSession.fromJsonString('{not-json');
      });
      expect(thrown instanceof TkwfSessionFormatError).assertTrue();
    });

    it('rejects sessionKey and externalSession together', Level.LEVEL1, () => {
      const thrown = captureSyncThrow((): void => {
        const session = new TkwfSession('key', null, null, new ExternalSession('token'));
        expect(session.isAuthenticated).assertTrue();
      });
      expect(thrown instanceof TkwfSessionFormatError).assertTrue();
    });

    it('returns null for valid JSON without a usable session', Level.LEVEL1, () => {
      expect(TkwfSession.fromJsonString('{}')).assertEqual(null);
      expect(TkwfSession.fromJsonString('{"sessionKey":""}')).assertEqual(null);
    });
  });

  describe('storage boundaries', () => {
    it('InMemoryStorage tracks counters and raw contents', Level.LEVEL1, async () => {
      const seed: Map<string, string> = new Map();
      seed.set('existing', 'v1');
      const storage = new InMemoryStorage(seed);
      expect(await storage.read('existing')).assertEqual('v1');
      expect(await storage.read('missing')).assertEqual(null);
      await storage.write('fresh', 'v2');
      expect(await storage.read('fresh')).assertEqual('v2');
      await storage.delete('existing');
      expect(await storage.read('existing')).assertEqual(null);
      expect(storage.readCount).assertEqual(4);
      expect(storage.writeCount).assertEqual(1);
      expect(storage.deleteCount).assertEqual(1);
      expect(storage.peek('fresh')).assertEqual('v2');
    });

    it('AssetSessionStorage fails loud before touching Asset Store Kit', Level.LEVEL1, async () => {
      const storage = new AssetSessionStorage('tkwf.test.');
      await expectDomainError(
        async (): Promise<Object | null> => {
          await storage.write('', 'value');
          return null;
        },
        TkwfErrorCodes.invalidArgument,
      );
      await expectDomainError(
        async (): Promise<Object | null> => {
          await storage.read('');
          return null;
        },
        TkwfErrorCodes.invalidArgument,
      );
      let longKey = '';
      for (let i = 0; i < 300; i++) {
        longKey += 'a';
      }
      await expectDomainError(
        async (): Promise<Object | null> => {
          await storage.write(longKey, 'value');
          return null;
        },
        TkwfErrorCodes.invalidArgument,
      );
      let longValue = '';
      for (let i = 0; i < 1025; i++) {
        longValue += 'x';
      }
      await expectDomainError(
        async (): Promise<Object | null> => {
          await storage.write('session', longValue);
          return null;
        },
        TkwfErrorCodes.invalidArgument,
      );
    });
  });
}
