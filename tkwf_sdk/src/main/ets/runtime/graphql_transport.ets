import { BaseHttpTransport } from './base_http_transport';
import { DomainClientError, TkwfErrorCodes, TkwfToErrorCodeInput, toErrorCode } from './error';
import { parseRpcEventEnvelope, RpcEventData } from './events';
import { WireObject, stringifyJson } from './json_decode';
import {
  TkwfHeaders,
  TkwfHttpRequest,
  TkwfRequestContext,
  TkwfTransportOptions,
} from './transport';
import { TkwfOperationKind, TkwfRequest } from './types';

/**
 * GraphQL transport: builds the GraphQL document from a TkwfRequest and
 * delegates the HTTP lifecycle to BaseHttpTransport. Returns the full JSON
 * response body (`{data, errors?, extensions?}`); generated services extract
 * `data[field]`. GraphQL `errors` are mapped to DomainClientError and are
 * never retried as HTTP failures.
 */
export class GraphQLTransport extends BaseHttpTransport {
  constructor(options: TkwfTransportOptions) {
    super(options);
  }

  async execute(request: TkwfRequest): Promise<WireObject> {
    const variables = request.variables;
    let varDecl = '';
    let varPass = '';
    if (variables !== null) {
      const names = Object.keys(variables);
      if (names.length > 0) {
        const decls: Array<string> = [];
        const passes: Array<string> = [];
        for (const name of names) {
          const type = resolveVariableType(name, variables[name], request.variableTypes);
          decls.push('$' + name + ': ' + type);
          passes.push(name + ': $' + name);
        }
        varDecl = '(' + decls.join(', ') + ')';
        varPass = '(' + passes.join(', ') + ')';
      }
    }
    const selection = request.selection;
    const sel = selection !== null && selection.length > 0
      ? ' { ' + selection + ' }'
      : '';
    const document =
      kindName(request.kind) + varDecl + ' { ' + request.field + varPass + sel + ' }';

    const headers = this.authHeaders(request.sessionKey, request.bearerToken);
    const payload: WireObject = { 'query': document };
    if (variables !== null) {
      payload['variables'] = variables;
    }
    // Route every request body through stringifyJson so BigInt support lives
    // in exactly one place (the global JSON.stringify may reject bigint in
    // nested Record values on some runtimes).
    const body = stringifyJson(payload);
    const ctx = new TkwfRequestContext(
      request.field,
      request.kind,
      variables,
      request.variableTypes,
      request.cancelToken,
      new Date().toISOString(),
      request.idempotencyKey,
    );
    return this.executeHttp(
      new TkwfHttpRequest(this.options.url, 'POST', headers, body),
      ctx,
      request,
    );
  }

  protected parseResponse(json: Object | null, status: number): WireObject {
    if (json === null || typeof json !== 'object' || Array.isArray(json)) {
      throw new DomainClientError(
        'Malformed GraphQL response',
        TkwfErrorCodes.invalidArgument,
        { httpStatus: status },
      );
    }
    const map = json as WireObject;
    const rawErrors = map['errors'];
    if (Array.isArray(rawErrors)) {
      const errors = rawErrors as Array<Object | null>;
      if (errors.length > 0) {
        let message = 'GraphQL error';
        let translationKey: string | null = null;
        let messageArgs: Array<Object | null> | null = null;
        let traceId: string | null = null;
        const first = errors[0];
        if (first !== null && typeof first === 'object' && !Array.isArray(first)) {
          const firstObj = first as WireObject;
          const rawMessage = firstObj['message'];
          if (typeof rawMessage === 'string') {
            message = rawMessage;
          }
          const rawExt = firstObj['extensions'];
          if (
            rawExt !== null &&
            rawExt !== undefined &&
            typeof rawExt === 'object' &&
            !Array.isArray(rawExt)
          ) {
            const ext = rawExt as WireObject;
            const tk = ext['translationKey'];
            if (typeof tk === 'string' && tk.length > 0) {
              translationKey = tk;
            }
            const args = ext['messageArgs'];
            if (Array.isArray(args)) {
              messageArgs = args as Array<Object | null>;
            }
            const tid = ext['traceId'];
            if (typeof tid === 'string' && tid.length > 0) {
              traceId = tid;
            }
          }
        }
        const input: TkwfToErrorCodeInput = {
          status: status,
          graphqlErrors: errors,
        };
        const errCode = toErrorCode(input);
        throw new DomainClientError(message, errCode, {
          httpStatus: status,
          translationKey: translationKey,
          messageArgs: messageArgs,
          traceId: traceId,
          details: errors as Object,
        });
      }
    }
    return map;
  }

