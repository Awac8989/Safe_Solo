const dns = require('dns').promises;
const net = require('net');
const { AppError } = require('../lib/errors');

const BLOCKED_HOSTNAMES = new Set([
  'localhost',
  '127.0.0.1',
  '0.0.0.0',
  '::1',
  'metadata.google.internal',
  'metadata',
]);

function isPrivateIp(ip) {
  const clean = String(ip || '').trim().toLowerCase();
  if (!clean) return true;
  if (net.isIPv4(clean)) {
    const parts = clean.split('.').map((n) => Number.parseInt(n, 10));
    if (parts.length !== 4 || parts.some((n) => !Number.isFinite(n))) return true;
    const [a, b] = parts;
    if (a === 10) return true;
    if (a === 127) return true;
    if (a === 0) return true;
    if (a === 169 && b === 254) return true;
    if (a === 172 && b >= 16 && b <= 31) return true;
    if (a === 192 && b === 168) return true;
    if (a === 100 && b >= 64 && b <= 127) return true;
    if (a >= 224) return true;
    return false;
  }
  if (net.isIPv6(clean)) {
    if (clean === '::1' || clean === '::') return true;
    if (clean.startsWith('fc') || clean.startsWith('fd')) return true;
    if (clean.startsWith('fe8') || clean.startsWith('fe9') || clean.startsWith('fea') || clean.startsWith('feb')) {
      return true;
    }
    if (clean.startsWith('::ffff:')) {
      return isPrivateIp(clean.slice(7));
    }
    return false;
  }
  return true;
}

function normalizeHost(rawHost) {
  return String(rawHost || '').trim().replace(/^\[|\]$/g, '').toLowerCase();
}

function validatePublicUrlSync(rawUrl) {
  let parsed;
  try {
    parsed = new URL(String(rawUrl || '').trim());
  } catch (_) {
    throw new AppError('Đường dẫn URL không hợp lệ.', 400);
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new AppError('Chỉ hỗ trợ đường dẫn http:// hoặc https://.', 400);
  }
  const host = normalizeHost(parsed.hostname);
  if (
    !host ||
    BLOCKED_HOSTNAMES.has(host) ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    host.endsWith('.localhost')
  ) {
    throw new AppError('URL nội bộ bị chặn vì lý do bảo mật (SSRF Guard).', 400);
  }
  if (net.isIP(host) && isPrivateIp(host)) {
    throw new AppError('Địa chỉ IP nội bộ bị chặn vì lý do bảo mật (SSRF Guard).', 400);
  }
  return parsed;
}

async function assertPublicDns(hostname) {
  const cleanHost = normalizeHost(hostname);
  if (net.isIP(cleanHost)) {
    if (isPrivateIp(cleanHost)) {
      throw new AppError('Địa chỉ IP nội bộ bị chặn vì lý do bảo mật (SSRF Guard).', 400);
    }
    return;
  }
  try {
    const records = await dns.lookup(cleanHost, { all: true });
    if (!records || records.length === 0) {
      throw new AppError('Không phân giải được tên miền.', 400);
    }
    for (const rec of records) {
      if (isPrivateIp(rec.address)) {
        throw new AppError('Tên miền trỏ vào mạng nội bộ bị chặn (SSRF Guard).', 400);
      }
    }
  } catch (err) {
    if (err instanceof AppError) throw err;
    throw new AppError('Không thể xác minh DNS tên miền đích (SSRF Guard).', 400);
  }
}

function extractYouTubeVideoId(urlObj) {
  const host = urlObj.hostname.toLowerCase().replace(/^www\./, '');
  if (host === 'youtu.be') {
    const id = urlObj.pathname.replace(/^\/+/, '').split('/')[0];
    return /^[a-zA-Z0-9_-]{11}$/.test(id) ? id : null;
  }
  if (host === 'youtube.com' || host === 'm.youtube.com' || host === 'music.youtube.com') {
    const v = urlObj.searchParams.get('v');
    if (v && /^[a-zA-Z0-9_-]{11}$/.test(v)) return v;
    const match = /^\/(?:shorts|embed|live)\/([a-zA-Z0-9_-]{11})/.exec(urlObj.pathname);
    if (match) return match[1];
  }
  return null;
}

function detectMusicProvider(urlObj) {
  const host = urlObj.hostname.toLowerCase().replace(/^www\./, '');
  if (host.includes('youtube.com') || host === 'youtu.be') return 'YOUTUBE';
  if (host.includes('spotify.com')) return 'SPOTIFY';
  if (host.includes('soundcloud.com')) return 'SOUNDCLOUD';
  if (host.includes('zingmp3.vn')) return 'ZINGMP3';
  if (host.includes('nhaccuatui.com')) return 'NCT';
  if (host.includes('music.apple.com')) return 'APPLE_MUSIC';
  return null;
}

