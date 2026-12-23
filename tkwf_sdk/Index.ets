// Public barrel of the tkwf_sdk HAR. ArkTS requires explicit exports in Index.ets.

export {
  TkwfOperationKind,
  TkwfCallOptions,
  TkwfRequest,
  TkwfOperation,
} from './src/main/ets/runtime/types';

export {
  TkwfCancelToken,
  TkwfCancelLink,
  TKW_TIMEOUT_CANCEL_REASON,
  cancellationError,
} from './src/main/ets/runtime/cancel';

export {
  WireValue,
  WireObject,
  TkwfDecodeError,
  parseJsonText,
  tryParseJsonObject,
  stringifyJson,
  decodeWireObject,
  decodeWireList,
  readArray,
  readString,
  readNullableString,
  readBoolean,
  readNullableBoolean,
  readNumber,
  readNullableNumber,
  readInt,
  readNullableInt,
  readFloat,
  readNullableFloat,
  readBigInt,
  readNullableBigInt,
  readDecimal,
  readNullableDecimal,
  readDateTime,
  readNullableDateTime,
  readLocalDate,
  readNullableLocalDate,
  readAnyJson,
  encodeAnyJson,
  encodeDateTime,
  encodeLocalDate,
  encodeDecimal,
  quoteGraphQLString,
} from './src/main/ets/runtime/json_decode';

export {
  DomainClientError,
  DomainClientErrorOptions,
  TkwfErrorCodes,
  TkwfParsedErrorMeta,
  EMPTY_ERROR_META,
  TkwfToErrorCodeInput,
  TkwfRetryAfterInput,
  toErrorCode,
  mapServerErrorCode,
  parseRetryAfterSeconds,
  parseErrorMeta,
  createDomainErrorWithMeta,
} from './src/main/ets/runtime/error';

export { TkwfServerErrorCodes } from './src/main/ets/generated/server_error_codes';

export {
  TkwfRetryConfig,
  isOperationRetryable,
  isRequestRetryable,
  calculateBackoffMs,
  delayWithCancel,
} from './src/main/ets/runtime/retry';

export {
  RpcEventData,
  TkwfEventBus,
  parseRpcEventEnvelope,
} from './src/main/ets/runtime/events';

export {
  TkwfHeaders,
  TkwfAuthCredentials,
  TkwfHttpRequest,
  TkwfHttpResponse,
  TkwfHttpClient,
  TkwfRequestContext,
  TkwfResponseContext,
  TkwfSignContext,
  TkwfRequestInterceptor,
  TkwfSignHandler,
  TkwfResponseInterceptor,
  TkwfTenantIdProvider,
  TkwfTransportOptions,
  TkwfTransport,
  TkwfRawGraphQLTransport,
} from './src/main/ets/runtime/transport';

export {
  BaseHttpTransport,
  validateEndpoint,
  headerValue,
  parseMetaForTest,
} from './src/main/ets/runtime/base_http_transport';

export { HarmonyHttpClient } from './src/main/ets/runtime/http_network_client';

export {
  GraphQLTransport,
  resolveVariableType,
  inferGraphQLType,
} from './src/main/ets/runtime/graphql_transport';

export {
  RestTransport,
  TkwfRestTransportOptions,
  TkwfRestPrefixDiagnosticsMode,
  TkwfRestPrefixDrift,
  TkwfRestRoutingManifest,
  TkwfRestOperationMeta,
  TkwfRestBinding,
  diffRestRouting,
} from './src/main/ets/runtime/rest_transport';

export {
  TkwfContextDelegate,
  TkwfContext,
  TkwfService,
  decodeOperationField,
  normalizeClientError,
} from './src/main/ets/runtime/contracts';

export {
  TkwfStorage,
  InMemoryStorage,
  PreferencesStorage,
  PreferencesStorageOptions,
} from './src/main/ets/runtime/storage';

export { AssetSessionStorage } from './src/main/ets/runtime/asset_storage';

export {
  TkwfCryptoApi,
  AuthCrypto,
  pbkdf2,
  hmac,
  randomSalt,
  randomCodeVerifier,
  bytesToHex,
  hexToBytes,
  base64ToBytes,
} from './src/main/ets/runtime/crypto';

export {
  TkwfSessionFormatError,
  ExternalSession,
  TkwfSession,
} from './src/main/ets/runtime/session';

export {
  TkwfAuthStateKind,
  TkwfAuthState,
  TkwfAuthUninitialized,
  TkwfAuthRestoring,
  TkwfAuthUnauthenticated,
  TkwfSessionKeyAuth,
  TkwfExternalJwtAuth,
  isSameAuthState,
} from './src/main/ets/runtime/auth_state';

export {
  decodeWireRecord,
  TkwfLoginPayload,
  TkwfChallengeResponse,
  TkwfRegisterResult,
  TkwfPingResult,
} from './src/main/ets/runtime/payloads';

export {
  TkwfHostBridge,
  LOGIN_SELECTION,
  CHALLENGE_SELECTION,
  REGISTER_SELECTION,
  PING_SELECTION,
  TkwfLoginAsOptions,
  TkwfLoginContextOptions,
  DomainClientUser,
} from './src/main/ets/runtime/domain_client_user';

export {
  TkwfTransportType,
  TkwfHeartbeatConfig,
  TkwfOptions,
  TkwfHost,
} from './src/main/ets/runtime/host';

export {
  PredicateInput,
  PredicateNode,
  LeafNode,
  CompoundNode,
  GroupBuilder,
  FieldOperators,
  StringFieldOperators,
  NumberFieldOperators,
  DateFieldOperators,
  DecimalFieldOperators,
  LongFieldOperators,
  BooleanFieldOperators,
  EnumFieldOperators,
  SortNode,
  SelectFieldToken,
  TkwfPageInfoData,
  TkwfPagedResponse,
  TkwfSortDirection,
  invalidSortDirection,
} from './src/main/ets/runtime/query_builder_types';

export { QueryBuilderBase } from './src/main/ets/runtime/query_builder';
