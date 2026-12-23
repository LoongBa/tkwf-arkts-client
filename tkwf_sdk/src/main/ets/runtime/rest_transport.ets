import { util } from '@kit.ArkTS';
import { BaseHttpTransport, headerValue } from './base_http_transport';
import { TkwfCancelToken } from './cancel';
import { DomainClientError, TkwfErrorCodes } from './error';
import { parseRpcEventEnvelope, RpcEventData } from './events';
import { parseJsonText, stringifyJson, WireObject } from './json_decode';
import {
  TkwfHeaders,
  TkwfHttpRequest,
  TkwfRequestContext,
  TkwfTransportOptions,
} from './transport';
import { TkwfOperationKind, TkwfRequest } from './types';

/** v4.10.188 (C-1): REST binding metadata (IR operations[].rest.bindings). */
export interface TkwfRestBinding {
  name: string;
  source: string;
  wireName: string;
  isBodyWrapper: boolean;
}

/** v4.10.188 (C-1): REST operation metadata (IR operations[].rest / manifest restOperations). */
export interface TkwfRestOperationMeta {
  method: string;
  route: string;
  moduleKey: string;
  moduleDefaultPrefix: string;
  subDomain?: string;
  subDomainRoutePrefix?: string;
  bindings: Array<TkwfRestBinding>;
}

/** v4.10.188 (C-1b): prefix drift diagnostics mode (default Warn). */
export enum TkwfRestPrefixDiagnosticsMode {
  Off = 'off',
  Warn = 'warn',
  Strict = 'strict',
}

/** v4.10.188 (C-1b): single prefix drift item (four-end identical shape). */
export class TkwfRestPrefixDrift {
  readonly kind: string;
  readonly scope: string | null;
  readonly moduleKey: string | null;
  readonly clientValue: string;
  readonly serverValue: string | null;

  constructor(
    kind: string,
    scope: string | null,
    moduleKey: string | null,
    clientValue: string,
    serverValue: string | null,
  ) {
    this.kind = kind;
    this.scope = scope;
    this.moduleKey = moduleKey;
    this.clientValue = clientValue;
    this.serverValue = serverValue;
  }

  toJson(): WireObject {
    const out: WireObject = {};
    out['kind'] = this.kind;
    out['scope'] = this.scope;
    out['moduleKey'] = this.moduleKey;
    out['clientValue'] = this.clientValue;
    out['serverValue'] = this.serverValue;
    return out;
  }
}

/** v4.10.188 (C-1b): runtime routing manifest (GET /_tk/rest-routing). */
export class TkwfRestRoutingManifest {
  readonly restBasePath: string;
  readonly extensionRestBasePath: string;
  readonly modules: Record<string, string>;

  constructor(
    restBasePath: string,
    extensionRestBasePath: string,
    modules: Record<string, string>,
  ) {
    this.restBasePath = restBasePath;
    this.extensionRestBasePath = extensionRestBasePath;
    this.modules = modules;
  }

  static tryParse(raw: Object | null): TkwfRestRoutingManifest | null {
    if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
      return null;
    }
    const rec = raw as Record<string, Object | null>;
    const restBase = rec['restBasePath'];
    const extensionBase = rec['extensionRestBasePath'];
    const modulesRaw = rec['modules'];
    if (typeof restBase !== 'string') {
      return null;
    }
    if (extensionBase !== undefined && extensionBase !== null && typeof extensionBase !== 'string') {
      return null;
    }
    if (modulesRaw === null || modulesRaw === undefined || typeof modulesRaw !== 'object' || Array.isArray(modulesRaw)) {
      return null;
    }
    const modulesObj = modulesRaw as Record<string, Object | null>;
    const modules: Record<string, string> = {};
    const keys = Object.keys(modulesObj);
    for (const key of keys) {
      const value = modulesObj[key];
      if (typeof value !== 'string') {
        return null;
      }
      modules[key] = value;
    }
    return new TkwfRestRoutingManifest(
      restBase,
      extensionBase === undefined || extensionBase === null ? restBase : extensionBase as string,
      modules,
    );
  }
}

