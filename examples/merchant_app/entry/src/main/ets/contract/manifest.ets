// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:69f487806ce1efd49621ce492b6ce54a5609550adf9ed54ec5d08bedcd9c1334 domain=merchant

/** Contract manifest used by CI parity checks and consumer diagnostics. */
export interface TkwfRestBinding {
  name: string;
  source: string;
  wireName: string;
  isBodyWrapper: boolean;
}

export interface TkwfRestOperationMeta {
  method: string;
  route: string;
  moduleKey: string;
  moduleDefaultPrefix: string;
  subDomain?: string;
  subDomainRoutePrefix?: string;
  bindings: Array<TkwfRestBinding>;
}

export class TkwfContractManifest {
  static readonly irSchemaVersion: number = 1;
  static readonly schemaVersion: number = 1;
  static readonly domain: string = 'merchant';
  static readonly schemaHash: string = 'sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30';
  static readonly contractHash: string = 'sha256:69f487806ce1efd49621ce492b6ce54a5609550adf9ed54ec5d08bedcd9c1334';
  static readonly generator: string = 'tkwf_arkts_codegen v0.1.0';
  static readonly operationCount: number = 4;
  static readonly typeCount: number = 10;
  static readonly enumCount: number = 2;
  static readonly queryableEntityCount: number = 1;
  static readonly errorCodeCount: number = 17;
  static readonly services: Array<string> = [
    'StoreInfoService',
  ];
  static readonly operations: Array<string> = [
    'createStore',
    'listStores',
    'store',
    'storeRankingView_aggregate',
  ];
  static readonly types: Array<string> = [
    'Error',
    'PageInfoDto',
    'StoreInfoDto',
    'StoreListResponseDto',
    'StoreRankingView',
    'StoreRankingViewAggregate',
    'StoreRankingViewConnection',
    'StoreRankingViewFilterInput',
    'StoreRankingViewSortInput',
    'StringOperationFilterInput',
  ];
  static readonly enums: Array<string> = [
    'SortEnumType',
    'StoreStatusEnum',
  ];
  static readonly queryableEntities: Array<string> = [
    'StoreRankingView',
  ];
  static readonly aliases: Record<string, string> = {
    'field:StoreInfoDto.type': 'type_',
    'field:StringOperationFilterInput.in': 'in_',
    'operationMethod:storeRankingView_aggregate': 'storeRankingViewAggregate',
    'type:Error': 'ErrorModel',
  };
  static readonly restOperations: Record<string, TkwfRestOperationMeta> = {};
}
