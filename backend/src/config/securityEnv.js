const crypto = require('crypto');

const KNOWN_WEAK_SECRETS = new Set([
  'safesolo-dev-secret',
  'safesolo_super_secret_key_2026',
  'safesolo-dev-encryption-key',
  'safesolo_pdpd_dev_secret_key_change_in_production_2026',
  'default-public-api-key-123',
  'changeme',
  'secret',
  'password',
  '123456',
]);

const MIN_PROD_SECRET_LENGTH = 32;

function isProductionEnv(env = process.env) {
  return String(env.NODE_ENV || '').trim().toLowerCase() === 'production';
}

function isWeakSecret(value) {
  const clean = String(value || '').trim();
  if (!clean || clean.length < MIN_PROD_SECRET_LENGTH) return true;
  if (KNOWN_WEAK_SECRETS.has(clean)) return true;
  if (/^(dev|test|changeme|example|placeholder)/i.test(clean)) return true;
  return false;
}

function extractPrimaryEncryptionKey(env = process.env) {
  const rawMap = String(env.DATA_ENCRYPTION_KEYS || '').trim();
  if (rawMap) {
    const first = rawMap
      .split(';')
      .map((s) => s.trim())
      .filter(Boolean)[0];
    if (first && first.includes('=')) {
      return first.slice(first.indexOf('=') + 1).trim();
    }
  }
  return String(env.DATA_ENCRYPTION_KEY || env.APP_ENCRYPTION_KEY || '').trim();
}

function validateProductionSecrets(env = process.env) {
  if (!isProductionEnv(env)) {
    return { ok: true, errors: [] };
  }

  const errors = [];
  const jwtSecret = String(env.JWT_SECRET || '').trim();
  const dataKey = extractPrimaryEncryptionKey(env);
  const otpSecret = String(env.OTP_HMAC_SECRET || '').trim();
  const heroZeroTrustSecret = String(env.HERO_ZERO_TRUST_SECRET || '').trim();
  const commsHmacSecret = String(env.COMMS_HMAC_SECRET || '').trim();
  const jwtRefreshSecret = String(env.JWT_REFRESH_SECRET || '').trim();

  if (!jwtSecret) {
    errors.push('JWT_SECRET is required in production.');
  } else if (isWeakSecret(jwtSecret)) {
    errors.push(`JWT_SECRET must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  if (!dataKey) {
    errors.push('DATA_ENCRYPTION_KEY (or DATA_ENCRYPTION_KEYS) is required in production.');
  } else if (isWeakSecret(dataKey)) {
    errors.push(`DATA_ENCRYPTION_KEY must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  if (jwtSecret && dataKey && jwtSecret === dataKey) {
    errors.push('DATA_ENCRYPTION_KEY must be distinct from JWT_SECRET in production.');
  }

  if (otpSecret && isWeakSecret(otpSecret)) {
    errors.push(`OTP_HMAC_SECRET (when set) must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  if (heroZeroTrustSecret && isWeakSecret(heroZeroTrustSecret)) {
    errors.push(`HERO_ZERO_TRUST_SECRET (when set) must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  if (commsHmacSecret && isWeakSecret(commsHmacSecret)) {
    errors.push(`COMMS_HMAC_SECRET (when set) must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  if (jwtRefreshSecret && isWeakSecret(jwtRefreshSecret)) {
    errors.push(`JWT_REFRESH_SECRET (when set) must be at least ${MIN_PROD_SECRET_LENGTH} chars and not a dev/default value.`);
  }

  return { ok: errors.length === 0, errors };
}

function assertProductionSecretsOrExit(env = process.env, { throwOnError = false } = {}) {
  const result = validateProductionSecrets(env);
  if (!result.ok) {
    const msg = `[SecurityEnv] FATAL: Invalid production security secrets:\n - ${result.errors.join('\n - ')}`;
    if (throwOnError) {
      throw new Error(msg);
    }
    console.error(msg);
    process.exit(1);
  }
  return result;
}

function getJwtSecret(env = process.env) {
  const configured = String(env.JWT_SECRET || '').trim();
  if (configured) return configured;
  if (isProductionEnv(env)) {
    throw new Error('JWT_SECRET is missing in production environment');
  }
  return 'safesolo-dev-secret';
}

function getOtpHmacSecret(env = process.env) {
  const configured = String(env.OTP_HMAC_SECRET || '').trim();
  if (configured) return configured;
  return crypto
    .createHmac('sha256', getJwtSecret(env))
    .update('safesolo:otp-hmac-domain:v1')
    .digest('hex');
}

function getDataEncryptionKey(env = process.env) {
  const configured = extractPrimaryEncryptionKey(env);
  if (configured) return configured;
  if (isProductionEnv(env)) {
    throw new Error('DATA_ENCRYPTION_KEY is missing in production environment');
  }
  return 'safesolo-dev-encryption-key';
}

function getMediaSignSecret(env = process.env) {
  const configured = String(env.MEDIA_SIGN_SECRET || '').trim();
  if (configured) return configured;
  return crypto
    .createHmac('sha256', getJwtSecret(env))
    .update('safesolo:media-sign-domain:v1')
    .digest('hex');
}

let _warnedHeroSecretFallback = false;
let _warnedCommsSecretFallback = false;

function getHeroZeroTrustSecret(env = process.env) {
  const configured = String(env.HERO_ZERO_TRUST_SECRET || env.SBAR_HMAC_SECRET || '').trim();
  if (configured) return configured;
  if (isProductionEnv(env) && !_warnedHeroSecretFallback) {
    _warnedHeroSecretFallback = true;
    console.warn('[SecurityEnv] HERO_ZERO_TRUST_SECRET not set; deriving domain-separated key from DATA_ENCRYPTION_KEY.');
  }
  return crypto
    .createHmac('sha256', getDataEncryptionKey(env))
    .update('safesolo:hero-zero-trust:v1')
    .digest('hex');
}

function getCommsHmacSecret(env = process.env) {
  const configured = String(env.COMMS_HMAC_SECRET || '').trim();
  if (configured) return configured;
  if (isProductionEnv(env) && !_warnedCommsSecretFallback) {
    _warnedCommsSecretFallback = true;
    console.warn('[SecurityEnv] COMMS_HMAC_SECRET not set; deriving domain-separated key from DATA_ENCRYPTION_KEY.');
  }
  return crypto
    .createHmac('sha256', getDataEncryptionKey(env))
    .update('safesolo:comms-hmac:v1')
    .digest('hex');
}

function getRefreshTokenSecret(env = process.env) {
  const configured = String(env.JWT_REFRESH_SECRET || '').trim();
  if (configured) return configured;
  return crypto
    .createHmac('sha256', getJwtSecret(env))
    .update('safesolo:refresh-token:v1')
    .digest('hex');
}

function isDevHeaderAuthEnabled(env = process.env) {
  return !isProductionEnv(env) || String(env.ALLOW_DEV_USER_HEADER || '').trim() === 'true';
}

module.exports = {
  KNOWN_WEAK_SECRETS,
  MIN_PROD_SECRET_LENGTH,
  isProductionEnv,
  validateProductionSecrets,
  assertProductionSecretsOrExit,
  getJwtSecret,
  getOtpHmacSecret,
  getDataEncryptionKey,
  getMediaSignSecret,
  getHeroZeroTrustSecret,
  getCommsHmacSecret,
  getRefreshTokenSecret,
  isDevHeaderAuthEnabled,
};
