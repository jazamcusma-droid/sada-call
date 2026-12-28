const assert = require('assert');
const http = require('http');
const { WebSocket } = require('ws');
const { createSignalingServer, buildIceServers } = require('./index');

function waitForMessage(ws, predicate, timeoutMs = 4000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      ws.off('message', onMsg);
      reject(new Error('Timed out waiting for message'));
    }, timeoutMs);

    function onMsg(data) {
      const msg = JSON.parse(data.toString());
      if (predicate(msg)) {
        clearTimeout(timer);
        ws.off('message', onMsg);
        resolve(msg);
      }
    }

    ws.on('message', onMsg);
  });
}

function openClient(url) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    ws.once('open', () => resolve(ws));
    ws.once('error', reject);
  });
}

async function runTests() {
  // Unit test buildIceServers with STUN + TURN
  const defaultIce = buildIceServers({});
  assert.strictEqual(defaultIce.length, 2);
  const customIce = buildIceServers({
    STUN_URLS: 'stun:stun.example.com:3478',
    TURN_URL: 'turn:turn.example.com:3478,turns:turn.example.com:5349',
    TURN_USER: 'sada_turn',
    TURN_PASS: 'secret',
  });
  assert.strictEqual(customIce.length, 2);
  assert.strictEqual(customIce[0].urls, 'stun:stun.example.com:3478');
  assert.deepStrictEqual(customIce[1], {
    urls: ['turn:turn.example.com:3478', 'turns:turn.example.com:5349'],
    username: 'sada_turn',
    credential: 'secret',
  });

  const server = createSignalingServer({
    port: 0,
    host: '127.0.0.1',
    iceServers: customIce,
  });
  const addr = await server.start();
  const url = `ws://127.0.0.1:${addr.port}`;

  let alice;
  let bob;
  try {
    alice = await openClient(url);
    bob = await openClient(url);

    // Register Alice
    const aliceRegPromise = waitForMessage(alice, (m) => m.type === 'registered');
    alice.send(JSON.stringify({ type: 'register', userId: 'alice', name: 'أحمد' }));
    const aliceReg = await aliceRegPromise;
    assert.strictEqual(aliceReg.user.userId, 'alice');
    assert.ok(Array.isArray(aliceReg.iceServers));
    assert.strictEqual(aliceReg.iceServers.length, 2);
    assert.strictEqual(aliceReg.iceServers[1].username, 'sada_turn');

    // Register Bob and verify presence
    const bobRegPromise = waitForMessage(bob, (m) => m.type === 'registered');
    const alicePresencePromise = waitForMessage(
      alice,
      (m) => m.type === 'presence' && m.users.length === 2
    );
    bob.send(JSON.stringify({ type: 'register', userId: 'bob', name: 'سارة' }));
    await bobRegPromise;
    const presence = await alicePresencePromise;
    assert.strictEqual(presence.users.length, 2);

    // Chat message and delivery ack
    const bobChatPromise = waitForMessage(bob, (m) => m.type === 'chat');
    const aliceAckPromise = waitForMessage(alice, (m) => m.type === 'chat_ack');
    alice.send(
      JSON.stringify({ type: 'chat', id: 'msg-1', to: 'bob', text: 'مرحباً سارة' })
    );
    const bobChat = await bobChatPromise;
    const aliceAck = await aliceAckPromise;
    assert.strictEqual(bobChat.text, 'مرحباً سارة');
    assert.strictEqual(aliceAck.delivered, true);

    // Call invite -> accept -> SDP offer/answer -> ICE -> hangup
    const bobInvitePromise = waitForMessage(bob, (m) => m.type === 'call_invite');
    alice.send(
      JSON.stringify({ type: 'call_invite', to: 'bob', callId: 'call-1', isVideo: true })
    );
    const invite = await bobInvitePromise;
    assert.strictEqual(invite.callId, 'call-1');
    assert.strictEqual(invite.isVideo, true);

    const aliceAcceptPromise = waitForMessage(alice, (m) => m.type === 'call_accept');
    bob.send(JSON.stringify({ type: 'call_accept', to: 'alice', callId: 'call-1' }));
    await aliceAcceptPromise;

    const bobOfferPromise = waitForMessage(bob, (m) => m.type === 'webrtc_offer');
    alice.send(
      JSON.stringify({
        type: 'webrtc_offer',
        to: 'bob',
        callId: 'call-1',
        sdp: { sdp: 'v=0', type: 'offer' },
      })
    );
    const offer = await bobOfferPromise;
    assert.strictEqual(offer.sdp.type, 'offer');

    const aliceHangupPromise = waitForMessage(alice, (m) => m.type === 'call_hangup');
    bob.send(JSON.stringify({ type: 'call_hangup', to: 'alice', callId: 'call-1' }));
    const hangup = await aliceHangupPromise;
    assert.strictEqual(hangup.callId, 'call-1');

    // Health endpoint
    const health = await new Promise((resolve, reject) => {
      http.get(`http://127.0.0.1:${addr.port}/health`, (res) => {
        let body = '';
        res.on('data', (chunk) => (body += chunk));
        res.on('end', () => resolve(JSON.parse(body)));
      }).on('error', reject);
    });
    assert.strictEqual(health.status, 'ok');
    assert.strictEqual(health.onlineUsers, 2);

    console.log('ALL SIGNALING TESTS PASSED');
  } finally {
    if (alice) alice.close();
    if (bob) bob.close();
    await server.stop();
  }
}

runTests().catch((err) => {
  console.error(err);
  process.exit(1);
});