function detectSocialVideoPlatform(urlObj) {
  const host = urlObj.hostname.toLowerCase().replace(/^www\./, '').replace(/^m\./, '');
  const pathname = String(urlObj.pathname || '').toLowerCase();

  if (host === 'tiktok.com' || host.endsWith('.tiktok.com')) {
    return { platform: 'TIKTOK', siteName: 'TikTok', aspectRatio: '9:16', isVideo: true };
  }
  if (host === 'youtube.com' || host === 'youtu.be' || host === 'music.youtube.com') {
    const isShort = pathname.startsWith('/shorts/');
    return {
      platform: isShort ? 'YOUTUBE_SHORTS' : 'YOUTUBE',
      siteName: isShort
        ? 'YouTube Shorts'
        : host === 'music.youtube.com'
          ? 'YouTube Music'
          : 'YouTube',
      aspectRatio: isShort ? '9:16' : '16:9',
      isVideo: host !== 'music.youtube.com',
    };
  }
  if (host === 'facebook.com' || host === 'fb.watch' || host.endsWith('.facebook.com')) {
    const isReel = pathname.includes('/reel/') || pathname.includes('/reels/');
    const isVid = isReel || host === 'fb.watch' || pathname.includes('/watch') || pathname.includes('/videos/');
    return {
      platform: 'FACEBOOK',
      siteName: isReel ? 'Facebook Reels' : 'Facebook',
      aspectRatio: isReel ? '9:16' : '16:9',
      isVideo: isVid,
    };
  }
  if (host === 'instagram.com' || host.endsWith('.instagram.com')) {
    const isReel = pathname.includes('/reel/') || pathname.includes('/reels/');
    return {
      platform: 'INSTAGRAM',
      siteName: isReel ? 'Instagram Reels' : 'Instagram',
      aspectRatio: '9:16',
      isVideo: isReel,
    };
  }
  if (host === 'threads.net' || host === 'threads.com') {
    return { platform: 'THREADS', siteName: 'Threads', aspectRatio: '16:9', isVideo: false };
  }
  if (host === 'vimeo.com' || host.endsWith('.vimeo.com')) {
    return { platform: 'VIMEO', siteName: 'Vimeo', aspectRatio: '16:9', isVideo: true };
  }
  if (host === 'x.com' || host === 'twitter.com') {
    return { platform: 'X', siteName: 'X', aspectRatio: '16:9', isVideo: false };
  }
  return { platform: 'LINK', siteName: host, aspectRatio: '16:9', isVideo: false };
}

function decodeHtmlEntities(str) {
  return String(str || '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)))
    .replace(/\s+/g, ' ')
    .trim();
}

function extractMetaContent(html, attrName, attrValue) {
  const escaped = attrValue.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const pattern1 = new RegExp(
    `<meta[^>]*${attrName}=["']${escaped}["'][^>]*content=["']([^"']+)["'][^>]*>`,
    'i',
  );
  const pattern2 = new RegExp(
    `<meta[^>]*content=["']([^"']+)["'][^>]*${attrName}=["']${escaped}["'][^>]*>`,
    'i',
  );
  const match = pattern1.exec(html) || pattern2.exec(html);
  return match ? decodeHtmlEntities(match[1]) : '';
}

function extractTitleTag(html) {
  const match = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html);
  return match ? decodeHtmlEntities(match[1]) : '';
}

function resolveMaybeRelativeUrl(candidate, baseUrlObj) {
  if (!candidate) return '';
  try {
    return new URL(candidate, baseUrlObj.toString()).toString();
  } catch (_) {
    return '';
  }
}

async function fetchHtmlSnippet(urlStr, timeoutMs = 4500, maxRedirects = 3) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    let currentUrl = urlStr;
    let res = null;
    for (let hop = 0; hop <= maxRedirects; hop += 1) {
      res = await fetch(currentUrl, {
        method: 'GET',
        redirect: 'manual',
        signal: controller.signal,
        headers: {
          'User-Agent': 'SafeSoloLinkPreviewBot/1.0 (+https://safesolo.app)',
          Accept: 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.5',
        },
      });
      if (res.status >= 300 && res.status < 400) {
        const location = res.headers?.get ? res.headers.get('location') : null;
        if (!location || hop === maxRedirects) {
          return { ok: false, text: '', contentType: '' };
        }
        const resolvedNext = new URL(location, currentUrl).toString();
        const nextUrlObj = validatePublicUrlSync(resolvedNext);
        await assertPublicDns(nextUrlObj.hostname);
        currentUrl = nextUrlObj.toString();
        continue;
      }
      break;
    }
    if (!res || !res.ok) return { ok: false, text: '', contentType: '' };
    const contentType = String(res.headers?.get ? (res.headers.get('content-type') || '') : '');
    const reader = res.body?.getReader ? res.body.getReader() : null;
    if (!reader) {
      const full = await res.text();
      return { ok: true, text: full.slice(0, 128 * 1024), contentType };
    }
    const chunks = [];
    let total = 0;
    const maxBytes = 128 * 1024;
    while (total < maxBytes) {
      const { done, value } = await reader.read();
      if (done) break;
      chunks.push(Buffer.from(value));
      total += value.byteLength;
    }
    try {
      await reader.cancel();
    } catch (_) {}
    return {
      ok: true,
      text: Buffer.concat(chunks).toString('utf8'),
      contentType,
    };
  } finally {
    clearTimeout(timer);
  }
}

