// v4.10.188 (C-1): four-end shared REST vectors (ArkTS side) + prefix drift diagnostics.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  diffRestRouting,
  DomainClientError,
  RestTransport,
  TkwfAuthCredentials,
  TkwfCancelToken,
  TkwfContext,
  TkwfContextDelegate,
  TkwfErrorCodes,
  TkwfHttpClient,
  TkwfHttpRequest,
  TkwfHttpResponse,
  TkwfOperation,
  TkwfOperationKind,
  TkwfRequest,
  TkwfRestBinding,
  TkwfRestOperationMeta,
  TkwfRestPrefixDiagnosticsMode,
  TkwfRestPrefixDrift,
  TkwfRestRoutingManifest,
  TkwfRestTransportOptions,
  TkwfService,
  TkwfTransport,
  WireObject,
  decodeWireObject,
  stringifyJson,
} from 'tkwf_sdk';
import {
  fixtureRoot,
  mustString,
  optionalString,
  stringArrayFrom,
  stringRecordFrom,
} from '../support/FixtureSupport';

class RestFakeHttpClient implements TkwfHttpClient {
  readonly requests: Array<TkwfHttpRequest> = [];
  handler: (request: TkwfHttpRequest) => TkwfHttpResponse;

  constructor(handler: (request: TkwfHttpRequest) => TkwfHttpResponse) {
    this.handler = handler;
  }

  async send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    this.requests.push(request);
    return this.handler(request);
  }

  async close(): Promise<void> {
  }
}

class RestFlatService extends TkwfService {
  constructor(context: TkwfContext) {
    super(context);
  }

  echo(): Promise<string> {
    const empty: WireObject = {};
    return this.callOperation<string>(
      new TkwfOperation('ping', TkwfOperationKind.Query, null, null),
      empty,
      (data: Object | null): string => {
        const map = decodeWireObject(data, 'ping');
        return mustString(optionalString(map['value']), 'ping.value');
      },
      null,
    );
  }
}

function newWireObject(): WireObject {
  return {};
}

function parseBindings(raw: Object | null | undefined): Array<TkwfRestBinding> {
  const out: Array<TkwfRestBinding> = [];
  if (!Array.isArray(raw)) {
    return out;
  }
  const list = raw as Array<Object | null>;
  for (const item of list) {
    const map = decodeWireObject(item, 'binding');
    const wrapperRaw = map['isBodyWrapper'];
    const wrapper = typeof wrapperRaw === 'boolean' ? wrapperRaw : false;
    out.push({
      name: mustString(optionalString(map['name']), 'binding.name'),
      source: mustString(optionalString(map['source']), 'binding.source'),
      wireName: mustString(optionalString(map['wireName']), 'binding.wireName'),
      isBodyWrapper: wrapper,
    });
  }
  return out;
}

function parseOperation(raw: Object | null | undefined): TkwfRestOperationMeta {
  const map = decodeWireObject(raw, 'operation');
  const meta: TkwfRestOperationMeta = {
    method: mustString(optionalString(map['method']), 'operation.method'),
    route: mustString(optionalString(map['route']), 'operation.route'),
    moduleKey: mustString(optionalString(map['moduleKey']), 'operation.moduleKey'),
    moduleDefaultPrefix: mustString(optionalString(map['moduleDefaultPrefix']), 'operation.moduleDefaultPrefix'),
    bindings: parseBindings(map['bindings']),
  };
  const subDomain = optionalString(map['subDomain']);
  if (subDomain !== null) {
    meta.subDomain = subDomain;
  }
  const subDomainRoutePrefix = optionalString(map['subDomainRoutePrefix']);
  if (subDomainRoutePrefix !== null) {
    meta.subDomainRoutePrefix = subDomainRoutePrefix;
  }
  return meta;
}

function parseOperations(root: WireObject): Record<string, TkwfRestOperationMeta> {
  const raw = decodeWireObject(root['operations'], 'operations');
  const out: Record<string, TkwfRestOperationMeta> = {};
  const keys = Object.keys(raw);
  for (const key of keys) {
    out[key] = parseOperation(raw[key]);
  }
  return out;
}

function headerOf(request: TkwfHttpRequest, name: string): string | null {
  const lower = name.toLowerCase();
  const keys = Object.keys(request.headers);
  for (const key of keys) {
    if (key.toLowerCase() === lower) {
      return request.headers[key];
    }
  }
  return null;
}

function makeTransport(
  operations: Record<string, TkwfRestOperationMeta>,
  client: TkwfHttpClient,
  configure?: (options: TkwfRestTransportOptions) => void,
): RestTransport {
  const options = new TkwfRestTransportOptions('http://localhost:5000');
  options.restOperations = operations;
  options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Off;
  options.httpClient = client;
  if (configure !== undefined) {
    configure(options);
  }
  return new RestTransport(options);
}

