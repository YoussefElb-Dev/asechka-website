#!/usr/bin/env node
/**
 * Generates a free Web Push VAPID P-256 keypair using built-in Node crypto.
 * Run: node scripts/generate-vapid.mjs
 */
import { generateKeyPairSync } from 'node:crypto';

const { publicKey, privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
const pubJwk = publicKey.export({ format: 'jwk' });
const privJwk = privateKey.export({ format: 'jwk' });

const x = Buffer.from(pubJwk.x, 'base64url');
const y = Buffer.from(pubJwk.y, 'base64url');
const uncompressedPublic = Buffer.concat([Buffer.from([0x04]), x, y]).toString('base64url');
const rawPrivate = Buffer.from(privJwk.d, 'base64url').toString('base64url');

console.log('VAPID_PUBLIC_KEY=' + uncompressedPublic);
console.log('VAPID_PRIVATE_KEY=' + rawPrivate);
console.log('VAPID_SUBJECT=mailto:love@asechka.app');
