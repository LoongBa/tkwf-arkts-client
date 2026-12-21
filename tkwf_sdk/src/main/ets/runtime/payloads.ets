import { WireObject } from './json_decode';

/**
 * Runtime payload models for built-in authentication operations.
 *
 * They mirror ts-client `LoginPayload` / `ChallengeResponse` / `RegisterResult`
 * / `PingResult`. The runtime keeps them prefixed with `Tkwf` so a generated
 * contract model with the same schema name never collides in the public
 * barrel. Decoders are written by hand against `Record` (no reflection, no
 * `any`): tolerant fields follow Dart's runtime payloads, while the challenge
 * payload fails loud because it feeds key derivation.
 */

export function decodeWireRecord(
  raw: Object | null | undefined,
  path: string,
): WireObject {
  if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`${path}: expected object`);
  }
  return raw as WireObject;
}

function optionalString(map: WireObject, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' ? value : null;
}

function tolerantBool(map: WireObject, key: string): boolean {
  const value = map[key];
  return typeof value === 'boolean' ? value : false;
}

export class TkwfLoginPayload {
  readonly success: boolean;
  readonly userName: string | null;
  readonly displayName: string | null;
  readonly sessionKey: string | null;
  readonly accessToken: string | null;
  readonly refreshToken: string | null;
  readonly expiresAt: string | null;
  readonly deviceId: string | null;
  readonly extensions: Object | null;

  constructor(
    success: boolean,
    userName: string | null = null,
    displayName: string | null = null,
    sessionKey: string | null = null,
    accessToken: string | null = null,
    refreshToken: string | null = null,
    expiresAt: string | null = null,
    deviceId: string | null = null,
    extensions: Object | null = null,
  ) {
    this.success = success;
    this.userName = userName;
    this.displayName = displayName;
    this.sessionKey = sessionKey;
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
    this.expiresAt = expiresAt;
    this.deviceId = deviceId;
    this.extensions = extensions;
  }

  static fromJson(json: WireObject): TkwfLoginPayload {
    const rawExtensions = json['extensions'];
    return new TkwfLoginPayload(
      tolerantBool(json, 'success'),
      optionalString(json, 'userName'),
      optionalString(json, 'displayName'),
      optionalString(json, 'sessionKey'),
      optionalString(json, 'accessToken'),
      optionalString(json, 'refreshToken'),
      optionalString(json, 'expiresAt'),
      optionalString(json, 'deviceId'),
      rawExtensions === undefined ? null : rawExtensions,
    );
  }
}

export class TkwfChallengeResponse {
  readonly challengeToken: string;
  readonly salt: string;
  readonly iterations: number;

  constructor(challengeToken: string, salt: string, iterations: number) {
    this.challengeToken = challengeToken;
    this.salt = salt;
    this.iterations = iterations;
  }

  static fromJson(json: WireObject): TkwfChallengeResponse {
    const rawToken = json['challengeToken'];
    if (typeof rawToken !== 'string' || rawToken.length === 0) {
      throw new Error('ChallengeResponse.challengeToken is missing or empty.');
    }
    const rawSalt = json['salt'];
    if (typeof rawSalt !== 'string' || rawSalt.length === 0) {
      throw new Error('ChallengeResponse.salt is missing or empty.');
    }
    const rawIterations = json['iterations'];
    if (
      typeof rawIterations !== 'number' ||
      !Number.isFinite(rawIterations) ||
      rawIterations <= 0 ||
      !Number.isInteger(rawIterations)
    ) {
      throw new Error('ChallengeResponse.iterations must be a positive integer.');
    }
    return new TkwfChallengeResponse(rawToken, rawSalt, rawIterations);
  }
}

export class TkwfRegisterResult {
  readonly success: boolean;
  readonly message: string | null;

  constructor(success: boolean, message: string | null = null) {
    this.success = success;
    this.message = message;
  }

  static fromJson(json: WireObject): TkwfRegisterResult {
    return new TkwfRegisterResult(
      tolerantBool(json, 'success'),
      optionalString(json, 'message'),
    );
  }
}

export class TkwfPingResult {
  readonly success: boolean;
  readonly isAuthenticated: boolean;
  readonly userName: string | null;
  readonly sessionKey: string | null;

  constructor(
    success: boolean,
    isAuthenticated: boolean,
    userName: string | null = null,
    sessionKey: string | null = null,
  ) {
    this.success = success;
    this.isAuthenticated = isAuthenticated;
    this.userName = userName;
    this.sessionKey = sessionKey;
  }

  static fromJson(json: WireObject): TkwfPingResult {
    return new TkwfPingResult(
      tolerantBool(json, 'success'),
      tolerantBool(json, 'isAuthenticated'),
      optionalString(json, 'userName'),
      optionalString(json, 'sessionKey'),
    );
  }
}
