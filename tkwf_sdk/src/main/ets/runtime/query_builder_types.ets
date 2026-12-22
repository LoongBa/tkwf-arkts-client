import { DomainClientError, TkwfErrorCodes } from './error';
import { WireObject } from './json_decode';

const GRAPHQL_ENUM_LITERAL_KIND = 'enum';
const GRAPHQL_DECIMAL_LITERAL_KIND = 'decimal';
const GRAPHQL_ENUM_NAME_PATTERN = /^[_A-Za-z][_0-9A-Za-z]*$/;
const GRAPHQL_DECIMAL_LITERAL_PATTERN = /^-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?$/;

/**
 * Explicit raw GraphQL literal for filter values that must stay unquoted.
 *
 * `kind`: `'enum'` (GraphQL Name, emitted bare: `eq: Active`) or `'decimal'`
 * (GraphQL decimal literal, emitted bare: `eq: 100`). Values are
 * validated in the constructor, so invalid values fail while the predicate
 * is built (`where` callback), not when the request is sent.
 */
export class GraphQLRawLiteral {
  readonly kind: string;
  readonly value: string;

  constructor(kind: string, value: string) {
    GraphQLRawLiteral.validate(kind, value);
    this.kind = kind;
    this.value = value;
  }

  /** Validates `kind`/`value`; `formatScalar` re-runs it as a depth check. */
  static validate(kind: string, value: string): void {
    if (kind === GRAPHQL_ENUM_LITERAL_KIND) {
      if (!GRAPHQL_ENUM_NAME_PATTERN.test(value)) {
        throw new DomainClientError(
          "QueryBuilder: invalid GraphQL enum literal '" + value + "' (expected a GraphQL Name).",
          TkwfErrorCodes.invalidArgument,
        );
      }
      return;
    }
    if (kind === GRAPHQL_DECIMAL_LITERAL_KIND) {
      if (!GRAPHQL_DECIMAL_LITERAL_PATTERN.test(value)) {
        throw new DomainClientError(
          "QueryBuilder: invalid GraphQL decimal literal '" + value + "'.",
          TkwfErrorCodes.invalidArgument,
        );
      }
      return;
    }
    throw new DomainClientError(
      "QueryBuilder: unsupported GraphQL raw literal kind '" + kind + "'.",
      TkwfErrorCodes.invalidArgument,
    );
  }
}

/** A predicate node or a callback resolving one against the fields facade. */
export type PredicateInput<TFields> =
  PredicateNode<TFields> | ((fields: TFields) => PredicateNode<TFields>);

function resolvePredicate<TFields>(
  other: PredicateInput<TFields>,
  fields: TFields,
): PredicateNode<TFields> {
  if (other instanceof PredicateNode) {
    return other as PredicateNode<TFields>;
  }
  const resolver = other as (fields: TFields) => PredicateNode<TFields>;
  return resolver(fields);
}

/**
 * Predicate node compiled into a GraphQL `where` filter fragment.
 * `and`/`or` accept either another node or a callback `(fields) => node`.
 */
export abstract class PredicateNode<TFields> {
  abstract toFilter(): WireObject;

  abstract and(other: PredicateInput<TFields>): PredicateNode<TFields>;

  abstract or(other: PredicateInput<TFields>): PredicateNode<TFields>;
}

/** Leaf predicate: `{ field: { op: value } }`. */
export class LeafNode<TFields> extends PredicateNode<TFields> {
  readonly field: string;
  readonly operator: string;
  readonly value: Object | null;
  readonly fields: TFields;

  constructor(field: string, operator: string, value: Object | null, fields: TFields) {
    super();
    this.field = field;
    this.operator = operator;
    this.value = value;
    this.fields = fields;
  }

  toFilter(): WireObject {
    const inner: WireObject = {};
    inner[this.operator] = this.value;
    const out: WireObject = {};
    out[this.field] = inner;
    return out;
  }

  and(other: PredicateInput<TFields>): PredicateNode<TFields> {
    const children: Array<PredicateNode<TFields>> = [this, resolvePredicate(other, this.fields)];
    return new CompoundNode<TFields>('and', children, this.fields);
  }

  or(other: PredicateInput<TFields>): PredicateNode<TFields> {
    const children: Array<PredicateNode<TFields>> = [this, resolvePredicate(other, this.fields)];
    return new CompoundNode<TFields>('or', children, this.fields);
  }
}

/** Compound predicate: `{ and|or: [...] }`. */
export class CompoundNode<TFields> extends PredicateNode<TFields> {
  readonly combinator: string;
  readonly children: Array<PredicateNode<TFields>>;
  readonly fields: TFields;

  constructor(
    combinator: string,
    children: Array<PredicateNode<TFields>>,
    fields: TFields,
  ) {
    super();
    this.combinator = combinator;
    this.children = children;
    this.fields = fields;
  }

  toFilter(): WireObject {
    const list: Array<Object | null> = [];
    for (const child of this.children) {
      list.push(child.toFilter());
    }
    const out: WireObject = {};
    out[this.combinator] = list;
    return out;
  }

