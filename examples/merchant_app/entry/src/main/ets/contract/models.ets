// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  WireObject,
  decodeWireObject,
  encodeAnyJson,
  encodeDateTime,
  encodeDecimal,
  encodeLocalDate,
  readAnyJson,
  readArray,
  readBigInt,
  readBoolean,
  readDateTime,
  readDecimal,
  readInt,
  readLocalDate,
  readNullableString,
  readString,
} from 'tkwf_sdk';
import {
  StoreStatusEnum,
  storeStatusEnumFromWire,
  storeStatusEnumToWire,
} from './enums';

export class ErrorModel {
  readonly code: string | null;
  readonly message: string | null;

  static readonly wireNames: Record<string, string> = {
    'code': 'code',
    'message': 'message',
  };

  constructor(
    code: string | null,
    message: string | null,
  ) {
    this.code = code;
    this.message = message;
  }

  static fromJson(record: WireObject, path: string): ErrorModel {
    return new ErrorModel(
      readNullableString(record['code'], path + '.code'),
      readNullableString(record['message'], path + '.message'),
    );
  }

  toJson(): WireObject {
    const out: WireObject = {
    };
    if (this.code !== null) {
      out['code'] = this.code;
    }
    if (this.message !== null) {
      out['message'] = this.message;
    }
    return out;
  }
}

export class PageInfoDto {
  readonly endCursor: string | null;
  readonly hasNextPage: boolean;

  static readonly wireNames: Record<string, string> = {
    'endCursor': 'endCursor',
    'hasNextPage': 'hasNextPage',
  };

  constructor(
    endCursor: string | null,
    hasNextPage: boolean,
  ) {
    this.endCursor = endCursor;
    this.hasNextPage = hasNextPage;
  }

  static fromJson(record: WireObject, path: string): PageInfoDto {
    return new PageInfoDto(
      readNullableString(record['endCursor'], path + '.endCursor'),
      readBoolean(record['hasNextPage'], path + '.hasNextPage'),
    );
  }

  toJson(): WireObject {
    const out: WireObject = {
      'hasNextPage': this.hasNextPage,
    };
    if (this.endCursor !== null) {
      out['endCursor'] = this.endCursor;
    }
    return out;
  }
}

export class StoreInfoDto {
  readonly isFromPersistentSource: boolean;
  readonly id: bigint;
  readonly merchantUId: string;
  readonly name: string;
  readonly type_: string | null;
  readonly status: StoreStatusEnum;
  readonly salesAmount: string;
  readonly orderCount: number;
  readonly openedAt: string;
  readonly bizDate: string;
  readonly remark: string | null;
  readonly metadata: Object | null;
  readonly tags: Array<string>;
  readonly labels: Array<string | null> | null;
  readonly lastError: ErrorModel | null;

  static readonly wireNames: Record<string, string> = {
    'isFromPersistentSource': 'isFromPersistentSource',
    'id': 'id',
    'merchantUId': 'merchantUId',
    'name': 'name',
    'type_': 'type',
    'status': 'status',
    'salesAmount': 'salesAmount',
    'orderCount': 'orderCount',
    'openedAt': 'openedAt',
    'bizDate': 'bizDate',
    'remark': 'remark',
    'metadata': 'metadata',
    'tags': 'tags',
    'labels': 'labels',
    'lastError': 'lastError',
  };

  constructor(
    isFromPersistentSource: boolean,
    id: bigint,
    merchantUId: string,
    name: string,
    type_: string | null,
    status: StoreStatusEnum,
    salesAmount: string,
    orderCount: number,
    openedAt: string,
    bizDate: string,
    remark: string | null,
    metadata: Object | null,
    tags: Array<string>,
    labels: Array<string | null> | null,
    lastError: ErrorModel | null,
  ) {
    this.isFromPersistentSource = isFromPersistentSource;
    this.id = id;
    this.merchantUId = merchantUId;
    this.name = name;
    this.type_ = type_;
    this.status = status;
    this.salesAmount = salesAmount;
    this.orderCount = orderCount;
    this.openedAt = openedAt;
    this.bizDate = bizDate;
    this.remark = remark;
    this.metadata = metadata;
    this.tags = tags;
    this.labels = labels;
    this.lastError = lastError;
  }

