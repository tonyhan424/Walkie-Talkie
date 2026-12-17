import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { buildServer } from '../src/server.js';

let server;
let url;
const quiet = { info() {}, warn() {}, error: console.error };

before(async () => {
  server = buildServer({
    config: { port: 0, host: '127.0.0.1', sendCooldownMs: 300, maxMessageChars: 20, emptyRoomTtlMs: 50 },
    logger: quiet,
  });
  const addr = await server.listen();
  url = `ws://127.0.0.1:${addr.port}/ws`;
});

after(async () => { await server.close(); });

/** Test client that buffers frames and lets tests await a specific event type. */
async function client(displayName) {
  const ws = new WebSocket(url);
  const inbox = [];
  const waiters = [];
  ws.on('message', (raw) => {
    const frame = JSON.parse(raw.toString());
    const i = waiters.findIndex((w) => w.match(frame));
    if (i >= 0) waiters.splice(i, 1)[0].resolve(frame);
    else inbox.push(frame);
  });
  await new Promise((r) => ws.once('open', r));
  const api = {
    ws,
    displayName,
    send: (type, data = {}) => ws.send(JSON.stringify({ type, data })),
    next: (type, pred = () => true, timeoutMs = 1000) => {
      const match = (f) => f.type === type && pred(f.data);
      const i = inbox.findIndex(match);
      if (i >= 0) return Promise.resolve(inbox.splice(i, 1)[0]);
      return new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error(`${displayName}: timed out waiting for ${type}`)), timeoutMs);
        waiters.push({ match, resolve: (f) => { clearTimeout(t); resolve(f); } });
      });
    },
    nothing: async (type, ms = 150) => {
      await new Promise((r) => setTimeout(r, ms));
      assert.ok(!inbox.some((f) => f.type === type), `${displayName} unexpectedly got ${type}`);
    },
    close: () => ws.close(),
  };
  return api;
}

