import { createHash } from 'node:crypto';

/**
 * Separates long-lived data encryption keys (Camera, Time Vault, DO hot state, Live Location)
 * from ephemeral session signing secrets (SESSION_SECRET), while remaining 100% backward-
 * compatible with existing data sealed under SESSION_SECRET and supporting zero-downtime rotation.
 */
export function resolveDataSecrets(explicitSecret) {
  const candidates = [];
  const add = value => {
    if (typeof value === 'string' && value.length >= 32 && !candidates.includes(value)) {
      candidates.push(value);
    }
  };
  const envPrimary = process.env.DATA_ENCRYPTION_KEY;
  const envPrevious = process.env.DATA_ENCRYPTION_KEY_PREVIOUS;
  const envSession = process.env.SESSION_SECRET;

  // If a caller explicitly passed a secret different from env SESSION_SECRET (e.g. unit tests),
  // prefer it first so tests remain completely isolated.
  if (typeof explicitSecret === 'string' && explicitSecret.length >= 32) {
    if (explicitSecret !== envSession) {
      add(explicitSecret);
    } else {
      add(envPrimary);
      add(explicitSecret);
    }
  } else {
    add(envPrimary);
    add(envSession);
  }
  add(envPrevious);
  add(envSession);
  return candidates;
}

export function primaryDataSecret(explicitSecret) {
  return resolveDataSecrets(explicitSecret)[0] || '';
}

export function deriveDomainKeys(domain, explicitSecret) {
  return resolveDataSecrets(explicitSecret).map(secret =>
    createHash('sha256').update(domain + '\0' + secret).digest()
  );
}
