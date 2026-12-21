// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 schemaHash=sha256:6f933f00a73ebbbd6f1ff8c4fcaa6bc04311267ac2fc1035b0fad43ef1eb9e30
// contractHash=sha256:75c131aa33b55bf40edf8bbd7398a0091740481158a97e34790526ca20639b64 domain=merchant

import {
  TkwfContext,
  TkwfHost,
} from 'tkwf_sdk';
import {
  StoreRankingViewQueryBuilder,
} from './query_builders';
import {
  StoreInfoService,
} from './services';

export class MerchantApi {
  readonly context: TkwfContext;
  readonly storeInfo: StoreInfoService;

  constructor(context: TkwfContext) {
    this.context = context;
    this.storeInfo = new StoreInfoService(context);
  }

  static fromHost(host: TkwfHost): MerchantApi {
    return new MerchantApi(host.context);
  }

  storeRankingViewQuery(): StoreRankingViewQueryBuilder {
    return new StoreRankingViewQueryBuilder(this.context);
  }
}

