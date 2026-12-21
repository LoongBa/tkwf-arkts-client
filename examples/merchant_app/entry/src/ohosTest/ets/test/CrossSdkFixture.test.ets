// Cross-SDK fixture suite: the same `cross-sdk-vectors.json` drives Dart, TS
// and ArkTS so error mapping, GraphQL document building, HTTP envelopes and
// QueryBuilder compilation cannot drift between languages.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  DomainClientError,
  GraphQLTransport,
  RpcEventData,
  TkwfContext,
  TkwfErrorCodes,
  TkwfEventBus,
  TkwfOperationKind,
  TkwfPagedResponse,
  TkwfRequest,
  TkwfRetryConfig,
  TkwfToErrorCodeInput,
  TkwfTransportOptions,
  WireObject,
  decodeWireObject,
  isOperationRetryable,
  parseRpcEventEnvelope,
  readBigInt,
  resolveVariableType,
  toErrorCode,
} from 'tkwf_sdk';
import {
  EventBusCase,
  ExpectedFirstPage,
  FakeHttpClient,
  FakeTransport,
  FixtureDelegate,
  FixtureEntity,
  FixtureQb,
  QueryBuilderCase,
  QueryBuilderVectors,
  ScriptedHttpResponse,
  ThrowingHttpClient,
  TransportVector,
  copyWithoutKey,
  errorSnapshot,
  expectDomainError,
  filterForStep,
  fixtureRoot,
  mustNumber,
  optionalNumber,
  parseErrorMappingVectors,
  parseEventsVectors,
  parseQueryBuilderVectors,
  parseRetryVectors,
  parseTransportVectors,
} from '../support/FixtureSupport';