  static fromJson(record: WireObject, path: string): StoreInfoDto {
    return new StoreInfoDto(
      readBoolean(record['isFromPersistentSource'], path + '.isFromPersistentSource'),
      readBigInt(record['id'], path + '.id'),
      readString(record['merchantUId'], path + '.merchantUId'),
      readString(record['name'], path + '.name'),
      readNullableString(record['type'], path + '.type'),
      storeStatusEnumFromWire(readString(record['status'], path + '.status'), path + '.status'),
      readDecimal(record['salesAmount'], path + '.salesAmount'),
      readInt(record['orderCount'], path + '.orderCount'),
      readDateTime(record['openedAt'], path + '.openedAt'),
      readLocalDate(record['bizDate'], path + '.bizDate'),
      readNullableString(record['remark'], path + '.remark'),
      readAnyJson(record['metadata'], path + '.metadata'),
      readArray<string>(record['tags'], path + '.tags', (item: Object | null, itemPath: string): string => readString(item, itemPath)),
      (record['labels'] === null || record['labels'] === undefined ? null : readArray<string | null>(record['labels'], path + '.labels', (item: Object | null, itemPath: string): string | null => readNullableString(item, itemPath))),
      (record['lastError'] === null || record['lastError'] === undefined ? null : ErrorModel.fromJson(decodeWireObject(record['lastError'], path + '.lastError'), path + '.lastError')),
    );
  }

  toJson(): WireObject {
    const out: WireObject = {
      'isFromPersistentSource': this.isFromPersistentSource,
      'id': this.id,
      'merchantUId': this.merchantUId,
      'name': this.name,
      'status': storeStatusEnumToWire(this.status),
      'salesAmount': encodeDecimal(this.salesAmount, 'StoreInfoDto.salesAmount'),
      'orderCount': this.orderCount,
      'openedAt': encodeDateTime(this.openedAt, 'StoreInfoDto.openedAt'),
      'bizDate': encodeLocalDate(this.bizDate, 'StoreInfoDto.bizDate'),
      'tags': this.tags,
    };
    if (this.type_ !== null) {
      out['type'] = this.type_;
    }
    if (this.remark !== null) {
      out['remark'] = this.remark;
    }
    if (this.metadata !== null) {
      out['metadata'] = encodeAnyJson(this.metadata, 'StoreInfoDto.metadata');
    }
    if (this.labels !== null) {
      out['labels'] = this.labels;
    }
    if (this.lastError !== null) {
      out['lastError'] = this.lastError.toJson();
    }
    return out;
  }
}

export class StoreListResponseDto {
  readonly totalCount: number;
  readonly nodes: Array<StoreInfoDto>;
  readonly pageInfo: PageInfoDto | null;

  static readonly wireNames: Record<string, string> = {
    'totalCount': 'totalCount',
    'nodes': 'nodes',
    'pageInfo': 'pageInfo',
  };

  constructor(
    totalCount: number,
    nodes: Array<StoreInfoDto>,
    pageInfo: PageInfoDto | null,
  ) {
    this.totalCount = totalCount;
    this.nodes = nodes;
    this.pageInfo = pageInfo;
  }

  static fromJson(record: WireObject, path: string): StoreListResponseDto {
    return new StoreListResponseDto(
      readInt(record['totalCount'], path + '.totalCount'),
      readArray<StoreInfoDto>(record['nodes'], path + '.nodes', (item: Object | null, itemPath: string): StoreInfoDto => StoreInfoDto.fromJson(decodeWireObject(item, itemPath), itemPath)),
      (record['pageInfo'] === null || record['pageInfo'] === undefined ? null : PageInfoDto.fromJson(decodeWireObject(record['pageInfo'], path + '.pageInfo'), path + '.pageInfo')),
    );
  }

  toJson(): WireObject {
    const wire_nodes: Array<Object | null> = [];
    for (const item of this.nodes) {
      wire_nodes.push(item.toJson());
    }
    const out: WireObject = {
      'totalCount': this.totalCount,
      'nodes': wire_nodes,
    };
    if (this.pageInfo !== null) {
      out['pageInfo'] = this.pageInfo.toJson();
    }
    return out;
  }
}

export class StoreRankingView {
  readonly id: bigint;
  readonly bizDate: string;
  readonly storeUid: string;
  readonly storeName: string;
  readonly salesAmount: string;
  readonly orderCount: bigint;
  readonly isFromPersistentSource: boolean;

