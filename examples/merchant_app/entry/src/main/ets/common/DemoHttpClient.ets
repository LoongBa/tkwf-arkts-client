import {
  cancellationError,
  DomainClientError,
  TkwfCancelToken,
  TkwfErrorCodes,
  TkwfHttpClient,
  TkwfHttpRequest,
  TkwfHttpResponse,
} from 'tkwf_sdk';
import { DemoConfig } from './DemoConfig';

/** Demo error scenarios selectable from the sample page. */
export enum DemoScenario {
  Normal = 'normal',
  Unauthorized = 'unauthorized',
  RateLimited = 'rateLimited',
  Validation = 'validation',
  ServerError = 'serverError',
}

/** Process-local scenario switch (one app, one demo user). */
export class DemoScenarioState {
  static current: DemoScenario = DemoScenario.Normal;
}

type DemoWire = Record<string, Object | null>;

interface DemoGraphQLBody {
  query?: string;
  variables?: Record<string, Object | null>;
}

function asWire(value: Object | null | undefined): DemoWire | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as DemoWire;
}

function wireString(source: DemoWire, key: string): string | null {
  const value = source[key];
  return typeof value === 'string' ? value : null;
}

function wireNumber(source: DemoWire, key: string, fallback: number): number {
  const value = source[key];
  if (typeof value === 'number' && Number.isFinite(value)) {
    return value;
  }
  return fallback;
}

function jsonHeaders(): Record<string, string> {
  return { 'Content-Type': 'application/json' };
}

function okResponse(data: DemoWire, extensions: DemoWire | null): TkwfHttpResponse {
  const envelope: DemoWire = { 'data': data };
  if (extensions !== null) {
    envelope['extensions'] = extensions;
  }
  return new TkwfHttpResponse(200, jsonHeaders(), JSON.stringify(envelope));
}

function errorResponse(status: number, code: string, message: string): TkwfHttpResponse {
  const body: DemoWire = {
    'errorCode': code,
    'message': message,
  };
  return new TkwfHttpResponse(status, jsonHeaders(), JSON.stringify(body));
}

function storeNode(index: number, nameOverride: string | null): DemoWire {
  const status = index % 5 === 0 ? 'CLOSED' : 'ACTIVE';
  const name = nameOverride === null
    ? 'Demo Store ' + (index + 1).toString()
    : nameOverride;
  const amount = (1200 + index * 37).toString() + '.50';
  const node: DemoWire = {
    'isFromPersistentSource': true,
    'id': 1000 + index,
    'merchantUId': 'demo-merchant',
    'name': name,
    'type': 'RETAIL',
    'status': status,
    'salesAmount': amount,
    'orderCount': 10 + index,
    'openedAt': '2026-01-01T00:00:00.000Z',
    'bizDate': '2026-01-01',
    'remark': index % 2 === 0 ? 'sample remark' : null,
    'metadata': null,
    'tags': ['demo'],
    'labels': null,
    'lastError': null,
  };
  return node;
}

function listStoresResponse(variables: DemoWire): TkwfHttpResponse {
  const page = wireNumber(variables, 'page', 1);
  const pageSize = wireNumber(variables, 'pageSize', 10);
  const rawName = wireString(variables, 'name');
  const keyword = rawName === null ? '' : rawName.trim();
  const filtered = keyword.length > 0;
  const total = filtered ? 3 : 42;
  const start = (page - 1) * pageSize;
  const nodes: Array<Object | null> = [];
  for (let i = 0; i < pageSize; i++) {
    const index = start + i;
    if (index >= total) {
      break;
    }
    const name = filtered ? keyword + ' Store ' + (index + 1).toString() : null;
    nodes.push(storeNode(index, name));
  }
  const pageInfo: DemoWire = {
    'endCursor': 'store-cursor-' + page.toString(),
    'hasNextPage': start + nodes.length < total,
  };
  const payload: DemoWire = {
    'totalCount': total,
    'nodes': nodes,
    'pageInfo': pageInfo,
  };
  return okResponse({ 'listStores': payload }, null);
}