  protected extractEvents(
    json: Object | null,
    headers: TkwfHeaders,
  ): Array<RpcEventData> | null {
    if (json === null || typeof json !== 'object' || Array.isArray(json)) {
      return null;
    }
    const map = json as WireObject;
    const rawExtensions = map['extensions'];
    if (
      rawExtensions === null ||
      rawExtensions === undefined ||
      typeof rawExtensions !== 'object' ||
      Array.isArray(rawExtensions)
    ) {
      return null;
    }
    const tkwf = (rawExtensions as WireObject)['tkwf'];
    if (
      tkwf === null ||
      tkwf === undefined ||
      typeof tkwf !== 'object' ||
      Array.isArray(tkwf)
    ) {
      return null;
    }
    const events = (tkwf as WireObject)['events'];
    if (!Array.isArray(events)) {
      return null;
    }
    const list = events as Array<Object | null>;
    if (list.length === 0) {
      return null;
    }
    const wrapper: WireObject = {};
    wrapper['events'] = list as Object;
    const parsed = parseRpcEventEnvelope(wrapper);
    return parsed.length === 0 ? null : parsed;
  }
}

function kindName(kind: TkwfOperationKind): string {
  return kind === TkwfOperationKind.Mutation ? 'mutation' : 'query';
}

/**
 * Resolves one GraphQL variable declaration type. Explicit variableTypes
 * always win; without an explicit type only pure scalar values (and lists of
 * scalars) are inferred. Null and object shapes fail loud as INVALID_ARGUMENT
 * instead of guessing String!/JSON.
 */
export function resolveVariableType(
  name: string,
  value: Object | null | undefined,
  explicit: Record<string, string> | null,
): string {
  if (explicit !== null) {
    const configured = explicit[name];
    if (configured !== undefined && configured.trim().length > 0) {
      return configured.trim();
    }
  }
  if (value === null || value === undefined) {
    throw new DomainClientError(
      'Cannot infer GraphQL type for null variable "$' + name +
        '"; provide variableTypes.',
      TkwfErrorCodes.invalidArgument,
    );
  }
  if (typeof value === 'object' && !Array.isArray(value)) {
    throw new DomainClientError(
      'Cannot infer GraphQL type for object variable "$' + name +
        '"; provide variableTypes.',
      TkwfErrorCodes.invalidArgument,
    );
  }
  if (Array.isArray(value)) {
    const list = value as Array<Object | null>;
    for (const rawItem of list) {
      if (rawItem === null || rawItem === undefined) {
        throw new DomainClientError(
          'Cannot infer GraphQL type for list variable "$' + name +
            '" containing null entries; provide variableTypes.',
          TkwfErrorCodes.invalidArgument,
        );
      }
      if (Array.isArray(rawItem)) {
        throw new DomainClientError(
          'Cannot infer GraphQL type for nested list variable "$' + name +
            '"; provide variableTypes.',
          TkwfErrorCodes.invalidArgument,
        );
      }
      if (typeof rawItem === 'object') {
        throw new DomainClientError(
          'Cannot infer GraphQL type for list variable "$' + name +
            '" containing object entries; provide variableTypes.',
          TkwfErrorCodes.invalidArgument,
        );
      }
    }
  }
  return inferGraphQLType(value);
}

/**
 * Runtime fallback only: infers a GraphQL type for untyped scalars and lists
 * of scalars. Null, empty lists and unsupported shapes fail loud with
 * INVALID_ARGUMENT; callers must provide explicit `variableTypes` for them.
 */
export function inferGraphQLType(value: Object | null | undefined): string {
  if (value === null || value === undefined) {
    throw new DomainClientError(
      'Cannot infer GraphQL type for null or undefined; provide variableTypes.',
      TkwfErrorCodes.invalidArgument,
    );
  }
  if (typeof value === 'boolean') {
    return 'Boolean!';
  }
  if (typeof value === 'bigint') {
    return 'Long!';
  }
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) {
      throw new DomainClientError(
        'Cannot infer GraphQL type for non-finite number; provide variableTypes.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    return Number.isInteger(value) ? 'Int!' : 'Float!';
  }
  if (typeof value === 'string') {
    return 'String!';
  }
  if (Array.isArray(value)) {
    const list = value as Array<Object | null>;
    if (list.length === 0) {
      throw new DomainClientError(
        'Cannot infer GraphQL type for empty list; provide variableTypes.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    return '[' + inferGraphQLType(list[0]) + ']';
  }
  throw new DomainClientError(
    'Cannot infer GraphQL type for value; provide variableTypes.',
    TkwfErrorCodes.invalidArgument,
  );
}
