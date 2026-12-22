import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { DomainClientError, TkwfErrorCodes } from './error';

/**
 * Pluggable crypto surface used by secure login / registration (mirrors Dart
 * `TkwfCryptoApi` / ts-client `AuthCryptoApi`). Default implementation is
 * `AuthCrypto` backed by Crypto Architecture Kit + `@kit.ArkTS` util.
 */
export interface TkwfCryptoApi {
  /** PBKDF2-HMAC-SHA256 deriving 32 bytes from password + hex salt. */
  pbkdf2(password: string, saltHex: string, iterations: number): Promise<Uint8Array>;

  /** HMAC-SHA256 over base64-decoded token, keyed by keyBytes; lowercase hex. */
  hmac(keyBytes: Uint8Array, tokenBase64: string): Promise<string>;

  /** 32 random bytes encoded as lowercase hex (64 chars). */
  randomSalt(): string;

  /** 43-char PKCE code_verifier (RFC 7636 unreserved charset). */
  randomCodeVerifier(): string;

  bytesToHex(bytes: Uint8Array): string;
  hexToBytes(hex: string): Uint8Array;
  base64ToBytes(base64: string): Uint8Array;
}

const HEX_DIGITS = '0123456789abcdef';
const UNRESERVED_CHARS =
  'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
const CRYPTO_FRAMEWORK_SYSCAP = 'SystemCapability.Security.CryptoFramework';

/** v4.10.180 (F4): device capability probe (module-local export; not in Index.ets). */
export type CryptoCapabilityProbe = (syscap: string) => boolean;
export type CanIUseProbe = (syscap: string) => boolean;

/**
 * v4.10.181 (ADR163): pure probe factory (module-local export; not in Index.ets) —
 * default probe and example relative-import tests share the exact missing/throw/
 * warn-once semantics without exposing a test hook on public classes.
 *
 * If the canIUse provider is absent or throws, capability cannot be determined:
 * return true and warn once; real Kit calls still fail through their normal path.
 */
export function createCryptoCapabilityProbe(
  getCanIUse: () => CanIUseProbe | undefined,
  warn: (message: string) => void,
): CryptoCapabilityProbe {
  let missingProbeWarned = false;
  return (syscap: string): boolean => {
    try {
      const probe = getCanIUse();
      if (typeof probe === 'function') {
        return probe(syscap);
      }
    } catch (err) {
      // Fall through to the unavailable-probe path below.
    }
    if (!missingProbeWarned) {
      missingProbeWarned = true;
      warn(
        'AuthCrypto: canIUse unavailable; treating ' + syscap +
          ' as available (CryptoFramework runtime errors still surface on call).',
      );
    }
    return true;
  };
}

const defaultCryptoCapabilityProbe: CryptoCapabilityProbe = createCryptoCapabilityProbe(
  (): CanIUseProbe | undefined => {
    if (typeof canIUse === 'function') {
      return canIUse;
    }
    return undefined;
  },
  (message: string): void => {
    console.warn(message);
  },
);

/** v4.10.180 (F4): AuthCrypto entry-point capability check (module-local export). */
export function assertCryptoFrameworkAvailable(): void {
  if (!AuthCrypto.capabilityProbe(CRYPTO_FRAMEWORK_SYSCAP)) {
    throw new DomainClientError(
      'AuthCrypto: ' + CRYPTO_FRAMEWORK_SYSCAP + ' unavailable',
      TkwfErrorCodes.serviceNotConfigured,
    );
  }
}

function invalidArgument(message: string, cause: Error | null = null): DomainClientError {
  return new DomainClientError(message, TkwfErrorCodes.invalidArgument, {
    causeError: cause,
  });
}

function bytesToHexImpl(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    const b = bytes[i] & 0xff;
    out += HEX_DIGITS.charAt((b >> 4) & 0x0f) + HEX_DIGITS.charAt(b & 0x0f);
  }
  return out;
}

function hexNibble(code: number): number {
  if (code >= 48 && code <= 57) {
    return code - 48;
  }
  if (code >= 65 && code <= 70) {
    return code - 55;
  }
  if (code >= 97 && code <= 102) {
    return code - 87;
  }
  return -1;
}

function hexToBytesImpl(hex: string): Uint8Array {
  if (hex.length % 2 !== 0) {
    throw invalidArgument('Invalid hex string length.');
  }
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < hex.length; i += 2) {
    const hi = hexNibble(hex.charCodeAt(i));
    const lo = hexNibble(hex.charCodeAt(i + 1));
    if (hi < 0 || lo < 0) {
      throw invalidArgument('Invalid hex string.');
    }
    out[i / 2] = (hi << 4) | lo;
  }
  return out;
}

/**
 * Default `TkwfCryptoApi` implementation on HarmonyOS.
 *
 * Notes:
 * - PBKDF2 uses the native KDF (`PBKDF2|SHA256`) so no manual HMAC loop is
 *   needed. Whether awaiting the native KDF keeps the ArkTS UI thread
 *   responsive is NOT verified (D07E U8 / G30 / C-29); treat it as potentially
 *   blocking until measured on a device.
 * - HMAC uses `createSymKeyGenerator('HMAC')` without a fixed digest so keys
 *   from 1..4096 bytes are accepted (converted to a `SymKey`), then
 *   `createMac('SHA256')` with init/update/doFinal.
 * - Random bytes come from `cryptoFramework.createRandom()` (secure RNG).
 */
