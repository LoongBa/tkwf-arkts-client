// Scalar boundary suite: Long/Decimal/DateTime/LocalDate/Any decoding and
// encoding. Driven by `scalar-vectors.json` (proposed for inclusion in the
// shared cross-SDK fixture) plus direct runtime checks.

import { describe, expect, it, Level } from '@ohos/hypium';
import {
  TkwfDecodeError,
  WireObject,
  WireValue,
  decodeWireObject,
  encodeAnyJson,
  encodeDateTime,
  encodeDecimal,
  encodeLocalDate,
  parseJsonText,
  readAnyJson,
  readBigInt,
  readBoolean,
  readDateTime,
  readDecimal,
  readInt,
  readLocalDate,
  readNumber,
  stringifyJson,
} from 'tkwf_sdk';
import {
  captureSyncThrow,
  fixtureRoot,
  mustString,
  optionalString,
  readFixtureBoolean,
  readFixtureList,
} from '../support/FixtureSupport';

class ScalarCase {
  readonly name: string;
  readonly hasJson: boolean;
  readonly jsonText: string | null;
  readonly hasWire: boolean;
  readonly wire: WireValue;
  readonly valueKind: string | null;
  readonly valueText: string | null;
  readonly reject: boolean;
  readonly expected: string | null;

  constructor(
    name: string,
    hasJson: boolean,
    jsonText: string | null,
    hasWire: boolean,
    wire: WireValue,
    valueKind: string | null,
    valueText: string | null,
    reject: boolean,
    expected: string | null,
  ) {
    this.name = name;
    this.hasJson = hasJson;
    this.jsonText = jsonText;
    this.hasWire = hasWire;
    this.wire = wire;
    this.valueKind = valueKind;
    this.valueText = valueText;
    this.reject = reject;
    this.expected = expected;
  }
}

function parseScalarCases(root: WireObject, section: string): Array<ScalarCase> {
  const list = readFixtureList(root[section], section);
  const out: Array<ScalarCase> = [];
  for (const raw of list) {
    const map = decodeWireObject(raw, section + '[]');
    const rawJson = map['json'];
    const rawWire = map['wire'];
    const rawValueKind = map['valueKind'];
    const rawWireKind = map['wireKind'];
    out.push(new ScalarCase(
      mustString(optionalString(map['name']), section + '.name'),
      rawJson !== undefined,
      optionalString(rawJson),
      rawWire !== undefined,
      rawWire === undefined ? null : rawWire,
      optionalString(rawValueKind !== undefined ? rawValueKind : rawWireKind),
      optionalString(map['value']),
      readFixtureBoolean(map['reject'], section + '.reject'),
      optionalString(map['expected']),
    ));
  }
  return out;
}

function bigIntInput(item: ScalarCase): WireValue {
  if (item.valueKind === 'bigint') {
    return BigInt(mustString(item.valueText, item.name + '.value'));
  }
  const parsed = decodeWireObject(
    parseJsonText(mustString(item.jsonText, item.name + '.json')),
    item.name + '.json',
  );
  const raw = parsed['value'];
  return raw === undefined ? null : raw;
}

function anyInput(item: ScalarCase): WireValue {
  if (item.valueKind === 'nonFiniteNumber') {
    return Number.NaN;
  }
  if (item.valueKind === 'bigint') {
    return BigInt(mustString(item.valueText ?? '9223372036854775807', 'any.value'));
  }
  return item.wire;
}

function expectDecodeFailure(action: () => void, label: string): TkwfDecodeError {
  const thrown = captureSyncThrow(action);
  if (!(thrown instanceof TkwfDecodeError)) {
    throw new Error('[' + label + '] expected TkwfDecodeError but got: ' + String(thrown));
  }
  return thrown;
}

