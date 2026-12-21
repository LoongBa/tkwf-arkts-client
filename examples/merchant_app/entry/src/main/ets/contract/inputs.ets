// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  WireObject,
} from 'tkwf_sdk';
import {
  SortEnumType,
  sortEnumTypeToWire,
} from './enums';

export interface StoreRankingViewFilterInput {
  and?: Array<StoreRankingViewFilterInput> | null;
  or?: Array<StoreRankingViewFilterInput> | null;
  storeName?: StringOperationFilterInput | null;
}

export function encodeStoreRankingViewFilterInput(value: StoreRankingViewFilterInput, path: string): WireObject {
  const out: WireObject = {};
  if (value.and !== undefined) {
    if (value.and === null) {
      out['and'] = null;
    } else {
      const wire_and: Array<Object | null> = [];
      for (let i = 0; i < value.and.length; i++) {
        const item = value.and[i];
        wire_and.push(encodeStoreRankingViewFilterInput(item, path + '.and' + '[' + i.toString() + ']'));
      }
      out['and'] = wire_and;
    }
  }
  if (value.or !== undefined) {
    if (value.or === null) {
      out['or'] = null;
    } else {
      const wire_or: Array<Object | null> = [];
      for (let i = 0; i < value.or.length; i++) {
        const item = value.or[i];
        wire_or.push(encodeStoreRankingViewFilterInput(item, path + '.or' + '[' + i.toString() + ']'));
      }
      out['or'] = wire_or;
    }
  }
  if (value.storeName !== undefined) {
    if (value.storeName === null) {
      out['storeName'] = null;
    } else {
      out['storeName'] = encodeStringOperationFilterInput(value.storeName, path + '.storeName');
    }
  }
  return out;
}

export interface StoreRankingViewSortInput {
  id?: SortEnumType | null;
}

export function encodeStoreRankingViewSortInput(value: StoreRankingViewSortInput, path: string): WireObject {
  const out: WireObject = {};
  if (value.id !== undefined) {
    if (value.id === null) {
      out['id'] = null;
    } else {
      out['id'] = sortEnumTypeToWire(value.id);
    }
  }
  return out;
}

export interface StringOperationFilterInput {
  eq?: string | null;
  in_?: Array<string> | null;
}

export function encodeStringOperationFilterInput(value: StringOperationFilterInput, path: string): WireObject {
  const out: WireObject = {};
  if (value.eq !== undefined) {
    if (value.eq === null) {
      out['eq'] = null;
    } else {
      out['eq'] = value.eq;
    }
  }
  if (value.in_ !== undefined) {
    if (value.in_ === null) {
      out['in'] = null;
    } else {
      out['in'] = value.in_;
    }
  }
  return out;
}

