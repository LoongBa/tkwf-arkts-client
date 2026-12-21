import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { TkwfCancelToken, cancellationError } from './cancel';
import { DomainClientError, TkwfErrorCodes } from './error';
import { parseJsonText, stringifyJson, WireObject } from './json_decode';
import {
  TkwfHeaders,
  TkwfHttpClient,
  TkwfHttpRequest,
  TkwfHttpResponse,
} from './transport';

/**
 * Default HTTP client backed by `@kit.NetworkKit` http.
 *
 * HarmonyOS http creates one request task per call and requires `destroy()`
 * after completion; cancellation/timeout destroys the task immediately so the
 * underlying socket is released. Network failures (BusinessError 2300001..
 * 2300999) map to `NETWORK_ERROR`; explicit `TkwfCallOptions.timeoutMs` is
 * enforced by the runtime timeout token, which yields `TIMEOUT` instead.
 *
 * `connectTimeoutMs` / `readTimeoutMs` are socket-level limits for
 * `http.HttpRequestOptions` (default 60000 ms, must be positive finite); they
 * are independent from the per-call `timeoutMs` cancellation budget.
 */
export class HarmonyHttpClient implements TkwfHttpClient {
  private readonly connectTimeoutMs: number;
  private readonly readTimeoutMs: number;

  constructor(connectTimeoutMs: number = 60000, readTimeoutMs: number = 60000) {
    if (
      !Number.isFinite(connectTimeoutMs) ||
      connectTimeoutMs <= 0 ||
      !Number.isFinite(readTimeoutMs) ||
      readTimeoutMs <= 0
    ) {
      throw new DomainClientError(
        'HarmonyHttpClient timeouts must be positive finite milliseconds.',
        TkwfErrorCodes.invalidArgument,
      );
    }
    this.connectTimeoutMs = connectTimeoutMs;
    this.readTimeoutMs = readTimeoutMs;
  }

  send(
    request: TkwfHttpRequest,
    cancelToken: TkwfCancelToken | null,
  ): Promise<TkwfHttpResponse> {
    if (cancelToken !== null && cancelToken.cancelled) {
      return Promise.reject(cancellationError(cancelToken));
    }
    return new Promise<TkwfHttpResponse>((resolve, reject) => {
      let settled = false;
      let unsubscribe: (() => void) | null = null;
      const task = http.createHttp();

      const cleanup = (): void => {
        if (unsubscribe !== null) {
          unsubscribe();
          unsubscribe = null;
        }
      };
      const destroyTask = (): void => {
        try {
          task.destroy();
        } catch (err) {
          // destroy() is best-effort once the task has already finished.
        }
      };
      const rejectFor = (error: DomainClientError): void => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        destroyTask();
        reject(error);
      };

      if (cancelToken !== null) {
        unsubscribe = cancelToken.onCancel(() => {
          rejectFor(cancellationError(cancelToken));
        });
      }
      if (settled) {
        // The token fired synchronously while subscribing.
        return;
      }

      const options: http.HttpRequestOptions = {
        method: request.method === 'POST'
          ? http.RequestMethod.POST
          : http.RequestMethod.GET,
        header: request.headers,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        connectTimeout: this.connectTimeoutMs,
        readTimeout: this.readTimeoutMs,
        maxLimit: 10 * 1024 * 1024,
      };
      if (request.body !== null) {
        options.extraData = request.body;
      }

      task.request(request.url, options).then((response: http.HttpResponse) => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        try {
          const headers = normalizeResponseHeaders(response.header);
          const body = responseBodyToString(response.result);
          const status = Number(response.responseCode);
          destroyTask();
          resolve(new TkwfHttpResponse(status, headers, body));
        } catch (err) {
          destroyTask();
          reject(new DomainClientError(
            'Invalid HTTP response',
            TkwfErrorCodes.networkError,
            { causeError: err as Error },
          ));
        }
      }).catch((err: Object) => {
        if (settled) {
          return;
        }
        const businessError = err as BusinessError;
        const message = businessError.message === undefined
          ? 'HTTP request failed'
          : '[' + businessError.code.toString() + '] ' + businessError.message;
        rejectFor(new DomainClientError('Network error', TkwfErrorCodes.networkError, {
          causeError: new Error(message),
        }));
      });
    });
  }

  async close(): Promise<void> {
    // Each call creates and destroys its own HttpRequest task.
  }
}

function responseBodyToString(result: string | Object | ArrayBuffer): string {
  if (typeof result === 'string') {
    return result;
  }
  if (result instanceof ArrayBuffer) {
    const decoder = new util.TextDecoder();
    return decoder.decodeToString(new Uint8Array(result));
  }
  return stringifyJson(result as WireObject);
}

function headerValueToString(value: Object | null | undefined): string | null {
  if (value === null || value === undefined) {
    return null;
  }
  if (
    typeof value === 'string' ||
    typeof value === 'number' ||
    typeof value === 'boolean'
  ) {
    return String(value);
  }
  return null;
}

function normalizeResponseHeaders(raw: Object): TkwfHeaders {
  const out: TkwfHeaders = {};
  let parsed: WireObject | null = null;
  if (typeof raw === 'string') {
    try {
      const decoded = parseJsonText(raw);
      if (decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
        parsed = decoded as WireObject;
      }
    } catch (err) {
      return out;
    }
  } else if (typeof raw === 'object' && !Array.isArray(raw)) {
    parsed = raw as WireObject;
  }
  if (parsed === null) {
    return out;
  }
  const keys = Object.keys(parsed);
  for (const key of keys) {
    const text = headerValueToString(parsed[key]);
    if (text !== null) {
      out[key.toLowerCase()] = text;
    }
  }
  return out;
}
