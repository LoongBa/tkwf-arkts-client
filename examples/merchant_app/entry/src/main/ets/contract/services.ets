// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  TkwfCallOptions,
  TkwfContext,
  TkwfService,
  WireObject,
  decodeWireObject,
  encodeAnyJson,
  encodeDateTime,
  encodeDecimal,
  encodeLocalDate,
} from 'tkwf_sdk';
import {
  StoreStatusEnum,
  storeStatusEnumToWire,
} from './enums';
import {
  StoreRankingViewFilterInput,
  encodeStoreRankingViewFilterInput,
} from './inputs';
import {
  StoreInfoDto,
  StoreListResponseDto,
  StoreRankingViewAggregate,
} from './models';
import {
  TkwfOperations,
} from './operations';

export interface CreateStoreArgs {
  name: string;
  status?: StoreStatusEnum | null;
  salesAmount?: string | null;
  openedAt?: string | null;
  bizDate?: string | null;
  remark?: string | null;
  metadata?: Object | null;
  tags?: Array<string> | null;
}

export interface ListStoresArgs {
  page: number;
  pageSize: number;
  name?: string | null;
  isMainStore?: boolean | null;
}

export interface StoreArgs {
  storeId: bigint;
}

export interface StoreRankingViewAggregateArgs {
  first?: number | null;
  where?: StoreRankingViewFilterInput | null;
}

export class StoreInfoService extends TkwfService {
  constructor(context: TkwfContext) {
    super(context);
  }

  createStore(
    args: CreateStoreArgs,
    options: TkwfCallOptions | null = null,
  ): Promise<StoreInfoDto> {
    return this.callOperationWithEncoder<StoreInfoDto>(
      TkwfOperations.createStore,
      (): WireObject => {
        const variables: WireObject = {};
        variables['name'] = args.name;
        if (args.status !== undefined) {
          if (args.status === null) {
            variables['status'] = null;
          } else {
            variables['status'] = storeStatusEnumToWire(args.status);
          }
        }
        if (args.salesAmount !== undefined) {
          if (args.salesAmount === null) {
            variables['salesAmount'] = null;
          } else {
            variables['salesAmount'] = encodeDecimal(args.salesAmount, 'createStore' + '.salesAmount');
          }
        }
        if (args.openedAt !== undefined) {
          if (args.openedAt === null) {
            variables['openedAt'] = null;
          } else {
            variables['openedAt'] = encodeDateTime(args.openedAt, 'createStore' + '.openedAt');
          }
        }
        if (args.bizDate !== undefined) {
          if (args.bizDate === null) {
            variables['bizDate'] = null;
          } else {
            variables['bizDate'] = encodeLocalDate(args.bizDate, 'createStore' + '.bizDate');
          }
        }
        if (args.remark !== undefined) {
          if (args.remark === null) {
            variables['remark'] = null;
          } else {
            variables['remark'] = args.remark;
          }
        }
        if (args.metadata !== undefined) {
          if (args.metadata === null) {
            variables['metadata'] = null;
          } else {
            variables['metadata'] = encodeAnyJson(args.metadata, 'createStore' + '.metadata');
          }
        }
        if (args.tags !== undefined) {
          if (args.tags === null) {
            variables['tags'] = null;
          } else {
            variables['tags'] = args.tags;
          }
        }
        return variables;
      },
      (data: Object | null): StoreInfoDto => StoreInfoDto.fromJson(decodeWireObject(data, 'createStore'), 'createStore'),
      options,
    );
  }

  listStores(
    args: ListStoresArgs,
    options: TkwfCallOptions | null = null,
  ): Promise<StoreListResponseDto> {
    return this.callOperationWithEncoder<StoreListResponseDto>(
      TkwfOperations.listStores,
      (): WireObject => {
        const variables: WireObject = {};
        variables['page'] = args.page;
        variables['pageSize'] = args.pageSize;
        if (args.name !== undefined) {
          if (args.name === null) {
            variables['name'] = null;
          } else {
            variables['name'] = args.name;
          }
        }
        if (args.isMainStore !== undefined) {
          if (args.isMainStore === null) {
            variables['isMainStore'] = null;
          } else {
            variables['isMainStore'] = args.isMainStore;
          }
        }
        return variables;
      },
      (data: Object | null): StoreListResponseDto => StoreListResponseDto.fromJson(decodeWireObject(data, 'listStores'), 'listStores'),
      options,
    );
  }

  store(
    args: StoreArgs,
    options: TkwfCallOptions | null = null,
  ): Promise<StoreInfoDto> {
    return this.callOperationWithEncoder<StoreInfoDto>(
      TkwfOperations.store,
      (): WireObject => {
        const variables: WireObject = {};
        variables['storeId'] = args.storeId;
        return variables;
      },
      (data: Object | null): StoreInfoDto => StoreInfoDto.fromJson(decodeWireObject(data, 'store'), 'store'),
      options,
    );
  }

  storeRankingViewAggregate(
    args: StoreRankingViewAggregateArgs,
    options: TkwfCallOptions | null = null,
  ): Promise<StoreRankingViewAggregate> {
    return this.callOperationWithEncoder<StoreRankingViewAggregate>(
      TkwfOperations.storeRankingView_aggregate,
      (): WireObject => {
        const variables: WireObject = {};
        if (args.first !== undefined) {
          if (args.first === null) {
            variables['first'] = null;
          } else {
            variables['first'] = args.first;
          }
        }
        if (args.where !== undefined) {
          if (args.where === null) {
            variables['where'] = null;
          } else {
            variables['where'] = encodeStoreRankingViewFilterInput(args.where, 'storeRankingView_aggregate' + '.where');
          }
        }
        return variables;
      },
      (data: Object | null): StoreRankingViewAggregate => StoreRankingViewAggregate.fromJson(decodeWireObject(data, 'storeRankingView_aggregate'), 'storeRankingView_aggregate'),
      options,
    );
  }
}