  and(other: PredicateInput<TFields>): PredicateNode<TFields> {
    const next: Array<PredicateNode<TFields>> = this.children.slice();
    next.push(resolvePredicate(other, this.fields));
    return new CompoundNode<TFields>('and', next, this.fields);
  }

  or(other: PredicateInput<TFields>): PredicateNode<TFields> {
    const next: Array<PredicateNode<TFields>> = this.children.slice();
    next.push(resolvePredicate(other, this.fields));
    return new CompoundNode<TFields>('or', next, this.fields);
  }
}

/** AND-only group builder (OR grouping is P2, intentionally not stubbed). */
export class GroupBuilder<TFields> {
  private readonly predicates: Array<(fields: TFields) => PredicateNode<TFields>> = [];

  and(predicate: (fields: TFields) => PredicateNode<TFields>): GroupBuilder<TFields> {
    this.predicates.push(predicate);
    return this;
  }

  build(fields: TFields): WireObject {
    if (this.predicates.length === 0) {
      return {};
    }
    const nodes: Array<PredicateNode<TFields>> = [];
    for (const predicate of this.predicates) {
      nodes.push(predicate(fields));
    }
    if (nodes.length === 1) {
      return nodes[0].toFilter();
    }
    const list: Array<Object | null> = [];
    for (const node of nodes) {
      list.push(node.toFilter());
    }
    const out: WireObject = {};
    out['and'] = list;
    return out;
  }
}

/** Typed field operator base. */
export class FieldOperators<TFields> {
  readonly field: string;
  readonly fields: TFields;

  constructor(field: string, fields: TFields) {
    this.field = field;
    this.fields = fields;
  }

  /** Sort ascending by this field (`orderBy((f) => f.name.asc())`). */
  asc(): SortNode {
    return new SortNode(this.field);
  }

  /** Sort descending by this field (`orderBy((f) => f.name.desc())`). */
  desc(): SortNode {
    return new SortNode(this.field, true);
  }
}

export class StringFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  eq(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', value, this.fields);
  }

  neq(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', value, this.fields);
  }

  contains(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'contains', value, this.fields);
  }

  startsWith(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'startsWith', value, this.fields);
  }

  endsWith(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'endsWith', value, this.fields);
  }

  inList(values: Array<string>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'in', values, this.fields);
  }

  notInList(values: Array<string>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'nin', values, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }

  ncontains(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'ncontains', value, this.fields);
  }

  nstartsWith(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'nstartsWith', value, this.fields);
  }

  nendsWith(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'nendsWith', value, this.fields);
  }
}

export class NumberFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  eq(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', value, this.fields);
  }

  neq(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', value, this.fields);
  }

  gt(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gt', value, this.fields);
  }

  gte(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gte', value, this.fields);
  }

  lt(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lt', value, this.fields);
  }

  lte(value: number): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lte', value, this.fields);
  }

  inList(values: Array<number>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'in', values, this.fields);
  }

  notInList(values: Array<number>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'nin', values, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }
}

/** Date operators accept ISO-8601 strings (or Date; formatted as UTC ISO). */
export class DateFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  eq(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', value, this.fields);
  }

  neq(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', value, this.fields);
  }

  gt(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gt', value, this.fields);
  }

  gte(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gte', value, this.fields);
  }

  lt(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lt', value, this.fields);
  }

  lte(value: Object): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lte', value, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }
}

/**
 * v4.10.180 (ADR162): `Decimal` operators compare exact decimal strings
 * (never binary floats) and wrap them as `GraphQLRawLiteral('decimal', ...)`.
 * Values are validated at predicate-construction time; `inList`/`notInList`
 * wrap every item (invalid item fails loud immediately).
 */
export class DecimalFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  private literal(value: string): GraphQLRawLiteral {
    return new GraphQLRawLiteral(GRAPHQL_DECIMAL_LITERAL_KIND, value);
  }

  eq(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', this.literal(value), this.fields);
  }

  neq(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', this.literal(value), this.fields);
  }

  gt(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gt', this.literal(value), this.fields);
  }

  gte(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gte', this.literal(value), this.fields);
  }

  lt(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lt', this.literal(value), this.fields);
  }

  lte(value: string): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lte', this.literal(value), this.fields);
  }

  inList(values: Array<string>): PredicateNode<TFields> {
    const wire: Array<Object | null> = [];
    for (const value of values) {
      wire.push(this.literal(value));
    }
    return new LeafNode<TFields>(this.field, 'in', wire, this.fields);
  }

  notInList(values: Array<string>): PredicateNode<TFields> {
    const wire: Array<Object | null> = [];
    for (const value of values) {
      wire.push(this.literal(value));
    }
    return new LeafNode<TFields>(this.field, 'nin', wire, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }
}

/** `Long` operators compare `bigint` values (serialised by `formatScalar`). */
export class LongFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  eq(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', value, this.fields);
  }

  neq(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', value, this.fields);
  }

  gt(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gt', value, this.fields);
  }

  gte(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'gte', value, this.fields);
  }

  lt(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lt', value, this.fields);
  }

  lte(value: bigint): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'lte', value, this.fields);
  }

  inList(values: Array<bigint>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'in', values, this.fields);
  }

  notInList(values: Array<bigint>): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'nin', values, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }
}