function makeRequest(vector: WireObject): TkwfRequest {
  const field = mustString(optionalString(vector['field']), 'case.field');
  const kind = mustString(optionalString(vector['type']), 'case.type') === 'query'
    ? TkwfOperationKind.Query
    : TkwfOperationKind.Mutation;
  const rawVars = vector['variables'];
  const variables: WireObject | null = rawVars === null || rawVars === undefined
    ? null
    : decodeWireObject(rawVars, 'case.variables');
  const selection = optionalString(vector['selection']);
  return new TkwfRequest(field, kind, variables, null, selection);
}

export default function restTransportTest(): void {
  describe('shared REST vectors (fixtureVersion 2)', () => {
    it('fixtureVersion is 2', Level.LEVEL1, () => {
      const root = fixtureRoot('rest-vectors.json');
      const version = root['fixtureVersion'];
      expect(typeof version === 'number' ? version : -1).assertEqual(2);
    });

    const root = fixtureRoot('rest-vectors.json');
    const operations = parseOperations(root);
    const cases = root['cases'] as Array<Object | null>;
    for (const rawCase of cases) {
      const vector = decodeWireObject(rawCase, 'case');
      const name = mustString(optionalString(vector['name']), 'case.name');
      it(name, Level.LEVEL1, async () => {
        const captured: Array<TkwfHttpRequest> = [];
        const client = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse => {
          captured.push(request);
          return new TkwfHttpResponse(200, { 'content-type': 'application/json' }, '{"ok":true}');
        });
        const restPrefixesRaw = vector['restModulePrefixes'];
        const restPrefixes: Record<string, string> | null = restPrefixesRaw === null || restPrefixesRaw === undefined
          ? null
          : stringRecordFrom(restPrefixesRaw);
        const urlMap = vector['restUrlMap'] === null || vector['restUrlMap'] === undefined
          ? null
          : stringRecordFrom(vector['restUrlMap']);
        const pathPrefix = optionalString(vector['pathPrefix']);
        const transport = makeTransport(operations, client, (options: TkwfRestTransportOptions): void => {
          if (restPrefixes !== null) {
            options.restModulePrefixes = restPrefixes;
          }
          if (urlMap !== null) {
            options.urlMap = urlMap;
          }
          if (pathPrefix !== null) {
            options.pathPrefix = pathPrefix;
          }
        });
        const request = makeRequest(vector);
        const expectError = optionalString(vector['expectError']);
        if (expectError !== null) {
          let thrown: DomainClientError | null = null;
          try {
            await transport.execute(request);
          } catch (err) {
            if (err instanceof DomainClientError) {
              thrown = err;
            }
          }
          expect(thrown !== null).assertTrue();
          expect(thrown!.code).assertEqual(expectError);
          expect(captured.length).assertEqual(0);
          return;
        }
        await transport.execute(request);
        expect(captured.length).assertEqual(1);
        const req = captured[0];
        expect(req.url).assertEqual('http://localhost:5000' + mustString(optionalString(vector['expectUrl']), 'case.expectUrl'));
        expect(req.method).assertEqual(mustString(optionalString(vector['expectMethod']), 'case.expectMethod'));
        const expectBody = optionalString(vector['expectBody']);
        expect(req.body === null ? '' : req.body).assertEqual(expectBody === null ? '' : expectBody);
        const expectContentType = optionalString(vector['expectContentType']);
        expect(headerOf(req, 'Content-Type')).assertEqual(expectContentType);
      });
    }
  });

  describe('prefix drift diagnostics (C-1b)', () => {
    const root = fixtureRoot('rest-vectors.json');
    const section = decodeWireObject(root['prefixDiagnostics'], 'prefixDiagnostics');
    const operations = parseOperations(root);
    const manifest = TkwfRestRoutingManifest.tryParse(section['manifest']);
    const cases = section['cases'] as Array<Object | null>;

    it('shared prefixDiagnostics cases match four-end comparator', Level.LEVEL1, () => {
      expect(manifest !== null).assertTrue();
      for (const rawCase of cases) {
        const vector = decodeWireObject(rawCase, 'prefixCase');
        const subset: Record<string, TkwfRestOperationMeta> = {};
        const fields = stringArrayFrom(vector['fields'], 'prefixCase.fields');
        for (const field of fields) {
          subset[field] = operations[field];
        }
        const rawPrefixes = vector['restModulePrefixes'];
        const prefixes = rawPrefixes === null || rawPrefixes === undefined
          ? null
          : stringRecordFrom(rawPrefixes);
        const drifts = diffRestRouting(
          manifest!,
          optionalString(vector['pathPrefix']),
          prefixes,
          subset,
        );
        const expected = vector['expectDrifts'] as Array<Object | null>;
        expect(drifts.length).assertEqual(expected.length);
        for (let i = 0; i < expected.length; i++) {
          const exp = decodeWireObject(expected[i], 'expectedDrift');
          const actual = drifts[i];
          expect(actual.kind).assertEqual(mustString(optionalString(exp['kind']), 'kind'));
          expect(actual.scope).assertEqual(optionalString(exp['scope']));
          expect(actual.moduleKey).assertEqual(optionalString(exp['moduleKey']));
          expect(actual.clientValue).assertEqual(mustString(optionalString(exp['clientValue']), 'clientValue'));
          expect(actual.serverValue).assertEqual(optionalString(exp['serverValue']));
        }
      }
    });

    it('manifest no-drift: single-flight manifest fetch + continue', Level.LEVEL1, async () => {
      const client = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse => {
        if (request.url.endsWith('/_tk/rest-routing')) {
          return new TkwfHttpResponse(200, {}, stringifyJson(decodeWireObject(section['manifest'], 'manifest')));
        }
        return new TkwfHttpResponse(200, {}, '{"ok":true}');
      });
      const transport = makeTransport(operations, client, (options: TkwfRestTransportOptions): void => {
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Warn;
        options.restModulePrefixes = { 'StoreInfo': 'store' };
      });
      await transport.execute(new TkwfRequest('listStores', TkwfOperationKind.Query));
      await transport.execute(new TkwfRequest('listStores', TkwfOperationKind.Query));
      expect(client.requests.length).assertEqual(3);
      expect(client.requests[0].url).assertEqual('http://localhost:5000/_tk/rest-routing');
    });

    it('warn drift invokes callback and still sends business request', Level.LEVEL1, async () => {
      const seen: Array<TkwfRestPrefixDrift> = [];
      const client = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse => {
        if (request.url.endsWith('/_tk/rest-routing')) {
          return new TkwfHttpResponse(200, {}, stringifyJson(decodeWireObject(section['manifest'], 'manifest')));
        }
        return new TkwfHttpResponse(200, {}, '{"ok":true}');
      });
      const transport = makeTransport(operations, client, (options: TkwfRestTransportOptions): void => {
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Warn;
        options.restModulePrefixes = { 'StoreInfo': 'merchant' };
        options.onRestPrefixDrift = (drifts: Array<TkwfRestPrefixDrift>): void => {
          for (const d of drifts) {
            seen.push(d);
          }
        };
      });
      await transport.execute(new TkwfRequest('listStores', TkwfOperationKind.Query));
      expect(seen.length).assertEqual(1);
      expect(seen[0].kind).assertEqual('modulePrefix');
      expect(seen[0].moduleKey).assertEqual('StoreInfo');
      expect(client.requests.length).assertEqual(2);
    });

    it('strict drift throws before business request', Level.LEVEL1, async () => {
      const client = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse =>
        new TkwfHttpResponse(200, {}, stringifyJson(decodeWireObject(section['manifest'], 'manifest'))));
      const transport = makeTransport(operations, client, (options: TkwfRestTransportOptions): void => {
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Strict;
        options.pathPrefix = '/v2';
      });
      let thrown: DomainClientError | null = null;
      try {
        await transport.execute(new TkwfRequest('users', TkwfOperationKind.Query));
      } catch (err) {
        if (err instanceof DomainClientError) {
          thrown = err;
        }
      }
      expect(thrown !== null).assertTrue();
      expect(thrown!.code).assertEqual(TkwfErrorCodes.invalidArgument);
      expect(client.requests.length).assertEqual(1);
    });

    it('manifest unavailable: warn fails open, strict throws', Level.LEVEL1, async () => {
      const warnClient = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse => {
        if (request.url.endsWith('/_tk/rest-routing')) {
          return new TkwfHttpResponse(404, {}, '');
        }
        return new TkwfHttpResponse(200, {}, '{"ok":true}');
      });
      const warnTransport = makeTransport(operations, warnClient, (options: TkwfRestTransportOptions): void => {
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Warn;
      });
      const result = await warnTransport.execute(new TkwfRequest('users', TkwfOperationKind.Query));
      expect(result['ok']).assertEqual(true);
      expect(warnClient.requests.length).assertEqual(2);

      const strictClient = new RestFakeHttpClient((_: TkwfHttpRequest): TkwfHttpResponse =>
        new TkwfHttpResponse(404, {}, ''));
      const strictTransport = makeTransport(operations, strictClient, (options: TkwfRestTransportOptions): void => {
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Strict;
      });
      let thrown: DomainClientError | null = null;
      try {
        await strictTransport.execute(new TkwfRequest('users', TkwfOperationKind.Query));
      } catch (err) {
        if (err instanceof DomainClientError) {
          thrown = err;
        }
      }
      expect(thrown !== null).assertTrue();
      expect(thrown!.code).assertEqual(TkwfErrorCodes.invalidArgument);
    });
  });

  describe('REST transport edges (C-1)', () => {
    const root = fixtureRoot('rest-vectors.json');
    const operations = parseOperations(root);

    it('REST endpoint with path fails fast at construction', Level.LEVEL1, () => {
      let thrown: DomainClientError | null = null;
      try {
        const options = new TkwfRestTransportOptions('https://example.test/graphql');
        options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Off;
      } catch (err) {
        if (err instanceof DomainClientError) {
          thrown = err;
        }
      }
      expect(thrown !== null).assertTrue();
      expect(thrown!.code).assertEqual(TkwfErrorCodes.invalidArgument);
    });

    it('REST transport marks rawResult and decodes flat response via TkwfService', Level.LEVEL1, async () => {
      const client = new RestFakeHttpClient((_: TkwfHttpRequest): TkwfHttpResponse =>
        new TkwfHttpResponse(200, { 'content-type': 'application/json' }, '{"value":"hi"}'));
      const transport = makeTransport(operations, client);
      expect(transport.isRawResult()).assertTrue();
      const delegate = new RestTestDelegate(transport);
      const context = new TkwfContext(delegate);
      const service = new RestFlatService(context);
      expect(await service.echo()).assertEqual('hi');
    });

    it('prefix diagnostics off skips manifest request', Level.LEVEL1, async () => {
      const client = new RestFakeHttpClient((_: TkwfHttpRequest): TkwfHttpResponse =>
        new TkwfHttpResponse(200, {}, '{"ok":true}'));
      const transport = makeTransport(operations, client);
      await transport.execute(new TkwfRequest('ping', TkwfOperationKind.Query));
      expect(client.requests.length).assertEqual(1);
      expect(client.requests[0].url).assertEqual('http://localhost:5000/api/ping');
    });

    it('single Body array/scalar serializes directly (no {"value":...} wrapper)', Level.LEVEL1, async () => {
      const ops: Record<string, TkwfRestOperationMeta> = {
        'bodyList': {
          method: 'POST',
          route: '/batch',
          moduleKey: '',
          moduleDefaultPrefix: '',
          bindings: [{ name: 'items', source: 'Body', wireName: 'items', isBodyWrapper: false }],
        },
        'bodyScalar': {
          method: 'POST',
          route: '/flag',
          moduleKey: '',
          moduleDefaultPrefix: '',
          bindings: [{ name: 'flag', source: 'Body', wireName: 'flag', isBodyWrapper: false }],
        },
      };
      const captured: Array<TkwfHttpRequest> = [];
      const client = new RestFakeHttpClient((request: TkwfHttpRequest): TkwfHttpResponse => {
        captured.push(request);
        return new TkwfHttpResponse(200, {}, '{"ok":true}');
      });
      const transport = makeTransport(ops, client);

      const listVars: WireObject = {};
      const items: Array<number> = [1, 2, 3];
      listVars['items'] = items;
      await transport.execute(new TkwfRequest('bodyList', TkwfOperationKind.Mutation, listVars, null, null));
      expect(captured[0].body).assertEqual('[1,2,3]');

      const scalarVars: WireObject = {};
      scalarVars['flag'] = 'ACTIVE';
      await transport.execute(new TkwfRequest('bodyScalar', TkwfOperationKind.Mutation, scalarVars, null, null));
      expect(captured[1].body).assertEqual('\"ACTIVE\"');
    });

    it('restModulePrefixes empty/whitespace key fails fast at RestTransport construction', Level.LEVEL1, () => {
      const options = new TkwfRestTransportOptions('http://localhost:5000');
      options.restPrefixDiagnostics = TkwfRestPrefixDiagnosticsMode.Off;
      const bad: Record<string, string> = {};
      bad[' '] = 'x';
      options.restModulePrefixes = bad;
      let thrown: DomainClientError | null = null;
      try {
        new RestTransport(options);
      } catch (err) {
        if (err instanceof DomainClientError) {
          thrown = err;
        }
      }
      expect(thrown !== null).assertTrue();
      expect(thrown!.code).assertEqual(TkwfErrorCodes.invalidArgument);
    });
  });
}

class RestTestDelegate implements TkwfContextDelegate {
  readonly transport: TkwfTransport;

  constructor(transport: TkwfTransport) {
    this.transport = transport;
  }

  getTransport(): TkwfTransport {
    return this.transport;
  }

  resolveAuth(): TkwfAuthCredentials {
    return new TkwfAuthCredentials(null, null);
  }

  async dispatchError(error: DomainClientError): Promise<void> {
  }
}