async function room(...names) {
  const [first, ...rest] = await Promise.all(names.map(client));
  first.send('join_room', { create: true, auth: { provider: 'anonymous', displayName: first.displayName } });
  const joined = (await first.next('room_joined')).data;
  first.self = joined.self;
  for (const c of rest) {
    c.send('join_room', { roomCode: joined.room.roomCode.toLowerCase(), auth: { displayName: c.displayName } });
    c.self = (await c.next('room_joined')).data.self;
  }
  return { code: joined.room.roomCode, joined, clients: [first, ...rest] };
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

test('create + join with a short room code', async () => {
  const { code, joined, clients: [a, b] } = await room('Ana', 'Ben');
  assert.match(code, /^[A-Z2-9]{6}$/);
  assert.match(joined.room.roomId, /^room_/);
  assert.equal(joined.limits.maxMessageChars, 20);
  const evt = await a.next('member_joined');
  assert.equal(evt.data.member.displayName, 'Ben');
  a.close(); b.close();
});

test('normal message is broadcast to others only, not to the sender', async () => {
  const { clients: [a, b, c] } = await room('A', 'B', 'C');
  a.send('send_message', { text: '  hello   team ', mentions: [b.self.userId, 'usr_bogus'] });
  const ack = await a.next('send_ack');
  assert.ok(ack.data.cooldownUntil > Date.now());
  const mb = await b.next('message');
  const mc = await c.next('message');
  assert.equal(mb.data.message.text, 'hello team');
  assert.equal(mb.data.message.kind, 'normal');
  assert.deepEqual(mb.data.message.mentions, [b.self.userId]);
  assert.equal(mc.data.message.id, mb.data.message.id);
  await a.nothing('message');
  [a, b, c].forEach((x) => x.close());
});

test('character cap and cooldown are enforced server-side', async () => {
  const { clients: [a, b] } = await room('A', 'B');
  a.send('send_message', { text: 'x'.repeat(21) });
  assert.equal((await a.next('error')).data.code, 'too_long');
  a.send('send_message', { text: '👍🏽'.repeat(20) }); // 20 graphemes is allowed
  await a.next('send_ack');
  a.send('send_message', { text: 'again' });
  const err = await a.next('error');
  assert.equal(err.data.code, 'cooldown');
  assert.ok(err.data.retryAfterMs > 0 && err.data.retryAfterMs <= 300);
  await sleep(320);
  a.send('send_message', { text: 'again' });
  await a.next('send_ack');
  a.close(); b.close();
});

test('confirmation tracks who confirmed and resolves when everyone has', async () => {
  const { code, clients: [a, b, c] } = await room('A', 'B', 'C');
  a.send('send_message', { text: 'deploy ok?', requiresConfirmation: true });
  const msg = (await b.next('message')).data.message;
  assert.equal(msg.kind, 'confirmation');
  await c.next('message');

  a.send('confirm_message', { messageId: msg.id });
  assert.equal((await a.next('error')).data.code, 'forbidden');

  b.send('confirm_message', { messageId: msg.id });
  const upd = await a.next('confirmation_updated');
  assert.deepEqual(upd.data.confirmedUserIds, [b.self.userId]);
  assert.equal(upd.data.confirmedBy, b.self.userId);

  // A late joiner sees it as pending.
  const d = await client('D');
  d.send('join_room', { roomCode: code, auth: { displayName: 'D' } });
  const snap = (await d.next('room_joined')).data;
  assert.equal(snap.confirmations.length, 1);
  assert.deepEqual(snap.confirmations[0].confirmedUserIds, [b.self.userId]);
  d.close();

  c.send('confirm_message', { messageId: msg.id });
  await a.next('confirmation_updated', (x) => x.confirmedBy === c.self.userId);
  const resolved = await a.next('confirmation_resolved');
  assert.equal(resolved.data.messageId, msg.id);
  [a, b, c].forEach((x) => x.close());
});

test('reply promotes a message into a thread; close deletes it and broadcasts a note', async () => {
  const { code, clients: [a, b, c] } = await room('A', 'B', 'C');
  a.send('send_message', { text: 'lunch?' });
  const msg = (await b.next('message')).data.message;
  await c.next('message');

  b.send('reply_thread', { messageId: msg.id, text: 'yes' });
  const created = await a.next('thread_updated');
  assert.equal(created.data.reason, 'created');
  assert.equal(created.data.thread.root.id, msg.id);
  assert.equal(created.data.thread.replies.length, 1);
  await b.next('send_ack');

  await sleep(320);
  c.send('reply_thread', { messageId: msg.id, text: 'me too' });
  const second = await a.next('thread_updated', (x) => x.reason === 'reply');
  assert.equal(second.data.thread.id, created.data.thread.id);
  assert.equal(second.data.thread.replies.length, 2);

  // Rejoining clients receive active threads in room_joined.
  const d = await client('D');
  d.send('join_room', { roomCode: code, auth: { displayName: 'D' } });
  const snap = (await d.next('room_joined')).data;
  assert.equal(snap.threads.length, 1);

  c.send('close_thread', { threadId: created.data.thread.id });
  const closed = await a.next('thread_closed');
  assert.equal(closed.data.closedBy, c.self.userId);
  const note = await a.next('message', (x) => x.message.kind === 'system');
  assert.equal(note.data.message.text, 'C deleted thread');
  await c.nothing('message');

  // Closing twice is a no-op; replying to a closed thread fails.
  c.send('close_thread', { threadId: created.data.thread.id });
  b.send('reply_thread', { threadId: created.data.thread.id, text: 'hm' });
  assert.equal((await b.next('error')).data.code, 'not_found');
  [a, b, c, d].forEach((x) => x.close());
});

test('presence updates fan out and leaving notifies the room', async () => {
  const { clients: [a, b] } = await room('A', 'B');
  b.send('presence_update', { state: 'idle' });
  const p = await a.next('presence_update', (x) => x.userId === b.self.userId);
  assert.equal(p.data.presence, 'idle');
  b.send('leave_room');
  const left = await a.next('member_left');
  assert.equal(left.data.userId, b.self.userId);
  a.close(); b.close();
});

test('reconnecting with the same anonymous userId keeps identity', async () => {
  const a = await client('A');
  const userId = 'usr_testdevice1234';
  a.send('join_room', { create: true, auth: { displayName: 'A', userId } });
  const j = (await a.next('room_joined')).data;
  assert.equal(j.self.userId, userId);
  a.close();
  await sleep(20);
  const again = await client('A');
  again.send('join_room', { roomCode: j.room.roomCode, auth: { displayName: 'A', userId } });
  const j2 = (await again.next('room_joined')).data;
  assert.equal(j2.self.userId, userId);
  again.send('heartbeat');
  await again.next('heartbeat_ack');
  again.close();
});

test('unknown events and bad JSON return errors without killing the socket', async () => {
  const a = await client('A');
  a.ws.send('nope');
  assert.equal((await a.next('error')).data.code, 'bad_request');
  a.send('teleport');
  assert.equal((await a.next('error')).data.code, 'unknown_event');
  a.send('send_message', { text: 'hi' });
  assert.equal((await a.next('error')).data.code, 'not_in_room');
  a.close();
});
