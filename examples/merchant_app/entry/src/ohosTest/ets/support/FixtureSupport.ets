// Shared support for the sample instrument tests: fixture loading/parsing,
// fake transports and expectations. Kept outside `test/` so the `.test.ets`
// filename rule only applies to actual suites.

import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { CROSS_SDK_VECTORS_JSON, SCALAR_VECTORS_JSON, REST_VECTORS_JSON } from './fixture_embedded';
import {
  DomainClientError,
  DecimalFieldOperators,
  EnumFieldOperators,
  QueryBuilderBase,
  TkwfAuthCredentials,
  TkwfCancelToken,
  cancellationError,
  TkwfContext,
  TkwfContextDelegate,
  TkwfErrorCodes,
  TkwfOperationKind,
  TkwfHttpClient,
  TkwfHttpRequest,
  TkwfHttpResponse,
  TkwfRawGraphQLTransport,
  TkwfRequest,
  TkwfTransport,
  WireObject,
  WireValue,
  decodeWireObject,
  parseJsonText,
  readBoolean,
  readInt,
  readString,
} from 'tkwf_sdk';

// ── Fixture loading ──

export function fixtureText(fileName: string): string {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  const context = delegator.getAppContext();
  const bytes = context.resourceManager.getRawFileContentSync(fileName);
  if (bytes.length > 0) {
    const decoder = new util.TextDecoder();
    return decoder.decodeToString(bytes);
  }
  // Local unit test runtime (hvigorw test / Previewer) returns an empty buffer
  // for rawfile reads; use the generated embedded copy of the same fixture.
  if (fileName === 'cross-sdk-vectors.json') {
    return CROSS_SDK_VECTORS_JSON;
  }
  if (fileName === 'scalar-vectors.json') {
    return SCALAR_VECTORS_JSON;
  }
  if (fileName === 'rest-vectors.json') {
    return REST_VECTORS_JSON;
  }
  throw new Error('Unknown fixture file "' + fileName + '".');
}

export function fixtureRoot(fileName: string): WireObject {
  const parsed = parseJsonText(fixtureText(fileName));
  return decodeWireObject(parsed, fileName);
}

// ── Parsing helpers (explicit, no dynamic field access) ──

export function optionalString(value: Object | null | undefined): string | null {
  return typeof value === 'string' ? value : null;
}

export function optionalNumber(value: Object | null | undefined): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

export function mustNumber(value: number | null, label: string): number {
  if (value === null) {
    throw new Error('Fixture is missing required number "' + label + '".');
  }
  return value;
}

export function mustString(value: string | null, label: string): string {
  if (value === null) {
    throw new Error('Fixture is missing required string "' + label + '".');
  }
  return value;
}

export function stringArrayFrom(value: Object | null | undefined, label: string): Array<string> {
  if (!Array.isArray(value)) {
    throw new Error('Fixture "' + label + '" must be an array of strings.');
  }
  const raw = value as Array<Object | null>;
  const out: Array<string> = [];
  for (const item of raw) {
    if (typeof item !== 'string') {
      throw new Error('Fixture "' + label + '" must contain only strings.');
    }
    out.push(item);
  }
  return out;
}

export function stringRecordFrom(value: Object | null | undefined): Record<string, string> {
  const out: Record<string, string> = {};
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return out;
  }
  const map = value as WireObject;
  const keys = Object.keys(map);
  for (const key of keys) {
    const item = map[key];
    if (typeof item === 'string') {
      out[key] = item;
    }
  }
  return out;
}

export function readFixtureBoolean(value: Object | null | undefined, label: string): boolean {
  if (typeof value !== 'boolean') {
    throw new Error('Fixture "' + label + '" must be a boolean.');
  }
  return value;
}

export function readFixtureList(value: Object | null | undefined, label: string): Array<Object | null> {
  if (!Array.isArray(value)) {
    throw new Error('Fixture "' + label + '" must be an array.');
  }
  return value as Array<Object | null>;
}

export function copyWithoutKey(source: WireObject, keyToDrop: string): WireObject {
  const out: WireObject = {};
  const keys = Object.keys(source);
  for (const key of keys) {
    if (key !== keyToDrop) {
      const value = source[key];
      out[key] = value === undefined ? null : value;
    }
  }
  return out;
}

// ── Error snapshot / expectation helpers ──

/** Snapshot shape shared with the cross-SDK fixture `expected` objects. */
export function errorSnapshot(error: DomainClientError): WireObject {
  const snapshot: WireObject = {
    'kind': 'error',
    'code': error.code,
  };
  if (error.httpStatus !== null) {
    snapshot['httpStatus'] = error.httpStatus;
  }
  if (error.retryAfterSeconds !== null) {
    snapshot['retryAfterSeconds'] = error.retryAfterSeconds;
  }
  if (error.translationKey !== null) {
    snapshot['translationKey'] = error.translationKey;
  }
  if (error.messageArgs !== null) {
    snapshot['messageArgs'] = error.messageArgs;
  }
  if (error.traceId !== null) {
    snapshot['traceId'] = error.traceId;
  }
  return snapshot;
}

