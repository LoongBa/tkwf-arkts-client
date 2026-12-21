import { util } from '@kit.ArkTS';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DomainClientError, TkwfErrorCodes } from './error';
import { TkwfStorage } from './storage';

const ERR_ASSET_NOT_FOUND = 24000002;
const ERR_ASSET_DUPLICATED = 24000003;
const MAX_SECRET_BYTES = 1024;
const MAX_ALIAS_BYTES = 256;

/**
 * Encodes a string as UTF-8.
 *
 * Deliberately hand-written instead of `util.TextEncoder().encodeInto`:
 * the ArkTS Previewer runtime (local unit tests) returns an empty `Uint8Array`
 * for any input, which would silently defeat the 256/1024-byte limits above
 * (found during C-29). Output matches standard UTF-8; unpaired surrogates are
 * replaced with U+FFFD.
 */
function stringToBytes(text: string): Uint8Array {
  const bytes: Array<number> = [];
  for (let i = 0; i < text.length; i++) {
    let code = text.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff) {
      const hasLow = i + 1 < text.length;
      const next = hasLow ? text.charCodeAt(i + 1) : 0;
      if (hasLow && next >= 0xdc00 && next <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
        i++;
      } else {
        code = 0xfffd;
      }
    } else if (code >= 0xdc00 && code <= 0xdfff) {
      code = 0xfffd;
    }
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6));
      bytes.push(0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      bytes.push(0xe0 | (code >> 12));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    } else {
      bytes.push(0xf0 | (code >> 18));
      bytes.push(0x80 | ((code >> 12) & 0x3f));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    }
  }
  const out = new Uint8Array(bytes.length);
  for (let i = 0; i < bytes.length; i++) {
    out[i] = bytes[i];
  }
  return out;
}

function bytesToString(bytes: Uint8Array): string {
  const decoder = new util.TextDecoder();
  return decoder.decodeToString(bytes);
}

function errorCodeOf(err: Object): number {
  const be = err as BusinessError;
  return typeof be.code === 'number' ? be.code : -1;
}

/**
 * Secure session storage backed by Asset Store Kit (`@kit.AssetStoreKit`).
 *
 * One asset per key: `Tag.ALIAS = aliasPrefix + key` and `Tag.SECRET = value`.
 * `Tag.ACCESSIBILITY` defaults to `DEVICE_FIRST_UNLOCKED` so background
 * refresh/login work after the first unlock while the device is locked.
 *
 * Boundaries (documented in D07E):
 * - `SECRET` plaintext is limited to 1024 bytes; a larger value fails loud as
 *   INVALID_ARGUMENT instead of silently truncating.
 * - `Tag.ALIAS` is NOT encrypted: never put sensitive data in the key name.
 * - `query` throws 24000002 when the asset does not exist (never an empty
 *   array); `delete` stays idempotent by treating 24000002 as success.
 * - `add` throws 24000003 on duplicate alias; `write` then falls back to
 *   `update` (no reliance on API 14 `Tag.CONFLICT_RESOLUTION`).
 */
export class AssetSessionStorage implements TkwfStorage {
  private readonly aliasPrefix: string;
  private readonly accessibility: asset.Accessibility;

  constructor(
    aliasPrefix: string = 'tkwf.session.',
    accessibility: asset.Accessibility = asset.Accessibility.DEVICE_FIRST_UNLOCKED,
  ) {
    this.aliasPrefix = aliasPrefix;
    this.accessibility = accessibility;
  }

  private aliasBytes(key: string): Uint8Array {
    if (key.length === 0) {
      throw new DomainClientError(
        'Asset storage key must not be empty.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    const bytes = stringToBytes(this.aliasPrefix + key);
    if (bytes.length > MAX_ALIAS_BYTES) {
      throw new DomainClientError(
        'Asset storage alias exceeds 256 bytes.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    return bytes;
  }

  private aliasQuery(key: string): asset.AssetMap {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.aliasBytes(key));
    return query;
  }

  async read(key: string): Promise<string | null> {
    const query = this.aliasQuery(key);
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    let results: Array<asset.AssetMap>;
    try {
      results = await asset.query(query);
    } catch (err) {
      if (errorCodeOf(err) === ERR_ASSET_NOT_FOUND) {
        return null;
      }
      throw new DomainClientError('Asset storage read failed.', TkwfErrorCodes.unknown, {
        causeError: err instanceof Error ? err : null,
      });
    }
    if (results.length === 0) {
      return null;
    }
    const rawSecret = results[0].get(asset.Tag.SECRET);
    if (!(rawSecret instanceof Uint8Array)) {
      throw new DomainClientError(
        'Asset storage entry has no SECRET value.',
        TkwfErrorCodes.unknown,
      );
    }
    return bytesToString(rawSecret);
  }

  async write(key: string, value: string): Promise<void> {
    const alias = this.aliasBytes(key);
    const secret = stringToBytes(value);
    if (secret.length > MAX_SECRET_BYTES) {
      throw new DomainClientError(
        'Asset SECRET exceeds 1024 bytes; persist a compact session or store the blob elsewhere.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    const attributes: asset.AssetMap = new Map();
    attributes.set(asset.Tag.ALIAS, alias);
    attributes.set(asset.Tag.SECRET, secret);
    attributes.set(asset.Tag.ACCESSIBILITY, this.accessibility);
    try {
      await asset.add(attributes);
      return;
    } catch (err) {
      if (errorCodeOf(err) !== ERR_ASSET_DUPLICATED) {
        throw new DomainClientError('Asset storage write failed.', TkwfErrorCodes.unknown, {
          causeError: err instanceof Error ? err : null,
        });
      }
    }
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, alias);
    const update: asset.AssetMap = new Map();
    update.set(asset.Tag.SECRET, secret);
    try {
      await asset.update(query, update);
    } catch (err) {
      throw new DomainClientError('Asset storage update failed.', TkwfErrorCodes.unknown, {
        causeError: err instanceof Error ? err : null,
      });
    }
  }

  async delete(key: string): Promise<void> {
    const query = this.aliasQuery(key);
    try {
      await asset.remove(query);
    } catch (err) {
      if (errorCodeOf(err) === ERR_ASSET_NOT_FOUND) {
        return;
      }
      throw new DomainClientError('Asset storage delete failed.', TkwfErrorCodes.unknown, {
        causeError: err instanceof Error ? err : null,
      });
    }
  }
}