async function fetchLinkPreview(rawUrl) {
  const urlObj = validatePublicUrlSync(rawUrl);
  await assertPublicDns(urlObj.hostname);

  const normalizedUrl = urlObj.toString();
  const host = urlObj.hostname.toLowerCase().replace(/^www\./, '');
  const musicProvider = detectMusicProvider(urlObj);
  const socialPlatform = detectSocialVideoPlatform(urlObj);
  const ytId = extractYouTubeVideoId(urlObj);

  const basePreview = {
    url: normalizedUrl,
    title: host,
    description: '',
    imageUrl: ytId ? `https://i.ytimg.com/vi/${ytId}/hqdefault.jpg` : '',
    siteName: socialPlatform.siteName || host,
    authorName: '',
    provider: musicProvider || (socialPlatform.platform !== 'LINK' ? socialPlatform.platform : 'LINK'),
    platform: socialPlatform.platform,
    aspectRatio: socialPlatform.aspectRatio,
    isVideo: socialPlatform.isVideo,
    suggestedCategory: musicProvider
      ? (host === 'music.youtube.com' || musicProvider !== 'YOUTUBE' ? 'MUSIC' : 'VIDEO')
      : (socialPlatform.isVideo ? 'VIDEO' : 'NEWS'),
  };

  // Fast-path 1: TikTok oEmbed (works for tiktok.com, vt.tiktok.com, vm.tiktok.com)
  if (socialPlatform.platform === 'TIKTOK') {
    try {
      const oembedUrl = `https://www.tiktok.com/oembed?url=${encodeURIComponent(normalizedUrl)}`;
      const oembedRes = await fetchHtmlSnippet(oembedUrl, 4000);
      if (oembedRes.ok && oembedRes.text && oembedRes.text.trim().startsWith('{')) {
        const parsed = JSON.parse(oembedRes.text);
        if (parsed && (parsed.title || parsed.thumbnail_url || parsed.author_name)) {
          return {
            ...basePreview,
            title: String(parsed.title || `Video TikTok của ${parsed.author_name || 'TikTok'}`).slice(0, 200),
            authorName: String(parsed.author_name || '').slice(0, 120),
            siteName: 'TikTok',
            imageUrl: String(parsed.thumbnail_url || basePreview.imageUrl),
            description: parsed.author_name ? `@${parsed.author_name} · TikTok` : 'Video TikTok',
          };
        }
      }
    } catch (_) {
      // Fall through to OpenGraph extraction
    }
  }

  // Fast-path 2: YouTube oEmbed gives crisp title + channel name + thumbnail
  if (ytId) {
    try {
      const oembedUrl = `https://www.youtube.com/oembed?url=${encodeURIComponent(normalizedUrl)}&format=json`;
      const oembedRes = await fetchHtmlSnippet(oembedUrl, 3500);
      if (oembedRes.ok && oembedRes.text) {
        const parsed = JSON.parse(oembedRes.text);
        return {
          ...basePreview,
          title: String(parsed.title || basePreview.title).slice(0, 200),
          authorName: String(parsed.author_name || '').slice(0, 120),
          siteName: socialPlatform.platform === 'YOUTUBE_SHORTS'
            ? 'YouTube Shorts'
            : (host === 'music.youtube.com' ? 'YouTube Music' : 'YouTube'),
          imageUrl: String(parsed.thumbnail_url || basePreview.imageUrl),
          description: parsed.author_name ? `Kênh: ${parsed.author_name}` : '',
        };
      }
    } catch (_) {
      return basePreview;
    }
  }

  try {
    const page = await fetchHtmlSnippet(normalizedUrl, 4500);
    if (!page.ok || !page.text) {
      return basePreview;
    }
    const html = page.text;
    const ogTitle =
      extractMetaContent(html, 'property', 'og:title') ||
      extractMetaContent(html, 'name', 'twitter:title') ||
      extractTitleTag(html);
    const ogDesc =
      extractMetaContent(html, 'property', 'og:description') ||
      extractMetaContent(html, 'name', 'description') ||
      extractMetaContent(html, 'name', 'twitter:description');
    const ogImageRaw =
      extractMetaContent(html, 'property', 'og:image') ||
      extractMetaContent(html, 'name', 'twitter:image');
    const ogSite =
      extractMetaContent(html, 'property', 'og:site_name') ||
      host;

    return {
      ...basePreview,
      title: (ogTitle || basePreview.title).slice(0, 200),
      description: (ogDesc || '').slice(0, 400),
      imageUrl: resolveMaybeRelativeUrl(ogImageRaw, urlObj) || basePreview.imageUrl,
      siteName: ogSite.slice(0, 80),
    };
  } catch (_) {
    return basePreview;
  }
}

module.exports = {
  fetchLinkPreview,
  validatePublicUrlSync,
  assertPublicDns,
  fetchHtmlSnippet,
  isPrivateIp,
  extractYouTubeVideoId,
  detectMusicProvider,
  detectSocialVideoPlatform,
};
