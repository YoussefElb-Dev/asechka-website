import { DurableObject } from 'cloudflare:workers';
import { SqliteKvEngine } from './kv-engine.js';

/**
 * Single-writer SQLite-backed Durable Object for all hot, ephemeral, and
 * atomic couple state (Together hearts/vibes/Love Jar/daily prompt,
 * Live Location positions, Time Vault presence & chunked upload staging).
 */
export class StateStoreDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.engine = new SqliteKvEngine(ctx.storage.sql);
  }

  async _scheduleExpiryAlarm(exSeconds) {
    if (!Number.isFinite(Number(exSeconds)) || Number(exSeconds) <= 0) return;
    const target = Date.now() + Math.round(Number(exSeconds) * 1000) + 1000;
    const existing = await this.ctx.storage.getAlarm();
    if (existing === null || target < existing) {
      await this.ctx.storage.setAlarm(target);
    }
  }

  async kvGet(key) {
    return this.engine.get(key);
  }

  async kvMGet(keys) {
    return this.engine.mGet(keys);
  }

  async kvSet(key, value, options = {}) {
    const result = this.engine.set(key, value, options);
    if (result === 'OK' && options?.EX) {
      await this._scheduleExpiryAlarm(options.EX);
    }
    return result;
  }

  async kvDel(keys) {
    return this.engine.del(keys);
  }

  async kvCas(key, expected, value, exSeconds = null) {
    const result = this.engine.cas(key, expected, value, exSeconds);
    if (result === 1 && exSeconds) {
      await this._scheduleExpiryAlarm(exSeconds);
    }
    return result;
  }

  async kvLocationStart(ownerKey, pointKey, ownerValue) {
    return this.engine.locationStart(ownerKey, pointKey, ownerValue);
  }

  async kvLocationCas(ownerKey, pointKey, expectedOwner, nextPoint, exSeconds, capturedAt) {
    const result = this.engine.locationCas(
      ownerKey,
      pointKey,
      expectedOwner,
      nextPoint,
      exSeconds,
      capturedAt
    );
    if (result === 1 && nextPoint && exSeconds) {
      await this._scheduleExpiryAlarm(exSeconds);
    }
    return result;
  }

  async alarm() {
    const nextAt = this.engine.purgeExpired();
    if (nextAt !== null) {
      await this.ctx.storage.setAlarm(Math.max(Date.now() + 1000, nextAt + 1000));
    }
  }
}
