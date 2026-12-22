import { TkwfCancelToken } from './cancel';
import { TkwfContext } from './contracts';
import { DomainClientError, TkwfErrorCodes } from './error';
import { quoteGraphQLString, WireObject } from './json_decode';
import {
  GraphQLRawLiteral,
  invalidSortDirection,
  TkwfPageInfoData,
  TkwfPagedResponse,
} from './query_builder_types';
import { TkwfCallOptions } from './types';

class TkwfSortEntry {
  readonly field: string;
  readonly desc: boolean;

  constructor(field: string, desc: boolean) {
    this.field = field;
    this.desc = desc;
  }
}

function deepCopyValue(value: Object | null): Object | null {
  if (value === null) {
    return null;
  }
  if (value instanceof GraphQLRawLiteral) {
    return value;
  }
  if (Array.isArray(value)) {
    const source = value as Array<Object | null>;
    const out: Array<Object | null> = [];
    for (const item of source) {
      out.push(deepCopyValue(item));
    }
    return out;
  }
  if (typeof value === 'object') {
    return deepCopyMap(value as WireObject);
  }
  return value;
}

function deepCopyMap(source: WireObject): WireObject {
  const out: WireObject = {};
  const keys = Object.keys(source);
  for (const key of keys) {
    const value = source[key];
    out[key] = value === undefined ? null : deepCopyValue(value);
  }
  return out;
}

function clampPageSize(size: number): number {
  if (size < 1) {
    return 1;
  }
  return size > 100 ? 100 : size;
}

/**
 * Runtime base for generated `XxxQueryBuilder` classes.
 *
 * ArkTS has no extension methods, so the ArkTS emitter generates the typed
 * chain API directly on the subclass (`StoreRankingViewQueryBuilder.where(...)`
 * etc.) while this base keeps the technical state mutators, cursor rules and
 * GraphQL compilation identical to Dart/TS.
 *
 * Methods accept an optional `TkwfCallOptions` (explicit tenant/cancel/timeout)
 * instead of Dart's bare cancel token; ArkTS has no Zone for ambient tenant
 * overrides.
 */
export abstract class QueryBuilderBase<TEntity> {
  readonly context: TkwfContext;
  readonly resolverField: string;
  private readonly defaultFieldsValue: Array<string>;
  private readonly decode: (json: Object | null) => TEntity;

  private readonly filters: Array<WireObject> = [];
  private readonly sorts: Array<TkwfSortEntry> = [];
  private selectedFields: Array<string> = [];
  private pageIndex: number = 1;
  private currentPageSize: number = 100;
  private afterCursor: string | null = null;
  private latestCursor: string | null = null;
  private readonly cursorCache: Map<number, string> = new Map();

  constructor(
    context: TkwfContext,
    resolverField: string,
    defaultFields: Array<string>,
    decodeEntity: (json: Object | null) => TEntity,
  ) {
    this.context = context;
    this.resolverField = resolverField;
    this.defaultFieldsValue = defaultFields.slice();
    this.decode = decodeEntity;
  }

  get defaultFields(): Array<string> {
    return this.defaultFieldsValue.slice();
  }

  get pageNumber(): number {
    return this.pageIndex;
  }

  get pageSize(): number {
    return this.currentPageSize;
  }

  /** Creates a fresh instance of the concrete builder (same context). */
  abstract newInstance(): QueryBuilderBase<TEntity>;

  // ── Technical state mutators (called by generated typed API) ──

  addPredicateFilter(filter: WireObject): void {
    this.filters.push(filter);
    this.invalidateCursor();
  }

  setSort(field: string, desc: boolean = false): void {
    this.sorts.splice(0, this.sorts.length);
    this.sorts.push(new TkwfSortEntry(field, desc));
    this.invalidateCursor();
  }

  addSort(field: string, desc: boolean = false): void {
    this.sorts.push(new TkwfSortEntry(field, desc));
    this.invalidateCursor();
  }