function createdStoreNode(variables: DemoWire): DemoWire {
  const name = wireString(variables, 'name');
  const status = wireString(variables, 'status');
  const amount = wireString(variables, 'salesAmount');
  const node: DemoWire = {
    'isFromPersistentSource': true,
    'id': 9001,
    'merchantUId': 'demo-merchant',
    'name': name === null ? 'New Store' : name,
    'type': 'RETAIL',
    'status': status === null ? 'ACTIVE' : status,
    'salesAmount': amount === null ? '0.00' : amount,
    'orderCount': 0,
    'openedAt': '2026-01-01T00:00:00.000Z',
    'bizDate': '2026-01-01',
    'remark': null,
    'metadata': null,
    'tags': ['demo'],
    'labels': null,
    'lastError': null,
  };
  return node;
}

function createStoreResponse(variables: DemoWire): TkwfHttpResponse {
  const node = createdStoreNode(variables);
  const event: DemoWire = {
    'name': 'StoreCreated',
    'type': 'store',
    'data': node,
    'timestamp': new Date().toISOString(),
  };
  const events: Array<Object | null> = [event];
  const tkwf: DemoWire = { 'events': events };
  const extensions: DemoWire = { 'tkwf': tkwf };
  return okResponse({ 'createStore': node }, extensions);
}

function rankingNode(index: number): DemoWire {
  const node: DemoWire = {
    'id': 500 + index,
    'bizDate': '2026-01-01',
    'storeUid': 'rank-' + index.toString(),
    'storeName': 'Ranking Store ' + (index + 1).toString(),
    'salesAmount': (5000 + index * 125).toString() + '.25',
    'orderCount': 200 + index,
    'isFromPersistentSource': true,
  };
  return node;
}

function rankingResponse(query: string): TkwfHttpResponse {
  const secondPage = query.indexOf('after:') >= 0;
  const start = secondPage ? 3 : 0;
  const count = secondPage ? 2 : 3;
  const nodes: Array<Object | null> = [];
  if (query.indexOf('nodes') >= 0) {
    for (let i = 0; i < count; i++) {
      nodes.push(rankingNode(start + i));
    }
  }
  const pageInfo: DemoWire = {
    'endCursor': 'ranking-cursor-' + (secondPage ? 2 : 1).toString(),
    'hasNextPage': !secondPage,
  };
  const payload: DemoWire = {
    'totalCount': 5,
    'nodes': nodes,
    'pageInfo': pageInfo,
  };
  return okResponse({ 'storeRankingView': payload }, null);
}

function loginPayload(userName: string): DemoWire {
  const payload: DemoWire = {
    'success': true,
    'userName': userName,
    'displayName': 'Demo User',
    'sessionKey': 'demo-session-key',
    'accessToken': null,
    'refreshToken': null,
    'expiresAt': null,
    'deviceId': 'harmony-demo-device',
  };
  return payload;
}

function loginResponse(query: string, variables: DemoWire): TkwfHttpResponse {
  let userName = wireString(variables, 'userName');
  if (userName === null) {
    const input = asWire(variables['input']);
    userName = input === null ? null : wireString(input, 'userName');
  }
  const field = query.indexOf('loginByPassword') >= 0 ? 'loginByPassword' : 'loginByContext';
  const data: DemoWire = {};
  data[field] = loginPayload(userName === null ? 'demo' : userName);
  return okResponse(data, null);
}

function challengeResponse(): TkwfHttpResponse {
  const payload: DemoWire = {
    'challengeToken': 'ZGVtby1jaGFsbGVuZ2UtdG9rZW4=',
    'salt': '00112233445566778899aabbccddeeff',
    'iterations': 1000,
  };
  return okResponse({ 'requestChallenge': payload }, null);
}

function simpleSuccess(field: string, payload: DemoWire): TkwfHttpResponse {
  const data: DemoWire = {};
  data[field] = payload;
  return okResponse(data, null);
}

