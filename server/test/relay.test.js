import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { buildServer } from '../src/server.js';

let server;
let url;
const quiet = { info() {}, warn() {}, error: console.error };

before(async () => {
  server = buildServer({
    config: { port: 0, host: '127.0.0.1', maxMessageChars: 20, emptyRoomTtlMs: 50, replyWindowMs: 200 },
    logger: quiet,
  });
  const addr = await server.listen();
  url = `ws://127.0.0.1:${addr.port}/ws`;
});

after(async () => { await server.close(); });

/** Test client that buffers frames and lets tests await a specific event type. */
async function client(displayName, to = url) {
  const ws = new WebSocket(to);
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
  const [first, ...rest] = await Promise.all(names.map((n) => client(n)));
  return join(first, rest);
}

async function join(first, rest) {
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
  assert.equal(ack.data.message.text, 'hello team');
  const mb = await b.next('message');
  const mc = await c.next('message');
  assert.equal(mb.data.message.text, 'hello team');
  assert.equal(mb.data.message.kind, 'normal');
  assert.deepEqual(mb.data.message.mentions, [b.self.userId]);
  assert.equal(mc.data.message.id, mb.data.message.id);
  await a.nothing('message');
  [a, b, c].forEach((x) => x.close());
});

test('character cap is enforced and messages can be sent back to back', async () => {
  const { clients: [a, b] } = await room('A', 'B');
  a.send('send_message', { text: 'x'.repeat(21) });
  assert.equal((await a.next('error')).data.code, 'too_long');
  a.send('send_message', { text: '👍🏽'.repeat(20) }); // 20 graphemes is allowed
  await a.next('send_ack');
  a.send('send_message', { text: 'again' });
  a.send('send_message', { text: 'and again' });
  await a.next('send_ack');
  await a.next('send_ack');
  await a.nothing('error');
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

test('a confirmation can be replied to after everyone confirmed, even long after it was sent', async () => {
  const { clients: [a, b] } = await room('A', 'B');
  a.send('send_message', { text: 'deploy ok?', requiresConfirmation: true });
  const msg = (await b.next('message')).data.message;
  await sleep(250); // past replyWindowMs
  b.send('confirm_message', { messageId: msg.id });
  await b.next('confirmation_resolved');
  b.send('reply_thread', { messageId: msg.id, text: 'done' });
  assert.equal((await a.next('thread_updated')).data.thread.root.id, msg.id);
  a.close(); b.close();
});

test('a thread reply can ask for confirmation', async () => {
  const { clients: [a, b, c] } = await room('A', 'B', 'C');
  a.send('send_message', { text: 'release today?' });
  const root = (await b.next('message')).data.message;
  await c.next('message');
  b.send('reply_thread', { messageId: root.id, text: 'freeze main?', requiresConfirmation: true });

  const { thread, reply } = (await a.next('thread_updated')).data;
  assert.equal(reply.requiresConfirmation, true);
  const ask = (await a.next('message')).data.message;
  assert.equal(ask.kind, 'confirmation');
  assert.equal(ask.id, reply.id);
  assert.equal(ask.threadId, thread.id);
  assert.equal((await b.next('send_ack')).data.message.id, reply.id);
  await b.nothing('message');

  // Answering the confirmation stays in the same thread.
  c.send('reply_thread', { messageId: ask.id, text: 'why?' });
  const next = (await a.next('thread_updated')).data;
  assert.equal(next.thread.id, thread.id);
  assert.equal(next.thread.replies.length, 2);
  assert.equal(next.reply.requiresConfirmation, undefined);

  // Closing the thread does not cancel the ask.
  a.send('close_thread', { threadId: thread.id });
  await a.next('thread_closed');
  a.send('confirm_message', { messageId: ask.id });
  c.send('confirm_message', { messageId: ask.id });
  assert.equal((await b.next('confirmation_resolved')).data.messageId, ask.id);
  [a, b, c].forEach((x) => x.close());
});

test('quiet threads clear for everyone, but not while a confirmation in them is pending', async () => {
  const own = buildServer({ config: { port: 0, host: '127.0.0.1', threadTtlMs: 200 }, logger: quiet });
  const { port } = await own.listen();
  const to = `ws://127.0.0.1:${port}/ws`;
  const { clients: [a, b] } = await join(await client('A', to), [await client('B', to)]);

  a.send('send_message', { text: 'lunch?' });
  const root = (await b.next('message')).data.message;
  b.send('reply_thread', { messageId: root.id, text: 'yes' });
  const { thread } = (await a.next('thread_updated')).data;
  await sleep(120);
  b.send('reply_thread', { threadId: thread.id, text: 'noon' });
  await a.nothing('thread_closed', 120); // the reply restarted the countdown
  assert.equal((await b.next('thread_closed')).data.threadId, thread.id);
  await a.next('thread_closed');
  await a.nothing('message', 20); // no "deleted thread" note

  // A reply that was being typed as it cleared brings the conversation back.
  a.send('reply_thread', { threadId: thread.id, text: 'ok?', requiresConfirmation: true });
  const back = (await b.next('thread_updated', (x) => x.reply.text === 'ok?')).data;
  assert.equal(back.thread.replies.length, 3);
  await b.nothing('thread_closed', 300);
  b.send('confirm_message', { messageId: back.reply.id });
  assert.equal((await b.next('thread_closed')).data.threadId, thread.id);
  a.close(); b.close();
  await own.close();
});

test('a whole room sending, replying and confirming at once loses nothing', async () => {
  const names = ['A', 'B', 'C', 'D', 'E', 'F'];
  const { clients } = await room(...names);
  const [a, ...others] = clients;
  a.send('send_message', { text: 'ready?', requiresConfirmation: true });
  const root = (await others[0].next('message')).data.message;

  others.forEach((c) => { c.send('reply_thread', { messageId: root.id, text: c.displayName }); });
  others.forEach((c) => { c.send('confirm_message', { messageId: root.id }); });
  const last = (await a.next('thread_updated', (x) => x.thread.replies.length === others.length)).data.thread;
  assert.deepEqual(last.replies.map((r) => r.text).sort(), names.slice(1));
  await a.next('confirmation_resolved');

  clients.forEach((c) => { for (let i = 0; i < 5; i += 1) c.send('send_message', { text: `${c.displayName}${i}` }); });
  for (const c of others) {
    for (let i = 0; i < 5; i += 1) {
      // Each person's messages arrive once and in order.
      const m = (await c.next('message', (x) => x.message.senderName === 'A' && x.message.kind === 'normal')).data.message;
      assert.equal(m.text, `A${i}`);
    }
  }
  clients.forEach((x) => x.close());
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
