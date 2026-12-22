// Enum filter literal suite: EnumFieldOperators must emit bare GraphQL enum
// tokens (never quoted strings), reject invalid GraphQL Names while the
// predicate is built, and leave ordinary string operators quoted.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  DecimalFieldOperators,
  DomainClientError,
  EnumFieldOperators,
  LongFieldOperators,
  NumberFieldOperators,
  QueryBuilderBase,
  StringFieldOperators,
  TkwfContext,
  TkwfErrorCodes,
  WireObject,
} from 'tkwf_sdk';
import {
  FakeTransport,
  FixtureDelegate,
  FixtureEntity,
  FixtureQb,
  QueryStep,
  captureSyncThrow,
  filterForStep,
} from '../support/FixtureSupport';

function enumOperators(): EnumFieldOperators<FixtureEntity, string> {
  return new EnumFieldOperators<FixtureEntity, string>(
    'status',
    new FixtureEntity(0, ''),
    (value: string): string => value,
  );
}

function decimalOperators(): DecimalFieldOperators<FixtureEntity> {
  return new DecimalFieldOperators<FixtureEntity>('amount', new FixtureEntity(0, ''));
}

function stringOperators(): StringFieldOperators<FixtureEntity> {
  return new StringFieldOperators<FixtureEntity>('userName', new FixtureEntity(0, ''));
}

function expectInvalidArgument(action: () => void): DomainClientError {
  const thrown = captureSyncThrow(action);
  if (!(thrown instanceof DomainClientError)) {
    throw new Error('Expected DomainClientError(INVALID_ARGUMENT) but got: ' + String(thrown));
  }
  if (thrown.code !== TkwfErrorCodes.invalidArgument) {
    throw new Error(
      'Expected INVALID_ARGUMENT but got ' + thrown.code + ': ' + thrown.message,
    );
  }
  return thrown;
}

function newBuilder(): FixtureQb {
  const transport = new FakeTransport((): WireObject => {
    const empty: WireObject = {};
    return empty;
  });
  const context = new TkwfContext(new FixtureDelegate(transport));
  return new FixtureQb(context, 'mockEntity', ['id', 'userName', 'status']);
}

function whereStep(field: string, operator: string, value: Object | null): QueryStep {
  return new QueryStep('where', field, operator, true, value, null, null, null, null, null);
}