async function demoDelay(ms: number, token: TkwfCancelToken | null): Promise<void> {
  if (token !== null && token.cancelled) {
    return Promise.reject(cancellationError(token));
  }
  return new Promise<void>((resolve, reject) => {
    let settled = false;
    let timerId = -1;
    let unsubscribe: (() => void) | null = null;
    const cleanup = (): void => {
      if (timerId >= 0) {
        clearTimeout(timerId);
        timerId = -1;
      }
      if (unsubscribe !== null) {
        unsubscribe();
        unsubscribe = null;
      }
    };
    timerId = setTimeout((): void => {
      if (settled) {
        return;
      }
      settled = true;
      cleanup();
      resolve();
    }, ms);
    if (token !== null) {
      unsubscribe = token.onCancel((): void => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        reject(cancellationError(token));
      });
    }
  });
}

/**
 * Local mock of the GraphQL HTTP endpoint.
 *
 * It exercises the real SDK pipeline (GraphQL document building, variable
 * encoding, error mapping, event parsing, retry/cancel), only the network is
 * replaced. The response shapes mirror the generated merchant contract.
 */
export class DemoHttpClient implements TkwfHttpClient {
  async send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    await demoDelay(DemoConfig.requestDelayMs, cancelToken);

    const scenario = DemoScenarioState.current;
    if (scenario === DemoScenario.Unauthorized) {
      return errorResponse(401, 'AUTH_EXPIRED', 'Session expired (demo scenario).');
    }
    if (scenario === DemoScenario.RateLimited) {
      const headers: Record<string, string> = {
        'Content-Type': 'application/json',
        'Retry-After': '2',
      };
      const body: DemoWire = {
        'errorCode': 'RATE_LIMITED',
        'message': 'Too many requests (demo scenario).',
        'retryAfterSeconds': 2,
      };
      return new TkwfHttpResponse(429, headers, JSON.stringify(body));
    }
    if (scenario === DemoScenario.Validation) {
      return errorResponse(400, 'VALIDATION_ERROR', 'Validation failed (demo scenario).');
    }
    if (scenario === DemoScenario.ServerError) {
      return errorResponse(500, 'INTERNAL_ERROR', 'Server error (demo scenario).');
    }

    const rawBody = request.body === null ? '{}' : request.body;
    let parsed: DemoGraphQLBody;
    try {
      parsed = JSON.parse(rawBody) as DemoGraphQLBody;
    } catch (err) {
      throw new DomainClientError(
        'Demo client received a malformed GraphQL body.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    const query = parsed.query === undefined ? '' : parsed.query;
    const variables: DemoWire = parsed.variables === undefined ? {} : parsed.variables;

    if (query.indexOf('requestChallenge') >= 0) {
      return challengeResponse();
    }
    if (query.indexOf('loginByPassword') >= 0 || query.indexOf('loginByContext') >= 0) {
      return loginResponse(query, variables);
    }
    if (query.indexOf('registerSecure') >= 0) {
      const payload: DemoWire = { 'success': true, 'message': 'Registered (demo).' };
      return simpleSuccess('registerSecure', payload);
    }
    if (query.indexOf('logout') >= 0) {
      const payload: DemoWire = { 'success': true };
      return simpleSuccess('logout', payload);
    }
    if (query.indexOf('ping') >= 0) {
      const payload: DemoWire = {
        'success': true,
        'isAuthenticated': true,
        'userName': 'demo',
        'sessionKey': 'demo-session-key',
      };
      return simpleSuccess('ping', payload);
    }
    if (query.indexOf('storeRankingView') >= 0) {
      return rankingResponse(query);
    }
    if (query.indexOf('listStores') >= 0) {
      return listStoresResponse(variables);
    }
    if (query.indexOf('createStore') >= 0) {
      return createStoreResponse(variables);
    }
    return errorResponse(400, 'INVALID_ARGUMENT', 'Unsupported demo operation.');
  }

  async close(): Promise<void> {
    // No persistent resources.
  }
}
