const BASE_URL = process.env.API_BASE_URL || 'http://127.0.0.1:4000/api';
const API_KEY = process.env.API_KEY || 'android-app-key-abc';

// Minimal valid 1x1 JPEG bytes for real multipart & base64 Vision E2E tests
const TINY_JPEG_B64 =
  '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=';

function assert(cond, msg) {
  if (!cond) throw new Error(`ASSERTION FAILED: ${msg}`);
}

async function req(method, endpoint, body, token) {
  const headers = {
    'Content-Type': 'application/json',
    'x-api-key': API_KEY,
  };
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${BASE_URL}${endpoint}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json;
  try {
    json = text ? JSON.parse(text) : {};
  } catch {
    json = { raw: text };
  }
  return { status: res.status, ok: res.ok, json, headers: res.headers };
}

async function run() {
  console.log('===================================================================');
  console.log('SAFESOLO NHÓM 17 — HEROES 2.0, LOCKET CIRCLE & SOLOCARE AI 2.0 E2E');
  console.log(`Target: ${BASE_URL}`);
  console.log('===================================================================\n');

  const results = [];
  const step = async (name, fn) => {
    try {
      await fn();
      console.log(`✅ [PASS] ${name}`);
      results.push({ name, pass: true });
    } catch (err) {
      console.error(`❌ [FAIL] ${name} -> ${err.message}`);
      results.push({ name, pass: false, error: err.message });
    }
  };

  const suffix = Date.now();
  let token = '';
  let userId = '';
  let userFullName = '';

  await step('SETUP — Register fresh user with fullName for Nhóm 17 E2E', async () => {
    const r = await req('POST', '/auth/register', {
      firstName: 'Nguyễn Minh',
      lastName: 'Thư',
      email: `nhom17_${suffix}@safesolo.app`,
      password: 'Password123!',
      phoneNumber: `097${String(suffix).slice(-7)}`,
    });
    const payload = r.json.data || r.json;
    assert(r.ok && payload.token && payload.user?.id, `Register failed: ${JSON.stringify(r.json)}`);
    token = payload.token;
    userId = payload.user.id;
    userFullName = payload.user.fullName || 'Nguyễn Minh Thư';
  });

  // -------------------------------------------------------------------------
  // TC-01 (17A): Heroes 2.0 — Duty Toggle + Radius + Real Directory Filter + Profile
  // -------------------------------------------------------------------------
  await step('TC-01 [17A] Update Hero Duty Status (5km) -> verify real GET /community/heroes & detail', async () => {
    const dutyRes = await req(
      'PATCH',
      '/community/heroes/duty-status',
      {
        isOnlineForRescue: true,
        dutyRadiusKm: 5,
        heroBio: 'Điều dưỡng cấp cứu trực đêm khu vực Thủ Đức',
        lat: 10.7769,
        lng: 106.7009,
      },
      token,
    );
    assert(dutyRes.ok && dutyRes.json.success, `Duty status failed: ${JSON.stringify(dutyRes.json)}`);
    assert(dutyRes.json.data.isOnlineForRescue === true, 'isOnlineForRescue must be true');
    assert(dutyRes.json.data.dutyRadiusKm === 5, 'dutyRadiusKm must be 5');

    const listRes = await req(
      'GET',
      '/community/heroes?onlineOnly=true&lat=10.7769&lng=106.7009',
      undefined,
      token,
    );
    assert(listRes.ok && Array.isArray(listRes.json.data), `List heroes failed: ${JSON.stringify(listRes.json)}`);
    const me = listRes.json.data.find((h) => h.id === userId);
    assert(me && me.isOnlineForRescue === true && me.dutyRadiusKm === 5, 'Newly on-duty hero must appear in live filtered list');
    assert(typeof me.heroRankTitle === 'string' && me.heroRankTitle.length > 0, 'heroRankTitle must be computed');

    const detailRes = await req('GET', `/community/heroes/${userId}`, undefined, token);
    assert(detailRes.ok && detailRes.json.data?.id === userId, 'GET hero detail failed');
    assert(Array.isArray(detailRes.json.data.receivedThankYouNotes), 'receivedThankYouNotes must be array');
  });

  // -------------------------------------------------------------------------
  // TC-02 (17B): Locket Circle — Multipart Photo + Real UUID Author + Auto Check-in + React + Reply + Delete
  // -------------------------------------------------------------------------
  let momentId = '';

  await step('TC-02A [17B] Upload Locket photo -> fixes UUID author name & extends Dead-Man timer', async () => {
    const form = new FormData();
    const imgBuf = Buffer.from(TINY_JPEG_B64, 'base64');
    form.append('userId', userId);
    form.append('caption', 'Vừa về tới phòng trọ an toàn ✨');
    form.append('mood', 'happy');
    form.append('locationTag', '🏠 Về tới nhà');
    form.append('visibility', 'ALL_GUARDIANS');
    form.append('photo', new Blob([imgBuf], { type: 'image/jpeg' }), 'locket_test.jpg');

    const res = await fetch(`${BASE_URL}/v1/moments`, {
      method: 'POST',
      headers: { 'x-api-key': API_KEY, 'x-user-id': userId },
      body: form,
    });
    const data = await res.json();
    assert(res.status === 201 && data._id, `Upload moment failed: ${JSON.stringify(data)}`);
    assert(
      data.authorName !== 'Người thân' && data.authorName.includes('Thư'),
      `UUID author bug still present! Got authorName="${data.authorName}" (expected "${userFullName}")`,
    );
    assert(data.autoCheckedIn === true, 'Uploading Locket moment must auto-check-in user');
    assert(Boolean(data.deadmanExtendedTo), 'Uploading Locket moment must return deadmanExtendedTo');
    assert(data.locationTag === '🏠 Về tới nhà', 'locationTag must persist');
    momentId = data._id;
  });

  await step('TC-02B [17B] React (❤️) + Reply + Verify Streak Header + Delete cleanly', async () => {
    const reactRes = await req(
      'POST',
      `/v1/moments/${momentId}/react`,
      { userId, emoji: '❤️', userName: userFullName },
      token,
    );
    assert(reactRes.ok && reactRes.json.data?.reactions?.length >= 1, `React failed: ${JSON.stringify(reactRes.json)}`);

    const replyRes = await req(
      'POST',
      `/v1/moments/${momentId}/reply`,
      { userId, message: 'Cả nhà thấy ảnh rồi, yên tâm ngủ ngon nhé!', userName: 'Mẹ' },
      token,
    );
    assert(replyRes.status === 201 && replyRes.json.data?.replies?.length >= 1, `Reply failed: ${JSON.stringify(replyRes.json)}`);

    const listRes = await req('GET', `/v1/moments?authorId=${userId}`, undefined, token);
    assert(listRes.ok && Array.isArray(listRes.json), 'GET moments failed');
    const found = listRes.json.find((m) => m._id === momentId);
    assert(found && found.reactions.length >= 1 && found.replies.length >= 1, 'Moment must include persisted reactions & replies');
    const streakHeader = Number(listRes.headers.get('x-locket-streak-days') || '0');
    assert(streakHeader >= 1, `Expected X-Locket-Streak-Days >= 1, got ${streakHeader}`);

    const delRes = await req('DELETE', `/v1/moments/${momentId}?userId=${userId}`, undefined, token);
    assert(delRes.ok && delRes.json.deletedId === momentId, 'Delete moment failed');
  });

  // -------------------------------------------------------------------------
  // TC-03 (17C): SoloCare AI 2.0 — Suggestions + Companion Chat + Wound Photo Triage + Allergy Check + History
  // -------------------------------------------------------------------------
  await step('TC-03A [17C] Proactive late-night suggestions & Empathetic Companion conversation', async () => {
    const sug = await req('GET', '/ai/solocare/suggestions?hour=23&mood=tired', undefined, token);
    assert(sug.ok && sug.json.data?.timeSlot === 'LATE_NIGHT', `Suggestions failed: ${JSON.stringify(sug.json)}`);
    assert(Array.isArray(sug.json.data.starters) && sug.json.data.starters.length >= 3, 'Must return contextual starters');

    const comp = await req(
      'POST',
      '/ai/solocare/chat',
      {
        mode: 'COMPANION',
        message: 'Khuya rồi mình vẫn khó ngủ và hơi cô đơn khi sống một mình.',
      },
      token,
    );
    assert(comp.status === 201 && comp.json.data?.reply?.length > 20, `Companion chat failed: ${JSON.stringify(comp.json)}`);
    assert(Array.isArray(comp.json.data.followUpSuggestions) && comp.json.data.followUpSuggestions.length >= 2, 'Must return followUpSuggestions');
    assert(comp.json.data.suggestBreathing === true, 'Late-night anxiety/insomnia should suggest breathing');
  });

  await step('TC-03B [17C] Wound photo consultation (base64 JPEG) + Allergy conflict detection + History CRUD', async () => {
    const wound = await req(
      'POST',
      '/ai/solocare/chat',
      {
        mode: 'WOUND',
        message: 'Mình bị đứt tay chảy máu nhẹ, mình có nên uống Penicillin phòng nhiễm trùng không?',
        imageBase64: TINY_JPEG_B64,
        imageMimeType: 'image/jpeg',
        medicalContext: {
          bloodType: 'O+',
          allergies: 'Penicillin',
          conditions: 'Không',
        },
      },
      token,
    );
    assert(wound.status === 201 && wound.json.data?.imageUrl?.startsWith('/uploads/wounds/'), `Wound upload failed: ${JSON.stringify(wound.json)}`);
    assert(wound.json.data.triageLevel === 'GREEN_HOME_CARE', `Expected GREEN_HOME_CARE triage, got ${wound.json.data.triageLevel}`);
    assert(wound.json.data.allergyWarning.includes('Penicillin'), `Must flag Penicillin allergy conflict! Got: ${wound.json.data.allergyWarning}`);
    assert(Array.isArray(wound.json.data.careChecklist) && wound.json.data.careChecklist.length >= 2, 'Must return structured careChecklist');

    const hist = await req('GET', '/ai/solocare/history', undefined, token);
    assert(hist.ok && Array.isArray(hist.json.data) && hist.json.data.length >= 4, `Expected >=4 persisted turns, got ${hist.json.data?.length}`);

    const clear = await req('DELETE', '/ai/solocare/history', undefined, token);
    assert(clear.ok && clear.json.data?.deletedCount >= 4, 'Clear history must remove all turns');
  });

  const passed = results.filter((r) => r.pass).length;
  const failed = results.filter((r) => !r.pass).length;
  console.log('\n===================================================================');
  console.log(`SUMMARY: ${passed}/${results.length} PASSED, ${failed} FAILED`);
  console.log('===================================================================');
  if (failed > 0) process.exit(1);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
