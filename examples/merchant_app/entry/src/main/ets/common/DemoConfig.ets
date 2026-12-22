/**
 * Demo configuration for the HarmonyOS ArkTS sample.
 *
 * The sample runs fully offline through `DemoHttpClient` by default so it can
 * be launched without a backend. Switch `useMockTransport` to `false` and set
 * `endpoint` to exercise a real TKWF WebApi.
 */
export class DemoConfig {
  /** Use the built-in mock HTTP client (no network). */
  static readonly useMockTransport: boolean = true;

  /** Real WebApi endpoint used only when `useMockTransport` is false. */
  static readonly endpoint: string = 'https://demo.tkwf.invalid/graphql';

  /** Session asset alias prefix (Asset Store Kit). */
  static readonly storageKey: string = 'tkwf.merchant.demo.session';

  /** Simulated network latency for the mock client. */
  static readonly requestDelayMs: number = 350;
}
