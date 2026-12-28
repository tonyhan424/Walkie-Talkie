// Runs a private relay with two scripted teammates and launches the macOS app into
// their room. Normally started through ../scripts/demo.sh.
//   node scripts/demo.js <path to the WalkieTalkie binary>
import { spawn } from 'node:child_process';
import WebSocket from 'ws';
import { buildServer } from '../src/server.js';

const appPath = process.argv[2];
if (!appPath) {
  console.error('usage: node scripts/demo.js <path to WalkieTalkie binary>');
  process.exit(1);
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const quiet = { info() {}, log() {}, warn() {}, error: console.error };
const server = buildServer({ config: { host: '127.0.0.1', port: 0, sendCooldownMs: 1000 }, logger: quiet });
const { port } = await server.listen();
const url = `ws://127.0.0.1:${port}/ws`;

async function teammate(name, join) {
  const ws = new WebSocket(url);
  const inbox = [];
  const send = (type, data = {}) => ws.send(JSON.stringify({ type, data }));
  /** Resolves with the first frame (past or future) matching `test`, or null on timeout. */
  const waitFor = async (test, timeoutMs = Infinity) => {
    const deadline = Date.now() + timeoutMs;
    for (let i = 0; Date.now() < deadline;) {
      if (i < inbox.length) { if (test(inbox[i])) return inbox[i]; i += 1; } else await sleep(50);
    }
    return null;
  };
  ws.on('message', (raw) => inbox.push(JSON.parse(raw.toString())));
  await new Promise((resolve, reject) => { ws.once('open', resolve); ws.once('error', reject); });
  setInterval(() => send('heartbeat'), 20_000).unref();
  send('join_room', { ...join, auth: { provider: 'anonymous', displayName: name } });
  const { data } = await waitFor((f) => f.type === 'room_joined');
  /** Sends a room message and resolves with it once the relay accepts it. */
  const say = async (text, requiresConfirmation = false) => {
    const from = inbox.length;
    send('send_message', { text, requiresConfirmation, mentions: [] });
    const ack = await waitFor((f) => inbox.indexOf(f) >= from && f.type === 'send_ack', 5000);
    if (!ack) throw new Error(`${name} could not send "${text}"`);
    return ack.data.message;
  };
  return { send, say, waitFor, room: data.room, id: data.self.userId };
}

const sam = await teammate('Sam', { create: true });
const maya = await teammate('Maya', { roomCode: sam.room.roomCode });

// Launch arguments override saved settings for this run only.
const app = spawn(appPath, [
  '-walkie.serverURL', url,
  '-walkie.lastRoomCode', sam.room.roomCode,
  '-walkie.displayName', 'You',
], { env: { ...process.env, WALKIE_DEFAULTS_SUITE: 'dev.walkietalkie.demo' }, stdio: 'ignore' });

let closing = false;
const shutdown = async (code = 0) => {
  if (closing) return;
  closing = true;
  app.kill();
  await server.close();
  process.exit(code);
};
app.on('error', (err) => { console.error(`Could not start the app: ${err.message}`); shutdown(1); });
app.on('exit', () => shutdown(0));
process.on('SIGINT', () => shutdown(0));
process.on('SIGTERM', () => shutdown(0));

const joined = await sam.waitFor((f) => f.type === 'member_joined' && f.data.member.userId !== maya.id, 20_000);
if (!joined) {
  console.error('The app did not join the demo room within 20 seconds.');
  await shutdown(1);
}
console.log('Walkie-Talkie is running. Click into any text editor and start typing.\n');
await sleep(4000);

console.log('1. Sam asks a question.   Shift+Tab, type a reply, Enter');
const question = await sam.say('Can you join a call at 3?');
const reply = await sam.waitFor((f) => f.type === 'thread_updated' && f.data.thread.root.id === question.id, 45_000);
if (reply) {
  await sleep(1500);
  sam.send('reply_thread', { threadId: reply.data.thread.id, text: "perfect, I'll send the link" });
  await sleep(8000);
} else {
  console.log('   (no reply, moving on)');
}

console.log("2. Maya shares some news. Ignore it and it fades");
await maya.say("pizza's in the kitchen btw");
await sleep(8000);

console.log('3. Sam needs a yes.       Shift+Tab to confirm');
const ask = await sam.say("Please don't push to main today, we're doing the release", true);
await sam.waitFor((f) => f.type === 'confirmation_updated' && f.data.message.id === ask.id
  && f.data.confirmedUserIds.includes(joined.data.member.userId));
console.log('   Confirmed.\n\nThat is the whole demo. The app stays open so you can keep trying it. Ctrl+C to quit.');