function normalizeSegment(value: string | null | undefined): string {
  if (value === null || value === undefined) {
    return '';
  }
  let s = value.trim();
  while (s.startsWith('/')) {
    s = s.substring(1);
  }
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

function hasOwnString(map: Record<string, string> | null | undefined, key: string): boolean {
  if (map === null || map === undefined) {
    return false;
  }
  return Object.keys(map).indexOf(key) >= 0;
}

function hasOwnWire(map: WireObject | null | undefined, key: string): boolean {
  if (map === null || map === undefined) {
    return false;
  }
  return Object.keys(map).indexOf(key) >= 0;
}

function asciiCompare(a: string, b: string): number {
  return a < b ? -1 : (a > b ? 1 : 0);
}

/**
 * v4.10.188 (C-1b): four-end identical prefix drift comparator.
 */
export function diffRestRouting(
  manifest: TkwfRestRoutingManifest,
  pathPrefix: string | null,
  restModulePrefixes: Record<string, string> | null,
  operations: Record<string, TkwfRestOperationMeta>,
): Array<TkwfRestPrefixDrift> {
  const fields = Object.keys(operations);
  fields.sort(asciiCompare);
  const drifts: Array<TkwfRestPrefixDrift> = [];
  const clientBase = normalizeSegment(pathPrefix);

  const scopes: Array<string> = ['default', 'extension'];
  for (const scope of scopes) {
    let relevant = 0;
    for (const field of fields) {
      const moduleKey = operations[field].moduleKey;
      const opScope = moduleKey.length > 0 ? 'extension' : 'default';
      if (opScope === scope) {
        relevant++;
      }
    }
    if (relevant === 0) {
      continue;
    }
    const serverBase = normalizeSegment(
      scope === 'extension' ? manifest.extensionRestBasePath : manifest.restBasePath,
    );
    if (clientBase !== serverBase) {
      drifts.push(new TkwfRestPrefixDrift('basePath', scope, null, clientBase, serverBase));
    }
  }

  const moduleDefaults: Record<string, string> = {};
  for (const field of fields) {
    const meta = operations[field];
    const key = meta.moduleKey;
    if (key.length > 0 && !hasOwnString(moduleDefaults, key)) {
      moduleDefaults[key] = meta.moduleDefaultPrefix;
    }
  }
  const moduleKeys = Object.keys(moduleDefaults);
  moduleKeys.sort(asciiCompare);
  for (const key of moduleKeys) {
    const clientRaw = hasOwnString(restModulePrefixes, key)
      ? (restModulePrefixes as Record<string, string>)[key]
      : moduleDefaults[key];
    const clientPrefix = normalizeSegment(clientRaw);
    const hasServer = hasOwnString(manifest.modules, key);
    const serverPrefix = hasServer ? normalizeSegment(manifest.modules[key]) : null;
    if (clientPrefix !== serverPrefix) {
      drifts.push(new TkwfRestPrefixDrift('modulePrefix', null, key, clientPrefix, serverPrefix));
    }
  }

  drifts.sort((a: TkwfRestPrefixDrift, b: TkwfRestPrefixDrift): number => {
    const rankA = a.kind === 'basePath' ? 0 : 1;
    const rankB = b.kind === 'basePath' ? 0 : 1;
    if (rankA !== rankB) {
      return rankA - rankB;
    }
    const scopeCmp = asciiCompare(a.scope ?? '', b.scope ?? '');
    if (scopeCmp !== 0) {
      return scopeCmp;
    }
    return asciiCompare(a.moduleKey ?? '', b.moduleKey ?? '');
  });
  return drifts;
}

/** v4.10.188 (C-1): REST transport options (ArkTS mutable-field idiom). */
export class TkwfRestTransportOptions extends TkwfTransportOptions {
  pathPrefix: string = '/api';
  urlMap: Record<string, string> | null = null;
  restOperations: Record<string, TkwfRestOperationMeta> | null = null;
  restModulePrefixes: Record<string, string> | null = null;
  restPrefixDiagnostics: TkwfRestPrefixDiagnosticsMode = TkwfRestPrefixDiagnosticsMode.Warn;
  restPrefixManifestPath: string = '/_tk/rest-routing';
  onRestPrefixDrift: ((drifts: Array<TkwfRestPrefixDrift>) => void) | null = null;

  constructor(url: string) {
    super(url);
    const root = url.replace(/\/+$/, '');
    if (!/^https?:\/\/[^/?#\s]+$/i.test(root)) {
      throw new DomainClientError(
        'Invalid REST endpoint URL "' + url + '": expected absolute http(s) host root URL (no path); use pathPrefix for path prefixes.',
        TkwfErrorCodes.invalidArgument,
      );
    }
  }
}

function restArgError(field: string, detail: string): DomainClientError {
  return new DomainClientError(
    'REST operation "' + field + '": ' + detail,
    TkwfErrorCodes.invalidArgument,
  );
}

function normalizeRestSource(raw: string, field: string): string {
  switch (raw.trim().toLowerCase()) {
    case 'route':
      return 'Route';
    case 'query':
      return 'Query';
    case 'body':
      return 'Body';
    case 'none':
      return 'None';
    default:
      throw restArgError(field, 'unsupported REST binding source "' + raw + '".');
  }
}

function scalarWireString(value: Object | null | undefined, field: string, label: string): string {
  if (typeof value === 'string') {
    return value;
  }
  if (typeof value === 'boolean') {
    return value ? 'true' : 'false';
  }
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) {
      throw restArgError(field, label + ' must be a finite scalar value.');
    }
    return value.toString();
  }
  if (typeof value === 'bigint') {
    return value.toString();
  }
  throw restArgError(field, label + ' must be a scalar value.');
}