export async function expectDomainError(
  action: () => Promise<Object | null>,
  expectedCode: string,
): Promise<DomainClientError> {
  try {
    await action();
  } catch (err) {
    if (err instanceof DomainClientError) {
      if (err.code !== expectedCode) {
        throw new Error(
          'Expected DomainClientError(' + expectedCode + ') but got ' +
            err.code + ': ' + err.message,
        );
      }
      return err;
    }
    throw new Error('Expected DomainClientError(' + expectedCode + ') but got: ' + String(err));
  }
  throw new Error('Expected DomainClientError(' + expectedCode + ') but call succeeded.');
}

/** Runs a synchronous action and returns the thrown value (or null). */
export function captureSyncThrow(action: () => void): Object | null {
  try {
    action();
    return null;
  } catch (err) {
    if (err instanceof Error) {
      return err;
    }
    return new Error(String(err));
  }
}

// ── Scripted HTTP client (drives GraphQLTransport) ──

export class ScriptedHttpResponse {
  readonly statusCode: number;
  readonly headers: Record<string, string>;
  readonly body: string;
  readonly networkError: Error | null;

  constructor(
    statusCode: number,
    headers: Record<string, string>,
    body: string,
    networkError: Error | null = null,
  ) {
    this.statusCode = statusCode;
    this.headers = headers;
    this.body = body;
    this.networkError = networkError;
  }

  static ok(body: string): ScriptedHttpResponse {
    const headers: Record<string, string> = { 'content-type': 'application/json' };
    return new ScriptedHttpResponse(200, headers, body);
  }

  static failure(statusCode: number, body: string, headers: Record<string, string> = {}): ScriptedHttpResponse {
    return new ScriptedHttpResponse(statusCode, headers, body);
  }

  static network(message: string): ScriptedHttpResponse {
    const headers: Record<string, string> = {};
    return new ScriptedHttpResponse(0, headers, '', new Error(message));
  }
}

export class FakeHttpClient implements TkwfHttpClient {
  readonly sent: Array<TkwfHttpRequest> = [];
  readonly parsedBodies: Array<WireObject> = [];
  private readonly scripts: Array<ScriptedHttpResponse> = [];
  closeCount: number = 0;

  enqueue(script: ScriptedHttpResponse): void {
    this.scripts.push(script);
  }

  async send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    const index = this.sent.length;
    this.sent.push(request);
    const bodyText = request.body === null ? '' : request.body;
    this.parsedBodies.push(decodeWireObject(parseJsonText(bodyText), 'requestBody'));
    if (index >= this.scripts.length) {
      throw new Error('FakeHttpClient: no scripted response for request #' + index.toString());
    }
    const script = this.scripts[index];
    if (script.networkError !== null) {
      // Mirror HarmonyHttpClient's contract: HTTP clients report network
      // failures as DomainClientError(NETWORK_ERROR); the transport rethrows
      // unknown errors unchanged.
      throw new DomainClientError('Network error', TkwfErrorCodes.networkError, {
        causeError: script.networkError,
      });
    }
    return new TkwfHttpResponse(script.statusCode, script.headers, script.body);
  }

  async close(): Promise<void> {
    this.closeCount++;
  }
}

/** Throws a raw (non-DomainClientError) failure to verify transport rethrow. */
export class ThrowingHttpClient implements TkwfHttpClient {
  readonly failure: Error;
  closeCount: number = 0;

  constructor(failure: Error) {
    this.failure = failure;
  }

  async send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    throw this.failure;
  }

  async close(): Promise<void> {
    this.closeCount++;
  }
}

// ── In-memory transport for host/service/query-builder tests ──

export class FakeTransport extends TkwfRawGraphQLTransport {
  readonly requests: Array<TkwfRequest> = [];
  readonly rawQueries: Array<string> = [];
  handler: (request: TkwfRequest) => WireObject;
  rawHandler: (query: string) => WireObject;
  closeCount: number = 0;

  constructor(handler: (request: TkwfRequest) => WireObject) {
    super();
    this.handler = handler;
    this.rawHandler = (query: string): WireObject => {
      const empty: WireObject = {};
      return empty;
    };
  }

  async execute(request: TkwfRequest): Promise<WireObject> {
    this.requests.push(request);
    return this.handler(request);
  }

  async executeRawGraphQL(query: string, request: TkwfRequest): Promise<WireObject> {
    this.rawQueries.push(query);
    return this.rawHandler(query);
  }

  async close(): Promise<void> {
    this.closeCount++;
  }
}

export class FixtureDelegate implements TkwfContextDelegate {
  readonly transport: TkwfTransport;
  readonly dispatchedErrors: Array<DomainClientError> = [];
  sessionKey: string | null = null;
  bearerToken: string | null = null;

  constructor(transport: TkwfTransport) {
    this.transport = transport;
  }

  getTransport(): TkwfTransport {
    return this.transport;
  }

  resolveAuth(): TkwfAuthCredentials {
    return new TkwfAuthCredentials(this.sessionKey, this.bearerToken);
  }

  async dispatchError(error: DomainClientError): Promise<void> {
    this.dispatchedErrors.push(error);
  }
}

// ── Cross-SDK fixture vector models ──

export class ErrorMappingVector {
  readonly name: string;
  readonly status: number;
  readonly responseBody: string | null;
  readonly graphqlErrors: Array<Object | null> | null;
  readonly expected: string;

  constructor(
    name: string,
    status: number,
    responseBody: string | null,
    graphqlErrors: Array<Object | null> | null,
    expected: string,
  ) {
    this.name = name;
    this.status = status;
    this.responseBody = responseBody;
    this.graphqlErrors = graphqlErrors;
    this.expected = expected;
  }
}

