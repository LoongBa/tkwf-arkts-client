import {
  AssetSessionStorage,
  DomainClientError,
  TkwfHeartbeatConfig,
  TkwfHost,
  TkwfOptions,
  TkwfRetryConfig,
} from 'tkwf_sdk';
import { MerchantApi } from '../contract/Index';
import { DemoConfig } from './DemoConfig';
import { DemoHttpClient } from './DemoHttpClient';

/**
 * Application-level host holder.
 *
 * HarmonyOS keeps the UIAbility process (and module state) alive across page
 * navigation, so the host belongs here, not to a page: pages subscribe to auth
 * events and unsubscribe in `aboutToDisappear`, but never dispose the host.
 */
export class DemoHostStore {
  private static hostValue: TkwfHost | null = null;
  private static apiValue: MerchantApi | null = null;
  private static bootstrapPromise: Promise<void> | null = null;

  /** Creates the host once. Safe to call from Ability.onCreate and pages. */
  static init(): void {
    const existing = DemoHostStore.hostValue;
    if (existing !== null) {
      return;
    }

    const options = new TkwfOptions(DemoConfig.endpoint);
    options.storage = new AssetSessionStorage('tkwf.merchant.demo.');
    // Keep the secure default: the demo mock implements requestChallenge +
    // loginByContext, so Challenge/PBKDF2/HMAC can be exercised on a device.
    // If a real backend lacks those endpoints, disable explicitly per G11.
    options.useSecureLogin = true;
    options.retry = new TkwfRetryConfig(2, 500, 3000, 0.2, null, false);
    const heartbeat = new TkwfHeartbeatConfig(5 * 60 * 1000);
    heartbeat.isActive = (): boolean => true;
    options.heartbeat = heartbeat;
    options.onAuthRequired = (): void => {
      console.info('[DemoHost] AUTH_REQUIRED: navigate to the login screen.');
    };
    options.onAuthFailed = (): void => {
      console.info('[DemoHost] AUTH_FAILED: show login error.');
    };
    options.onServiceError = (error: DomainClientError): void => {
      console.warn('[DemoHost] service error: ' + error.code + ' traceId=' +
        (error.traceId === null ? '-' : error.traceId));
    };
    options.onGlobalError = (error: DomainClientError): void => {
      console.error('[DemoHost] global error: ' + error.code + ' ' + error.message);
    };
    if (DemoConfig.useMockTransport) {
      options.httpClient = new DemoHttpClient();
    }

    const host = new TkwfHost(DemoConfig.storageKey, options);
    DemoHostStore.hostValue = host;
    DemoHostStore.apiValue = MerchantApi.fromHost(host);
  }

  static getHost(): TkwfHost {
    const host = DemoHostStore.hostValue;
    if (host === null) {
      throw new Error('DemoHostStore.init() must run before getHost().');
    }
    return host;
  }

  static getApi(): MerchantApi {
    const api = DemoHostStore.apiValue;
    if (api === null) {
      throw new Error('DemoHostStore.init() must run before getApi().');
    }
    return api;
  }

  /** Restores the persisted session once (single-flight). Never blocks first paint. */
  static bootstrap(): Promise<void> {
    DemoHostStore.init();
    const existing = DemoHostStore.bootstrapPromise;
    if (existing !== null) {
      return existing;
    }
    const host = DemoHostStore.getHost();
    const promise = host.bootstrap();
    DemoHostStore.bootstrapPromise = promise;
    promise.then(
      (): void => {
        // Keep the resolved future cached.
      },
      (): void => {
        // Allow a later retry after a storage failure.
        DemoHostStore.bootstrapPromise = null;
      },
    );
    return promise;
  }

  /** Releases the host when the UIAbility is destroyed. */
  static async dispose(): Promise<void> {
    const host = DemoHostStore.hostValue;
    DemoHostStore.hostValue = null;
    DemoHostStore.apiValue = null;
    DemoHostStore.bootstrapPromise = null;
    if (host !== null) {
      await host.dispose();
    }
  }
}
