const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { getPublicWebBaseUrl } = require('../src/services/guardianResolverService');

const REPO_ROOT = path.resolve(__dirname, '../..');

function withEnv(overrides, fn) {
  const backup = {};
  for (const key of Object.keys(overrides)) {
    backup[key] = process.env[key];
    if (overrides[key] === undefined) {
      delete process.env[key];
    } else {
      process.env[key] = overrides[key];
    }
  }
  try {
    return fn();
  } finally {
    for (const key of Object.keys(overrides)) {
      if (backup[key] === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = backup[key];
      }
    }
  }
}

test('Nhóm 55 P0-11: getPublicWebBaseUrl in production prefers PUBLIC_WEB_URL and SAFESOLO_SITE_ADDRESS and never leaks RFC1918/localhost', () => {
  const fromPublic = withEnv(
    {
      NODE_ENV: 'production',
      PUBLIC_WEB_URL: 'https://safesolo-102342.eastasia.cloudapp.azure.com/',
      WEB_ADMIN_PUBLIC_URL: undefined,
      SAFESOLO_SITE_ADDRESS: undefined,
    },
    () => getPublicWebBaseUrl(),
  );
  assert.equal(fromPublic, 'https://safesolo-102342.eastasia.cloudapp.azure.com');

  const fromSiteAddr = withEnv(
    {
      NODE_ENV: 'production',
      PUBLIC_WEB_URL: undefined,
      WEB_ADMIN_PUBLIC_URL: undefined,
      SAFESOLO_SITE_ADDRESS: 'safesolo-102342.eastasia.cloudapp.azure.com',
    },
    () => getPublicWebBaseUrl(),
  );
  assert.equal(fromSiteAddr, 'https://safesolo-102342.eastasia.cloudapp.azure.com');

  const rejectedPrivate = withEnv(
    {
      NODE_ENV: 'production',
      PUBLIC_WEB_URL: 'http://172.18.0.4:5173',
      WEB_ADMIN_PUBLIC_URL: 'http://192.168.1.5:5173',
      SAFESOLO_SITE_ADDRESS: ':80',
    },
    () => getPublicWebBaseUrl('http://10.0.0.2:5173'),
  );
  assert.equal(rejectedPrivate, '');

  const rejectedLocalhost = withEnv(
    {
      NODE_ENV: 'production',
      PUBLIC_WEB_URL: 'http://localhost:5173',
      WEB_ADMIN_PUBLIC_URL: 'http://127.0.0.1:5173',
      SAFESOLO_SITE_ADDRESS: undefined,
    },
    () => getPublicWebBaseUrl(),
  );
  assert.equal(rejectedLocalhost, '');
});

test('Nhóm 55 P0-11: getPublicWebBaseUrl in development accepts overrideUrl and falls back cleanly', () => {
  const devOverride = withEnv(
    {
      NODE_ENV: 'development',
      PUBLIC_WEB_URL: undefined,
      WEB_ADMIN_PUBLIC_URL: undefined,
      SAFESOLO_SITE_ADDRESS: undefined,
    },
    () => getPublicWebBaseUrl('https://dev-preview.safesolo.vn/'),
  );
  assert.equal(devOverride, 'https://dev-preview.safesolo.vn');

  const devFallback = withEnv(
    {
      NODE_ENV: 'development',
      PUBLIC_WEB_URL: undefined,
      WEB_ADMIN_PUBLIC_URL: undefined,
      SAFESOLO_SITE_ADDRESS: undefined,
    },
    () => getPublicWebBaseUrl(),
  );
  assert.match(devFallback, /^http:\/\/.+:5173$/);
});

test('Nhóm 55 P0-11: server.js health endpoints expose buildSha, securityHardeningLevel, publicWebUrl and support strict=true/1', () => {
  const serverSrc = fs.readFileSync(path.join(REPO_ROOT, 'backend/server.js'), 'utf8');
  assert.match(serverSrc, /buildSha:\s*RESOLVED_BUILD_SHA/);
  assert.match(serverSrc, /securityHardeningLevel:\s*'nhom59-hardened'/);
  assert.match(serverSrc, /publicWebUrl:\s*getPublicWebBaseUrl\(\)\s*\|\|\s*null/);
  assert.match(serverSrc, /query\?\.strict === '1' \|\| query\?\.strict === 'true'/);
  assert.match(serverSrc, /isProd \? \[\] : getLanIpv4Addresses\(\)/);
});

test('Nhóm 55 P0-11: azure/scripts/deploy-vm.sh enforces preflight checks, BUILD_SHA, uploads chown and strict health retry loop', () => {
  const script = fs.readFileSync(path.join(REPO_ROOT, 'azure/scripts/deploy-vm.sh'), 'utf8');
  assert.match(script, /JWT_SECRET/);
  assert.match(script, /DATA_ENCRYPTION_KEY/);
  assert.match(script, /CORS_ORIGINS/);
  assert.match(script, /BUILD_SHA=/);
  assert.match(script, /chown -R node:node \/app\/uploads/);
  assert.match(script, /for attempt in \$\(seq 1 24\)/);
  assert.match(script, /api\/health\?strict=true/);
  assert.match(script, /exit 1/);
});

test('Nhóm 55 P0-11: GitHub workflows run backend npm test, web-admin build, @v4 actions and split-per-abi APK build', () => {
  const deployYml = fs.readFileSync(path.join(REPO_ROOT, '.github/workflows/deploy_azure.yml'), 'utf8');
  assert.match(deployYml, /run:\s*npm test/);
  assert.match(deployYml, /verify-web-admin:/);
  assert.match(deployYml, /needs:\s*\[verify-backend,\s*verify-web-admin\]/);
  assert.match(deployYml, /https:\/\/\$\{VM_HOST\}\/api\/health/);

  const flutterYml = fs.readFileSync(path.join(REPO_ROOT, '.github/workflows/flutter_ci_cd.yml'), 'utf8');
  assert.doesNotMatch(flutterYml, /actions\/checkout@v3/);
  assert.doesNotMatch(flutterYml, /actions\/upload-artifact@v3/);
  assert.doesNotMatch(flutterYml, /actions\/setup-java@v3/);
  assert.match(flutterYml, /actions\/checkout@v4/);
  assert.match(flutterYml, /actions\/upload-artifact@v4/);
  assert.match(flutterYml, /actions\/setup-java@v4/);
  assert.match(flutterYml, /--split-per-abi/);
  assert.match(flutterYml, /--obfuscate/);
});

test('Nhóm 55 P0-11: azure/.env.azure.example removes weak defaults and documents all required security secrets', () => {
  const envExample = fs.readFileSync(path.join(REPO_ROOT, 'azure/.env.azure.example'), 'utf8');
  assert.doesNotMatch(envExample, /=admin123\b/);
  assert.doesNotMatch(envExample, /=dispatch123\b/);
  assert.doesNotMatch(envExample, /=mod123\b/);
  assert.doesNotMatch(envExample, /^CORS_ORIGINS=\*$/m);
  assert.match(envExample, /^PUBLIC_WEB_URL=/m);
  assert.match(envExample, /^TELEGRAM_WEBHOOK_SECRET=/m);
  assert.match(envExample, /^SMS_RELAY_WEBHOOK_SECRET=/m);
  assert.match(envExample, /^OTP_HMAC_SECRET=/m);
  assert.match(envExample, /^MEDIA_SIGN_SECRET=/m);
  assert.match(envExample, /^FIREBASE_SERVICE_ACCOUNT_JSON=/m);
});