export function parseErrorMappingVectors(root: WireObject): Array<ErrorMappingVector> {
  const raw = root['errorMappings'];
  const out: Array<ErrorMappingVector> = [];
  if (!Array.isArray(raw)) {
    return out;
  }
  const list = raw as Array<Object | null>;
  for (const item of list) {
    const map = decodeWireObject(item, 'errorMappings[]');
    const rawErrors = map['graphqlErrors'];
    let errors: Array<Object | null> | null = null;
    if (Array.isArray(rawErrors)) {
      errors = rawErrors as Array<Object | null>;
    }
    out.push(new ErrorMappingVector(
      readString(map['name'], 'errorMappings.name'),
      readInt(map['status'], 'errorMappings.status'),
      optionalString(map['responseBody']),
      errors,
      readString(map['expected'], 'errorMappings.expected'),
    ));
  }
  return out;
}

export class TransportOperation {
  readonly field: string;
  readonly kind: string;
  readonly variables: WireObject | null;
  readonly selection: string | null;

  constructor(
    field: string,
    kind: string,
    variables: WireObject | null,
    selection: string | null,
  ) {
    this.field = field;
    this.kind = kind;
    this.variables = variables;
    this.selection = selection;
  }
}

export class TransportResponse {
  readonly status: number;
  readonly headers: Record<string, string>;
  readonly body: string;

  constructor(status: number, headers: Record<string, string>, body: string) {
    this.status = status;
    this.headers = headers;
    this.body = body;
  }
}

export class TransportVector {
  readonly name: string;
  readonly operation: TransportOperation;
  readonly expectedDocument: string;
  readonly networkError: boolean;
  readonly response: TransportResponse | null;
  readonly expected: WireObject;

  constructor(
    name: string,
    operation: TransportOperation,
    expectedDocument: string,
    networkError: boolean,
    response: TransportResponse | null,
    expected: WireObject,
  ) {
    this.name = name;
    this.operation = operation;
    this.expectedDocument = expectedDocument;
    this.networkError = networkError;
    this.response = response;
    this.expected = expected;
  }
}

export function parseTransportVectors(root: WireObject): Array<TransportVector> {
  const raw = root['transport'];
  const out: Array<TransportVector> = [];
  if (!Array.isArray(raw)) {
    return out;
  }
  const list = raw as Array<Object | null>;
  for (const item of list) {
    const map = decodeWireObject(item, 'transport[]');
    const opMap = decodeWireObject(map['operation'], 'transport.operation');
    const rawVariables = opMap['variables'];
    const variables = rawVariables === null || rawVariables === undefined
      ? null
      : decodeWireObject(rawVariables, 'transport.operation.variables');
    const operation = new TransportOperation(
      readString(opMap['field'], 'operation.field'),
      readString(opMap['kind'], 'operation.kind'),
      variables,
      optionalString(opMap['selection']),
    );
    const rawResponse = map['response'];
    let response: TransportResponse | null = null;
    if (rawResponse !== null && rawResponse !== undefined) {
      const resMap = decodeWireObject(rawResponse, 'transport.response');
      response = new TransportResponse(
        readInt(resMap['status'], 'response.status'),
        stringRecordFrom(resMap['headers']),
        readString(resMap['body'], 'response.body'),
      );
    }
    const rawNetworkError = map['networkError'];
    out.push(new TransportVector(
      readString(map['name'], 'transport.name'),
      operation,
      readString(map['expectedDocument'], 'transport.expectedDocument'),
      readBoolean(rawNetworkError === undefined ? false : rawNetworkError, 'transport.networkError'),
      response,
      decodeWireObject(map['expected'], 'transport.expected'),
    ));
  }
  return out;
}

export class QueryStep {
  readonly op: string;
  readonly field: string | null;
  readonly operator: string | null;
  readonly hasValue: boolean;
  readonly value: WireValue;
  readonly direction: string | null;
  readonly fields: Array<string> | null;
  readonly numberValue: number | null;
  readonly size: number | null;
  readonly count: number | null;

  constructor(
    op: string,
    field: string | null,
    operator: string | null,
    hasValue: boolean,
    value: WireValue,
    direction: string | null,
    fields: Array<string> | null,
    numberValue: number | null,
    size: number | null,
    count: number | null,
  ) {
    this.op = op;
    this.field = field;
    this.operator = operator;
    this.hasValue = hasValue;
    this.value = value;
    this.direction = direction;
    this.fields = fields;
    this.numberValue = numberValue;
    this.size = size;
    this.count = count;
  }
}

export class ExpectedFirstPage {
  readonly pageNumber: number;
  readonly pageSize: number;
  readonly totalCount: number;
  readonly itemCount: number;
  readonly endCursor: string | null;
  readonly hasNextPage: boolean;

  constructor(
    pageNumber: number,
    pageSize: number,
    totalCount: number,
    itemCount: number,
    endCursor: string | null,
    hasNextPage: boolean,
  ) {
    this.pageNumber = pageNumber;
    this.pageSize = pageSize;
    this.totalCount = totalCount;
    this.itemCount = itemCount;
    this.endCursor = endCursor;
    this.hasNextPage = hasNextPage;
  }
}

export class ExpectedError {
  readonly code: string;

  constructor(code: string) {
    this.code = code;
  }
}

