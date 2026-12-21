// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  TkwfOperation,
  TkwfOperationKind,
} from 'tkwf_sdk';

/** Compile-time operation metadata (field / kind / selection / variableTypes). */
export class TkwfOperations {

  static readonly createStore: TkwfOperation = new TkwfOperation(
    'createStore',
    TkwfOperationKind.Mutation,
    'isFromPersistentSource id merchantUId name type status salesAmount orderCount openedAt bizDate remark metadata tags labels lastError { code message }',
    {
      'name': 'String!',
      'status': 'StoreStatusEnum',
      'salesAmount': 'Decimal',
      'openedAt': 'DateTime',
      'bizDate': 'LocalDate',
      'remark': 'String',
      'metadata': 'Any',
      'tags': '[String!]',
    },
  );

  static readonly listStores: TkwfOperation = new TkwfOperation(
    'listStores',
    TkwfOperationKind.Query,
    'totalCount nodes { isFromPersistentSource id merchantUId name type status salesAmount orderCount openedAt bizDate remark metadata tags labels lastError { code message } } pageInfo { endCursor hasNextPage }',
    {
      'page': 'Int!',
      'pageSize': 'Int!',
      'name': 'String',
      'isMainStore': 'Boolean',
    },
  );

  static readonly store: TkwfOperation = new TkwfOperation(
    'store',
    TkwfOperationKind.Query,
    'isFromPersistentSource id merchantUId name type status salesAmount orderCount openedAt bizDate remark metadata tags labels lastError { code message }',
    {
      'storeId': 'Long!',
    },
  );

  static readonly storeRankingView_aggregate: TkwfOperation = new TkwfOperation(
    'storeRankingView_aggregate',
    TkwfOperationKind.Query,
    'count totalSalesAmount',
    {
      'first': 'Int',
      'where': 'StoreRankingViewFilterInput',
    },
  );
}