  applyOrderByField(field: string, direction: string): void {
    this.setSort(field, this.parseDirection(direction));
  }

  applyThenByField(field: string, direction: string): void {
    this.addSort(field, this.parseDirection(direction));
  }

  private parseDirection(direction: string): boolean {
    const upper = direction.toUpperCase();
    if (upper === 'ASC') {
      return false;
    }
    if (upper === 'DESC') {
      return true;
    }
    throw invalidSortDirection(direction);
  }

  setSelectedFields(names: Array<string>): void {
    this.selectedFields = names.slice();
    this.invalidateCursor();
  }

  applyPage(page: number, pageSize: number = 20): void {
    const normalizedPage = page < 1 ? 1 : page;
    const normalizedPageSize = clampPageSize(pageSize);
    if (normalizedPage > 1) {
      const cursor = this.cursorCache.get(normalizedPage - 1);
      if (cursor === undefined || cursor.length === 0) {
        throw new DomainClientError(
          'page(' + normalizedPage.toString() + ') 缺少前序页游标：请按顺序调用 nextPage()/prevPage()，或改用 offset 分页（skip/take）随机跳页。',
          TkwfErrorCodes.invalidArgument,
        );
      }
      this.afterCursor = cursor;
    } else {
      this.afterCursor = null;
    }
    this.pageIndex = normalizedPage;
    this.currentPageSize = normalizedPageSize;
  }

  applyTake(count: number): void {
    this.currentPageSize = clampPageSize(count);
  }

  advancePage(pageSize: number | null = null): void {
    const cursor = this.latestCursor;
    if (cursor === null || cursor.length === 0) {
      throw new DomainClientError(
        'nextPage() 缺少上一页游标：请先成功执行当前页（executePage）并确认 pageInfo.endCursor 非空；若已无下一页请勿调用 nextPage()。',
        TkwfErrorCodes.invalidArgument,
      );
    }
    this.pageIndex++;
    if (pageSize !== null && pageSize !== 0) {
      this.currentPageSize = clampPageSize(pageSize);
    }
    this.afterCursor = cursor;
  }

  retreatPage(pageSize: number | null = null): void {
    if (this.pageIndex > 1) {
      this.pageIndex--;
    }
    if (pageSize !== null && pageSize !== 0) {
      this.currentPageSize = clampPageSize(pageSize);
    }
    const cursor = this.pageIndex > 0 ? this.cursorCache.get(this.pageIndex - 1) : undefined;
    this.afterCursor = cursor === undefined ? null : cursor;
  }

  // ── Execution ──