  static readonly wireNames: Record<string, string> = {
    'id': 'id',
    'bizDate': 'bizDate',
    'storeUid': 'storeUid',
    'storeName': 'storeName',
    'salesAmount': 'salesAmount',
    'orderCount': 'orderCount',
    'isFromPersistentSource': 'isFromPersistentSource',
  };

  constructor(
    id: bigint,
    bizDate: string,
    storeUid: string,
    storeName: string,
    salesAmount: string,
    orderCount: bigint,
    isFromPersistentSource: boolean,
  ) {
    this.id = id;
    this.bizDate = bizDate;
    this.storeUid = storeUid;
    this.storeName = storeName;
    this.salesAmount = salesAmount;
    this.orderCount = orderCount;
    this.isFromPersistentSource = isFromPersistentSource;
  }

  static fromJson(record: WireObject, path: string): StoreRankingView {
    return new StoreRankingView(
      readBigInt(record['id'], path + '.id'),
      readLocalDate(record['bizDate'], path + '.bizDate'),
      readString(record['storeUid'], path + '.storeUid'),
      readString(record['storeName'], path + '.storeName'),
      readDecimal(record['salesAmount'], path + '.salesAmount'),
      readBigInt(record['orderCount'], path + '.orderCount'),
      readBoolean(record['isFromPersistentSource'], path + '.isFromPersistentSource'),
    );
  }

  toJson(): WireObject {
    const out: WireObject = {
      'id': this.id,
      'bizDate': encodeLocalDate(this.bizDate, 'StoreRankingView.bizDate'),
      'storeUid': this.storeUid,
      'storeName': this.storeName,
      'salesAmount': encodeDecimal(this.salesAmount, 'StoreRankingView.salesAmount'),
      'orderCount': this.orderCount,
      'isFromPersistentSource': this.isFromPersistentSource,
    };
    return out;
  }
}

export class StoreRankingViewAggregate {
  readonly count: number;
  readonly totalSalesAmount: string;

  static readonly wireNames: Record<string, string> = {
    'count': 'count',
    'totalSalesAmount': 'totalSalesAmount',
  };

  constructor(
    count: number,
    totalSalesAmount: string,
  ) {
    this.count = count;
    this.totalSalesAmount = totalSalesAmount;
  }

  static fromJson(record: WireObject, path: string): StoreRankingViewAggregate {
    return new StoreRankingViewAggregate(
      readInt(record['count'], path + '.count'),
      readDecimal(record['totalSalesAmount'], path + '.totalSalesAmount'),
    );
  }

  toJson(): WireObject {
    const out: WireObject = {
      'count': this.count,
      'totalSalesAmount': encodeDecimal(this.totalSalesAmount, 'StoreRankingViewAggregate.totalSalesAmount'),
    };
    return out;
  }
}

export class StoreRankingViewConnection {
  readonly totalCount: number;
  readonly nodes: Array<StoreRankingView>;
  readonly pageInfo: PageInfoDto;

  static readonly wireNames: Record<string, string> = {
    'totalCount': 'totalCount',
    'nodes': 'nodes',
    'pageInfo': 'pageInfo',
  };

  constructor(
    totalCount: number,
    nodes: Array<StoreRankingView>,
    pageInfo: PageInfoDto,
  ) {
    this.totalCount = totalCount;
    this.nodes = nodes;
    this.pageInfo = pageInfo;
  }

  static fromJson(record: WireObject, path: string): StoreRankingViewConnection {
    return new StoreRankingViewConnection(
      readInt(record['totalCount'], path + '.totalCount'),
      readArray<StoreRankingView>(record['nodes'], path + '.nodes', (item: Object | null, itemPath: string): StoreRankingView => StoreRankingView.fromJson(decodeWireObject(item, itemPath), itemPath)),
      PageInfoDto.fromJson(decodeWireObject(record['pageInfo'], path + '.pageInfo'), path + '.pageInfo'),
    );
  }

  toJson(): WireObject {
    const wire_nodes: Array<Object | null> = [];
    for (const item of this.nodes) {
      wire_nodes.push(item.toJson());
    }
    const out: WireObject = {
      'totalCount': this.totalCount,
      'nodes': wire_nodes,
      'pageInfo': this.pageInfo.toJson(),
    };
    return out;
  }
}