export default function crossSdkFixtureTest(): void {
  const root = fixtureRoot('cross-sdk-vectors.json');

  describe('cross-sdk fixture: version', () => {
    it('fixtureVersion is 2', Level.LEVEL1, () => {
      expect(mustNumber(optionalNumber(root['fixtureVersion']), 'fixtureVersion')).assertEqual(2);
    });
  });

  describe('cross-sdk fixture: events', () => {
    const vectors = parseEventsVectors(root);
    for (const vector of vectors.parseCases) {
      it(vector.name, Level.LEVEL1, () => {
        const parsed = parseRpcEventEnvelope(vector.raw);
        const actual: Array<WireObject> = [];
        for (const event of parsed) {
          actual.push(eventSnapshotForFixture(event));
        }
        expect(actual).assertDeepEquals(vector.expected);
      });
    }
    for (const vector of vectors.busCases) {
      it(vector.name, Level.LEVEL1, () => {
        const parsed = parseRpcEventEnvelope(envelopeForBusCase(vector));
        const bus = new TkwfEventBus();
        let throwingCalls = 0;
        let recordingCalls = 0;
        const unsubscribeThrowing = bus.on(vector.eventName, (_event: RpcEventData): void => {
          throwingCalls++;
          throw new Error('expected handler failure');
        });
        const unsubscribeRecording = bus.on(vector.eventName, (_event: RpcEventData): void => {
          recordingCalls++;
        });
        for (const event of parsed) {
          bus.emit(event);
        }
        expect(throwingCalls).assertEqual(vector.expectedThrowingCalls);
        expect(recordingCalls).assertEqual(vector.expectedRecordingCalls);
        unsubscribeThrowing();
        unsubscribeRecording();
        for (const event of parsed) {
          bus.emit(event);
        }
        expect(throwingCalls).assertEqual(vector.expectedThrowingCalls);
        expect(recordingCalls).assertEqual(vector.expectedRecordingCalls);
      });
    }
  });

  describe('cross-sdk fixture: retry', () => {
    const vectors = parseRetryVectors(root);
    for (const vector of vectors) {
      it(vector.name, Level.LEVEL1, () => {
        const error = new DomainClientError('fixture', vector.code);
        const actual = isOperationRetryable(
          error,
          vector.kind,
          vector.variables,
          vector.retryMutations,
          null,
        );
        expect(actual).assertEqual(vector.expected);
      });
    }
    it('ArkTS call-level idempotencyKey participates when variables have no key', Level.LEVEL1, () => {
      const error = new DomainClientError('fixture', 'NETWORK_ERROR');
      const allowed = isOperationRetryable(
        error,
        TkwfOperationKind.Mutation,
        null,
        true,
        'call-key',
      );
      expect(allowed).assertTrue();
      const blank = isOperationRetryable(
        error,
        TkwfOperationKind.Mutation,
        null,
        true,
        '   ',
      );
      expect(blank).assertFalse();
      const variablesKey = isOperationRetryable(
        error,
        TkwfOperationKind.Mutation,
        { 'idempotency_key': 'var-key' },
        true,
        null,
      );
      expect(variablesKey).assertTrue();
    });
  });

  describe('cross-sdk fixture: errorMappings', () => {
    const vectors = parseErrorMappingVectors(root);
    for (const vector of vectors) {
      it(vector.name, Level.LEVEL1, () => {
        const input: TkwfToErrorCodeInput = {
          status: vector.status,
          responseBody: vector.responseBody,
          graphqlErrors: vector.graphqlErrors,
        };
        expect(toErrorCode(input)).assertEqual(vector.expected);
      });
    }
  });

  describe('cross-sdk fixture: transport', () => {
    const retry = new TkwfRetryConfig(1, 0, 0, 0, null, false);
    const vectors = parseTransportVectors(root);
    for (const vector of vectors) {
      it(vector.name, Level.LEVEL1, async () => {
        const actual = await runTransportVector(vector, retry);
        expect(actual.snapshot).assertDeepEquals(vector.expected);
        expect(actual.client.sent.length).assertEqual(1);
        const sent = actual.client.sent[0];
        expect(sent.method).assertEqual('POST');
        expect(sent.headers['Content-Type'] ?? '').assertEqual('application/json');
        const payload = actual.client.parsedBodies[0];
        expect(payload['query'] ?? null).assertEqual(vector.expectedDocument);
        if (vector.operation.variables !== null) {
          expect(payload['variables'] ?? null).assertDeepEquals(vector.operation.variables);
        }
        await actual.transport.close();
        expect(actual.client.closeCount).assertEqual(0);
      });
    }
  });

  describe('cross-sdk fixture: request body serialization', () => {
    it('GraphQLTransport serializes Long bigint variables as unquoted decimal tokens', Level.LEVEL1, async () => {
      const client = new FakeHttpClient();
      client.enqueue(ScriptedHttpResponse.ok('{"data":{"store":null}}'));
      const options = new TkwfTransportOptions('http://localhost/graphql');
      options.httpClient = client;
      options.retry = new TkwfRetryConfig(1, 0, 0, 0, null, false);
      const transport = new GraphQLTransport(options);
      const variables: WireObject = { 'storeId': BigInt('9007199254740993') };
      const variableTypes: Record<string, string> = { 'storeId': 'Long!' };
      const request = new TkwfRequest(
        'store',
        TkwfOperationKind.Query,
        variables,
        variableTypes,
        null,
      );
      await transport.execute(request);
      const rawBody = client.sent[0].body ?? '';
      expect(rawBody.indexOf('"storeId":9007199254740993') >= 0).assertTrue();
      expect(rawBody.indexOf('"storeId":"9007199254740993"') < 0).assertTrue();
      const payload = client.parsedBodies[0];
      const payloadVariables = decodeWireObject(payload['variables'], 'variables');
      expect(readBigInt(payloadVariables['storeId'], 'storeId').toString()).assertEqual('9007199254740993');
      await transport.close();
    });

    it('resolveVariableType fails loud for empty arrays and null without explicit types', Level.LEVEL1, () => {
      const emptyList: Array<Object | null> = [];
      const explicit: Record<string, string> = { 'ids': '[Long!]' };
      let emptyFailed = false;
      try {
        resolveVariableType('tags', emptyList, null);
      } catch (err) {
        emptyFailed = err instanceof DomainClientError &&
          err.code === TkwfErrorCodes.invalidArgument;
      }
      expect(emptyFailed).assertTrue();
      let nullFailed = false;
      try {
        resolveVariableType('remark', null, null);
      } catch (err) {
        nullFailed = err instanceof DomainClientError &&
          err.code === TkwfErrorCodes.invalidArgument;
      }
      expect(nullFailed).assertTrue();
      expect(resolveVariableType('ids', emptyList, explicit)).assertEqual('[Long!]');
    });

    it('transport rethrows unknown non-DomainClientError unchanged', Level.LEVEL1, async () => {
      const failure = new Error('programming failure');
      const client = new ThrowingHttpClient(failure);
      const options = new TkwfTransportOptions('http://localhost/graphql');
      options.httpClient = client;
      options.retry = new TkwfRetryConfig(1, 0, 0, 0, null, false);
      const transport = new GraphQLTransport(options);
      const request = new TkwfRequest(
        'store',
        TkwfOperationKind.Query,
        null,
        null,
        null,
      );
      let caught: Object | null = null;
      try {
        await transport.execute(request);
      } catch (err) {
        caught = err as Object;
      }
      expect(caught === failure).assertTrue();
      await transport.close();
    });
  });

  describe('cross-sdk fixture: queryBuilder', () => {
    const vectors: QueryBuilderVectors = parseQueryBuilderVectors(root);
    for (const vector of vectors.cases) {
      it(vector.name, Level.LEVEL1, async () => {
        await runQueryBuilderCase(vector, vectors);
      });
    }
  });
}