export class QueryBuilderCase {
  readonly name: string;
  readonly steps: Array<QueryStep>;
  readonly expectedDocument: string | null;
  readonly expectedCountDocument: string | null;
  readonly expectedDocuments: Array<string> | null;
  readonly pageResponse: WireObject | null;
  readonly expectedFirstPage: ExpectedFirstPage | null;
  readonly expectedError: ExpectedError | null;

  constructor(
    name: string,
    steps: Array<QueryStep>,
    expectedDocument: string | null,
    expectedCountDocument: string | null,
    expectedDocuments: Array<string> | null,
    pageResponse: WireObject | null,
    expectedFirstPage: ExpectedFirstPage | null,
    expectedError: ExpectedError | null,
  ) {
    this.name = name;
    this.steps = steps;
    this.expectedDocument = expectedDocument;
    this.expectedCountDocument = expectedCountDocument;
    this.expectedDocuments = expectedDocuments;
    this.pageResponse = pageResponse;
    this.expectedFirstPage = expectedFirstPage;
    this.expectedError = expectedError;
  }
}

export class QueryBuilderVectors {
  readonly resolverField: string;
  readonly defaultFields: Array<string>;
  readonly enumFields: Array<string>;
  readonly decimalFields: Array<string>;
  readonly cases: Array<QueryBuilderCase>;

  constructor(
    resolverField: string,
    defaultFields: Array<string>,
    enumFields: Array<string>,
    decimalFields: Array<string>,
    cases: Array<QueryBuilderCase>,
  ) {
    this.resolverField = resolverField;
    this.defaultFields = defaultFields;
    this.enumFields = enumFields;
    this.decimalFields = decimalFields;
    this.cases = cases;
  }
}

export function parseQueryBuilderVectors(root: WireObject): QueryBuilderVectors {
  const config = decodeWireObject(root['queryBuilder'], 'queryBuilder');
  const rawCases = config['cases'];
  const cases: Array<QueryBuilderCase> = [];
  if (Array.isArray(rawCases)) {
    const caseList = rawCases as Array<Object | null>;
    for (const item of caseList) {
      const map = decodeWireObject(item, 'queryBuilder.cases[]');
      const steps: Array<QueryStep> = [];
      const rawSteps = map['steps'];
      if (Array.isArray(rawSteps)) {
        const stepList = rawSteps as Array<Object | null>;
        for (const rawStep of stepList) {
          const stepMap = decodeWireObject(rawStep, 'queryBuilder.step');
          const rawFields = stepMap['fields'];
          let fields: Array<string> | null = null;
          if (Array.isArray(rawFields)) {
            fields = stringArrayFrom(rawFields, 'step.fields');
          }
          const rawValue = stepMap['value'];
          steps.push(new QueryStep(
            readString(stepMap['op'], 'step.op'),
            optionalString(stepMap['field']),
            optionalString(stepMap['operator']),
            rawValue !== undefined,
            rawValue === undefined ? null : rawValue,
            optionalString(stepMap['direction']),
            fields,
            optionalNumber(stepMap['number']),
            optionalNumber(stepMap['size']),
            optionalNumber(stepMap['count']),
          ));
        }
      }
      const rawExpectedDocs = map['expectedDocuments'];
      const expectedDocuments: Array<string> | null = Array.isArray(rawExpectedDocs)
        ? stringArrayFrom(rawExpectedDocs, 'expectedDocuments')
        : null;
      const rawResponse = map['pageResponse'];
      const pageResponse: WireObject | null =
        rawResponse === null || rawResponse === undefined
          ? null
          : decodeWireObject(rawResponse, 'pageResponse');
      let expectedFirstPage: ExpectedFirstPage | null = null;
      const rawFirstPage = map['expectedFirstPage'];
      if (rawFirstPage !== null && rawFirstPage !== undefined) {
        const firstMap = decodeWireObject(rawFirstPage, 'expectedFirstPage');
        expectedFirstPage = new ExpectedFirstPage(
          readInt(firstMap['pageNumber'], 'expectedFirstPage.pageNumber'),
          readInt(firstMap['pageSize'], 'expectedFirstPage.pageSize'),
          readInt(firstMap['totalCount'], 'expectedFirstPage.totalCount'),
          readInt(firstMap['itemCount'], 'expectedFirstPage.itemCount'),
          optionalString(firstMap['endCursor']),
          readBoolean(firstMap['hasNextPage'], 'expectedFirstPage.hasNextPage'),
        );
      }
      let expectedError: ExpectedError | null = null;
      const rawExpectedError = map['expectedError'];
      if (rawExpectedError !== null && rawExpectedError !== undefined) {
        const errMap = decodeWireObject(rawExpectedError, 'expectedError');
        expectedError = new ExpectedError(readString(errMap['code'], 'expectedError.code'));
      }
      cases.push(new QueryBuilderCase(
        readString(map['name'], 'queryBuilder.name'),
        steps,
        optionalString(map['expectedDocument']),
        optionalString(map['expectedCountDocument']),
        expectedDocuments,
        pageResponse,
        expectedFirstPage,
        expectedError,
      ));
    }
  }
  const rawEnumFields = config['enumFields'];
  const enumFields = rawEnumFields === null || rawEnumFields === undefined
    ? []
    : stringArrayFrom(rawEnumFields, 'queryBuilder.enumFields');
  const rawDecimalFields = config['decimalFields'];
  const decimalFields = rawDecimalFields === null || rawDecimalFields === undefined
    ? []
    : stringArrayFrom(rawDecimalFields, 'queryBuilder.decimalFields');
  return new QueryBuilderVectors(
    readString(config['resolverField'], 'queryBuilder.resolverField'),
    stringArrayFrom(config['defaultFields'], 'queryBuilder.defaultFields'),
    enumFields,
    decimalFields,
    cases,
  );
}

