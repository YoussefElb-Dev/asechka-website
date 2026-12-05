const REDACTED_KEYS = /(pass|secret|cookie|token|auth|key|caption|text|note|message|body|prompt|position|lat|lon)/i;

function sanitize(value, depth = 0) {
  if (value === null || value === undefined) return value;
  if (typeof value === 'number' || typeof value === 'boolean') return value;
  if (typeof value === 'string') return value.length > 160 ? value.slice(0, 160) + '…' : value;
  if (depth >= 2) return '[truncated]';
  if (Array.isArray(value)) return value.slice(0, 8).map(item => sanitize(item, depth + 1));
  if (typeof value === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(value)) {
      if (REDACTED_KEYS.test(k)) continue;
      out[k] = sanitize(v, depth + 1);
    }
    return out;
  }
  return String(value);
}

function emit(level, event, meta = {}) {
  const entry = {
    ts: new Date().toISOString(),
    level,
    event: String(event || 'log'),
    ...sanitize(meta),
  };
  const line = JSON.stringify(entry);
  if (level === 'error') console.error(line);
  else if (level === 'warn') console.warn(line);
  else console.log(line);
}

export const logInfo = (event, meta) => emit('info', event, meta);
export const logWarn = (event, meta) => emit('warn', event, meta);
export const logError = (event, meta) => emit('error', event, meta);