export default function scalarBoundaryTest(): void {
  const root = fixtureRoot('scalar-vectors.json');

  describe('scalar boundaries: Long -> bigint', () => {
    for (const item of parseScalarCases(root, 'bigInt')) {
      it(item.name, Level.LEVEL1, () => {
        const value = bigIntInput(item);
        if (item.reject) {
          expectDecodeFailure((): void => {
            readBigInt(value, 'value');
          }, item.name);
          return;
        }
        expect(readBigInt(value, 'value').toString()).assertEqual(mustString(item.expected, item.name));
      });
    }
  });

  describe('scalar boundaries: Decimal -> exact string', () => {
    for (const item of parseScalarCases(root, 'decimal')) {
      it(item.name, Level.LEVEL1, () => {
        if (item.reject) {
          expectDecodeFailure((): void => {
            readDecimal(item.wire, 'value');
          }, item.name);
          return;
        }
        expect(readDecimal(item.wire, 'value')).assertEqual(mustString(item.expected, item.name));
      });
    }
  });

  describe('scalar boundaries: DateTime -> validated ISO text', () => {
    for (const item of parseScalarCases(root, 'dateTime')) {
      it(item.name, Level.LEVEL1, () => {
        if (item.reject) {
          expectDecodeFailure((): void => {
            readDateTime(item.wire, 'value');
          }, item.name);
          return;
        }
        expect(readDateTime(item.wire, 'value')).assertEqual(mustString(item.expected, item.name));
      });
    }
  });

  describe('scalar boundaries: LocalDate -> YYYY-MM-DD', () => {
    for (const item of parseScalarCases(root, 'localDate')) {
      it(item.name, Level.LEVEL1, () => {
        if (item.reject) {
          expectDecodeFailure((): void => {
            readLocalDate(item.wire, 'value');
          }, item.name);
          return;
        }
        expect(readLocalDate(item.wire, 'value')).assertEqual(mustString(item.expected, item.name));
      });
    }
  });

  describe('scalar boundaries: Any -> validated JSON value', () => {
    for (const item of parseScalarCases(root, 'any')) {
      it(item.name, Level.LEVEL1, () => {
        if (item.reject) {
          expectDecodeFailure((): void => {
            readAnyJson(anyInput(item), 'value');
          }, item.name);
          expectDecodeFailure((): void => {
            encodeAnyJson(anyInput(item), 'value');
          }, item.name + ' (encode)');
          return;
        }
        const decoded = readAnyJson(anyInput(item), 'value');
        if (item.wire === null) {
          expect(decoded === null).assertTrue();
        }
      });
    }

    it('encodeAnyJson accepts nested JSON and rejects deep nesting', Level.LEVEL1, () => {
      const nested: WireObject = {};
      nested['a'] = 1;
      const list: Array<Object | null> = [nested, 'x', true, null];
      const value: WireObject = {};
      value['items'] = list;
      expect(encodeAnyJson(value, 'any')).assertDeepEquals(value);

      let deep: WireValue = 'leaf';
      for (let i = 0; i < 66; i++) {
        const holder: WireObject = {};
        holder['n'] = deep;
        deep = holder;
      }
      expectDecodeFailure((): void => {
        readAnyJson(deep, 'deep');
      }, 'deep nesting');
    });
  });

  describe('scalar boundaries: JSON parse / stringify', () => {
    it('PARSE_AS_BIGINT keeps safe integers as number', Level.LEVEL1, () => {
      const parsed = decodeWireObject(parseJsonText('{"v":42}'), 'parsed');
      expect(typeof parsed['v']).assertEqual('number');
      expect(readBigInt(parsed['v'], 'v').toString()).assertEqual('42');
    });

    it('PARSE_AS_BIGINT turns integers beyond 2^53-1 into bigint', Level.LEVEL1, () => {
      const parsed = decodeWireObject(parseJsonText('{"v":9007199254740993}'), 'parsed');
      expect(typeof parsed['v']).assertEqual('bigint');
      expect(readBigInt(parsed['v'], 'v').toString()).assertEqual('9007199254740993');
    });

    it('stringifyJson round-trips plain JSON', Level.LEVEL1, () => {
      const original: WireObject = {};
      original['name'] = '店';
      original['count'] = 3;
      original['ok'] = true;
      original['missing'] = null;
      const text = stringifyJson(original);
      const reparsed = decodeWireObject(parseJsonText(text), 'reparsed');
      expect(reparsed).assertDeepEquals(original);
    });

    // Toolchain verification point: @kit.ArkTS JSON.stringify BigInt nested
    // inside a Record is not explicitly documented. If this fails on a real
    // device, the runtime needs a manual bigint encoder before release.
    it('stringifyJson preserves nested bigint (toolchain verification point)', Level.LEVEL1, () => {
      const original: WireObject = {};
      original['id'] = BigInt('9007199254740993');
      const text = stringifyJson(original);
      const reparsed = decodeWireObject(parseJsonText(text), 'reparsed');
      expect(readBigInt(reparsed['id'], 'id').toString()).assertEqual('9007199254740993');
    });
  });

  describe('scalar boundaries: primitive readers and encoders', () => {
    it('readInt enforces signed 32-bit integers', Level.LEVEL1, () => {
      expect(readInt(2147483647, 'i')).assertEqual(2147483647);
      expect(readInt(-2147483648, 'i')).assertEqual(-2147483648);
      expectDecodeFailure((): void => {
        readInt(2147483648, 'i');
      }, 'int overflow');
      expectDecodeFailure((): void => {
        readInt(1.5, 'i');
      }, 'int fraction');
      expectDecodeFailure((): void => {
        readInt('1', 'i');
      }, 'int string');
    });

    it('readNumber rejects non-finite numbers', Level.LEVEL1, () => {
      expectDecodeFailure((): void => {
        readNumber(Number.POSITIVE_INFINITY, 'n');
      }, 'infinity');
      expectDecodeFailure((): void => {
        readNumber(Number.NaN, 'n');
      }, 'nan');
    });

    it('readBoolean requires a boolean', Level.LEVEL1, () => {
      expect(readBoolean(true, 'b')).assertTrue();
      expectDecodeFailure((): void => {
        readBoolean('true', 'b');
      }, 'boolean string');
    });

    it('decode errors carry the exact field path', Level.LEVEL1, () => {
      const thrown = expectDecodeFailure((): void => {
        readDecimal('not-a-number', 'order.salesAmount');
      }, 'path');
      expect(thrown.path).assertEqual('order.salesAmount');
      expect(thrown.message.indexOf('order.salesAmount') >= 0).assertTrue();
    });

    it('readDecimal rejects JSON numbers/bigint, loose text and surrounding whitespace (string only)', Level.LEVEL1, () => {
      expect(readDecimal('12.50', 'd')).assertEqual('12.50');
      expectDecodeFailure((): void => {
        readDecimal(' 12.50 ', 'd');
      }, 'decimal whitespace');
      expectDecodeFailure((): void => {
        readDecimal(12.5, 'order.salesAmount');
      }, 'decimal number');
      expectDecodeFailure((): void => {
        readDecimal(BigInt('12'), 'order.salesAmount');
      }, 'decimal bigint');
      // v4.10.180 (ADR162) post-review strict alignment: decode/encode enforce
      // the same GraphQL decimal grammar as the server scalar/TS/Dart clients.
      for (const bad of ['abc', '1.2abc', '.5', '12.', '+1', '01']) {
        expectDecodeFailure((): void => {
          readDecimal(bad, 'order.salesAmount');
        }, 'decimal invalid text ' + bad);
      }
    });

    it('encoders validate input before sending', Level.LEVEL1, () => {
      expect(encodeDecimal('12.50', 'd')).assertEqual('12.50');
      expectDecodeFailure((): void => {
        encodeDecimal(' 12.50 ', 'd');
      }, 'decimal whitespace');
      expect(encodeDateTime('2026-01-01T00:00:00Z', 'dt')).assertEqual('2026-01-01T00:00:00Z');
      expect(encodeLocalDate('2024-02-29', 'ld')).assertEqual('2024-02-29');
      expectDecodeFailure((): void => {
        encodeDecimal('abc', 'd');
      }, 'decimal');
      expectDecodeFailure((): void => {
        encodeDateTime('2026-01-01', 'dt');
      }, 'dateTime');
      expectDecodeFailure((): void => {
        encodeLocalDate('2023-02-29', 'ld');
      }, 'localDate');
    });
  });
}