function eventSnapshotForFixture(event: RpcEventData): WireObject {
  const snapshot: WireObject = {
    'name': event.name,
    'type': event.type,
    'data': event.data,
    'timestamp': event.timestamp,
  };
  if (event.triggeredBy !== null) {
    snapshot['triggeredBy'] = event.triggeredBy;
  }
  if (event.correlationId !== null) {
    snapshot['correlationId'] = event.correlationId;
  }
  return snapshot;
}

function envelopeForBusCase(vector: EventBusCase): WireObject {
  const envelope: WireObject = {};
  envelope['events'] = vector.events;
  return envelope;
}

class TransportRun {
  readonly client: FakeHttpClient;
  readonly transport: GraphQLTransport;
  readonly snapshot: WireObject;

  constructor(client: FakeHttpClient, transport: GraphQLTransport, snapshot: WireObject) {
    this.client = client;
    this.transport = transport;
    this.snapshot = snapshot;
  }
}

async function runTransportVector(
  vector: TransportVector,
  retry: TkwfRetryConfig,
): Promise<TransportRun> {
  const client = new FakeHttpClient();
  if (vector.networkError) {
    client.enqueue(ScriptedHttpResponse.network('connection refused'));
  } else {
    const response = vector.response;
    if (response === null) {
      throw new Error('Fixture "' + vector.name + '" has neither response nor networkError.');
    }
    client.enqueue(new ScriptedHttpResponse(response.status, response.headers, response.body));
  }
  const options = new TkwfTransportOptions('http://localhost/graphql');
  options.httpClient = client;
  options.retry = retry;
  const transport = new GraphQLTransport(options);
  const kind = vector.operation.kind === 'mutation'
    ? TkwfOperationKind.Mutation
    : TkwfOperationKind.Query;
  const request = new TkwfRequest(
    vector.operation.field,
    kind,
    vector.operation.variables,
    null,
    vector.operation.selection,
  );
  const snapshot: WireObject = {};
  try {
    const body = await transport.execute(request);
    const rawData = body['data'];
    snapshot['kind'] = 'success';
    snapshot['data'] = rawData === undefined ? null : rawData;
  } catch (err) {
    if (!(err instanceof DomainClientError)) {
      throw new Error('Unexpected non-DomainClientError: ' + String(err));
    }
    const errorMap = errorSnapshot(err);
    const keys = Object.keys(errorMap);
    for (const key of keys) {
      const value = errorMap[key];
      snapshot[key] = value === undefined ? null : value;
    }
  }
  return new TransportRun(client, transport, snapshot);
}

