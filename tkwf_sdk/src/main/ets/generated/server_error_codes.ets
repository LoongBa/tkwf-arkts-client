// GENERATED — DO NOT EDIT. generator=tkwf_arkts_codegen v0.1.0 codeCount=17
// Generated from `error-codes.json` (single source: DomainException.ErrorCodes).

export class TkwfServerErrorCodes {
  static readonly authRequired: string = 'AUTH_REQUIRED';
  static readonly authFailed: string = 'AUTH_FAILED';
  static readonly forbidden: string = 'FORBIDDEN';
  static readonly notFound: string = 'NOT_FOUND';
  static readonly validationError: string = 'VALIDATION_ERROR';
  static readonly invalidArgument: string = 'INVALID_ARGUMENT';
  static readonly conflict: string = 'CONFLICT';
  static readonly domainError: string = 'DOMAIN_ERROR';
  static readonly internalError: string = 'INTERNAL_ERROR';
  static readonly networkError: string = 'NETWORK_ERROR';
  static readonly domainInitError: string = 'DOMAIN_INIT_ERROR';
  static readonly systemSetupRequired: string = 'SYSTEM_SETUP_REQUIRED';
  static readonly infrastructureOffline: string = 'INFRASTRUCTURE_OFFLINE';
  static readonly rateLimited: string = 'RATE_LIMITED';
  static readonly invalidCredentials: string = 'INVALID_CREDENTIALS';
  static readonly serviceNotConfigured: string = 'SERVICE_NOT_CONFIGURED';
  static readonly upstreamServiceError: string = 'UPSTREAM_SERVICE_ERROR';

  /** All declared server codes in declaration order. */
  static readonly all: Array<string> = [
    'AUTH_REQUIRED',
    'AUTH_FAILED',
    'FORBIDDEN',
    'NOT_FOUND',
    'VALIDATION_ERROR',
    'INVALID_ARGUMENT',
    'CONFLICT',
    'DOMAIN_ERROR',
    'INTERNAL_ERROR',
    'NETWORK_ERROR',
    'DOMAIN_INIT_ERROR',
    'SYSTEM_SETUP_REQUIRED',
    'INFRASTRUCTURE_OFFLINE',
    'RATE_LIMITED',
    'INVALID_CREDENTIALS',
    'SERVICE_NOT_CONFIGURED',
    'UPSTREAM_SERVICE_ERROR',
  ];

  /** Wire code -> canonical code map (clientOnly entries excluded). */
  static readonly serverCodeMap: Record<string, string> = {
    'AUTH_REQUIRED': 'AUTH_REQUIRED',
    'AUTH_FAILED': 'AUTH_FAILED',
    'FORBIDDEN': 'FORBIDDEN',
    'NOT_FOUND': 'NOT_FOUND',
    'VALIDATION_ERROR': 'VALIDATION_ERROR',
    'INVALID_ARGUMENT': 'INVALID_ARGUMENT',
    'CONFLICT': 'CONFLICT',
    'DOMAIN_ERROR': 'DOMAIN_ERROR',
    'INTERNAL_ERROR': 'INTERNAL_ERROR',
    'DOMAIN_INIT_ERROR': 'DOMAIN_INIT_ERROR',
    'SYSTEM_SETUP_REQUIRED': 'SYSTEM_SETUP_REQUIRED',
    'INFRASTRUCTURE_OFFLINE': 'INFRASTRUCTURE_OFFLINE',
    'RATE_LIMITED': 'RATE_LIMITED',
    'INVALID_CREDENTIALS': 'INVALID_CREDENTIALS',
    'SERVICE_NOT_CONFIGURED': 'SERVICE_NOT_CONFIGURED',
    'UPSTREAM_SERVICE_ERROR': 'UPSTREAM_SERVICE_ERROR',
  };
}
