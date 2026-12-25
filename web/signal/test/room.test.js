// When the room tells the other side that a role has left. Run with `npm test`.
import assert from 'node:assert/strict';
import test from 'node:test';

import { Room } from '../src/index.js';

const OPEN = 1;
const CLOSING = 2;

function socket(role, readyState) {
  return {
    role,
    readyState,
    sent: [],
    send(text) {
      this.sent.push(JSON.parse(text));
    },
    close() {},
  };
}

// A room holding a game, the phone socket that is going away, and any other
// phone sockets. A closing socket can still be listed, as the real room does.
function setUp(...otherPhones) {
  const game = socket('game', OPEN);
  const phone = socket('phone', CLOSING);
  const sockets = [game, phone, ...otherPhones.map((state) => socket('phone', state))];
  const room = new Room({
    getWebSockets: (role) => sockets.filter((ws) => ws.role === role),
    getTags: (ws) => [ws.role],
  });
  return { room, game, phone };
}

const LEFT = [{ type: 'left', role: 'phone' }];

test('a dead socket says nothing while its replacement is open', () => {
  for (const code of [1000, 1001, 1006]) {
    const { room, game, phone } = setUp(OPEN);
    room.webSocketClose(phone, code);
    assert.deepEqual(game.sent, [], `code ${code}`);
  }
});

test('a replaced socket that is still closing does not hide a real leave', () => {
  const { room, game, phone } = setUp(CLOSING);
  room.webSocketClose(phone, 1001);
  assert.deepEqual(game.sent, LEFT);
});

test('the last socket reports that its role left', () => {
  const { room, game, phone } = setUp();
  room.webSocketClose(phone, 1001);
  assert.deepEqual(game.sent, LEFT);
});

test('a replaced socket (4000) says nothing', () => {
  const { room, game, phone } = setUp();
  room.webSocketClose(phone, 4000);
  assert.deepEqual(game.sent, []);
});

test('a socket error follows the same rule', () => {
  const replaced = setUp(OPEN);
  replaced.room.webSocketError(replaced.phone);
  assert.deepEqual(replaced.game.sent, []);

  const alone = setUp();
  alone.room.webSocketError(alone.phone);
  assert.deepEqual(alone.game.sent, LEFT);
});
