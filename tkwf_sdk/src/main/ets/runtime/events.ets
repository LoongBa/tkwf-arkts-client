import { parseJsonText, WireObject } from './json_decode';

/** A single domain event carried on the RPC response side-channel (ADR33). */
export class RpcEventData {
  readonly name: string;
  readonly type: string;
  readonly data: Object | null;
  readonly timestamp: string;
  readonly triggeredBy: string | null;
  readonly correlationId: string | null;

  constructor(
    name: string,
    type: string,
    data: Object | null,
    timestamp: string,
    triggeredBy: string | null = null,
    correlationId: string | null = null,
  ) {
    this.name = name;
    this.type = type;
    this.data = data;
    this.timestamp = timestamp;
    this.triggeredBy = triggeredBy;
    this.correlationId = correlationId;
  }

  toJson(): WireObject {
    const out: WireObject = {
      'name': this.name,
      'type': this.type,
      'data': this.data,
      'timestamp': this.timestamp,
    };
    if (this.triggeredBy !== null) {
      out['triggeredBy'] = this.triggeredBy;
    }
    if (this.correlationId !== null) {
      out['correlationId'] = this.correlationId;
    }
    return out;
  }
}

function isObjectValue(value: Object | null | undefined): boolean {
  return value !== null && value !== undefined && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Tolerant envelope parser: malformed entries are skipped individually. Accepts
 * an already-decoded object or a JSON string; returns [] on malformed input.
 */
export function parseRpcEventEnvelope(
  raw: Object | null | undefined,
): Array<RpcEventData> {
  let env: Object | null | undefined = raw;
  if (typeof raw === 'string') {
    try {
      env = parseJsonText(raw);
    } catch (err) {
      return [];
    }
  }
  if (!isObjectValue(env)) {
    return [];
  }
  const record = env as WireObject;
  const events = record['events'];
  if (!Array.isArray(events)) {
    return [];
  }
  const out: Array<RpcEventData> = [];
  const list = events as Array<Object | null>;
  for (const item of list) {
    if (!isObjectValue(item)) {
      continue;
    }
    const event = item as WireObject;
    const name = event['name'];
    const type = event['type'];
    const timestamp = event['timestamp'];
    if (typeof name !== 'string' || typeof type !== 'string' || typeof timestamp !== 'string') {
      continue;
    }
    const rawData = event['data'];
    const emptyData: WireObject = {};
    // v4.10.172: missing/null data normalizes to an empty object, matching TS/Dart.
    const data: Object | null =
      rawData === undefined || rawData === null ? emptyData : rawData;
    const rawTriggeredBy = event['triggeredBy'];
    const triggeredBy = typeof rawTriggeredBy === 'string' ? rawTriggeredBy : null;
    const rawCorrelationId = event['correlationId'];
    const correlationId = typeof rawCorrelationId === 'string' ? rawCorrelationId : null;
    out.push(new RpcEventData(name, type, data, timestamp, triggeredBy, correlationId));
  }
  return out;
}

/** Process-local event bus for RPC-carried events (best-effort side-channel). */
export class TkwfEventBus {
  private handlers: Map<string, Array<(event: RpcEventData) => void>> = new Map();

  on(eventName: string, handler: (event: RpcEventData) => void): () => void {
    let list = this.handlers.get(eventName);
    if (list === undefined) {
      list = [];
      this.handlers.set(eventName, list);
    }
    list.push(handler);
    let active = true;
    return () => {
      if (!active) {
        return;
      }
      active = false;
      this.off(eventName, handler);
    };
  }

  off(eventName: string, handler: (event: RpcEventData) => void): void {
    const list = this.handlers.get(eventName);
    if (list === undefined) {
      return;
    }
    const index = list.indexOf(handler);
    if (index >= 0) {
      list.splice(index, 1);
    }
    if (list.length === 0) {
      this.handlers.delete(eventName);
    }
  }

  emit(event: RpcEventData): void {
    if (event.name.length === 0) {
      return;
    }
    const list = this.handlers.get(event.name);
    if (list === undefined) {
      return;
    }
    const snapshot = list.slice();
    for (const handler of snapshot) {
      try {
        handler(event);
      } catch (err) {
        // Best-effort side-channel: never propagate handler failures.
      }
    }
  }

  dispatch(envelope: Array<RpcEventData>): void {
    for (const event of envelope) {
      this.emit(event);
    }
  }

  clear(): void {
    this.handlers.clear();
  }
}
