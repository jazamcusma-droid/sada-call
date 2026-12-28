const http = require('http');
const crypto = require('crypto');
const { WebSocketServer, WebSocket } = require('ws');

const PORT = parseInt(process.env.PORT || '8080', 10);
const HOST = process.env.HOST || '0.0.0.0';

function buildIceServers(env = process.env) {
  const defaultStun = [
    'stun:stun.l.google.com:19302',
    'stun:stun1.l.google.com:19302',
  ];
  const stunUrls = (env.STUN_URLS || '')
    .split(',')
    .map((u) => u.trim())
    .filter(Boolean);

  const servers = (stunUrls.length > 0 ? stunUrls : defaultStun).map((url) => ({
    urls: url,
  }));

  const turnUrls = (env.TURN_URL || '')
    .split(',')
    .map((u) => u.trim())
    .filter(Boolean);
  if (turnUrls.length > 0) {
    const turnEntry = {
      urls: turnUrls.length === 1 ? turnUrls[0] : turnUrls,
    };
    if (env.TURN_USER) turnEntry.username = env.TURN_USER;
    if (env.TURN_PASS) turnEntry.credential = env.TURN_PASS;
    servers.push(turnEntry);
  }

  return servers;
}

function createSignalingServer(options = {}) {
  const port = options.port ?? PORT;
  const host = options.host ?? HOST;
  const iceServers = Array.isArray(options.iceServers)
    ? options.iceServers
    : buildIceServers(options.env || process.env);

  // Map<userId, { ws, userId, name, avatarColor, busy, activeCallId, peerId }>
  const clients = new Map();

  const httpServer = http.createServer((req, res) => {
    if (req.url === '/health' && req.method === 'GET') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          status: 'ok',
          onlineUsers: clients.size,
          uptime: Math.floor(process.uptime()),
        })
      );
      return;
    }

    res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Sada Call Signaling Server is running.\nConnect via WebSocket.');
  });

  const wss = new WebSocketServer({ server: httpServer });

  function safeSend(ws, payload) {
    if (ws && ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify(payload));
    }
  }

  function serializeUsers() {
    return Array.from(clients.values()).map((c) => ({
      userId: c.userId,
      name: c.name,
      avatarColor: c.avatarColor,
      busy: Boolean(c.busy),
    }));
  }

  function broadcastPresence() {
    const users = serializeUsers();
    const message = { type: 'presence', users };
    for (const client of clients.values()) {
      safeSend(client.ws, message);
    }
  }

  function clearCallState(client) {
    if (!client) return;
    client.busy = false;
    client.activeCallId = null;
    client.peerId = null;
  }

  function sanitizeText(value, maxLen = 2000) {
    if (typeof value !== 'string') return '';
    return value.trim().slice(0, maxLen);
  }

  function handleMessage(ws, raw) {
    let msg;
    try {
      msg = JSON.parse(raw.toString());
    } catch {
      safeSend(ws, { type: 'error', code: 'invalid_json', message: 'رسالة غير صالحة' });
      return;
    }

    if (!msg || typeof msg.type !== 'string') {
      safeSend(ws, { type: 'error', code: 'invalid_type', message: 'نوع الرسالة مفقود' });
      return;
    }

    if (msg.type === 'ping') {
      safeSend(ws, { type: 'pong', timestamp: Date.now() });
      return;
    }

    if (msg.type === 'register') {
      const userId = sanitizeText(msg.userId, 64);
      const name = sanitizeText(msg.name, 64);
      const avatarColor = sanitizeText(msg.avatarColor, 16) || '#0D9488';

      if (!userId || !name) {
        safeSend(ws, {
          type: 'error',
          code: 'invalid_register',
          message: 'معرّف المستخدم والاسم مطلوبان',
        });
        return;
      }

      // Replace previous socket if same userId reconnects.
      const existing = clients.get(userId);
      if (existing && existing.ws !== ws) {
        existing.ws.isReplaced = true;
        try {
          existing.ws.close(4001, 'Replaced by new connection');
        } catch {
          // ignore
        }
      }

      const clientRecord = {
        ws,
        userId,
        name,
        avatarColor,
        busy: false,
        activeCallId: null,
        peerId: null,
      };
      ws.userId = userId;
      clients.set(userId, clientRecord);

      safeSend(ws, {
        type: 'registered',
        user: { userId, name, avatarColor },
        users: serializeUsers(),
        iceServers,
      });
      broadcastPresence();
      return;
    }

    const senderId = ws.userId;
    const sender = senderId ? clients.get(senderId) : null;
    if (!sender) {
      safeSend(ws, {
        type: 'error',
        code: 'unregistered',
        message: 'يجب تسجيل الدخول أولاً',
      });
      return;
    }

    const targetId = sanitizeText(msg.to, 64);
    const target = targetId ? clients.get(targetId) : null;

    switch (msg.type) {
      case 'chat': {
        const text = sanitizeText(msg.text, 4000);
        const id = sanitizeText(msg.id, 64) || crypto.randomUUID();
        const timestamp = Date.now();

        if (!text || !targetId) {
          safeSend(ws, {
            type: 'error',
            code: 'invalid_chat',
            message: 'نص الرسالة والمستلم مطلوبان',
          });
          return;
        }

        if (!target) {
          safeSend(ws, {
            type: 'chat_ack',
            id,
            to: targetId,
            delivered: false,
            timestamp,
          });
          return;
        }

        safeSend(target.ws, {
          type: 'chat',
          id,
          from: sender.userId,
          fromName: sender.name,
          fromColor: sender.avatarColor,
          to: target.userId,
          text,
          timestamp,
        });
        safeSend(sender.ws, {
          type: 'chat_ack',
          id,
          to: target.userId,
          delivered: true,
          timestamp,
        });
        break;
      }

      case 'call_invite': {
        const callId = sanitizeText(msg.callId, 64) || crypto.randomUUID();
        const isVideo = Boolean(msg.isVideo);

        if (!target) {
          safeSend(sender.ws, {
            type: 'call_reject',
            from: targetId,
            callId,
            reason: 'offline',
          });
          return;
        }

        if (target.userId === sender.userId) {
          safeSend(sender.ws, {
            type: 'call_reject',
            from: targetId,
            callId,
            reason: 'self_call',
          });
          return;
        }

        if (target.busy) {
          safeSend(sender.ws, {
            type: 'call_reject',
            from: target.userId,
            callId,
            reason: 'busy',
          });
          return;
        }

        sender.busy = true;
        sender.activeCallId = callId;
        sender.peerId = target.userId;

        target.busy = true;
        target.activeCallId = callId;
        target.peerId = sender.userId;

        safeSend(target.ws, {
          type: 'call_invite',
          from: sender.userId,
          fromName: sender.name,
          fromColor: sender.avatarColor,
          callId,
          isVideo,
        });
        broadcastPresence();
        break;
      }

      case 'call_accept': {
        const callId = sanitizeText(msg.callId, 64);
        if (target) {
          sender.busy = true;
          sender.activeCallId = callId;
          sender.peerId = target.userId;
          target.busy = true;
          target.activeCallId = callId;
          target.peerId = sender.userId;

          safeSend(target.ws, {
            type: 'call_accept',
            from: sender.userId,
            callId,
          });
          broadcastPresence();
        }
        break;
      }

      case 'call_reject': {
        const callId = sanitizeText(msg.callId, 64);
        const reason = sanitizeText(msg.reason, 32) || 'declined';
        clearCallState(sender);
        if (target && (!callId || target.activeCallId === callId || !target.activeCallId)) {
          clearCallState(target);
          safeSend(target.ws, {
            type: 'call_reject',
            from: sender.userId,
            callId,
            reason,
          });
        }
        broadcastPresence();
        break;
      }

      case 'call_hangup': {
        const callId = sanitizeText(msg.callId, 64);
        clearCallState(sender);
        if (target) {
          if (!callId || target.activeCallId === callId || target.peerId === sender.userId) {
            clearCallState(target);
          }
          safeSend(target.ws, {
            type: 'call_hangup',
            from: sender.userId,
            callId,
          });
        }
        broadcastPresence();
        break;
      }

      case 'webrtc_offer':
      case 'webrtc_answer':
      case 'webrtc_ice': {
        if (!target) {
          safeSend(sender.ws, {
            type: 'error',
            code: 'peer_offline',
            message: 'الطرف الآخر غير متصل',
          });
          return;
        }
        const payload = {
          type: msg.type,
          from: sender.userId,
          callId: sanitizeText(msg.callId, 64),
        };
        if (msg.type === 'webrtc_ice') {
          payload.candidate = msg.candidate;
        } else {
          payload.sdp = msg.sdp;
        }
        safeSend(target.ws, payload);
        break;
      }

      default:
        safeSend(ws, {
          type: 'error',
          code: 'unknown_type',
          message: `نوع رسالة غير معروف: ${msg.type}`,
        });
    }
  }

  wss.on('connection', (ws) => {
    ws.isAlive = true;
    ws.on('pong', () => {
      ws.isAlive = true;
    });

    ws.on('message', (data) => handleMessage(ws, data));

    ws.on('close', () => {
      if (ws.isReplaced || !ws.userId) return;
      const record = clients.get(ws.userId);
      if (!record || record.ws !== ws) return;

      if (record.peerId) {
        const peer = clients.get(record.peerId);
        if (peer) {
          clearCallState(peer);
          safeSend(peer.ws, {
            type: 'call_hangup',
            from: record.userId,
            callId: record.activeCallId || '',
            reason: 'disconnected',
          });
        }
      }

      clients.delete(ws.userId);
      broadcastPresence();
    });
  });

  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.isAlive) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
  }, 30000);

  wss.on('close', () => clearInterval(heartbeat));

  return {
    httpServer,
    wss,
    start: () =>
      new Promise((resolve) => {
        httpServer.listen(port, host, () => resolve(httpServer.address()));
      }),
    stop: () =>
      new Promise((resolve) => {
        clearInterval(heartbeat);
        for (const ws of wss.clients) {
          ws.terminate();
        }
        wss.close(() => httpServer.close(() => resolve()));
      }),
  };
}

if (require.main === module) {
  const server = createSignalingServer();
  server.start().then((addr) => {
    const actualPort = typeof addr === 'object' && addr ? addr.port : PORT;
    console.log(`Sada Call signaling server listening on ws://${HOST}:${actualPort}`);
    console.log(`Health check: http://${HOST}:${actualPort}/health`);
  });
}

module.exports = { createSignalingServer, buildIceServers };
