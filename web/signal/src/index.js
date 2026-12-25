// Pairing server for the web build of Roadster Racing.
//
// The game in a browser and the iPhone controller each open a WebSocket to
// /room/<code>?role=game or ?role=phone. The room relays their WebRTC offer,
// answer and ICE candidates to each other and tells each side when the other
// arrives or leaves. Once paired, the two talk directly over a WebRTC data
// channel; no game traffic passes through here.
//
// Messages are JSON text. The server only adds two of its own:
//   {"type": "peer", "role": "<other role>"}   the other side is in the room
//     ("joined": true when it has just arrived, rather than having been there)
//   {"type": "left", "role": "<other role>"}   the other side went away

const ROLES = ['game', 'phone'];
const ROOM = /^[a-z0-9]{6,32}$/;
const MAX_MESSAGE = 16 * 1024;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const match = url.pathname.match(/^\/room\/([^/]+)$/);
    if (!match) {
      return new Response('Roadster Racing pairing server\n', { status: url.pathname === '/' ? 200 : 404 });
    }
    const code = match[1].toLowerCase();
    if (!ROOM.test(code)) {
      return new Response('bad room code\n', { status: 400 });
    }
    if (!ROLES.includes(url.searchParams.get('role'))) {
      return new Response('role must be game or phone\n', { status: 400 });
    }
    if (request.headers.get('Upgrade') !== 'websocket') {
      return new Response('expected a WebSocket\n', { status: 426 });
    }
    return env.ROOMS.get(env.ROOMS.idFromName(code)).fetch(request);
  },
};

// A socket can be closing while still listed; losing that one message is fine.
function send(ws, message) {
  try {
    ws.send(typeof message === 'string' ? message : JSON.stringify(message));
  } catch {}
}

export class Room {
  constructor(state) {
    this.state = state;
  }

  async fetch(request) {
    const role = new URL(request.url).searchParams.get('role');
    const other = role === 'game' ? 'phone' : 'game';
    // One of each: a newer connection replaces an older one, such as a page
    // reloaded or a phone coming back from the background.
    for (const old of this.state.getWebSockets(role)) {
      old.close(4000, 'replaced');
    }
    const [client, server] = Object.values(new WebSocketPair());
    this.state.acceptWebSocket(server, [role]);
    const present = this.state.getWebSockets(other);
    if (present.length > 0) {
      send(server, { type: 'peer', role: other });
      for (const ws of present) {
        send(ws, { type: 'peer', role, joined: true });
      }
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(ws, message) {
    if (typeof message !== 'string' || message.length > MAX_MESSAGE) {
      return;
    }
    const [role] = this.state.getTags(ws);
    const other = role === 'game' ? 'phone' : 'game';
    for (const peer of this.state.getWebSockets(other)) {
      send(peer, message);
    }
  }

  webSocketClose(ws, code) {
    const [role] = this.state.getTags(ws);
    const other = role === 'game' ? 'phone' : 'game';
    // A replaced socket's role is still present, so don't report it leaving. The
    // old connection can also end with its own code after the new one has joined.
    // A socket that is itself closing doesn't count as present.
    const present = this.state.getWebSockets(role).some((s) => s !== ws && s.readyState === 1);
    if (code !== 4000 && !present) {
      for (const peer of this.state.getWebSockets(other)) {
        send(peer, { type: 'left', role });
      }
    }
    try {
      ws.close(code, 'closed');
    } catch {}
  }

  webSocketError(ws) {
    this.webSocketClose(ws, 1011);
  }
}