export class BooleanFieldOperators<TFields> extends FieldOperators<TFields> {
  constructor(field: string, fields: TFields) {
    super(field, fields);
  }

  eq(value: boolean): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', value, this.fields);
  }

  neq(value: boolean): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', value, this.fields);
  }

  isTrue(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', true, this.fields);
  }

  isFalse(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', false, this.fields);
  }
}

export class EnumFieldOperators<TFields, E> extends FieldOperators<TFields> {
  private readonly toWire: (value: E) => string;

  constructor(field: string, fields: TFields, toWire: (value: E) => string) {
    super(field, fields);
    this.toWire = toWire;
  }

  eq(value: E): PredicateNode<TFields> {
    return new LeafNode<TFields>(
      this.field,
      'eq',
      new GraphQLRawLiteral(GRAPHQL_ENUM_LITERAL_KIND, this.toWire(value)),
      this.fields,
    );
  }

  neq(value: E): PredicateNode<TFields> {
    return new LeafNode<TFields>(
      this.field,
      'neq',
      new GraphQLRawLiteral(GRAPHQL_ENUM_LITERAL_KIND, this.toWire(value)),
      this.fields,
    );
  }

  inList(values: Array<E>): PredicateNode<TFields> {
    const wire: Array<Object | null> = [];
    for (const value of values) {
      wire.push(new GraphQLRawLiteral(GRAPHQL_ENUM_LITERAL_KIND, this.toWire(value)));
    }
    return new LeafNode<TFields>(this.field, 'in', wire, this.fields);
  }

  notInList(values: Array<E>): PredicateNode<TFields> {
    const wire: Array<Object | null> = [];
    for (const value of values) {
      wire.push(new GraphQLRawLiteral(GRAPHQL_ENUM_LITERAL_KIND, this.toWire(value)));
    }
    return new LeafNode<TFields>(this.field, 'nin', wire, this.fields);
  }

  isNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'eq', null, this.fields);
  }

  isNotNull(): PredicateNode<TFields> {
    return new LeafNode<TFields>(this.field, 'neq', null, this.fields);
  }
}

/** Sort node; `asc()` / `desc()` return a new node with the direction set. */
export class SortNode {
  readonly field: string;
  readonly isDesc: boolean;

  constructor(field: string, isDesc: boolean = false) {
    this.field = field;
    this.isDesc = isDesc;
  }

  asc(): SortNode {
    return new SortNode(this.field, false);
  }

  desc(): SortNode {
    return new SortNode(this.field, true);
  }
}

/** Field token returned by generated `XxxSelectFields` getters. */
export class SelectFieldToken {
  readonly name: string;

  constructor(name: string) {
    this.name = name;
  }
}

/** Connection pageInfo (subset requested by QueryBuilder). */
export class TkwfPageInfoData {
  readonly hasNextPage: boolean;
  readonly endCursor: string | null;

  constructor(hasNextPage: boolean = false, endCursor: string | null = null) {
    this.hasNextPage = hasNextPage;
    this.endCursor = endCursor;
  }

  static fromJson(raw: Object | null | undefined): TkwfPageInfoData {
    if (raw === null || raw === undefined || typeof raw !== 'object' || Array.isArray(raw)) {
      return new TkwfPageInfoData();
    }
    const map = raw as WireObject;
    const hasNext = map['hasNextPage'];
    const endCursor = map['endCursor'];
    return new TkwfPageInfoData(
      typeof hasNext === 'boolean' ? hasNext : false,
      typeof endCursor === 'string' ? endCursor : null,
    );
  }
}

/** Paged query result returned by `QueryBuilderBase.executePage`. */
export class TkwfPagedResponse<T> {
  readonly nodes: Array<T> | null;
  readonly totalCount: number;
  readonly pageNumber: number;
  readonly pageSize: number;
  readonly pageInfo: TkwfPageInfoData | null;

  constructor(
    nodes: Array<T> | null = null,
    totalCount: number = 0,
    pageNumber: number = 1,
    pageSize: number = 20,
    pageInfo: TkwfPageInfoData | null = null,
  ) {
    this.nodes = nodes;
    this.totalCount = totalCount;
    this.pageNumber = pageNumber;
    this.pageSize = pageSize;
    this.pageInfo = pageInfo;
  }

  get items(): Array<T> {
    const nodes = this.nodes;
    return nodes === null ? [] : nodes;
  }
}

/** Sort direction for dynamic field sorting. */
export enum TkwfSortDirection {
  Asc = 'asc',
  Desc = 'desc',
}

/** Builds the canonical INVALID_ARGUMENT error for a bad sort direction. */
export function invalidSortDirection(direction: string): DomainClientError {
  return new DomainClientError(
    "QueryBuilder: invalid sort direction '" + direction + "' (expected ASC or DESC).",
    TkwfErrorCodes.invalidArgument,
  );
}