export default function queryBuilderEnumTest(): void {
  describe('query builder enum literals: EnumFieldOperators', () => {
    it('emits bare enum literals for eq/neq', Level.LEVEL1, () => {
      const ops = enumOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.eq('Active').toFilter()))
        .assertEqual('{ status: { eq: Active } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.neq('Pending').toFilter()))
        .assertEqual('{ status: { neq: Pending } }');
    });

    it('emits bare enum literals for in/notIn lists', Level.LEVEL1, () => {
      const ops = enumOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.inList(['Active', 'Pending']).toFilter()))
        .assertEqual('{ status: { in: [Active, Pending] } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.notInList(['Active']).toFilter()))
        .assertEqual('{ status: { nin: [Active] } }');
    });

    it('keeps null checks unquoted', Level.LEVEL1, () => {
      const ops = enumOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.isNull().toFilter()))
        .assertEqual('{ status: { eq: null } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.isNotNull().toFilter()))
        .assertEqual('{ status: { neq: null } }');
    });

    it('accepts GraphQL Name edge forms', Level.LEVEL1, () => {
      const ops = enumOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.eq('_Active1').toFilter()))
        .assertEqual('{ status: { eq: _Active1 } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.eq('__STATUS_PENDING').toFilter()))
        .assertEqual('{ status: { eq: __STATUS_PENDING } }');
    });

    it('compiles a QueryBuilder where clause with a bare enum literal', Level.LEVEL1, () => {
      const builder = newBuilder();
      builder.addPredicateFilter(enumOperators().eq('Active').toFilter());
      expect(builder.compileGraphQL()).assertEqual(
        'query { mockEntity(first: 100 where: { status: { eq: Active } }) ' +
          '{ totalCount nodes { id userName status } pageInfo { endCursor hasNextPage } } }',
      );
      expect(builder.compileGraphQLCountMode()).assertEqual(
        'query { mockEntity(first: 1 where: { status: { eq: Active } }) { totalCount } }',
      );
    });

    it('compiles a QueryBuilder where clause with a bare enum in list', Level.LEVEL1, () => {
      const builder = newBuilder();
      builder.addPredicateFilter(enumOperators().inList(['Active', 'Pending']).toFilter());
      expect(builder.compileGraphQL()).assertEqual(
        'query { mockEntity(first: 100 where: { status: { in: [Active, Pending] } }) ' +
          '{ totalCount nodes { id userName status } pageInfo { endCursor hasNextPage } } }',
      );
    });

    it('cloneBuilder preserves raw enum literals', Level.LEVEL1, () => {
      const builder = newBuilder();
      builder.addPredicateFilter(enumOperators().eq('Active').toFilter());
      const cloned = builder.cloneBuilder();
      expect(cloned.compileGraphQL()).assertEqual(builder.compileGraphQL());
      expect(cloned.compileGraphQL().indexOf('eq: Active') >= 0).assertTrue();
    });
  });

  describe('query builder enum literals: validation', () => {
    it('rejects invalid enum names when building eq/neq predicates', Level.LEVEL1, () => {
      const ops = enumOperators();
      expectInvalidArgument((): void => {
        ops.eq('Bad-Name');
      });
      expectInvalidArgument((): void => {
        ops.neq('1Active');
      });
      expectInvalidArgument((): void => {
        ops.eq('');
      });
      expectInvalidArgument((): void => {
        ops.eq('Active Pending');
      });
    });

    it('rejects invalid enum names in in/notIn lists', Level.LEVEL1, () => {
      expectInvalidArgument((): void => {
        enumOperators().inList(['Active', 'Bad-Name']);
      });
      expectInvalidArgument((): void => {
        enumOperators().notInList(['Bad-Name']);
      });
    });

    it('fails during where construction via the fixture enumFields mapping', Level.LEVEL1, () => {
      const builder = newBuilder();
      expectInvalidArgument((): void => {
        builder.addPredicateFilter(
          filterForStep(whereStep('status', 'eq', 'Bad-Name'), ['status']),
        );
      });
      expectInvalidArgument((): void => {
        builder.addPredicateFilter(
          filterForStep(whereStep('status', 'in', ['Active', 'Bad-Name']), ['status']),
        );
      });
    });

    it('routes enum fields through typed operators and other fields through strings', Level.LEVEL1, () => {
      const enumFilter = filterForStep(whereStep('status', 'eq', 'Active'), ['status']);
      expect(QueryBuilderBase.toHCWhereCondition(enumFilter))
        .assertEqual('{ status: { eq: Active } }');
      const stringFilter = filterForStep(whereStep('userName', 'eq', 'Active'), ['status']);
      expect(QueryBuilderBase.toHCWhereCondition(stringFilter))
        .assertEqual('{ userName: { eq: "Active" } }');
    });
  });

  describe('query builder decimal literals: DecimalFieldOperators', () => {
    it('wraps decimal strings as raw literals and emits unquoted tokens', Level.LEVEL1, () => {
      const ops = decimalOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.eq('100').toFilter()))
        .assertEqual('{ amount: { eq: 100 } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.gt('123.45').toFilter()))
        .assertEqual('{ amount: { gt: 123.45 } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.gte('-1e3').toFilter()))
        .assertEqual('{ amount: { gte: -1e3 } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.inList(['1', '2.5']).toFilter()))
        .assertEqual('{ amount: { in: [1, 2.5] } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.notInList(['3']).toFilter()))
        .assertEqual('{ amount: { nin: [3] } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.isNull().toFilter()))
        .assertEqual('{ amount: { eq: null } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.isNotNull().toFilter()))
        .assertEqual('{ amount: { neq: null } }');
    });

    it('rejects invalid GraphQL decimal literals at predicate construction', Level.LEVEL1, () => {
      const ops = decimalOperators();
      for (const bad of ['', '.5', '12.', '+1', '01', '1.2abc']) {
        expectInvalidArgument((): void => {
          ops.gt(bad);
        });
      }
      expectInvalidArgument((): void => {
        ops.inList(['1', '12.']);
      });
      expectInvalidArgument((): void => {
        ops.notInList(['Bad']);
      });
      // Ordinary numeric operator families keep numeric values.
      const num = new NumberFieldOperators<FixtureEntity>('id', new FixtureEntity(0, ''));
      expect(num.gt(100).toFilter()).assertDeepEquals({
        'id': { 'gt': 100 },
      });
      const longOps = new LongFieldOperators<FixtureEntity>('id', new FixtureEntity(0, ''));
      const longFilter = longOps.gt(BigInt('9007199254740993')).toFilter() as WireObject;
      const longInner = longFilter['id'] as WireObject;
      const longValue = longInner['gt'];
      expect(longValue !== null && longValue !== undefined).assertTrue();
      if (longValue !== null && longValue !== undefined) {
        expect(longValue.toString()).assertEqual('9007199254740993');
      }
    });

    it('compiles Decimal predicate through the fixture driver typed path', Level.LEVEL1, () => {
      const builder = newBuilder();
      builder.addPredicateFilter(
        filterForStep(whereStep('amount', 'gt', '100'), ['status'], ['amount']),
      );
      expect(builder.compileGraphQL()).assertEqual(
        'query { mockEntity(first: 100 where: { amount: { gt: 100 } }) ' +
          '{ totalCount nodes { id userName status } pageInfo { endCursor hasNextPage } } }',
      );
    });
  });

  describe('query builder enum literals: ordinary strings stay quoted', () => {
    it('StringFieldOperators keeps quoting enum-like strings', Level.LEVEL1, () => {
      const ops = stringOperators();
      expect(QueryBuilderBase.toHCWhereCondition(ops.eq('Active').toFilter()))
        .assertEqual('{ userName: { eq: "Active" } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.inList(['Active', 'Pending']).toFilter()))
        .assertEqual('{ userName: { in: ["Active", "Pending"] } }');
      expect(QueryBuilderBase.toHCWhereCondition(ops.contains('Act').toFilter()))
        .assertEqual('{ userName: { contains: "Act" } }');
    });
  });
}