function enumStepScalar(step: QueryStep, operator: string): string {
  const value = step.hasValue ? step.value : null;
  if (typeof value !== 'string') {
    throw new Error('Fixture enum "' + operator + '" step requires a string value.');
  }
  return value as string;
}

function enumStepList(step: QueryStep, operator: string): Array<string> {
  const value = step.hasValue ? step.value : null;
  if (!Array.isArray(value)) {
    throw new Error('Fixture enum "' + operator + '" step requires an array of strings.');
  }
  return stringArrayFrom(value, 'step.value');
}

function enumFilterForStep(step: QueryStep, field: string, operator: string): WireObject {
  const fields = new FixtureEntity(0, '');
  const operators = new EnumFieldOperators<FixtureEntity, string>(
    field,
    fields,
    (value: string): string => value,
  );
  if (operator === 'eq') {
    return operators.eq(enumStepScalar(step, operator)).toFilter();
  }
  if (operator === 'neq') {
    return operators.neq(enumStepScalar(step, operator)).toFilter();
  }
  if (operator === 'in') {
    return operators.inList(enumStepList(step, operator)).toFilter();
  }
  if (operator === 'nin') {
    return operators.notInList(enumStepList(step, operator)).toFilter();
  }
  if (operator === 'isNull') {
    return operators.isNull().toFilter();
  }
  if (operator === 'isNotNull') {
    return operators.isNotNull().toFilter();
  }
  throw new Error('Unsupported enum filter operator "' + operator + '" for field "' + field + '".');
}

function decimalStepScalar(step: QueryStep, operator: string): string {
  const value = step.hasValue ? step.value : null;
  if (typeof value !== 'string') {
    throw new Error('Fixture decimal "' + operator + '" step requires a string value.');
  }
  return value as string;
}

function decimalStepList(step: QueryStep, operator: string): Array<string> {
  const value = step.hasValue ? step.value : null;
  if (!Array.isArray(value)) {
    throw new Error('Fixture decimal "' + operator + '" step requires an array of strings.');
  }
  return stringArrayFrom(value, 'step.value');
}