function substituteRestRoute(
  template: string,
  routeValues: WireObject,
  field: string,
): string {
  if (template.indexOf('{') < 0) {
    return template;
  }
  let out = '';
  let i = 0;
  while (i < template.length) {
    const open = template.indexOf('{', i);
    if (open < 0) {
      out += template.substring(i);
      break;
    }
    const close = template.indexOf('}', open + 1);
    if (close < 0) {
      out += template.substring(i);
      break;
    }
    out += template.substring(i, open);
    let token = template.substring(open + 1, close).trim();
    if (token.startsWith('*')) {
      token = token.substring(1).trimStart();
    }
    const colon = token.indexOf(':');
    const question = token.indexOf('?');
    const equals = token.indexOf('=');
    let end = -1;
    const candidates: Array<number> = [colon, question, equals];
    for (const idx of candidates) {
      if (idx >= 0 && (end < 0 || idx < end)) {
        end = idx;
      }
    }
    const name = (end >= 0 ? token.substring(0, end) : token).trim();
    if (name.length === 0) {
      out += template.substring(open, close + 1);
      i = close + 1;
      continue;
    }
    if (!hasOwnWire(routeValues, name) || routeValues[name] === null || routeValues[name] === undefined) {
      throw restArgError(
        field,
        'route placeholder "{' + token + '}" is missing a route value for parameter "' + name + '".',
      );
    }
    const scalar = scalarWireString(
      routeValues[name],
      field,
      'route placeholder "{' + token + '}" parameter "' + name + '"',
    );
    out += encodeURIComponent(scalar);
    i = close + 1;
  }
  return out;
}

function appendRestQuery(
  path: string,
  queryKeys: Array<string>,
  queryValues: Array<Object | null | undefined>,
  field: string,
): string {
  let out = path;
  const separator = path.indexOf('?') >= 0 ? '&' : '?';
  let first = true;
  for (let i = 0; i < queryKeys.length; i++) {
    const value = queryValues[i];
    if (value === null || value === undefined) {
      continue;
    }
    const scalar = scalarWireString(value, field, 'query parameter "' + queryKeys[i] + '"');
    out += (first ? separator : '&') + queryKeys[i] + '=' + encodeURIComponent(scalar);
    first = false;
  }
  return out;
}

function stripContentType(headers: TkwfHeaders): TkwfHeaders {
  const out: TkwfHeaders = {};
  const keys = Object.keys(headers);
  for (const key of keys) {
    if (key.toLowerCase() !== 'content-type') {
      out[key] = headers[key];
    }
  }
  return out;
}

/**
 * REST transport (v4.10.188 / C-1): authoritative IR `restOperations` execution.
 * Returns flat DTO results (`isRawResult() === true`) and supports prefix drift diagnostics.
 */
export class RestTransport extends BaseHttpTransport {
  private readonly restOptions: TkwfRestTransportOptions;
  private manifestTask: Promise<TkwfRestRoutingManifest | null> | null = null;

