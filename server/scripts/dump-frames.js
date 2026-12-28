// Records every frame the relay sends during a scripted session and writes them
// as JSON lines. The Swift test suite decodes this file to prove wire compatibility.
//   node scripts/dump-frames.js ../macos/Tests/WalkieKitTests/Fixtures/server-frames.jsonl
import { writeFileSync } from 'node:fs';
import WebSocket from 'ws';
import { buildServer } from '../src/server.js';

const out = process.argv[2] ?? 'server-frames.jsonl';
const server = buildServer({ config: { port: 0, host: '127.0.0.1' }, logger: { info() {}, warn() {}, error: console.error } });
const { port } = await server.listen();
const frames = [];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function client(name) {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/ws`);
  const inbox = [];
  ws.on('message', (raw) => { const f = JSON.parse(raw.toString()); frames.push(f); inbox.push(f); });
  await new Promise((r) => ws.once('open', r));
  return { ws, inbox, send: (type, data = {}) => ws.send(JSON.stringify({ type, data })), name };
}

const a = await client('Ana');
const b = await client('Ben');
a.send('join_room', { create: true, auth: { provider: 'anonymous', displayName: 'Ana' } });
await sleep(50);
const code = a.inbox.find((f) => f.type === 'room_joined').data.room.roomCode;
b.send('join_room', { roomCode: code, auth: { displayName: 'Ben' } });
await sleep(50);
const benId = b.inbox.find((f) => f.type === 'room_joined').data.self.userId;
a.send('send_message', { text: 'hi @Ben', mentions: [benId] });
await sleep(10);
a.send('send_message', { text: 'x'.repeat(server.config.maxMessageChars + 1) }); // too_long error
await sleep(200);
b.send('send_message', { text: 'ship it?', requiresConfirmation: true });
await sleep(80);
const conf = a.inbox.find((f) => f.type === 'message' && f.data.message.kind === 'confirmation').data.message;
a.send('confirm_message', { messageId: conf.id });
await sleep(200);
const hi = b.inbox.find((f) => f.type === 'message').data.message;
b.send('reply_thread', { messageId: hi.id, text: 'yo' });
await sleep(80);
const thread = a.inbox.find((f) => f.type === 'thread_updated').data.thread;
a.send('reply_thread', { threadId: thread.id, text: 'all good?', requiresConfirmation: true });
await sleep(50);
a.send('close_thread', { threadId: thread.id });
await sleep(50);
b.send('presence_update', { state: 'idle' });
b.send('heartbeat');
b.send('leave_room');
await sleep(80);

writeFileSync(out, frames.map((f) => JSON.stringify(f)).join('\n') + '\n');
console.log(`wrote ${frames.length} frames (${[...new Set(frames.map((f) => f.type))].join(', ')}) to ${out}`);
a.ws.close(); b.ws.close();
await server.close();
