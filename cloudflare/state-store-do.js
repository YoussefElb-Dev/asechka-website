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
    if (result === 'OK' && typeof key === 'string' && (key.endsWith(':hot') || key.startsWith('asechka:snapshot:'))) {
      this._broadcastSync(key);
    }
    return result;
  }

  _broadcastSync(key) {
    try {
      const sockets = this.ctx.getWebSockets ? this.ctx.getWebSockets() : [];
      if (!sockets.length) return;
      const msg = JSON.stringify({
        type: 'sync',
        channel: key.includes('together') ? 'together' : 'all',
        ts: Date.now(),
      });
      for (const ws of sockets) {
        try { ws.send(msg); } catch {}
      }
    } catch {}
  }

  async fetch(request) {
    if (request.headers.get('upgrade')?.toLowerCase() === 'websocket') {
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      this.ctx.acceptWebSocket(server);
      try {
        server.send(JSON.stringify({ type: 'connected', ts: Date.now() }));
      } catch {}
      return new Response(null, { status: 101, webSocket: client });
    }
    return new Response('Expected WebSocket', { status: 426 });
  }

  async webSocketMessage(ws, message) {
    try {
      if (message === 'ping' || (typeof message === 'string' && message.includes('"ping"'))) {
        ws.send(JSON.stringify({ type: 'pong', ts: Date.now() }));
      }
    } catch {}
  }

  async webSocketClose(ws, code, reason) {
    try { ws.close(code, reason); } catch {}
  }

  async webSocketError(ws) {
    try { ws.close(1011, 'Socket error'); } catch {}
  }

  async kvDel(keys) {
    return this.engine.del(keys);
  }

  async kvCas(key, expected, value, exSeconds = null) {
    const result = this.engine.cas(key, expected, value, exSeconds);
    if (result === 1) {
      if (exSeconds) {
        await this._scheduleExpiryAlarm(exSeconds);
      }
      if (typeof key === 'string' && (key.endsWith(':hot') || key.startsWith('asechka:snapshot:'))) {
        this._broadcastSync(key);
      }
    }
    return result;
  }

  async kvIncrWindow(key, windowSeconds, limit) {
    const result = this.engine.incrWindow(key, windowSeconds, limit);
    if (windowSeconds) {
      await this._scheduleExpiryAlarm(windowSeconds);
    }
    return result;
  }

  async kvListPrefix(prefix) {
    return this.engine.listByPrefix(prefix);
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