  async executeList(options: TkwfCallOptions | null = null): Promise<Array<TEntity>> {
    const result = await this.executeAsync(options);
    if (result === null) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response returned null for resolver field '" +
          this.resolverField + "' (expected { nodes: [...] }).",
      );
    }
    if (result === null || typeof result !== 'object' || Array.isArray(result)) {
      await this.failInvalid(
        "QueryBuilder: expected an object for resolver field '" + this.resolverField + "'.",
      );
    }
    const map = result as WireObject;
    const rawNodes = map['nodes'];
    if (!Array.isArray(rawNodes)) {
      await this.failInvalid(
        "QueryBuilder: expected 'nodes' array in GraphQL response for '" +
          this.resolverField + "'.",
      );
    }
    const nodes = rawNodes as Array<Object | null>;
    return this.runWithDispatch(
      (): Array<TEntity> => this.decodeNodes(nodes),
      "QueryBuilder: invalid entity in '" + this.resolverField + "'",
    );
  }

  async executePage(
    options: TkwfCallOptions | null = null,
  ): Promise<TkwfPagedResponse<TEntity>> {
    const raw = await this.executeAsync(options);
    if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response missing resolver field '" + this.resolverField + "'.",
      );
    }
    const map = raw as WireObject;
    const rawNodes = map['nodes'];
    let nodes: Array<TEntity> | null = null;
    if (rawNodes !== null && rawNodes !== undefined) {
      if (!Array.isArray(rawNodes)) {
        await this.failInvalid(
          "QueryBuilder: expected 'nodes' array in GraphQL response for '" +
            this.resolverField + "'.",
        );
      }
      const list = rawNodes as Array<Object | null>;
      nodes = await this.runWithDispatch(
        (): Array<TEntity> => this.decodeNodes(list),
        "QueryBuilder: invalid entity in '" + this.resolverField + "'",
      );
    }
    const rawTotal = map['totalCount'];
    if (typeof rawTotal !== 'number' || !Number.isFinite(rawTotal)) {
      await this.failInvalid(
        "QueryBuilder: expected numeric 'totalCount' in GraphQL response for '" +
          this.resolverField + "'.",
      );
    }
    let pageInfo: TkwfPageInfoData | null = null;
    const rawPageInfo = map['pageInfo'];
    if (rawPageInfo !== null && rawPageInfo !== undefined) {
      pageInfo = await this.runWithDispatch(
        (): TkwfPageInfoData => {
          if (typeof rawPageInfo !== 'object' || Array.isArray(rawPageInfo)) {
            throw new Error('pageInfo must be an object.');
          }
          return TkwfPageInfoData.fromJson(rawPageInfo);
        },
        "QueryBuilder: invalid 'pageInfo' in GraphQL response for '" +
          this.resolverField + "'",
      );
    }
    const total = typeof rawTotal === 'number' ? rawTotal : 0;
    const result = new TkwfPagedResponse<TEntity>(
      nodes,
      Math.trunc(total),
      this.pageIndex,
      this.currentPageSize,
      pageInfo,
    );
    this.cacheCursor(result);
    return result;
  }

  async executeCount(options: TkwfCallOptions | null = null): Promise<number> {
    const query = await this.compileWithDispatch((): string => this.compileGraphQLCountMode());
    const body = await this.context.executeRawGraphQL(query, options);
    const rawData = body['data'];
    if (
      rawData === null ||
      rawData === undefined ||
      typeof rawData !== 'object' ||
      Array.isArray(rawData)
    ) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response missing resolver field '" +
          this.resolverField + "'. Available fields: none.",
      );
    }
    const data = rawData as WireObject;
    const dataKeys = Object.keys(data);
    if (dataKeys.indexOf(this.resolverField) < 0) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response missing resolver field '" +
          this.resolverField + "'. Available fields: " + dataKeys.join(', ') + '.',
      );
    }
    const result = data[this.resolverField];
    if (result === null || typeof result !== 'object' || Array.isArray(result)) {
      await this.failInvalid(
        "QueryBuilder: expected an object for resolver field '" +
          this.resolverField + "' in count response.",
      );
    }
    const rawTotal = (result as WireObject)['totalCount'];
    if (typeof rawTotal !== 'number' || !Number.isFinite(rawTotal)) {
      await this.failInvalid(
        "QueryBuilder: expected numeric 'totalCount' in count response for '" +
          this.resolverField + "'.",
      );
    }
    const total = rawTotal as number;
    return Math.trunc(total);
  }

  /** Deep-copies builder state; the returned builder is independent. */
  cloneBuilder(): QueryBuilderBase<TEntity> {
    const cloned = this.newInstance();
    for (const filter of this.filters) {
      cloned.filters.push(deepCopyMap(filter));
    }
    for (const sort of this.sorts) {
      cloned.sorts.push(new TkwfSortEntry(sort.field, sort.desc));
    }
    cloned.selectedFields = this.selectedFields.slice();
    cloned.pageIndex = this.pageIndex;
    cloned.currentPageSize = this.currentPageSize;
    cloned.afterCursor = this.afterCursor;
    cloned.latestCursor = this.latestCursor;
    const cacheKeys = Array.from(this.cursorCache.keys());
    for (const key of cacheKeys) {
      const value = this.cursorCache.get(key);
      if (value !== undefined) {
        cloned.cursorCache.set(key, value);
      }
    }
    return cloned;
  }

  private decodeNodes(nodes: Array<Object | null>): Array<TEntity> {
    const out: Array<TEntity> = [];
    for (const node of nodes) {
      out.push(this.decodeEntity(node));
    }
    return out;
  }

  private decodeEntity(node: Object | null): TEntity {
    try {
      return this.decode(node);
    } catch (err) {
      if (err instanceof DomainClientError) {
        throw err;
      }
      const detail = err instanceof Error ? err.message : String(err);
      throw new DomainClientError(
        'Invalid "' + this.resolverField + '" entity: ' + detail,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
    }
  }

  // ── Internals ──

  private async failInvalid(message: string): Promise<never> {
    const error = new DomainClientError(message, TkwfErrorCodes.invalidArgument);
    await this.context.dispatchError(error);
    throw error;
  }

  private async runWithDispatch<T>(
    action: () => T,
    errorMessage: string,
  ): Promise<T> {
    try {
      return action();
    } catch (err) {
      if (err instanceof DomainClientError) {
        await this.context.dispatchError(err);
        throw err;
      }
      const detail = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        errorMessage + ': ' + detail,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.context.dispatchError(wrapped);
      throw wrapped;
    }
  }

  private async compileWithDispatch(compile: () => string): Promise<string> {
    try {
      return compile();
    } catch (err) {
      if (err instanceof DomainClientError) {
        await this.context.dispatchError(err);
        throw err;
      }
      const detail = err instanceof Error ? err.message : String(err);
      const wrapped = new DomainClientError(
        'QueryBuilder: ' + detail,
        TkwfErrorCodes.invalidArgument,
        { causeError: err instanceof Error ? err : null },
      );
      await this.context.dispatchError(wrapped);
      throw wrapped;
    }
  }

  private async executeAsync(
    options: TkwfCallOptions | null,
  ): Promise<Object | null> {
    const query = await this.compileWithDispatch((): string => this.compileGraphQL());
    const body = await this.context.executeRawGraphQL(query, options);
    const rawData = body['data'];
    if (
      rawData === null ||
      rawData === undefined ||
      typeof rawData !== 'object' ||
      Array.isArray(rawData)
    ) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response missing resolver field '" +
          this.resolverField + "'. Available fields: none.",
      );
    }
    const data = rawData as WireObject;
    const keys = Object.keys(data);
    if (keys.indexOf(this.resolverField) < 0) {
      await this.failInvalid(
        "QueryBuilder: GraphQL response missing resolver field '" +
          this.resolverField + "'. Available fields: " + keys.join(', ') + '.',
      );
    }
    const value = data[this.resolverField];
    return value === undefined ? null : value;
  }

  cacheCursor(result: TkwfPagedResponse<TEntity>): void {
    const info = result.pageInfo;
    const endCursor = info === null ? null : info.endCursor;
    if (endCursor !== null && endCursor.length > 0) {
      this.cursorCache.set(this.pageIndex, endCursor);
      this.latestCursor = endCursor;
      const keys = Array.from(this.cursorCache.keys());
      for (const key of keys) {
        if (key > this.pageIndex) {
          this.cursorCache.delete(key);
        }
      }
    } else {
      // Missing/empty endCursor: never cache, and clear forward cursor so
      // advancePage() fails loud instead of requesting a stale page.
      this.cursorCache.delete(this.pageIndex);
      this.latestCursor = null;
    }
  }

  invalidateCursor(): void {
    this.cursorCache.clear();
    this.afterCursor = null;
    this.latestCursor = null;
  }

  // ── GraphQL compilation ──

  buildWhereClause(): string {
    if (this.filters.length === 0) {
      return '';
    }
    const conditions: Array<string> = [];
    for (const filter of this.filters) {
      conditions.push(QueryBuilderBase.toHCWhereCondition(filter));
    }
    if (this.filters.length === 1) {
      return ' where: ' + conditions[0];
    }
    return ' where: { and: [' + conditions.join(', ') + '] }';
  }

  buildOrderClause(): string {
    if (this.sorts.length === 0) {
      return '';
    }
    const entries: Array<string> = [];
    for (const sort of this.sorts) {
      entries.push(sort.field + ': ' + (sort.desc ? 'DESC' : 'ASC'));
    }
    return ' order: { ' + entries.join(' ') + ' }';
  }

  static toHCWhereCondition(condition: WireObject): string {
    const parts: Array<string> = [];
    const keys = Object.keys(condition);
    for (const key of keys) {
      const value = condition[key];
      if (Array.isArray(value)) {
        const list = value as Array<Object | null>;
        const items: Array<string> = [];
        for (const item of list) {
          if (item instanceof GraphQLRawLiteral) {
            items.push(QueryBuilderBase.formatScalar(item));
          } else if (item !== null && typeof item === 'object' && !Array.isArray(item)) {
            items.push(QueryBuilderBase.toHCWhereCondition(item as WireObject));
          } else {
            items.push(QueryBuilderBase.formatScalar(item));
          }
        }
        parts.push(key + ': [' + items.join(', ') + ']');
      } else if (value instanceof GraphQLRawLiteral) {
        parts.push(key + ': ' + QueryBuilderBase.formatScalar(value));
      } else if (value !== null && value !== undefined &&
        typeof value === 'object' && !(value instanceof Date)) {
        parts.push(key + ': ' + QueryBuilderBase.toHCWhereCondition(value as WireObject));
      } else {
        parts.push(key + ': ' + QueryBuilderBase.formatScalar(value));
      }
    }
    return '{ ' + parts.join(', ') + ' }';
  }

  static formatScalar(value: Object | null | undefined): string {
    if (value === null || value === undefined) {
      return 'null';
    }
    if (value instanceof GraphQLRawLiteral) {
      // Re-validate on output as a depth check; an unknown `kind` fails loud
      // instead of falling through to `String(value)`.
      GraphQLRawLiteral.validate(value.kind, value.value);
      return value.value;
    }
    if (typeof value === 'string') {
      return quoteGraphQLString(value);
    }
    if (typeof value === 'boolean') {
      return value ? 'true' : 'false';
    }
    if (typeof value === 'number') {
      const isNegativeZero = value === 0 && (1 / value) === -Infinity;
      if (!Number.isFinite(value) || isNegativeZero) {
        throw new DomainClientError(
          'QueryBuilder: unsupported filter value ' + String(value) +
            '. NaN, Infinity, and -0 are not valid GraphQL values.',
          TkwfErrorCodes.invalidArgument,
        );
      }
      return String(value);
    }
    if (typeof value === 'bigint') {
      return (value as bigint).toString();
    }
    if (value instanceof Date) {
      return quoteGraphQLString(value.toISOString());
    }
    return String(value);
  }

  compileGraphQL(): string {
    const selected = this.selectedFields.length > 0
      ? this.selectedFields.join(' ')
      : this.defaultFieldsValue.join(' ');
    const whereClause = this.buildWhereClause();
    const orderClause = this.buildOrderClause();
    const afterClause = (this.afterCursor !== null && this.afterCursor.length > 0)
      ? ', after: "' + this.afterCursor + '"'
      : '';
    // G18: request pageInfo from the first page so advancePage() always has an
    // authoritative cursor.
    return 'query { ' + this.resolverField + '(first: ' +
      this.currentPageSize.toString() + afterClause + whereClause + orderClause +
      ') { totalCount nodes { ' + selected +
      ' } pageInfo { endCursor hasNextPage } } }';
  }

  compileGraphQLCountMode(): string {
    const whereClause = this.buildWhereClause();
    return 'query { ' + this.resolverField + '(first: 1' + whereClause +
      ') { totalCount } }';
  }
}
