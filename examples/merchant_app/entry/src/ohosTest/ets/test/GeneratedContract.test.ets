// v4.10.170: generated contract smoke tests (compiled contract + runtime
// callOperationWithEncoder + recursive input encoding + QueryBuilder Long).

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  TkwfContext,
  TkwfErrorCodes,
  TkwfRequest,
  WireObject,
  mapServerErrorCode,
  readBigInt,
} from 'tkwf_sdk';
import {
  CreateStoreArgs,
  MerchantApi,
  StoreInfoDto,
  StoreInfoService,
  StoreRankingView,
  StoreRankingViewAggregateArgs,
  StoreRankingViewFilterInput,
  StoreRankingViewQueryBuilder,
  StoreRankingViewFields,
  StoreRankingViewSelectFields,
  StoreStatusEnum,
  StringOperationFilterInput,
  TkwfContractManifest,
  TkwfOperations,
} from '../../../main/ets/contract/Index';
import {
  FakeTransport,
  FixtureDelegate,
  expectDomainError,
} from '../support/FixtureSupport';

function storeWire(): WireObject {
  const metadata: WireObject = { 'tier': 2 };
  const lastError: WireObject = { 'code': 'E1', 'message': 'minor' };
  const tags: Array<string> = ['sample', 'main'];
  const labels: Array<string | null> = ['a', null];
  const out: WireObject = {
    'isFromPersistentSource': true,
    'id': BigInt('9007199254740993'),
    'merchantUId': 'm-1',
    'name': 'Main Store',
    'type': 'retail',
    'status': 'ACTIVE',
    'salesAmount': '12345.67',
    'orderCount': 7,
    'openedAt': '2026-01-01T00:00:00.000Z',
    'bizDate': '2026-01-01',
    'remark': null,
    'metadata': metadata,
    'tags': tags,
    'labels': labels,
    'lastError': lastError,
  };
  return out;
}

function rankingWire(): WireObject {
  const out: WireObject = {
    'id': BigInt('9007199254740995'),
    'bizDate': '2026-01-02',
    'storeUid': 's-1',
    'storeName': 'Main Store',
    'salesAmount': '999.50',
    'orderCount': BigInt('42'),
    'isFromPersistentSource': true,
  };
  return out;
}