async function runQueryBuilderCase(
  vector: QueryBuilderCase,
  vectors: QueryBuilderVectors,
): Promise<void> {
  const transport = new FakeTransport((): WireObject => {
    const empty: WireObject = {};
    return empty;
  });
  transport.rawHandler = (query: string): WireObject => {
    const data: WireObject = {};
    if (vector.pageResponse !== null) {
      const response = query.indexOf('pageInfo') < 0
        ? copyWithoutKey(vector.pageResponse, 'pageInfo')
        : vector.pageResponse;
      data['mockEntity'] = response;
    } else {
      const emptyEntity: WireObject = {};
      data['mockEntity'] = emptyEntity;
    }
    const body: WireObject = {};
    body['data'] = data;
    return body;
  };
  const delegate = new FixtureDelegate(transport);
  const context = new TkwfContext(delegate);
  const builder = new FixtureQb(context, vectors.resolverField, vectors.defaultFields);

  const expectedError = vector.expectedError;
  if (expectedError !== null) {
    await expectDomainError((): Promise<Object | null> => {
      for (const step of vector.steps) {
        if (step.op === 'page') {
          builder.applyPage(
            mustNumber(step.numberValue, 'page.number'),
            mustNumber(step.size, 'page.size'),
          );
        } else {
          throw new Error('Unsupported error-path step: ' + step.op);
        }
      }
      return Promise.resolve(null);
    }, expectedError.code);
    return;
  }

  let firstPage: TkwfPagedResponse<FixtureEntity> | null = null;
  for (const step of vector.steps) {
    const op = step.op;
    if (op === 'where') {
      builder.addPredicateFilter(filterForStep(step));
    } else if (op === 'orderBy') {
      builder.applyOrderByField(step.field ?? '', step.direction ?? 'asc');
    } else if (op === 'thenBy') {
      builder.applyThenByField(step.field ?? '', step.direction ?? 'asc');
    } else if (op === 'select') {
      builder.setSelectedFields(step.fields === null ? [] : step.fields);
    } else if (op === 'page') {
      builder.applyPage(
        mustNumber(step.numberValue, 'page.number'),
        mustNumber(step.size, 'page.size'),
      );
    } else if (op === 'take') {
      builder.applyTake(mustNumber(step.count, 'take.count'));
    } else if (op === 'nextPage') {
      builder.advancePage(step.size);
    } else if (op === 'toPage') {
      const page = await builder.executePage();
      if (firstPage === null) {
        firstPage = page;
      }
    } else {
      throw new Error('Unsupported fixture step: ' + op);
    }
  }

  const expectedDocuments = vector.expectedDocuments;
  if (expectedDocuments !== null) {
    expect(transport.rawQueries.length).assertEqual(expectedDocuments.length);
    for (let i = 0; i < expectedDocuments.length; i++) {
      expect(transport.rawQueries[i]).assertEqual(expectedDocuments[i]);
    }
    const expectedFirst: ExpectedFirstPage | null = vector.expectedFirstPage;
    expect(expectedFirst !== null).assertTrue();
    expect(firstPage !== null).assertTrue();
    if (expectedFirst === null || firstPage === null) {
      return;
    }
    const page: TkwfPagedResponse<FixtureEntity> = firstPage;
    expect(page.pageNumber).assertEqual(expectedFirst.pageNumber);
    expect(page.pageSize).assertEqual(expectedFirst.pageSize);
    expect(page.totalCount).assertEqual(expectedFirst.totalCount);
    expect(page.items.length).assertEqual(expectedFirst.itemCount);
    const info = page.pageInfo;
    expect(info !== null).assertTrue();
    if (info !== null) {
      expect(info.endCursor).assertEqual(expectedFirst.endCursor);
      expect(info.hasNextPage).assertEqual(expectedFirst.hasNextPage);
    }
    return;
  }

  const expectedDocument = vector.expectedDocument;
  if (expectedDocument !== null) {
    expect(builder.compileGraphQL()).assertEqual(expectedDocument);
  }
  const expectedCountDocument = vector.expectedCountDocument;
  if (expectedCountDocument !== null) {
    expect(builder.compileGraphQLCountMode()).assertEqual(expectedCountDocument);
  }
  expect(transport.rawQueries.length).assertEqual(0);
}
