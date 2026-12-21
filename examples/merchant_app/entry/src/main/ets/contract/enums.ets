// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  TkwfDecodeError,
} from 'tkwf_sdk';

export enum SortEnumType {
  Asc = 'ASC',
  Desc = 'DESC',
}

export function sortEnumTypeFromWire(
  value: string,
  path: string,
): SortEnumType {
  switch (value) {
    case 'ASC':
      return SortEnumType.Asc;
    case 'DESC':
      return SortEnumType.Desc;
    default:
      throw new TkwfDecodeError(path, 'Unknown SortEnumType wire value "' + value + '"');
  }
}

export function sortEnumTypeToWire(value: SortEnumType): string {
  switch (value) {
    case SortEnumType.Asc:
      return 'ASC';
    case SortEnumType.Desc:
      return 'DESC';
    default:
      throw new Error('Unsupported SortEnumType value: ' + String(value));
  }
}

export enum StoreStatusEnum {
  Active = 'ACTIVE',
  Closed = 'CLOSED',
}

export function storeStatusEnumFromWire(
  value: string,
  path: string,
): StoreStatusEnum {
  switch (value) {
    case 'ACTIVE':
      return StoreStatusEnum.Active;
    case 'CLOSED':
      return StoreStatusEnum.Closed;
    default:
      throw new TkwfDecodeError(path, 'Unknown StoreStatusEnum wire value "' + value + '"');
  }
}

export function storeStatusEnumToWire(value: StoreStatusEnum): string {
  switch (value) {
    case StoreStatusEnum.Active:
      return 'ACTIVE';
    case StoreStatusEnum.Closed:
      return 'CLOSED';
    default:
      throw new Error('Unsupported StoreStatusEnum value: ' + String(value));
  }
}

