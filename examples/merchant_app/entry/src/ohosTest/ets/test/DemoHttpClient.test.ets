// Example-level tests for the built-in mock HTTP client. They exercise the
// real SDK JSON/GraphQL envelope shape without a network or a device.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  DomainClientError,
  InMemoryStorage,
  SortNode,
  TkwfCancelToken,
  TkwfErrorCodes,
  TkwfHost,
  TkwfHttpRequest,
  TkwfHttpResponse,
  TkwfOptions,
  WireObject,
} from 'tkwf_sdk';
import {
  MerchantApi,
  StoreRankingViewFields,
  StoreStatusEnum,
} from '../../../main/ets/contract/Index';
import {
  DemoHttpClient,
  DemoScenario,
  DemoScenarioState,
} from '../../../main/ets/common/DemoHttpClient';

function demoRequest(query: string, variables: WireObject | null): TkwfHttpRequest {
  const body: WireObject = { 'query': query };
  if (variables !== null) {
    body['variables'] = variables;
  }
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  return new TkwfHttpRequest(
    'https://demo.tkwf.invalid/graphql',
    'POST',
    headers,
    JSON.stringify(body),
  );
}

function parseBody(response: TkwfHttpResponse): WireObject {
  return JSON.parse(response.body) as WireObject;
}

export default function demoHttpClientTest(): void {
  describe('demo mock client', () => {
    it('returns a paged store list', Level.LEVEL1, async () => {
      DemoScenarioState.current = DemoScenario.Normal;
      const client = new DemoHttpClient();
      const variables: WireObject = { 'page': 1, 'pageSize': 10 };
      const response = await client.send(
        demoRequest('query { listStores(page: 1, pageSize: 10) { totalCount } }', variables),
        null,
      );
      expect(response.statusCode).assertEqual(200);
      const body = parseBody(response);
      const data = body['data'] as WireObject;
      const list = data['listStores'] as WireObject;
      expect(list['totalCount']).assertEqual(42);
      const nodes = list['nodes'] as Array<Object | null>;
      expect(nodes.length).assertEqual(10);
    });

    it('emits a StoreCreated event on createStore', Level.LEVEL1, async () => {
      DemoScenarioState.current = DemoScenario.Normal;
      const client = new DemoHttpClient();
      const variables: WireObject = { 'name': 'Test Store', 'salesAmount': '10.50' };
      const response = await client.send(
        demoRequest('mutation { createStore(name: "Test Store") { id } }', variables),
        null,
      );
      expect(response.statusCode).assertEqual(200);
      expect(response.body.indexOf('StoreCreated') >= 0).assertTrue();
    });

    it('returns 429 with Retry-After for the rate-limit scenario', Level.LEVEL1, async () => {
      DemoScenarioState.current = DemoScenario.RateLimited;
      const client = new DemoHttpClient();
      const response = await client.send(
        demoRequest('query { listStores { totalCount } }', null),
        null,
      );
      expect(response.statusCode).assertEqual(429);
      expect(response.headers['Retry-After']).assertEqual('2');
      DemoScenarioState.current = DemoScenario.Normal;
    });

    it('rejects before sending when the token is already cancelled', Level.LEVEL1, async () => {
      DemoScenarioState.current = DemoScenario.Normal;
      const client = new DemoHttpClient();
      const token = new TkwfCancelToken();
      token.cancel('before-send');
      let code = '';
      try {
        await client.send(demoRequest('query { listStores { totalCount } }', null), token);
      } catch (err) {
        if (err instanceof DomainClientError) {
          code = err.code;
        }
      }
      expect(code).assertEqual(TkwfErrorCodes.cancelled);
    });

    it('runs login -> list -> create -> ranking through the SDK pipeline', Level.LEVEL1, async () => {
      DemoScenarioState.current = DemoScenario.Normal;
      const options = new TkwfOptions('https://demo.tkwf.invalid/graphql');
      options.storage = new InMemoryStorage();
      options.useSecureLogin = false;
      options.httpClient = new DemoHttpClient();
      const host = new TkwfHost('demo-flow-test', options);
      try {
        await host.bootstrap();
        await host.guest.loginAs('demo', 'demo');
        expect(host.isAuthenticated).assertTrue();
        const api = MerchantApi.fromHost(host);
        const list = await api.storeInfo.listStores({ page: 1, pageSize: 5 });
        expect(list.totalCount).assertEqual(42);
        expect(list.nodes.length).assertEqual(5);
        const created = await api.storeInfo.createStore({
          name: 'New Store',
          status: StoreStatusEnum.Active,
        });
        expect(created.name).assertEqual('New Store');
        const page = await api.storeRankingViewQuery()
          .orderBy((fields: StoreRankingViewFields): SortNode => fields.salesAmount.desc())
          .page(1, 5)
          .toPage();
        expect(page.totalCount).assertEqual(5);
        expect(page.items.length).assertEqual(3);
      } finally {
        await host.dispose();
      }
    });
  });
}