export class AuthCrypto implements TkwfCryptoApi {
  static readonly instance: AuthCrypto = new AuthCrypto();

  /** Replaceable capability probe (tests inject true/false). */
  static capabilityProbe: CryptoCapabilityProbe = defaultCryptoCapabilityProbe;

  async pbkdf2(
    password: string,
    saltHex: string,
    iterations: number,
  ): Promise<Uint8Array> {
    assertCryptoFrameworkAvailable();
    if (!Number.isInteger(iterations) || iterations < 1) {
      throw invalidArgument('iterations must be a positive integer.');
    }
    const salt = hexToBytesImpl(saltHex);
    const spec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: password,
      salt: salt,
      iterations: iterations,
      keySize: 32,
    };
    try {
      const kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
      const blob = await kdf.generateSecret(spec);
      if (blob.data.length !== 32) {
        throw new Error('PBKDF2 returned an unexpected key length.');
      }
      return blob.data;
    } catch (err) {
      throw invalidArgument(
        'PBKDF2 key derivation failed.',
        err instanceof Error ? err : null,
      );
    }
  }

  async hmac(keyBytes: Uint8Array, tokenBase64: string): Promise<string> {
    assertCryptoFrameworkAvailable();
    if (keyBytes.length < 1 || keyBytes.length > 4096) {
      throw invalidArgument('HMAC key length must be within 1..4096 bytes.');
    }
    const token = this.base64ToBytes(tokenBase64);
    try {
      const keyBlob: cryptoFramework.DataBlob = { data: keyBytes };
      const keyGenerator = cryptoFramework.createSymKeyGenerator('HMAC');
      const symKey = await keyGenerator.convertKey(keyBlob);
      const mac = cryptoFramework.createMac('SHA256');
      await mac.init(symKey);
      const message: cryptoFramework.DataBlob = { data: token };
      await mac.update(message);
      const digest = await mac.doFinal();
      if (digest.data.length !== 32) {
        throw new Error('HMAC returned an unexpected digest length.');
      }
      return bytesToHexImpl(digest.data);
    } catch (err) {
      throw invalidArgument(
        'HMAC computation failed.',
        err instanceof Error ? err : null,
      );
    }
  }

  randomSalt(): string {
    assertCryptoFrameworkAvailable();
    return bytesToHexImpl(this.randomBytes(32));
  }

  /**
   * 43-char PKCE `code_verifier` (RFC 7636 unreserved charset). Uses
   * rejection sampling so every character is uniform (plain `byte % 66` has a
   * modulo bias because 256 is not a multiple of 66).
   */
  randomCodeVerifier(): string {
    assertCryptoFrameworkAvailable();
    const alphabetSize = UNRESERVED_CHARS.length;
    const unbiasedLimit = 256 - (256 % alphabetSize);
    let out = '';
    while (out.length < 43) {
      const bytes = this.randomBytes(43);
      for (let i = 0; i < bytes.length && out.length < 43; i++) {
        const b = bytes[i] & 0xff;
        if (b < unbiasedLimit) {
          out += UNRESERVED_CHARS.charAt(b % alphabetSize);
        }
      }
    }
    return out;
  }

  bytesToHex(bytes: Uint8Array): string {
    return bytesToHexImpl(bytes);
  }

  hexToBytes(hex: string): Uint8Array {
    return hexToBytesImpl(hex);
  }

  base64ToBytes(base64: string): Uint8Array {
    try {
      const helper = new util.Base64Helper();
      return helper.decodeSync(base64, util.Type.BASIC);
    } catch (err) {
      throw invalidArgument(
        'Invalid base64 input.',
        err instanceof Error ? err : null,
      );
    }
  }

  private randomBytes(length: number): Uint8Array {
    try {
      const random = cryptoFramework.createRandom();
      const blob = random.generateRandomSync(length);
      if (blob.data.length !== length) {
        throw invalidArgument('Secure random generation returned an unexpected length.');
      }
      return blob.data;
    } catch (err) {
      throw invalidArgument(
        'Secure random generation failed.',
        err instanceof Error ? err : null,
      );
    }
  }
}

/** Top-level PBKDF2-HMAC-SHA256 helper (32 bytes). */
export function pbkdf2(
  password: string,
  saltHex: string,
  iterations: number,
): Promise<Uint8Array> {
  return AuthCrypto.instance.pbkdf2(password, saltHex, iterations);
}

/** Top-level HMAC-SHA256 -> lowercase hex helper. */
export function hmac(keyBytes: Uint8Array, tokenBase64: string): Promise<string> {
  return AuthCrypto.instance.hmac(keyBytes, tokenBase64);
}

export function randomSalt(): string {
  return AuthCrypto.instance.randomSalt();
}

export function randomCodeVerifier(): string {
  return AuthCrypto.instance.randomCodeVerifier();
}

export function bytesToHex(bytes: Uint8Array): string {
  return bytesToHexImpl(bytes);
}

export function hexToBytes(hex: string): Uint8Array {
  return hexToBytesImpl(hex);
}

export function base64ToBytes(base64: string): Uint8Array {
  return AuthCrypto.instance.base64ToBytes(base64);
}
