// Tiny terminal teammate for testing the macOS app on one machine.
//   node scripts/cli.js <ROOMCODE> [name] [ws://localhost:8787/ws]
// Type a line to broadcast. Prefix with "!" for a Confirmation, "/c <id>" to confirm,
// "/r <messageId> text" to reply (promotes to a thread), "/x <threadId>" to close a thread.
import readline from 'node:readline';
import WebSocket from 'ws';

const [code, name = 'Terminal', url = 'ws://localhost:8787/ws'] = process.argv.slice(2);
if (!code) {
  console.error('usage: node scripts/cli.js <ROOMCODE> [name] [url]');
  process.exit(1);
}
const ws = new WebSocket(url);
const send = (type, data = {}) => ws.send(JSON.stringify({ type, data }));
let members = [];

ws.on('open', () => send('join_room', { roomCode: code, auth: { provider: 'anonymous', displayName: name } }));
ws.on('message', (raw) => {
  const { type, data } = JSON.parse(raw.toString());
  if (type === 'room_joined') members = data.members;
  if (type === 'member_joined') members.push(data.member);
  if (type === 'message') {
    const m = data.message;
    console.log(`[${m.kind}] ${m.senderName}: ${m.text}   (id ${m.id})`);
  } else if (type !== 'heartbeat_ack') {
    console.log(`<- ${type}`, JSON.stringify(data));
  }
});
ws.on('close', () => process.exit(0));
setInterval(() => send('heartbeat'), 20_000).unref();

readline.createInterface({ input: process.stdin }).on('line', (line) => {
  const text = line.trim();
  if (!text) return;
  if (text.startsWith('/c ')) return send('confirm_message', { messageId: text.slice(3).trim() });
  if (text.startsWith('/x ')) return send('close_thread', { threadId: text.slice(3).trim() });
  if (text.startsWith('/r ')) {
    const [, messageId, ...rest] = text.split(' ');
    return send('reply_thread', { messageId, text: rest.join(' ') });
  }
  const confirm = text.startsWith('!');
  const body = confirm ? text.slice(1).trim() : text;
  const mentions = members
    .filter((m) => body.toLowerCase().includes('@' + m.displayName.replace(/\s+/g, '').toLowerCase()))
    .map((m) => m.userId);
  send('send_message', { text: body, requiresConfirmation: confirm, mentions });
});