export default function generatedContractTest(): void {
  describe('generated contract: models and manifest', () => {
    it('decodes Long/Decimal/DateTime/LocalDate/Any/enum/nullable list and escaped fields', Level.LEVEL1, () => {
      const dto = StoreInfoDto.fromJson(storeWire(), 'StoreInfoDto');
      expect(dto.id.toString()).assertEqual('9007199254740993');
      expect(dto.salesAmount).assertEqual('12345.67');
      expect(dto.type_).assertEqual('retail');
      expect(dto.status).assertEqual(StoreStatusEnum.Active);
      expect(dto.labels !== null && dto.labels.length === 2 && dto.labels[1] === null).assertTrue();
      expect(dto.lastError !== null && dto.lastError.code === 'E1').assertTrue();
      expect(StoreInfoDto.wireNames['type_']).assertEqual('type');
      const out = dto.toJson();
      expect(out['type']).assertEqual('retail');
      expect(readBigInt(out['id'], 'id').toString()).assertEqual('9007199254740993');
      expect(out['remark'] === undefined).assertTrue();
      expect(out['lastError'] !== undefined).assertTrue();
      expect(TkwfContractManifest.operationCount).assertEqual(4);
      expect(TkwfContractManifest.aliases['type:Error']).assertEqual('ErrorModel');
      expect(TkwfContractManifest.aliases['field:StringOperationFilterInput.in']).assertEqual('in_');
      expect(TkwfOperations.storeRankingView_aggregate.field).assertEqual('storeRankingView_aggregate');
    });

    it('maps server error codes from generated serverCodeMap but excludes clientOnly NETWORK_ERROR', Level.LEVEL1, () => {
      expect(mapServerErrorCode('AUTH_REQUIRED')).assertEqual(TkwfErrorCodes.authRequired);
      expect(mapServerErrorCode('INVALID_ARGUMENT')).assertEqual(TkwfErrorCodes.invalidArgument);
      expect(mapServerErrorCode('NETWORK_ERROR')).assertNull();
      expect(TkwfErrorCodes.networkError).assertEqual('NETWORK_ERROR');
    });
  });

  describe('generated contract: services and callOperationWithEncoder', () => {
    it('encodes optional args (undefined omitted, null preserved) and decodes response', Level.LEVEL1, async () => {
      const transport = new FakeTransport((request: TkwfRequest): WireObject => {
        const data: WireObject = {};
        data['createStore'] = storeWire();
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const context = new TkwfContext(new FixtureDelegate(transport));
      const service = new StoreInfoService(context);
      const args: CreateStoreArgs = {
        'name': 'New Store',
        'status': null,
        'salesAmount': '88.50',
        'openedAt': '2026-01-01T00:00:00Z',
        'remark': null,
        'metadata': null,
      };
      const created = await service.createStore(args);
      expect(created.id.toString()).assertEqual('9007199254740993');
      expect(created.type_).assertEqual('retail');
      expect(transport.requests.length).assertEqual(1);
      const sent = transport.requests[0].variables;
      expect(sent !== null).assertTrue();
      if (sent !== null) {
        expect(sent['name']).assertEqual('New Store');
        expect(sent['status']).assertNull();
        expect(sent['salesAmount']).assertEqual('88.50');
        expect(sent['openedAt']).assertEqual('2026-01-01T00:00:00Z');
        expect(sent['remark']).assertNull();
        expect(sent['metadata']).assertNull();
        expect(sent['bizDate'] === undefined).assertTrue();
        expect(sent['tags'] === undefined).assertTrue();
      }
    });

    it('normalizes argument encoding failures to DomainClientError(INVALID_ARGUMENT) without transport call', Level.LEVEL1, async () => {
      const transport = new FakeTransport((): WireObject => {
        throw new Error('transport must not be called for invalid args');
      });
      const delegate = new FixtureDelegate(transport);
      const context = new TkwfContext(delegate);
      const service = new StoreInfoService(context);
      // v4.10.181 (ADR163): 严格无 trim——生成服务对首尾空白 Decimal 入参 fail-loud INVALID_ARGUMENT
      const badArgs: CreateStoreArgs = { 'name': 'X', 'salesAmount': ' 88.50 ' };
      const err = await expectDomainError((): Promise<StoreInfoDto> => {
        return service.createStore(badArgs);
      }, TkwfErrorCodes.invalidArgument);
      expect(err.message.indexOf('Invalid "createStore" arguments:') >= 0).assertTrue();
      expect(transport.requests.length).assertEqual(0);
      expect(delegate.dispatchedErrors.length).assertEqual(1);
      expect(delegate.dispatchedErrors[0].code).assertEqual(TkwfErrorCodes.invalidArgument);
    });

    it('encodes recursive filter input and reserved input field in_ to wire `in`', Level.LEVEL1, async () => {
      const transport = new FakeTransport((_request: TkwfRequest): WireObject => {
        const aggregate: WireObject = {
          'count': 2,
          'totalSalesAmount': '300.00',
        };
        const data: WireObject = {};
        data['storeRankingView_aggregate'] = aggregate;
        const body: WireObject = {};
        body['data'] = data;
        return body;
      });
      const context = new TkwfContext(new FixtureDelegate(transport));
      const service = new StoreInfoService(context);
      const inFilter: StringOperationFilterInput = { 'in_': ['A', 'B'] };
      const firstBranch: StoreRankingViewFilterInput = { 'storeName': inFilter };
      const eqFilter: StringOperationFilterInput = { 'eq': 'C' };
      const secondBranchInner: StoreRankingViewFilterInput = { 'storeName': eqFilter };
      const orList: Array<StoreRankingViewFilterInput> = [secondBranchInner];
      const secondBranch: StoreRankingViewFilterInput = { 'or': orList };
      const andList: Array<StoreRankingViewFilterInput> = [firstBranch, secondBranch];
      const where: StoreRankingViewFilterInput = { 'and': andList };
      const aggregateArgs: StoreRankingViewAggregateArgs = { 'first': 1, 'where': where };
      const result = await service.storeRankingViewAggregate(aggregateArgs);
      expect(result.count).assertEqual(2);
      expect(result.totalSalesAmount).assertEqual('300.00');
      const sent = transport.requests[0].variables;
      expect(sent !== null).assertTrue();
      if (sent !== null) {
        const where = sent['where'];
        expect(where !== null && where !== undefined).assertTrue();
        const whereObj = where as WireObject;
        const andList = whereObj['and'] as Array<Object | null>;
        expect(andList.length).assertEqual(2);
        const firstNode = andList[0] as WireObject;
        const storeName = firstNode['storeName'] as WireObject;
        const inList = storeName['in'] as Array<Object | null>;
        expect(inList[0]).assertEqual('A');
        expect(inList[1]).assertEqual('B');
        expect(storeName['in_'] === undefined).assertTrue();
      }
    });
  });

  describe('generated contract: QueryBuilder Long/Decimal operators and API root', () => {
    it('compiles Long bigint predicate and Decimal predicate with concrete builder type', Level.LEVEL1, () => {
      const transport = new FakeTransport((): WireObject => {
        const empty: WireObject = {};
        return empty;
      });
      const context = new TkwfContext(new FixtureDelegate(transport));
      const api = new MerchantApi(context);
      const builder: StoreRankingViewQueryBuilder = api.storeRankingViewQuery();
      builder
        .where((fields: StoreRankingViewFields) => fields.id.gt(BigInt('9007199254740992')))
        .where((fields: StoreRankingViewFields) => fields.salesAmount.gte('1000.00'))
        .orderBy((fields: StoreRankingViewFields) => fields.orderCount.desc())
        .select((fields: StoreRankingViewSelectFields) => [fields.id, fields.salesAmount])
        .page(1, 10);
      const doc = builder.compileGraphQL();
      expect(doc.indexOf('query { storeRankingView(') === 0).assertTrue();
      expect(doc.indexOf('id: { gt: 9007199254740992 }') >= 0).assertTrue();
      expect(doc.indexOf('salesAmount: { gte: 1000.00 }') >= 0).assertTrue();
      expect(doc.indexOf('order: { orderCount: DESC }') >= 0).assertTrue();
      expect(doc.indexOf('nodes { id salesAmount }') >= 0).assertTrue();
      expect(StoreRankingView.fromJson(rankingWire(), 'StoreRankingView').orderCount.toString()).assertEqual('42');
    });
  });
}