  constructor(options: TkwfRestTransportOptions) {
    super(options);
    this.restOptions = options;
    // v4.10.188 (C-1 / code-review MINOR-1): validate mutable options after
    // callers assign fields (ArkTS idiom assigns fields after new Options(url)).
    const prefixes = options.restModulePrefixes;
    if (prefixes !== null) {
      const keys = Object.keys(prefixes);
      for (const key of keys) {
        if (key.trim().length === 0) {
          throw new DomainClientError(
            'RestTransport restModulePrefixes contains an empty module key.',
            TkwfErrorCodes.invalidArgument,
          );
        }
        if (key !== key.trim()) {
          throw new DomainClientError(
            'RestTransport restModulePrefixes module key "' + key + '" must not have leading or trailing whitespace.',
            TkwfErrorCodes.invalidArgument,
          );
        }
        if (typeof prefixes[key] !== 'string') {
          throw new DomainClientError(
            'RestTransport restModulePrefixes value for module key "' + key + '" must be a string.',
            TkwfErrorCodes.invalidArgument,
          );
        }
      }
    }
  }

  isRawResult(): boolean {
    return true;
  }

  async execute(request: TkwfRequest): Promise<WireObject> {
    const field = request.field;
    const variables = request.variables;
    const meta = this.lookupMeta(field);
    let headers = this.authHeaders(request.sessionKey, request.bearerToken);
    let method = '';
    let url = '';
    let body: string | null = null;

    if (meta !== null) {
      const upperMethod = meta.method.trim().toUpperCase();
      if (
        upperMethod !== 'GET' &&
        upperMethod !== 'POST' &&
        upperMethod !== 'PUT' &&
        upperMethod !== 'PATCH' &&
        upperMethod !== 'DELETE'
      ) {
        throw restArgError(field, 'unsupported REST method "' + meta.method + '".');
      }
      method = upperMethod;
      if (meta.route.trim().length === 0) {
        throw restArgError(field, 'rest metadata route must be non-empty.');
      }
      const routeValues: WireObject = {};
      const queryKeys: Array<string> = [];
      const queryValues: Array<Object | null | undefined> = [];
      const bodyBindings: Array<TkwfRestBinding> = [];
      for (const binding of meta.bindings) {
        if (typeof binding.isBodyWrapper !== 'boolean') {
          throw restArgError(field, 'rest binding isBodyWrapper must be a boolean.');
        }
        const source = normalizeRestSource(binding.source, field);
        const wireKey = binding.wireName.length > 0 ? binding.wireName : binding.name;
        const value: Object | null | undefined =
          hasOwnWire(variables, binding.name) ? variables![binding.name] : undefined;
        if (source === 'Route') {
          routeValues[wireKey] = value === undefined ? null : value;
        } else if (source === 'Query') {
          queryKeys.push(wireKey);
          queryValues.push(value);
        } else if (source === 'Body') {
          bodyBindings.push(binding);
        }
      }
      let wrapperMode = false;
      for (const binding of bodyBindings) {
        if (binding.isBodyWrapper) {
          wrapperMode = true;
        }
      }
      if (wrapperMode) {
        for (const binding of bodyBindings) {
          if (!binding.isBodyWrapper) {
            throw restArgError(field, 'mixed IsBodyWrapper and plain Body bindings.');
          }
        }
      } else if (bodyBindings.length > 1) {
        throw restArgError(field, 'multiple Body bindings are not supported.');
      }

      const explicitPath = hasOwnString(this.restOptions.urlMap, field)
        ? (this.restOptions.urlMap as Record<string, string>)[field]
        : null;
      let path: string;
      if (explicitPath !== null) {
        path = substituteRestRoute(explicitPath, routeValues, field);
      } else {
        let modulePrefix = meta.moduleDefaultPrefix;
        if (hasOwnString(this.restOptions.restModulePrefixes, meta.moduleKey)) {
          modulePrefix = (this.restOptions.restModulePrefixes as Record<string, string>)[meta.moduleKey];
        }
        const substituted = substituteRestRoute(meta.route, routeValues, field);
        let subDomain = '';
        if (meta.subDomain !== undefined && meta.subDomain.length > 0) {
          subDomain = meta.subDomainRoutePrefix !== undefined && meta.subDomainRoutePrefix.length > 0
            ? meta.subDomainRoutePrefix.replace(/^\/+/, '')
            : meta.subDomain;
        }
        const segments: Array<string> = [
          normalizeSegment(this.restOptions.pathPrefix),
          normalizeSegment(modulePrefix),
          normalizeSegment(subDomain),
          substituted.replace(/^\/+/, ''),
        ];
        const nonEmpty: Array<string> = [];
        for (const segment of segments) {
          if (segment.length > 0) {
            nonEmpty.push(segment);
          }
        }
        path = nonEmpty.length > 0 ? '/' + nonEmpty.join('/') : '/';
      }
      path = appendRestQuery(path, queryKeys, queryValues, field);

      let bodyValue: Object | null | undefined = undefined;
      let hasBody = false;
      if (wrapperMode) {
        const wrapper: WireObject = {};
        for (const binding of bodyBindings) {
          const key = binding.wireName.length > 0 ? binding.wireName : binding.name;
          const value: Object | null | undefined =
            hasOwnWire(variables, binding.name) ? variables![binding.name] : null;
          wrapper[key] = value === undefined ? null : value;
        }
        bodyValue = wrapper;
        hasBody = true;
      } else if (bodyBindings.length === 1) {
        bodyValue = hasOwnWire(variables, bodyBindings[0].name)
          ? variables![bodyBindings[0].name]
          : null;
        hasBody = bodyValue !== null && bodyValue !== undefined;
      }
      if ((method === 'GET' || method === 'HEAD') && hasBody) {
        throw restArgError(field, 'method ' + method + ' cannot carry a JSON body.');
      }
      if (hasBody) {
        body = this.encodeJson(bodyValue, field);
        headers['Content-Type'] = 'application/json';
      } else {
        headers = stripContentType(headers);
      }
      url = this.baseUrl() + path;
      await this.checkPrefixDiagnostics(field, meta);
    } else {
      const explicitPath = hasOwnString(this.restOptions.urlMap, field)
        ? (this.restOptions.urlMap as Record<string, string>)[field]
        : null;
      if (explicitPath === null) {
        throw new DomainClientError(
          'REST operation "' + field + '" has no rest metadata; regenerate contract and pass restOperations (or provide explicit restUrlMap override).',
          TkwfErrorCodes.invalidArgument,
        );
      }
      if (request.kind === TkwfOperationKind.Query) {
        method = 'GET';
        const merged: WireObject = {};
        if (variables !== null) {
          const varKeys = Object.keys(variables);
          for (const key of varKeys) {
            merged[key] = variables[key];
          }
        }
        if (request.selection !== null && request.selection.length > 0) {
          merged['fields'] = selectionToFields(request.selection);
        }
        const queryKeys = Object.keys(merged);
        const queryValues: Array<Object | null | undefined> = [];
        for (const key of queryKeys) {
          queryValues.push(merged[key]);
        }
        url = this.baseUrl() + appendRestQuery(explicitPath, queryKeys, queryValues, field);
        headers = stripContentType(headers);
      } else {
        method = 'POST';
        body = this.encodeJson(variables === null ? ({} as WireObject) : variables, field);
        headers['Content-Type'] = 'application/json';
        url = this.baseUrl() + explicitPath;
      }
    }

    const ctx = new TkwfRequestContext(
      field,
      request.kind,
      variables,
      request.variableTypes,
      request.cancelToken,
      new Date().toISOString(),
      request.idempotencyKey,
    );
    return this.executeHttp(
      new TkwfHttpRequest(url, method, headers, body),
      ctx,
      request,
    );
  }

