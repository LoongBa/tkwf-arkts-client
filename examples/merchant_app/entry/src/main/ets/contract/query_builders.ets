// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  BooleanFieldOperators,
  DateFieldOperators,
  DecimalFieldOperators,
  GroupBuilder,
  LongFieldOperators,
  PredicateNode,
  QueryBuilderBase,
  SelectFieldToken,
  SortNode,
  StringFieldOperators,
  TkwfCallOptions,
  TkwfContext,
  TkwfPagedResponse,
  decodeWireObject,
} from 'tkwf_sdk';
import {
  StoreRankingView,
} from './models';

/** Typed operators for every filterable field of StoreRankingView. */
export class StoreRankingViewFields {
  get id(): LongFieldOperators<StoreRankingViewFields> {
    return new LongFieldOperators<StoreRankingViewFields>('id', this);
  }
  get bizDate(): DateFieldOperators<StoreRankingViewFields> {
    return new DateFieldOperators<StoreRankingViewFields>('bizDate', this);
  }
  get storeUid(): StringFieldOperators<StoreRankingViewFields> {
    return new StringFieldOperators<StoreRankingViewFields>('storeUid', this);
  }
  get storeName(): StringFieldOperators<StoreRankingViewFields> {
    return new StringFieldOperators<StoreRankingViewFields>('storeName', this);
  }
  get salesAmount(): DecimalFieldOperators<StoreRankingViewFields> {
    return new DecimalFieldOperators<StoreRankingViewFields>('salesAmount', this);
  }
  get orderCount(): LongFieldOperators<StoreRankingViewFields> {
    return new LongFieldOperators<StoreRankingViewFields>('orderCount', this);
  }
  get isFromPersistentSource(): BooleanFieldOperators<StoreRankingViewFields> {
    return new BooleanFieldOperators<StoreRankingViewFields>('isFromPersistentSource', this);
  }
}

export class StoreRankingViewSelectFields {
  get id(): SelectFieldToken {
    return new SelectFieldToken('id');
  }
  get bizDate(): SelectFieldToken {
    return new SelectFieldToken('bizDate');
  }
  get storeUid(): SelectFieldToken {
    return new SelectFieldToken('storeUid');
  }
  get storeName(): SelectFieldToken {
    return new SelectFieldToken('storeName');
  }
  get salesAmount(): SelectFieldToken {
    return new SelectFieldToken('salesAmount');
  }
  get orderCount(): SelectFieldToken {
    return new SelectFieldToken('orderCount');
  }
  get isFromPersistentSource(): SelectFieldToken {
    return new SelectFieldToken('isFromPersistentSource');
  }
}

export class StoreRankingViewQueryBuilder extends QueryBuilderBase<StoreRankingView> {
  constructor(context: TkwfContext) {
    super(
      context,
      'storeRankingView',
      [
        'id',
        'bizDate',
        'storeUid',
        'storeName',
        'salesAmount',
        'orderCount',
        'isFromPersistentSource',
      ],
      (json: Object | null): StoreRankingView =>
        StoreRankingView.fromJson(decodeWireObject(json, 'StoreRankingView'), 'StoreRankingView'),
    );
  }

  newInstance(): QueryBuilderBase<StoreRankingView> {
    return new StoreRankingViewQueryBuilder(this.context);
  }

  where(
    predicate: (fields: StoreRankingViewFields) => PredicateNode<StoreRankingViewFields>,
  ): StoreRankingViewQueryBuilder {
    const fields = new StoreRankingViewFields();
    this.addPredicateFilter(predicate(fields).toFilter());
    return this;
  }

  whereGroup(
    build: (group: GroupBuilder<StoreRankingViewFields>) => void,
  ): StoreRankingViewQueryBuilder {
    const fields = new StoreRankingViewFields();
    const group = new GroupBuilder<StoreRankingViewFields>();
    build(group);
    const filter = group.build(fields);
    if (Object.keys(filter).length > 0) {
      this.addPredicateFilter(filter);
    }
    return this;
  }

  orderBy(
    selector: (fields: StoreRankingViewFields) => SortNode,
  ): StoreRankingViewQueryBuilder {
    const node = selector(new StoreRankingViewFields());
    this.setSort(node.field, node.isDesc);
    return this;
  }

  thenBy(
    selector: (fields: StoreRankingViewFields) => SortNode,
  ): StoreRankingViewQueryBuilder {
    const node = selector(new StoreRankingViewFields());
    this.addSort(node.field, node.isDesc);
    return this;
  }

  orderByField(field: string, direction: string = 'ASC'): StoreRankingViewQueryBuilder {
    this.applyOrderByField(field, direction);
    return this;
  }

  thenByField(field: string, direction: string = 'ASC'): StoreRankingViewQueryBuilder {
    this.applyThenByField(field, direction);
    return this;
  }

  select(
    selector: (fields: StoreRankingViewSelectFields) => Array<SelectFieldToken>,
  ): StoreRankingViewQueryBuilder {
    const tokens = selector(new StoreRankingViewSelectFields());
    const names: Array<string> = [];
    for (const token of tokens) {
      names.push(token.name);
    }
    this.setSelectedFields(names);
    return this;
  }

  page(page: number, pageSize: number = 20): StoreRankingViewQueryBuilder {
    this.applyPage(page, pageSize);
    return this;
  }

  nextPage(pageSize: number | null = null): StoreRankingViewQueryBuilder {
    this.advancePage(pageSize);
    return this;
  }

  prevPage(pageSize: number | null = null): StoreRankingViewQueryBuilder {
    this.retreatPage(pageSize);
    return this;
  }

  take(count: number): StoreRankingViewQueryBuilder {
    this.applyTake(count);
    return this;
  }

  clone(): StoreRankingViewQueryBuilder {
    const cloned = this.cloneBuilder();
    return cloned as StoreRankingViewQueryBuilder;
  }

  toPage(
    options: TkwfCallOptions | null = null,
  ): Promise<TkwfPagedResponse<StoreRankingView>> {
    return this.executePage(options);
  }

  toList(
    options: TkwfCallOptions | null = null,
  ): Promise<Array<StoreRankingView>> {
    return this.executeList(options);
  }

  count(options: TkwfCallOptions | null = null): Promise<number> {
    return this.executeCount(options);
  }
}

