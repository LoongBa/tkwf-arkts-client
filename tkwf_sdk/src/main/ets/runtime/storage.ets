import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { DomainClientError, TkwfErrorCodes } from './error';

/**
 * Async key-value storage used by TkwfHost/DomainClientUser for session
 * persistence.
 *
 * Production apps should use secure storage (see `asset_storage.ets`, Asset
 * Store Kit) for the session blob; tests use `InMemoryStorage`. The default
 * host storage is `InMemoryStorage` (a deliberate fail-safe: nothing is written
 * to disk until the app chooses a storage implementation).
 */
export interface TkwfStorage {
  read(key: string): Promise<string | null>;
  write(key: string, value: string): Promise<void>;
  delete(key: string): Promise<void>;
}

/** In-memory storage with counters and raw peek helper (tests / preview). */
export class InMemoryStorage implements TkwfStorage {
  private values: Map<string, string> = new Map();
  readCount: number = 0;
  writeCount: number = 0;
  deleteCount: number = 0;

  constructor(seed: Map<string, string> | null = null) {
    if (seed !== null) {
      const keys = Array.from(seed.keys());
      for (const key of keys) {
        const value = seed.get(key);
        if (value !== undefined) {
          this.values.set(key, value);
        }
      }
    }
  }

  async read(key: string): Promise<string | null> {
    this.readCount++;
    const value = this.values.get(key);
    return value === undefined ? null : value;
  }

  async write(key: string, value: string): Promise<void> {
    this.writeCount++;
    this.values.set(key, value);
  }

  async delete(key: string): Promise<void> {
    this.deleteCount++;
    this.values.delete(key);
  }

  /** Test helper: inspects raw contents without affecting counters. */
  peek(key: string): string | null {
    const value = this.values.get(key);
    return value === undefined ? null : value;
  }
}

/** Options for `PreferencesStorage`. */
export class PreferencesStorageOptions {
  readonly storeName: string;

  constructor(storeName: string = 'tkwf_session') {
    this.storeName = storeName;
  }
}

const MISSING_SENTINEL = '\u0000__tkwf_missing__';

/**
 * Preferences-backed storage (`@kit.ArkData` preferences).
 *
 * Boundaries (documented in the design doc):
 * - preferences is NOT encrypted and NOT multi-process safe; it stores
 *   non-sensitive data or a short-lived session key. For long-lived tokens use
 *   `AssetSessionStorage` (Asset Store Kit) instead.
 * - `getPreferences` is awaited once (single-flight) and the opened instance is
 *   reused; `flush()` is awaited after every write/delete so a cold start sees
 *   the durable value.
 */
export class PreferencesStorage implements TkwfStorage {
  private readonly context: common.Context;
  private readonly options: preferences.Options;
  private prefs: preferences.Preferences | null = null;
  private opening: Promise<preferences.Preferences> | null = null;

  constructor(context: common.Context, storeName: string = 'tkwf_session') {
    this.context = context;
    this.options = { name: storeName };
  }

  private open(): Promise<preferences.Preferences> {
    if (this.prefs !== null) {
      return Promise.resolve(this.prefs);
    }
    if (this.opening !== null) {
      return this.opening;
    }
    this.opening = preferences.getPreferences(this.context, this.options)
      .then((instance: preferences.Preferences) => {
        this.prefs = instance;
        this.opening = null;
        return instance;
      })
      .catch((err: Object) => {
        this.opening = null;
        throw err as Error;
      });
    return this.opening;
  }

  async read(key: string): Promise<string | null> {
    const prefs = await this.open();
    const value = await prefs.get(key, MISSING_SENTINEL);
    if (value === MISSING_SENTINEL) {
      return null;
    }
    if (typeof value !== 'string') {
      throw new DomainClientError(
        'Preferences value for key "' + key + '" is not a string.',
        TkwfErrorCodes.unknown,
      );
    }
    return value;
  }

  async write(key: string, value: string): Promise<void> {
    const prefs = await this.open();
    await prefs.put(key, value);
    await prefs.flush();
  }

  async delete(key: string): Promise<void> {
    const prefs = await this.open();
    await prefs.delete(key);
    await prefs.flush();
  }

  /** Removes all entries in this preferences store. */
  async clear(): Promise<void> {
    const prefs = await this.open();
    await prefs.clear();
    await prefs.flush();
  }
}