  protected parseResponse(json: Object | null, status: number): WireObject {
    if (json === null || typeof json !== 'object' || Array.isArray(json)) {
      throw new DomainClientError(
        'Malformed REST response (expected JSON object).',
        TkwfErrorCodes.invalidArgument,
        { httpStatus: status },
      );
    }
    return json as WireObject;
  }

  protected extractEvents(
    json: Object | null,
    headers: TkwfHeaders,
  ): Array<RpcEventData> | null {
    const raw = headerValue(headers, 'X-TKWF-Events');
    if (raw === null || raw.length === 0) {
      return null;
    }
    try {
      const base64 = raw.replace(/-/g, '+').replace(/_/g, '/');
      let padded = base64;
      while (padded.length % 4 !== 0) {
        padded += '=';
      }
      const bytes = new util.Base64Helper().decodeSync(padded, util.Type.BASIC);
      const text = new util.TextDecoder().decodeToString(bytes);
      const root = parseJsonText(text);
      const parsed = parseRpcEventEnvelope(root);
      return parsed.length === 0 ? null : parsed;
    } catch (err) {
      return null;
    }
  }

  async executeRawGraphQL(query: string, request: TkwfRequest): Promise<WireObject> {
    throw new DomainClientError(
      'QueryBuilder is GraphQL-only; REST transport does not support executeRawGraphQL.',
      TkwfErrorCodes.invalidArgument,
    );
  }

