import http from 'node:http';
import { WebSocketServer } from 'ws';
import { config as defaultConfig } from './config.js';
import { createRelay } from './relay.js';
import { InMemoryRoomRepository } from './store/InMemoryRoomRepository.js';
import { LocalHub } from './transport/LocalHub.js';
import { Connection } from './transport/Connection.js';
import { AnonymousAuthVerifier, AuthRegistry } from './auth.js';

/**
 * Builds (but does not start) the relay. Every dependency is injectable so tests
 * and future deployments can swap the store, hub, or auth providers.
 */
export function buildServer(overrides = {}) {
  const config = { ...defaultConfig, ...overrides.config };
  const logger = overrides.logger ?? console;
  const now = overrides.now ?? (() => Date.now());
  const repo = overrides.repo ?? new InMemoryRoomRepository({ now });
  const hub = overrides.hub ?? new LocalHub();
  const auth = overrides.auth ?? new AuthRegistry({
    anonymous: new AnonymousAuthVerifier({ maxDisplayNameChars: config.maxDisplayNameChars }),
  });

  const relay = createRelay({ repo, hub, auth, config, now, logger });

  const httpServer = http.createServer((req, res) => {
    if (req.url === '/healthz') {
      res.writeHead(200, { 'content-type': 'application/json' });
      res.end(JSON.stringify({ ok: true }));
      return;
    }
    res.writeHead(404).end();
  });

  const wss = new WebSocketServer({ server: httpServer, path: '/ws', maxPayload: config.maxPayloadBytes });
  const connections = new Set();

  wss.on('connection', (socket) => {
    const conn = new Connection(socket, { now });
    connections.add(conn);
    // Process frames from one socket strictly in order.
    let queue = Promise.resolve();
    socket.on('message', (raw, isBinary) => {
      conn.lastSeenAt = now();
      if (isBinary) return;
      queue = queue.then(() => relay.router.dispatch(conn, raw.toString()));
    });
    socket.on('close', () => {
      connections.delete(conn);
      queue = queue.then(() => relay.onDisconnect(conn)).catch((err) => logger.error('[server] disconnect', err));
    });
    socket.on('error', (err) => logger.warn?.('[server] socket error', err.message));
  });

  const sweep = setInterval(() => {
    const cutoff = now() - config.heartbeatTimeoutMs;
    for (const conn of connections) if (conn.lastSeenAt < cutoff) conn.socket.terminate();
  }, Math.min(config.heartbeatTimeoutMs, 15_000));
  sweep.unref();

  return {
    config,
    repo,
    hub,
    httpServer,
    listen: () => new Promise((resolve) => {
      httpServer.listen(config.port, config.host, () => resolve(httpServer.address()));
    }),
    close: async () => {
      clearInterval(sweep);
      relay.dispose();
      for (const c of connections) c.socket.terminate();
      await new Promise((resolve) => wss.close(() => resolve()));
      await new Promise((resolve) => httpServer.close(() => resolve()));
    },
  };
}