function decimalFilterForStep(step: QueryStep, field: string, operator: string): WireObject {
  const fields = new FixtureEntity(0, '');
  const operators = new DecimalFieldOperators<FixtureEntity>(field, fields);
  if (operator === 'eq') {
    return operators.eq(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'neq') {
    return operators.neq(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'gt') {
    return operators.gt(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'gte') {
    return operators.gte(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'lt') {
    return operators.lt(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'lte') {
    return operators.lte(decimalStepScalar(step, operator)).toFilter();
  }
  if (operator === 'in') {
    return operators.inList(decimalStepList(step, operator)).toFilter();
  }
  if (operator === 'nin') {
    return operators.notInList(decimalStepList(step, operator)).toFilter();
  }
  if (operator === 'isNull') {
    return operators.isNull().toFilter();
  }
  if (operator === 'isNotNull') {
    return operators.isNotNull().toFilter();
  }
  throw new Error('Unsupported decimal filter operator "' + operator + '" for field "' + field + '".');
}

/** Mirrors the Dart fixture driver's typed-operator DSL mapping. */
export function filterForStep(
  step: QueryStep,
  enumFields: Array<string>,
  decimalFields: Array<string> = [],
): WireObject {
  const operator = mustString(step.operator, 'step.operator');
  const field = mustString(step.field, 'step.field');
  if (decimalFields.indexOf(field) >= 0) {
    return decimalFilterForStep(step, field, operator);
  }
  if (enumFields.indexOf(field) >= 0) {
    return enumFilterForStep(step, field, operator);
  }
  let compiledOperator = operator;
  if (operator === 'isNull' || operator === 'isFalse' || operator === 'isTrue') {
    compiledOperator = 'eq';
  } else if (operator === 'isNotNull') {
    compiledOperator = 'neq';
  }
  let compiledValue: WireValue = step.hasValue ? step.value : null;
  if (operator === 'isNull' || operator === 'isNotNull') {
    compiledValue = null;
  } else if (operator === 'isFalse') {
    compiledValue = false;
  } else if (operator === 'isTrue') {
    compiledValue = true;
  }
  const inner: WireObject = {};
  inner[compiledOperator] = compiledValue;
  const out: WireObject = {};
  out[field] = inner;
  return out;
}

// ── Fixture QueryBuilder (same shape as generated builders) ──

export class FixtureEntity {
  readonly id: number;
  readonly userName: string;

  constructor(id: number, userName: string) {
    this.id = id;
    this.userName = userName;
  }
}

export function decodeFixtureEntity(node: Object | null, path: string): FixtureEntity {
  const record = decodeWireObject(node, path);
  return new FixtureEntity(
    readInt(record['id'], path + '.id'),
    readString(record['userName'], path + '.userName'),
  );
}

export class FixtureQb extends QueryBuilderBase<FixtureEntity> {
  constructor(context: TkwfContext, resolverField: string, defaultFields: Array<string>) {
    super(
      context,
      resolverField,
      defaultFields,
      (node: Object | null): FixtureEntity => decodeFixtureEntity(node, 'node'),
    );
  }

  newInstance(): QueryBuilderBase<FixtureEntity> {
    return new FixtureQb(this.context, this.resolverField, this.defaultFields);
  }
}

// ── Events / retry fixture models (v4.10.172 suite v2) ──

export class EventParseCase {
  readonly name: string;
  readonly raw: Object | null;
  readonly expected: Array<WireObject>;

  constructor(name: string, raw: Object | null, expected: Array<WireObject>) {
    this.name = name;
    this.raw = raw;
    this.expected = expected;
  }
}

export class EventBusCase {
  readonly name: string;
  readonly eventName: string;
  readonly events: Array<Object | null>;
  readonly expectedThrowingCalls: number;
  readonly expectedRecordingCalls: number;

  constructor(
    name: string,
    eventName: string,
    events: Array<Object | null>,
    expectedThrowingCalls: number,
    expectedRecordingCalls: number,
  ) {
    this.name = name;
    this.eventName = eventName;
    this.events = events;
    this.expectedThrowingCalls = expectedThrowingCalls;
    this.expectedRecordingCalls = expectedRecordingCalls;
  }
}

export class EventsVectors {
  readonly parseCases: Array<EventParseCase>;
  readonly busCases: Array<EventBusCase>;

  constructor(parseCases: Array<EventParseCase>, busCases: Array<EventBusCase>) {
    this.parseCases = parseCases;
    this.busCases = busCases;
  }
}

export function parseEventsVectors(root: WireObject): EventsVectors {
  const events = decodeWireObject(root['events'], 'events');
  const parseCases: Array<EventParseCase> = [];
  const rawParseCases = readFixtureList(events['parseCases'], 'events.parseCases');
  for (const item of rawParseCases) {
    const map = decodeWireObject(item, 'events.parseCases[]');
    const rawValue = map['raw'];
    const expected: Array<WireObject> = [];
    const rawExpected = readFixtureList(map['expected'], 'events.expected');
    for (const expectedItem of rawExpected) {
      expected.push(decodeWireObject(expectedItem, 'events.expected[]'));
    }
    parseCases.push(new EventParseCase(
      readString(map['name'], 'events.parseCases.name'),
      rawValue === undefined ? null : rawValue,
      expected,
    ));
  }
  const busCases: Array<EventBusCase> = [];
  const rawBusCases = readFixtureList(events['busCases'], 'events.busCases');
  for (const item of rawBusCases) {
    const map = decodeWireObject(item, 'events.busCases[]');
    busCases.push(new EventBusCase(
      readString(map['name'], 'events.busCases.name'),
      readString(map['eventName'], 'events.busCases.eventName'),
      readFixtureList(map['events'], 'events.busCases.events'),
      readInt(map['expectedThrowingCalls'], 'events.busCases.expectedThrowingCalls'),
      readInt(map['expectedRecordingCalls'], 'events.busCases.expectedRecordingCalls'),
    ));
  }
  return new EventsVectors(parseCases, busCases);
}

export class RetryCase {
  readonly name: string;
  readonly code: string;
  readonly kind: TkwfOperationKind;
  readonly variables: WireObject | null;
  readonly idempotencyKey: string | null;
  readonly retryMutations: boolean;
  readonly expected: boolean;

  constructor(
    name: string,
    code: string,
    kind: TkwfOperationKind,
    variables: WireObject | null,
    idempotencyKey: string | null,
    retryMutations: boolean,
    expected: boolean,
  ) {
    this.name = name;
    this.code = code;
    this.kind = kind;
    this.variables = variables;
    this.idempotencyKey = idempotencyKey;
    this.retryMutations = retryMutations;
    this.expected = expected;
  }
}

export function parseRetryVectors(root: WireObject): Array<RetryCase> {
  const out: Array<RetryCase> = [];
  const list = readFixtureList(root['retry'], 'retry');
  for (const item of list) {
    const map = decodeWireObject(item, 'retry[]');
    const rawVariables = map['variables'];
    const variables = rawVariables === null || rawVariables === undefined
      ? null
      : decodeWireObject(rawVariables, 'retry.variables');
    const kindValue = readString(map['kind'], 'retry.kind');
    const kind = kindValue === 'mutation'
      ? TkwfOperationKind.Mutation
      : TkwfOperationKind.Query;
    out.push(new RetryCase(
      readString(map['name'], 'retry.name'),
      readString(map['code'], 'retry.code'),
      kind,
      variables,
      optionalString(map['idempotencyKey']),
      readFixtureBoolean(map['retryMutations'], 'retry.retryMutations'),
      readFixtureBoolean(map['expected'], 'retry.expected'),
    ));
  }
  return out;
}

// ── v4.10.173 CallOptions vectors ──

export class TimeoutValidationCase {
  readonly name: string;
  readonly timeoutMs: number;
  readonly preCancelled: boolean;
  readonly expectedCode: string | null;

  constructor(
    name: string,
    timeoutMs: number,
    preCancelled: boolean,
    expectedCode: string | null,
  ) {
    this.name = name;
    this.timeoutMs = timeoutMs;
    this.preCancelled = preCancelled;
    this.expectedCode = expectedCode;
  }
}

export class TenantResolutionCase {
  readonly name: string;
  readonly hostTenantId: string | null;
  readonly providerConfigured: boolean;
  readonly providerResult: string | null;
  readonly callMode: string;
  readonly callValue: string | null;
  readonly expected: string | null;

  constructor(
    name: string,
    hostTenantId: string | null,
    providerConfigured: boolean,
    providerResult: string | null,
    callMode: string,
    callValue: string | null,
    expected: string | null,
  ) {
    this.name = name;
    this.hostTenantId = hostTenantId;
    this.providerConfigured = providerConfigured;
    this.providerResult = providerResult;
    this.callMode = callMode;
    this.callValue = callValue;
    this.expected = expected;
  }
}

export class TimeoutAndCancelCase {
  readonly name: string;
  readonly mode: string;
  readonly timeoutMs: number;
  readonly cancelAfterMs: number | null;
  readonly cancelReason: string | null;
  readonly expectedCode: string;
  readonly expectedCalls: number;

  constructor(
    name: string,
    mode: string,
    timeoutMs: number,
    cancelAfterMs: number | null,
    cancelReason: string | null,
    expectedCode: string,
    expectedCalls: number,
  ) {
    this.name = name;
    this.mode = mode;
    this.timeoutMs = timeoutMs;
    this.cancelAfterMs = cancelAfterMs;
    this.cancelReason = cancelReason;
    this.expectedCode = expectedCode;
    this.expectedCalls = expectedCalls;
  }
}

export class CallOptionsVectors {
  readonly timeoutValidation: Array<TimeoutValidationCase>;
  readonly tenantResolution: Array<TenantResolutionCase>;
  readonly timeoutAndCancel: Array<TimeoutAndCancelCase>;

  constructor(
    timeoutValidation: Array<TimeoutValidationCase>,
    tenantResolution: Array<TenantResolutionCase>,
    timeoutAndCancel: Array<TimeoutAndCancelCase>,
  ) {
    this.timeoutValidation = timeoutValidation;
    this.tenantResolution = tenantResolution;
    this.timeoutAndCancel = timeoutAndCancel;
  }
}

export function parseCallOptionsVectors(root: WireObject): CallOptionsVectors {
  const rawCallOptions = root['callOptions'];
  if (rawCallOptions === null || rawCallOptions === undefined) {
    return new CallOptionsVectors([], [], []);
  }
  const callOptions = decodeWireObject(rawCallOptions, 'callOptions');
  const timeoutValidation: Array<TimeoutValidationCase> = [];
  for (const item of readFixtureList(callOptions['timeoutValidation'], 'callOptions.timeoutValidation')) {
    const map = decodeWireObject(item, 'callOptions.timeoutValidation[]');
    timeoutValidation.push(new TimeoutValidationCase(
      readString(map['name'], 'timeoutValidation.name'),
      readInt(map['timeoutMs'], 'timeoutValidation.timeoutMs'),
      readFixtureBoolean(map['preCancelled'] === undefined ? false : map['preCancelled'], 'timeoutValidation.preCancelled'),
      optionalString(map['expectedCode']),
    ));
  }
  const tenantResolution: Array<TenantResolutionCase> = [];
  for (const item of readFixtureList(callOptions['tenantResolution'], 'callOptions.tenantResolution')) {
    const map = decodeWireObject(item, 'callOptions.tenantResolution[]');
    const call = decodeWireObject(map['call'], 'tenantResolution.call');
    tenantResolution.push(new TenantResolutionCase(
      readString(map['name'], 'tenantResolution.name'),
      optionalString(map['hostTenantId']),
      readFixtureBoolean(map['providerConfigured'], 'tenantResolution.providerConfigured'),
      optionalString(map['providerResult']),
      readString(call['mode'], 'tenantResolution.call.mode'),
      optionalString(call['value']),
      optionalString(map['expected']),
    ));
  }
  const timeoutAndCancel: Array<TimeoutAndCancelCase> = [];
  for (const item of readFixtureList(callOptions['timeoutAndCancel'], 'callOptions.timeoutAndCancel')) {
    const map = decodeWireObject(item, 'callOptions.timeoutAndCancel[]');
    timeoutAndCancel.push(new TimeoutAndCancelCase(
      readString(map['name'], 'timeoutAndCancel.name'),
      readString(map['mode'], 'timeoutAndCancel.mode'),
      readInt(map['timeoutMs'], 'timeoutAndCancel.timeoutMs'),
      optionalNumber(map['cancelAfterMs']),
      optionalString(map['cancelReason']),
      readString(map['expectedCode'], 'timeoutAndCancel.expectedCode'),
      readInt(map['expectedCalls'], 'timeoutAndCancel.expectedCalls'),
    ));
  }
  return new CallOptionsVectors(timeoutValidation, tenantResolution, timeoutAndCancel);
}

/** Cancel-aware fake client for timeout/cancel/backoff vectors. */
export class CancelAwareHttpClient implements TkwfHttpClient {
  readonly backoff: boolean;
  calls: number = 0;

  constructor(backoff: boolean) {
    this.backoff = backoff;
  }

  send(
    _request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    this.calls++;
    if (this.backoff) {
      return Promise.resolve(new TkwfHttpResponse(503, {}, '{}'));
    }
    return new Promise<TkwfHttpResponse>((_resolve, reject) => {
      if (cancelToken !== null) {
        cancelToken.onCancel(() => {
          reject(cancellationError(cancelToken));
        });
      }
    });
  }

  async close(): Promise<void> {
    // nothing to release
  }
}

export class HostCallOptionsCase {
  readonly name: string;
  readonly entry: string;
  readonly transport: string;
  readonly timeoutMs: number | null;
  readonly preCancelled: boolean;
  readonly tenantMode: string | null;
  readonly tenantValue: string | null;
  readonly hostTenantId: string | null;
  readonly cryptoDelayMs: number | null;
  readonly expectedOutcome: string;
  readonly expectedCode: string | null;
  readonly expectedRequests: number | null;
  readonly expectedObservedTenantId: string | null;
  readonly expectedProgressPhases: Array<string> | null;

  constructor(
    name: string,
    entry: string,
    transport: string,
    timeoutMs: number | null,
    preCancelled: boolean,
    tenantMode: string | null,
    tenantValue: string | null,
    hostTenantId: string | null,
    cryptoDelayMs: number | null,
    expectedOutcome: string,
    expectedCode: string | null,
    expectedRequests: number | null,
    expectedObservedTenantId: string | null,
    expectedProgressPhases: Array<string> | null,
  ) {
    this.name = name;
    this.entry = entry;
    this.transport = transport;
    this.timeoutMs = timeoutMs;
    this.preCancelled = preCancelled;
    this.tenantMode = tenantMode;
    this.tenantValue = tenantValue;
    this.hostTenantId = hostTenantId;
    this.cryptoDelayMs = cryptoDelayMs;
    this.expectedOutcome = expectedOutcome;
    this.expectedCode = expectedCode;
    this.expectedRequests = expectedRequests;
    this.expectedObservedTenantId = expectedObservedTenantId;
    this.expectedProgressPhases = expectedProgressPhases;
  }
}

export function parseHostCallOptionsCases(root: WireObject): Array<HostCallOptionsCase> {
  const rawSection = root['hostCallOptions'];
  if (rawSection === null || rawSection === undefined) {
    return [];
  }
  const section = decodeWireObject(rawSection, 'hostCallOptions');
  const cases: Array<HostCallOptionsCase> = [];
  for (const item of readFixtureList(section['cases'], 'hostCallOptions.cases')) {
    const map = decodeWireObject(item, 'hostCallOptions.cases[]');
    const expected = decodeWireObject(map['expected'], 'hostCallOptions.expected');
    const rawPhases = expected['progressPhases'];
    const progressPhases: Array<string> | null = Array.isArray(rawPhases)
      ? stringArrayFrom(rawPhases, 'hostCallOptions.expected.progressPhases')
      : null;
    cases.push(new HostCallOptionsCase(
      readString(map['name'], 'hostCallOptions.name'),
      readString(map['entry'], 'hostCallOptions.entry'),
      readString(map['transport'], 'hostCallOptions.transport'),
      optionalNumber(map['timeoutMs']),
      readFixtureBoolean(map['preCancelled'], 'hostCallOptions.preCancelled'),
      optionalString(map['tenantMode']),
      optionalString(map['tenantValue']),
      optionalString(map['hostTenantId']),
      optionalNumber(map['cryptoDelayMs']),
      readString(expected['outcome'], 'hostCallOptions.expected.outcome'),
      optionalString(expected['code']),
      optionalNumber(expected['requests']),
      optionalString(expected['observedTenantId']),
      progressPhases,
    ));
  }
  return cases;
}

export class HostCallOptionsHttpClient implements TkwfHttpClient {
  readonly mode: string;
  sentCount: number = 0;
  seenTenant: string | null = null;
  private secureStep: number = 0;

  constructor(mode: string) {
    this.mode = mode;
  }

  async send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    this.sentCount++;
    const keys = Object.keys(request.headers);
    for (const key of keys) {
      if (key.toLowerCase() === 'x-tenant-id') {
        this.seenTenant = request.headers[key];
      }
    }
    if (this.mode === 'hang') {
      return new Promise<TkwfHttpResponse>((_resolve, reject) => {
        if (cancelToken !== null) {
          cancelToken.onCancel(() => {
            reject(cancellationError(cancelToken));
          });
        }
      });
    }
    if (this.mode === 'secure') {
      this.secureStep++;
      if (this.secureStep === 1) {
        return new TkwfHttpResponse(
          200,
          { 'content-type': 'application/json' },
          '{"data":{"requestChallenge":{"challengeToken":"Y3Q=","salt":"00112233445566778899aabbccddeeff","iterations":1000}}}',
        );
      }
      return new TkwfHttpResponse(
        200,
        { 'content-type': 'application/json' },
        '{"data":{"loginByContext":{"success":true,"sessionKey":"sk","userName":"fixture"}}}',
      );
    }
    if (this.mode === 'register') {
      return new TkwfHttpResponse(
        200,
        { 'content-type': 'application/json' },
        '{"data":{"registerSecure":{"success":true}}}',
      );
    }
    return new TkwfHttpResponse(
      200,
      { 'content-type': 'application/json' },
      '{"data":{"loginByPassword":{"success":true,"sessionKey":"sk","userName":"fixture"}}}',
    );
  }

  async close(): Promise<void> {
    // nothing to release
  }
}

export function newFixtureError(): DomainClientError {
  return new DomainClientError('unreachable', TkwfErrorCodes.unknown);
}
