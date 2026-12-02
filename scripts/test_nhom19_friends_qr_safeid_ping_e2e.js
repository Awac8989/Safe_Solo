/**
 * Nhóm 19 E2E Verification Script:
 * Tests REAL 2-Phone Friend Connections (QR Scan, SafeID, Phone), SOS Guardian Sync,
 * Speed Dial Pinning, 1-Tap Safety Ping ("Bạn ổn không?") & Sleep Mode Visibility over live Socket.IO + MongoDB.
 */

let ioClient;
try {
  ({ io: ioClient } = require('../web-admin/node_modules/socket.io-client'));
} catch (_) {
  ({ io: ioClient } = require('../backend/node_modules/socket.io-client'));
}

const BASE_URL = process.env.SAFESOLO_BASE_URL || 'http://127.0.0.1:4000';
const API_URL = `${BASE_URL}/api`;
const API_KEY = 'android-app-key-abc';

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function loginOrFetchUser(phone, fallbackName) {
  const loginRes = await fetch(`${API_URL}/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({ identifier: phone, password: 'Password@123' }),
  });
  const loginJson = await loginRes.json().catch(() => ({}));
  if (loginRes.ok && loginJson?.data?.user) {
    return { user: loginJson.data.user, token: loginJson.data.token };
  }

  const listRes = await fetch(`${API_URL}/users`, { headers: { 'x-api-key': API_KEY } });
  const listJson = await listRes.json().catch(() => ({}));
  const users = Array.isArray(listJson) ? listJson : listJson?.data || [];
  const found = users.find((u) => u.phoneNumber === phone);
  if (found) return { user: found, token: null };

  const regRes = await fetch(`${API_URL}/auth/register`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'x-api-key': API_KEY },
    body: JSON.stringify({
      fullName: fallbackName,
      phoneNumber: phone,
      email: `${phone}@safesolo.test`,
      password: 'Password@123',
    }),
  });
  const regJson = await regRes.json();
  assert(regRes.ok && regJson?.data?.user, `Register failed for ${phone}`);
  return { user: regJson.data.user, token: regJson.data.token };
}

function authHeaders(session) {
  return {
    'Content-Type': 'application/json',
    'x-api-key': API_KEY,
    'x-user-id': String(session.user._id || session.user.id),
    ...(session.token ? { Authorization: `Bearer ${session.token}` } : {}),
  };
}

function connectSocket(session) {
  return new Promise((resolve, reject) => {
    const uid = String(session.user._id || session.user.id);
    const socket = ioClient(BASE_URL, {
      transports: ['websocket'],
      auth: {
        apiKey: API_KEY,
        userId: uid,
        ...(session.token ? { token: session.token } : {}),
      },
      timeout: 6000,
    });
    const timer = setTimeout(() => {
      socket.disconnect();
      reject(new Error(`Socket timeout for ${uid}`));
    }, 6000);
    socket.on('connect', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.on('connect_error', (err) => {
      clearTimeout(timer);
      reject(new Error(`Socket error for ${uid}: ${err.message}`));
    });
  });
}

function waitForEvent(socket, eventName, predicate = () => true, timeoutMs = 6000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(eventName, handler);
      reject(new Error(`Timed out waiting for "${eventName}"`));
    }, timeoutMs);
    function handler(payload) {
      if (predicate(payload)) {
        clearTimeout(timer);
        socket.off(eventName, handler);
        resolve(payload);
      }
    }
    socket.on(eventName, handler);
  });
}

async function run() {
  console.log('=== NHÓM 19 E2E TEST: KẾT BẠN QR · SAFEID · GUARDIAN SOS · HỎI THĂM 1 CHẠM · NGỦ ===');
  let passed = 0;
  let socketA = null;
  let socketB = null;

  try {
    const sessionA = await loginOrFetchUser('0908889999', 'Minh Anh A53');
    const sessionB = await loginOrFetchUser('0913843958', 'Hiệp sĩ Hoàng A71');
    const idA = String(sessionA.user._id || sessionA.user.id);
    const idB = String(sessionB.user._id || sessionB.user.id);

    socketA = await connectSocket(sessionA);
    socketB = await connectSocket(sessionB);
    console.log(`[Setup] Connected live Socket.IO clients: A=${idA} <-> B=${idB}`);

    // Clean any pre-existing friendship between A & B so tests run from a fresh state
    const existingListRes = await fetch(`${API_URL}/friends`, { headers: authHeaders(sessionA) });
    const existingList = await existingListRes.json();
    const allExisting = [
      ...(existingList.data?.friends || []),
      ...(existingList.data?.incomingRequests || []),
      ...(existingList.data?.outgoingRequests || []),
    ];
    for (const item of allExisting) {
      if (item.id === idB && item.connectionId) {
        await fetch(`${API_URL}/friends/${item.connectionId}`, {
          method: 'DELETE',
          headers: authHeaders(sessionA),
        });
      }
    }

    // CASE 1: Auto SafeID & Dynamic QR Card
    let cardB;
    {
      const [resA, resB] = await Promise.all([
        fetch(`${API_URL}/friends/me-card`, { headers: authHeaders(sessionA) }),
        fetch(`${API_URL}/friends/me-card`, { headers: authHeaders(sessionB) }),
      ]);
      const cardA = (await resA.json()).data;
      cardB = (await resB.json()).data;
      assert(/^SS-[A-Z0-9]{6}$/.test(cardA.safeId), `Invalid SafeID A: ${cardA.safeId}`);
      assert(/^SS-[A-Z0-9]{6}$/.test(cardB.safeId), `Invalid SafeID B: ${cardB.safeId}`);
      assert(cardB.qrPayload.startsWith('safesolo://connect?id='), `Invalid QR payload: ${cardB.qrPayload}`);
      console.log(`PASS [1/5] SafeID & Thẻ QR động (A=${cardA.safeId}, B=${cardB.safeId})`);
      passed += 1;
    }

    // CASE 2: Real Lookup by SafeID, Phone & QR URI
    {
      const bySafeId = await (
        await fetch(`${API_URL}/friends/lookup?q=${encodeURIComponent(cardB.safeId)}`, {
          headers: authHeaders(sessionA),
        })
      ).json();
      assert(bySafeId.success && bySafeId.data.user.id === idB, 'Lookup by SafeID failed');

      const byPhone = await (
        await fetch(`${API_URL}/friends/lookup?q=0913843958`, {
          headers: authHeaders(sessionA),
        })
      ).json();
      assert(byPhone.success && byPhone.data.user.id === idB, 'Lookup by phone failed');

      const byQr = await (
        await fetch(`${API_URL}/friends/lookup?q=${encodeURIComponent(cardB.qrPayload)}`, {
          headers: authHeaders(sessionA),
        })
      ).json();
      assert(byQr.success && byQr.data.qrVerified === true, 'QR verification failed on lookup');
      console.log('PASS [2/5] Tra cứu thật qua SafeID, SĐT & QR URI (qrVerified=true)');
      passed += 1;
    }

    // CASE 3: Remote Friend Request via SafeID -> Realtime Socket -> Accept + GUARDIAN_SOS Sync
    let connectionId;
    {
      const waitReqOnB = waitForEvent(socketB, 'friend:request_received', (p) => p.requesterId === idA);
      const sendRes = await fetch(`${API_URL}/friends/request`, {
        method: 'POST',
        headers: authHeaders(sessionA),
        body: JSON.stringify({
          query: cardB.safeId,
          relationshipType: 'GUARDIAN_SOS',
          connectedVia: 'SAFE_ID',
        }),
      });
      const sendJson = await sendRes.json();
      assert(sendRes.status === 201 && sendJson.data.autoAccepted === false, 'Remote request should start PENDING');
      connectionId = sendJson.data.connection._id;
      const incoming = await waitReqOnB;
      assert(incoming.connectionId === connectionId, 'Device B did not receive friend:request_received');

      const waitAccOnA = waitForEvent(socketA, 'friend:request_accepted', (p) => p.connectionId === connectionId);
      const accRes = await fetch(`${API_URL}/friends/respond`, {
        method: 'POST',
        headers: authHeaders(sessionB),
        body: JSON.stringify({ connectionId, action: 'ACCEPT' }),
      });
      const accJson = await accRes.json();
      assert(accRes.ok && Boolean(accJson.data.directRoomId), 'Accept request failed or did not create directRoomId');
      await waitAccOnA;

      console.log('PASS [3/5] Lời mời kết bạn SafeID -> Realtime Socket -> Chấp nhận & đồng bộ GUARDIAN_SOS + Phòng chat 1-1');
      passed += 1;
    }

    // CASE 4: Face-to-Face Instant QR Connect (qrToken) + Speed Dial Pinning + Chat Contacts Priority
    {
      // Delete and reconnect via face-to-face QR scan to verify auto-accept!
      await fetch(`${API_URL}/friends/${connectionId}`, {
        method: 'DELETE',
        headers: authHeaders(sessionA),
      });

      const waitQrAccB = waitForEvent(socketB, 'friend:request_accepted', (p) => p.autoAcceptedViaQr === true);
      const qrConnRes = await fetch(`${API_URL}/friends/request`, {
        method: 'POST',
        headers: authHeaders(sessionA),
        body: JSON.stringify({
          query: cardB.qrPayload,
          relationshipType: 'GUARDIAN_SOS',
          connectedVia: 'QR_SCAN',
        }),
      });
      const qrConnJson = await qrConnRes.json();
      assert(
        qrConnRes.status === 201 && qrConnJson.data.autoAccepted === true && qrConnJson.data.qrVerified === true,
        `Face-to-face QR connect failed: ${JSON.stringify(qrConnJson)}`,
      );
      connectionId = qrConnJson.data.connection._id;
      await waitQrAccB;

      // Pin as Speed Dial favorite
      const favRes = await fetch(`${API_URL}/friends/${connectionId}`, {
        method: 'PATCH',
        headers: authHeaders(sessionA),
        body: JSON.stringify({ isFavorite: true }),
      });
      assert(favRes.ok, 'PATCH /friends/:id isFavorite failed');

      const listRes = await (await fetch(`${API_URL}/friends`, { headers: authHeaders(sessionA) })).json();
      assert(listRes.data.speedDial.some((f) => f.id === idB && f.isFavorite === true), 'B missing from speedDial');

      const contactsRes = await (await fetch(`${API_URL}/chat/contacts`, { headers: authHeaders(sessionA) })).json();
      const firstContact = contactsRes.data.contacts[0];
      assert(firstContact && firstContact.id === idB && firstContact.isFriend === true, 'Accepted friend should appear first in /chat/contacts');

      console.log('PASS [4/5] Quét QR gặp mặt kết bạn tức thì + Ghim Speed Dial + Ưu tiên đầu danh bạ Chat');
      passed += 1;
    }

    // CASE 5: 1-Tap Safety Ping ("Bạn ổn không?") + Sleep Mode Visibility
    {
      const waitPingOnA = waitForEvent(socketA, 'family:ping_received', (p) => p.fromUserId === idB);
      const pingRes = await fetch(`${API_URL}/users/${idA}/family-ping`, {
        method: 'POST',
        headers: authHeaders(sessionB),
        body: JSON.stringify({
          fromUserId: idB,
          fromName: 'Hiệp sĩ Hoàng A71',
          message: 'Bạn về đến nhà an toàn chưa?',
        }),
      });
      const pingJson = await pingRes.json();
      assert(pingRes.status === 201 && Boolean(pingJson.ping?.id), 'Send Safety Ping failed');
      const receivedPing = await waitPingOnA;

      const waitReplyOnB = waitForEvent(socketB, 'family:ping_responded', (p) => p.pingId === receivedPing.pingId);
      const respondRes = await fetch(`${API_URL}/users/${idA}/family-ping/respond`, {
        method: 'POST',
        headers: authHeaders(sessionA),
        body: JSON.stringify({
          pingId: receivedPing.pingId,
          fromUserId: idB,
          responseMessage: '✅ Mình ổn, yên tâm nhé!',
        }),
      });
      const respondJson = await respondRes.json();
      assert(respondRes.ok && Boolean(respondJson.deadmanExtendedTo), 'Respond Safety Ping did not extend Dead-Man');
      await waitReplyOnB;

      // Enable Sleep Mode (8h) on A -> verify B sees isSleeping=true in /friends!
      const sleepOn = await fetch(`${API_URL}/users/${idA}/sleep-mode`, {
        method: 'PATCH',
        headers: authHeaders(sessionA),
        body: JSON.stringify({ minutes: 480 }),
      });
      assert(sleepOn.ok, 'Enable sleep-mode failed');
      const friendsOnB = await (await fetch(`${API_URL}/friends`, { headers: authHeaders(sessionB) })).json();
      const friendA = friendsOnB.data.friends.find((f) => f.id === idA);
      assert(friendA && friendA.isSleeping === true, 'Device B did not see isSleeping=true for Device A');

      // Turn sleep mode back off cleanly
      await fetch(`${API_URL}/users/${idA}/sleep-mode`, {
        method: 'PATCH',
        headers: authHeaders(sessionA),
        body: JSON.stringify({ minutes: 0 }),
      });

      console.log('PASS [5/5] Hỏi thăm nhanh 1 chạm (Safety Ping -> gia hạn Dead-Man -> báo xanh B) & Trạng thái Chế độ Ngủ');
      passed += 1;
    }

    console.log(`\nALL NHÓM 19 E2E CHECKS PASSED: ${passed}/5 ✅`);
  } finally {
    socketA?.disconnect();
    socketB?.disconnect();
  }
}

run().catch((err) => {
  console.error('\n❌ NHÓM 19 E2E FAILED:', err);
  process.exit(1);
});
