/**
 * Nhóm 18 E2E Verification Script:
 * Tests REAL 2-Phone Flows (User A Galaxy A53 <-> User B Galaxy A71) over HTTP + 2 live Socket.IO clients:
 *   1. Khoảnh khắc Locket chuyên môn (SAFE_ARRIVAL + NEED_CHECK_IN + safetySnapshot + Dead-Man extend + Socket alert)
 *   2. Trả lời Story Khoảnh khắc -> tự tạo phòng chat 1-1 DIRECT + tin nhắn MOMENT_REPLY kèm thumbnail & caption
 *   3. Danh bạ SafeSolo thật (/api/chat/contacts với trạng thái isOnline) & /api/chat/direct-room
 *   4. Gửi Ảnh thật (Multipart /upload-image) + Thẻ An Toàn (SAFETY_CARD) nhận realtime trên máy B
 *   5. Nghe gọi Thoại & Video 2 chiều thật qua Socket.IO (call:invite -> incoming -> accept -> audio_chunk -> video_frame -> end -> CALL_LOG trong DB)
 */

const fs = require('fs');
const path = require('path');

let ioClient;
try {
  ({ io: ioClient } = require('../web-admin/node_modules/socket.io-client'));
} catch (_) {
  ({ io: ioClient } = require('../backend/node_modules/socket.io-client'));
}

const BASE_URL = process.env.SAFESOLO_BASE_URL || 'http://127.0.0.1:4000';
const API_URL = `${BASE_URL}/api`;
const API_KEY = 'android-app-key-abc';

// Minimal valid 1x1 PNG buffer
const TINY_PNG = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  'base64',
);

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
    return {
      user: loginJson.data.user,
      token: loginJson.data.token,
    };
  }

  // Fallback: query user list & use dev x-user-id auth (matching OTP login path on Android!)
  const listRes = await fetch(`${API_URL}/users`, {
    headers: { 'x-api-key': API_KEY },
  });
  const listJson = await listRes.json().catch(() => ({}));
  const users = Array.isArray(listJson) ? listJson : listJson?.data || [];
  const found = users.find((u) => u.phoneNumber === phone);
  if (found) {
    return { user: found, token: null };
  }

  // Register clean test user if missing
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
  assert(regRes.ok && regJson?.data?.user, `Failed registering ${phone}: ${JSON.stringify(regJson)}`);
  return { user: regJson.data.user, token: regJson.data.token };
}

function authHeaders(session, isJson = true) {
  return {
    ...(isJson ? { 'Content-Type': 'application/json' } : {}),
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
      reject(new Error(`Socket connect timeout for ${uid}`));
    }, 6000);
    socket.on('connect', () => {
      clearTimeout(timer);
      resolve(socket);
    });
    socket.on('connect_error', (err) => {
      clearTimeout(timer);
      reject(new Error(`Socket connect error for ${uid}: ${err.message}`));
    });
  });
}

