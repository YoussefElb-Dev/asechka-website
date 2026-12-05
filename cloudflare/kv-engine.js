/**
 * Strongly-consistent SQLite KV engine used inside StateStoreDO.
 * Supports TTL (EX), NX, atomic CAS, and Live Location START/CAS semantics
 * so existing Together, Live Location, and Time Vault modules run natively
 * on Cloudflare Durable Objects without an external Redis server.
 */
export class SqliteKvEngine {
  constructor(sql, { now = () => Date.now() } = {}) {
    this.sql = sql;
    this.now = now;
    this.initialized = false;
  }

  init() {
    if (this.initialized) return;
    this.sql.exec(
      'CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL, expires_at INTEGER)'
    );
    this.sql.exec(
      'CREATE INDEX IF NOT EXISTS idx_kv_expires ON kv(expires_at) WHERE expires_at IS NOT NULL'
    );
    this.initialized = true;
  }

  _readRow(key, nowMs = this.now()) {
    this.init();
    const rows = [...this.sql.exec('SELECT v, expires_at FROM kv WHERE k = ?', key)];
    if (!rows.length) return null;
    const row = rows[0];
    if (row.expires_at !== null && row.expires_at !== undefined && Number(row.expires_at) <= nowMs) {
      this.sql.exec('DELETE FROM kv WHERE k = ?', key);
      return null;
    }
    return String(row.v);
  }

  get(key) {
    return this._readRow(key);
  }

  mGet(keys) {
    const nowMs = this.now();
    return (Array.isArray(keys) ? keys : []).map(key => this._readRow(key, nowMs));
  }

  set(key, value, options = {}) {
    this.init();
    const nowMs = this.now();
    if (options && options.NX) {
      const existing = this._readRow(key, nowMs);
      if (existing !== null) return null;
    }
    const ex = options && Number.isFinite(Number(options.EX)) && Number(options.EX) > 0
      ? nowMs + Math.round(Number(options.EX) * 1000)
      : null;
    this.sql.exec(
      'INSERT INTO kv (k, v, expires_at) VALUES (?, ?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v, expires_at = excluded.expires_at',
      key,
      String(value),
      ex
    );
    return 'OK';
  }

  del(keys) {
    this.init();
    const list = Array.isArray(keys) ? keys : [keys];
    let removed = 0;
    for (const key of list) {
      if (typeof key !== 'string') continue;
      const had = this._readRow(key) !== null;
      this.sql.exec('DELETE FROM kv WHERE k = ?', key);
      if (had) removed++;
    }
    return removed;
  }

  cas(key, expected, value, exSeconds = null) {
    this.init();
    const nowMs = this.now();
    const current = this._readRow(key, nowMs) ?? '';
    if (current !== (expected ?? '')) return 0;
    const ex = Number.isFinite(Number(exSeconds)) && Number(exSeconds) > 0
      ? nowMs + Math.round(Number(exSeconds) * 1000)
      : null;
    this.sql.exec(
      'INSERT INTO kv (k, v, expires_at) VALUES (?, ?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v, expires_at = excluded.expires_at',
      key,
      String(value),
      ex
    );
    return 1;
  }

  locationStart(ownerKey, pointKey, ownerValue) {
    this.init();
    this.sql.exec(
      'INSERT INTO kv (k, v, expires_at) VALUES (?, ?, NULL) ON CONFLICT(k) DO UPDATE SET v = excluded.v, expires_at = NULL',
      ownerKey,
      String(ownerValue)
    );
    this.sql.exec('DELETE FROM kv WHERE k = ?', pointKey);
    return 1;
  }

  locationCas(ownerKey, pointKey, expectedOwner, nextPoint, exSeconds, capturedAt) {
    this.init();
    const nowMs = this.now();
    const owner = this._readRow(ownerKey, nowMs) ?? '';
    if (owner !== (expectedOwner ?? '')) return 0;
    if (!nextPoint) {
      this.sql.exec('DELETE FROM kv WHERE k = ?', ownerKey);
      this.sql.exec('DELETE FROM kv WHERE k = ?', pointKey);
      return 1;
    }
    const oldPointRaw = this._readRow(pointKey, nowMs);
    if (oldPointRaw) {
      try {
        const parsed = JSON.parse(oldPointRaw);
        if (Number(parsed.capturedAt) > Number(capturedAt)) return -1;
      } catch {
        // Ignore malformed legacy entry and overwrite with fresh validated point.
      }
    }
    const ex = Number.isFinite(Number(exSeconds)) && Number(exSeconds) > 0
      ? nowMs + Math.round(Number(exSeconds) * 1000)
      : null;
    this.sql.exec(
      'INSERT INTO kv (k, v, expires_at) VALUES (?, ?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v, expires_at = excluded.expires_at',
      pointKey,
      String(nextPoint),
      ex
    );
    return 1;
  }

  incrWindow(key, windowSeconds, limit) {
    this.init();
    const nowMs = this.now();
    const winMs = Math.max(1, Math.round(Number(windowSeconds) * 1000));
    const rows = [...this.sql.exec('SELECT v, expires_at FROM kv WHERE k = ?', key)];
    let count = 0;
    let expiresAt = nowMs + winMs;
    if (rows.length) {
      const row = rows[0];
      if (row.expires_at !== null && row.expires_at !== undefined && Number(row.expires_at) > nowMs) {
        count = Number(row.v) || 0;
        expiresAt = Number(row.expires_at);
      }
    }
    count += 1;
    this.sql.exec(
      'INSERT INTO kv (k, v, expires_at) VALUES (?, ?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v, expires_at = excluded.expires_at',
      key,
      String(count),
      expiresAt
    );
    return {
      allowed: count <= limit,
      count,
      remaining: Math.max(0, limit - count),
      retryAfterSec: Math.max(1, Math.ceil((expiresAt - nowMs) / 1000)),
      expiresAt,
    };
  }

  listByPrefix(prefix) {
    this.init();
    const nowMs = this.now();
    const rows = [...this.sql.exec('SELECT k, v, expires_at FROM kv WHERE k LIKE ?', `${prefix}%`)];
    const out = [];
    for (const row of rows) {
      if (row.expires_at !== null && row.expires_at !== undefined && Number(row.expires_at) <= nowMs) {
        this.sql.exec('DELETE FROM kv WHERE k = ?', row.k);
        continue;
      }
      out.push({ key: String(row.k), value: String(row.v), expiresAt: row.expires_at === null ? null : Number(row.expires_at) });
    }
    return out;
  }

  purgeExpired() {
    this.init();
    const nowMs = this.now();
    this.sql.exec('DELETE FROM kv WHERE expires_at IS NOT NULL AND expires_at <= ?', nowMs);
    const nextRows = [...this.sql.exec('SELECT MIN(expires_at) AS next_at FROM kv WHERE expires_at IS NOT NULL')];
    const nextAt = nextRows[0]?.next_at;
    return nextAt !== null && nextAt !== undefined ? Number(nextAt) : null;
  }
}
