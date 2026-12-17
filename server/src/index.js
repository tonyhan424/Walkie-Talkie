import { buildServer } from './server.js';

const server = buildServer();
const address = await server.listen();
console.log(`[walkie-relay] listening on ws://${address.address}:${address.port}/ws`);
console.log(`[walkie-relay] limits: ${server.config.maxMessageChars} chars, ${server.config.sendCooldownMs / 1000}s cooldown`);

const shutdown = async (signal) => {
  console.log(`[walkie-relay] ${signal} received, shutting down`);
  await server.close();
  process.exit(0);
};
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