function waitForEvent(socket, eventName, predicate = () => true, timeoutMs = 6000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(eventName, handler);
      reject(new Error(`Timed out waiting for socket event "${eventName}"`));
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
  console.log('=== NHÓM 18 E2E TEST: KHOẢNH KHẮC · MESSENGER 2 MÁY · SAFECALL ===');
  let passed = 0;
  let socketA = null;
  let socketB = null;

  try {
    const sessionA = await loginOrFetchUser('0908889999', 'Minh Anh A53');
    const sessionB = await loginOrFetchUser('0913843958', 'Hiệp sĩ Hoàng A71');
    const idA = String(sessionA.user._id || sessionA.user.id);
    const idB = String(sessionB.user._id || sessionB.user.id);
    assert(idA && idB && idA !== idB, `Need 2 distinct users, got A=${idA}, B=${idB}`);

    socketA = await connectSocket(sessionA);
    socketB = await connectSocket(sessionB);
    console.log(`[Setup] Connected 2 live Socket.IO clients: A=${idA} <-> B=${idB}`);

    // CASE 1: Specialized Safety Moments (SAFE_ARRIVAL + NEED_CHECK_IN + safetySnapshot)
    {
      const waitMomentOnB = waitForEvent(socketB, 'new_moment', (m) => m.momentType === 'SAFE_ARRIVAL');
      const form = new FormData();
      form.append('userId', idA);
      form.append('caption', 'Đã về đến nhà an toàn rồi nhé 🏠✨');
      form.append('locationTag', '🏠 Quận 1');
      form.append('momentType', 'SAFE_ARRIVAL');
      form.append('batteryLevel', '86');
      form.append('heartRateBpm', '74');
      form.append('lat', '10.7769');
      form.append('lng', '106.7009');
      form.append('verifiedLiveCamera', 'true');
      form.append('photo', new Blob([TINY_PNG], { type: 'image/png' }), 'arrival.png');

      const res = await fetch(`${API_URL}/v1/moments`, {
        method: 'POST',
        headers: { 'x-api-key': API_KEY, 'x-user-id': idA },
        body: form,
      });
      const created = await res.json();
      assert(res.status === 201, `Expected 201 creating SAFE_ARRIVAL moment, got ${res.status}`);
      assert(created.momentType === 'SAFE_ARRIVAL', 'momentType mismatch');
      assert(created.safetySnapshot?.batteryLevel === 86, 'batteryLevel snapshot mismatch');
      assert(created.safetySnapshot?.heartRateBpm === 74, 'heartRateBpm snapshot mismatch');
      assert(created.safetySnapshot?.verifiedLiveCamera === true, 'verifiedLiveCamera mismatch');
      assert(Boolean(created.deadmanExtendedTo), 'deadmanExtendedTo should be populated');

      const pushedToB = await waitMomentOnB;
      assert(String(pushedToB._id) === String(created._id), 'Device B did not receive realtime new_moment');

      // Also test NEED_CHECK_IN priority socket alert
      const waitNeedAlertOnB = waitForEvent(socketB, 'moment:need_checkin_alert', (p) => p.userId === idA);
      const form2 = new FormData();
      form2.append('userId', idA);
      form2.append('caption', 'Hôm nay hơi mệt 💛');
      form2.append('momentType', 'NEED_CHECK_IN');
      form2.append('photo', new Blob([TINY_PNG], { type: 'image/png' }), 'tired.png');
      const res2 = await fetch(`${API_URL}/v1/moments`, {
        method: 'POST',
        headers: { 'x-api-key': API_KEY, 'x-user-id': idA },
        body: form2,
      });
      assert(res2.status === 201, `Expected 201 creating NEED_CHECK_IN moment`);
      await waitNeedAlertOnB;

      console.log('PASS [1/5] Khoảnh khắc Chuyên môn (SAFE_ARRIVAL + NEED_CHECK_IN + safetySnapshot + Dead-Man + Realtime Socket)');
      passed += 1;

      // CASE 2: Reply to Story Moment -> auto-creates MOMENT_REPLY message in 1-1 DIRECT ChatRoom!
      const waitMirroredChatOnA = waitForEvent(
        socketA,
        'new_message',
        (m) => m.messageType === 'MOMENT_REPLY' && m.content.includes('Mừng quá'),
      );
      const replyRes = await fetch(`${API_URL}/v1/moments/${created._id}/reply`, {
        method: 'POST',
        headers: authHeaders(sessionB),
        body: JSON.stringify({
          userId: idB,
          message: 'Mừng quá bạn về nhà an toàn rồi!',
        }),
      });
      const replyJson = await replyRes.json();
      assert(replyRes.status === 201 && replyJson.success === true, `Reply failed: ${JSON.stringify(replyJson)}`);
      assert(Boolean(replyJson.chatRoomId), 'Reply did not return chatRoomId');
      assert(replyJson.chatMessage?.messageType === 'MOMENT_REPLY', 'Mirrored chat message should be MOMENT_REPLY');
      assert(
        replyJson.chatMessage?.metadata?.momentId === String(created._id),
        'MOMENT_REPLY metadata.momentId mismatch',
      );

      const receivedOnA = await waitMirroredChatOnA;
      assert(receivedOnA.metadata?.momentPhotoUrl === created.photoUrl, 'Thumbnail photoUrl missing on MOMENT_REPLY');

      console.log('PASS [2/5] Trả lời Story Khoảnh khắc -> tự động đồng bộ tin nhắn MOMENT_REPLY 1-1 sang máy A');
      passed += 1;
    }

    // CASE 3: Real SafeSolo Contacts (isOnline=true) + Direct 1-1 Room
    let directRoomId;
    {
      const contactsRes = await fetch(`${API_URL}/chat/contacts`, {
        headers: authHeaders(sessionA),
      });
      const contactsJson = await contactsRes.json();
      assert(contactsRes.ok && contactsJson.success === true, 'GET /chat/contacts failed');
      const peerB = (contactsJson.data?.contacts || []).find((c) => c.id === idB);
      assert(Boolean(peerB), 'User B not found in User A /chat/contacts');
      assert(peerB.isOnline === true, 'User B should report isOnline=true while socket connected');

      const roomRes = await fetch(`${API_URL}/chat/direct-room`, {
        method: 'POST',
        headers: authHeaders(sessionA),
        body: JSON.stringify({ targetUserId: idB }),
      });
      const roomJson = await roomRes.json();
      assert(roomRes.ok && roomJson.success === true, 'POST /chat/direct-room failed');
      directRoomId = String(roomJson.data.room._id || roomJson.data.room.id);
      assert(Boolean(directRoomId), 'Direct room ID missing');

      console.log(`PASS [3/5] Danh bạ thật (/chat/contacts isOnline=true) & phòng chat 1-1 (${directRoomId})`);
      passed += 1;
    }

    // CASE 4: Real Multipart Image Upload + SAFETY_CARD delivered realtime to Device B
    {
      const waitImgOnB = waitForEvent(
        socketB,
        'new_message',
        (m) => m.roomId === directRoomId && m.messageType === 'IMAGE',
      );
      const imgForm = new FormData();
      imgForm.append('caption', 'Ảnh thực tế gửi từ A53');
      imgForm.append('image', new Blob([TINY_PNG], { type: 'image/png' }), 'chat-photo.png');

      const upRes = await fetch(`${API_URL}/chat/${directRoomId}/upload-image`, {
        method: 'POST',
        headers: authHeaders(sessionA, false),
        body: imgForm,
      });
      const upJson = await upRes.json();
      assert(upRes.status === 201 && upJson.success === true, `upload-image failed: ${JSON.stringify(upJson)}`);
      const imgMsgOnB = await waitImgOnB;
      assert(imgMsgOnB.content.includes('/uploads/'), 'Image URL missing in IMAGE message');

      // Verify uploaded file is actually downloadable via HTTP 200
      const fileCheck = await fetch(`${BASE_URL}${imgMsgOnB.content}`);
      assert(fileCheck.status === 200, `Uploaded chat image not accessible: HTTP ${fileCheck.status}`);

      // Send SAFETY_CARD from B -> A
      const waitCardOnA = waitForEvent(
        socketA,
        'new_message',
        (m) => m.roomId === directRoomId && m.messageType === 'SAFETY_CARD',
      );
      const cardRes = await fetch(`${API_URL}/chat/${directRoomId}/messages`, {
        method: 'POST',
        headers: authHeaders(sessionB),
        body: JSON.stringify({
          messageType: 'SAFETY_CARD',
          content: 'Vị trí & pin an toàn hiện tại của tôi 📍',
          metadata: {
            cardType: 'LOCATION',
            lat: 10.7769,
            lng: 106.7009,
            batteryLevel: 91,
          },
        }),
      });
      assert(cardRes.status === 201, `SAFETY_CARD send failed: ${cardRes.status}`);
      const cardOnA = await waitCardOnA;
      assert(cardOnA.metadata?.batteryLevel === 91, 'SAFETY_CARD metadata mismatch');

      console.log('PASS [4/5] Gửi ảnh multipart (/upload-image HTTP 200) & Thẻ An Toàn (SAFETY_CARD) realtime 2 máy');
      passed += 1;
    }

    // CASE 5: Full 2-Way Voice & Video Call Signaling + Audio/Video Frame Relay + Persistent CALL_LOG
    {
      const callId = `e2e-call-${Date.now()}`;
      const waitIncomingB = waitForEvent(socketB, 'call:incoming', (p) => p.callId === callId);
      const waitRingingA = waitForEvent(socketA, 'call:ringing', (p) => p.callId === callId);

      socketA.emit('call:invite', {
        callId,
        roomId: directRoomId,
        callerId: idA,
        callerName: 'Minh Anh A53',
        calleeId: idB,
        calleeName: 'Hiệp sĩ Hoàng A71',
        callType: 'VIDEO',
      });

      const [incoming, ringing] = await Promise.all([waitIncomingB, waitRingingA]);
      assert(incoming.callType === 'VIDEO', 'Incoming callType mismatch');
      assert(ringing.calleeOnline === true, 'Callee should be reported online in call:ringing');

      const waitAcceptedA = waitForEvent(socketA, 'call:accepted', (p) => p.callId === callId);
      socketB.emit('call:accept', { callId });
      await waitAcceptedA;

      // Test full-duplex audio PCM chunk + video JPEG frame relay in both directions
      const waitAudioOnB = waitForEvent(socketB, 'call:audio_chunk', (p) => p.callId === callId);
      const waitVideoOnA = waitForEvent(socketA, 'call:video_frame', (p) => p.callId === callId);

      socketA.emit('call:audio_chunk', {
        callId,
        pcmBase64: Buffer.from([1, 2, 3, 4, 5, 6]).toString('base64'),
        sampleRate: 16000,
      });
      socketB.emit('call:video_frame', {
        callId,
        frameBase64: TINY_PNG.toString('base64'),
        facing: 'front',
      });

      const [audioRx, videoRx] = await Promise.all([waitAudioOnB, waitVideoOnA]);
      assert(Boolean(audioRx.pcmBase64), 'Audio chunk relay failed');
      assert(Boolean(videoRx.frameBase64), 'Video frame relay failed');

      // End call -> verify CALL_LOG persisted to DB and broadcast via new_message!
      const waitEndedB = waitForEvent(socketB, 'call:ended', (p) => p.callId === callId);
      const waitCallLogOnA = waitForEvent(
        socketA,
        'new_message',
        (m) => m.roomId === directRoomId && m.messageType === 'CALL_LOG' && m.metadata?.callId === callId,
      );
      socketA.emit('call:end', { callId, durationSeconds: 42 });
      const [endedPayload, callLogMsg] = await Promise.all([waitEndedB, waitCallLogOnA]);
      assert(endedPayload.status === 'COMPLETED', `Expected COMPLETED call status, got ${endedPayload.status}`);
      assert(callLogMsg.content.includes('Cuộc gọi video'), `Unexpected call log label: ${callLogMsg.content}`);

      // Confirm persisted in GET /api/chat/:roomId/messages
      const histRes = await fetch(`${API_URL}/chat/${directRoomId}/messages`, {
        headers: authHeaders(sessionA),
      });
      const histJson = await histRes.json();
      const msgs = histJson.data?.messages || [];
      assert(
        msgs.some((m) => m.messageType === 'CALL_LOG' && m.metadata?.callId === callId),
        'CALL_LOG not found in persistent room history',
      );
      assert(
        msgs.some((m) => m.messageType === 'MOMENT_REPLY'),
        'MOMENT_REPLY not found in persistent room history',
      );
      assert(
        msgs.some((m) => m.messageType === 'IMAGE'),
        'IMAGE not found in persistent room history',
      );

      console.log('PASS [5/5] Nghe gọi Thoại/Video 2 chiều (invite -> accept -> audio/video relay -> end -> CALL_LOG DB)');
      passed += 1;
    }

    console.log(`\nALL NHÓM 18 E2E CHECKS PASSED: ${passed}/5 ✅`);
  } finally {
    socketA?.disconnect();
    socketB?.disconnect();
  }
}

run().catch((err) => {
  console.error('\n❌ NHÓM 18 E2E FAILED:', err);
  process.exit(1);
});