  private lookupMeta(field: string): TkwfRestOperationMeta | null {
    const ops = this.restOptions.restOperations;
    if (ops === null) {
      return null;
    }
    if (Object.keys(ops).indexOf(field) < 0) {
      return null;
    }
    const meta = ops[field];
    if (meta === null || meta === undefined) {
      return null;
    }
    return meta;
  }

  private baseUrl(): string {
    return this.restOptions.url.replace(/\/+$/, '');
  }

  private encodeJson(value: Object | null | undefined, field: string): string {
    try {
      if (value === null || value === undefined) {
        return 'null';
      }
      // Single Body values (DTO object / List array / enum scalar) serialize as-is,
      // matching TS JSON.stringify / Dart jsonEncode / C# typed JsonTypeInfo.
      return stringifyJson(value as Object);
    } catch (err) {
      throw restArgError(
        field,
        'request body is not JSON-serializable (' + (err instanceof Error ? err.message : String(err)) + ').',
      );
    }
  }

  private async checkPrefixDiagnostics(
    field: string,
    meta: TkwfRestOperationMeta | null,
  ): Promise<void> {
    const mode = this.restOptions.restPrefixDiagnostics;
    if (mode === TkwfRestPrefixDiagnosticsMode.Off) {
      return;
    }
    if (this.manifestTask === null) {
      this.manifestTask = this.fetchRoutingManifest();
    }
    const manifest = await this.manifestTask;
    if (manifest === null) {
      if (mode === TkwfRestPrefixDiagnosticsMode.Strict) {
        throw new DomainClientError(
          'REST routing manifest is unavailable at "' + this.restOptions.restPrefixManifestPath + '" (strict prefix diagnostics).',
          TkwfErrorCodes.invalidArgument,
        );
      }
      return;
    }
    const synthetic: TkwfRestOperationMeta = meta === null
      ? {
        method: 'POST',
        route: '',
        moduleKey: '',
        moduleDefaultPrefix: '',
        bindings: [],
      }
      : meta;
    const ops: Record<string, TkwfRestOperationMeta> = {};
    ops[field] = synthetic;
    const drifts = diffRestRouting(
      manifest,
      this.restOptions.pathPrefix,
      this.restOptions.restModulePrefixes,
      ops,
    );
    if (drifts.length === 0) {
      return;
    }
    const parts: Array<string> = [];
    for (const d of drifts) {
      if (d.kind === 'basePath') {
        parts.push("basePath[" + (d.scope ?? '') + "]: client='" + d.clientValue + "' server='" + (d.serverValue ?? '') + "'");
      } else {
        parts.push("modulePrefix[" + (d.moduleKey ?? '') + "]: client='" + d.clientValue + "' server='" + (d.serverValue ?? '<missing>') + "'");
      }
    }
    const detail = parts.join('; ') +
      ' — check TKWF:Api:RestBasePath / TKWF:Api:Modules:{Key}:Prefix and client restModulePrefixes/restPathPrefix.';
    if (mode === TkwfRestPrefixDiagnosticsMode.Strict) {
      throw new DomainClientError(
        'REST prefix drift detected before request: ' + detail,
        TkwfErrorCodes.invalidArgument,
      );
    }
    console.warn('[tkwf] REST prefix drift (operation "' + field + '"): ' + detail);
    try {
      const handler = this.restOptions.onRestPrefixDrift;
      if (handler !== null) {
        handler(drifts);
      }
    } catch (err) {
      // Diagnostic callback failures are isolated.
    }
  }

  private async fetchRoutingManifest(): Promise<TkwfRestRoutingManifest | null> {
    const path = this.restOptions.restPrefixManifestPath.startsWith('/')
      ? this.restOptions.restPrefixManifestPath
      : '/' + this.restOptions.restPrefixManifestPath;
    const token = new TkwfCancelToken();
    const timer = setTimeout(() => {
      token.cancel('tkwf:manifest-timeout');
    }, 3000);
    try {
      const headers: TkwfHeaders = { 'Accept': 'application/json' };
      const req = new TkwfHttpRequest(this.baseUrl() + path, 'GET', headers, null);
      const response = await this.client.send(req, token);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      return TkwfRestRoutingManifest.tryParse(parseJsonText(response.body));
    } catch (err) {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }
}

function selectionToFields(selection: string): string {
  const cleaned = selection.replace(/[{}]/g, '').replace(/,/g, ' ');
  const parts = cleaned.split(/\s+/);
  const out: Array<string> = [];
  for (const part of parts) {
    if (part.length > 0) {
      out.push(part);
    }
  }
  return out.join(',');
}
