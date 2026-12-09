/* eslint-disable no-console */
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const soloCareAiService = require('../src/services/soloCareAiService');

test('Nhóm 70.1: AI services default to gemini-3.5-flash with zero deprecated 2.0/2.5 defaults', () => {
  const files = [
    path.join(__dirname, '../src/services/soloCareAiService.js'),
    path.join(__dirname, '../src/services/aiIncidentCommanderService.js'),
    path.join(__dirname, '../src/services/heroAiCopilotService.js'),
  ];
  for (const filePath of files) {
    const src = fs.readFileSync(filePath, 'utf8');
    assert.ok(
      src.includes("'gemini-3.5-flash'"),
      `Expected gemini-3.5-flash default in ${path.basename(filePath)}`,
    );
    assert.equal(
      src.includes("'gemini-2.5-flash'"),
      false,
      `Deprecated gemini-2.5-flash default must be removed from ${path.basename(filePath)}`,
    );
    assert.equal(
      src.includes('gemini-2.0-flash'),
      false,
      `Deprecated gemini-2.0-flash must be absent in ${path.basename(filePath)}`,
    );
  }
});

test('Nhóm 70.2: soloCareAiService._callGeminiStructured falls back to gemini-3.5-flash-lite on HTTP 404/503', async () => {
  const origFetch = global.fetch;
  const origKey = process.env.GEMINI_API_KEY;
  const origModel = process.env.GEMINI_MODEL;

  const calledUrls = [];
  process.env.GEMINI_API_KEY = 'test-fake-key-for-unit-test';
  delete process.env.GEMINI_MODEL;

  global.fetch = async (url) => {
    calledUrls.push(String(url));
    if (String(url).includes('gemini-3.5-flash:')) {
      return { ok: false, status: 503, json: async () => ({}) };
    }
    return {
      ok: true,
      status: 200,
      json: async () => ({
        candidates: [
          {
            content: {
              parts: [
                {
                  text: JSON.stringify({
                    reply: 'Xin chào! Bạn nghỉ ngơi, uống đủ nước ấm nhé.',
                    spokenScript: 'Xin chào, bạn nghỉ ngơi và uống đủ nước ấm nhé.',
                    triageLevel: 'GREEN_HOME_CARE',
                  }),
                },
              ],
            },
          },
        ],
      }),
    };
  };

  try {
    const out = await soloCareAiService._callGeminiStructured({
      systemPrompt: 'Trả lời bằng tiếng Việt.',
      prompt: 'Tôi hơi nhức đầu',
      history: [],
      imageBase64: null,
      imageMimeType: null,
      temperature: 0.4,
      maxOutputTokens: 256,
    });
    assert.equal(calledUrls.length, 2);
    assert.ok(calledUrls[0].includes('models/gemini-3.5-flash:generateContent'));
    assert.ok(calledUrls[1].includes('models/gemini-3.5-flash-lite:generateContent'));
    assert.ok(out && typeof out.reply === 'string' && out.reply.includes('Xin chào'));
  } finally {
    global.fetch = origFetch;
    if (origKey !== undefined) process.env.GEMINI_API_KEY = origKey;
    else delete process.env.GEMINI_API_KEY;
    if (origModel !== undefined) process.env.GEMINI_MODEL = origModel;
    else delete process.env.GEMINI_MODEL;
  }
});
