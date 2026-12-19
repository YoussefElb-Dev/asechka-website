import test from 'node:test';
import assert from 'node:assert/strict';
import { runSyntheticRestoreRehearsal } from '../scripts/continuity/restore-rehearsal.mjs';

test('synthetic restore rehearsal verifies shared state, media, voice, sealed film and due vault, and detects missing bytes', async () => {
  const result = await runSyntheticRestoreRehearsal();
  assert.equal(result.passed, true);
  assert.equal(result.liveServicesUsed, false);
  assert.equal(result.userDataRead, false);
  assert.deepEqual(result.counts, { sharedPlans: 1, photos: 1, voiceNotes: 1, filmFrames: 1, vaults: 1, vaultFiles: 1 });
  assert(result.checks.includes('photo bytes hash verified'));
  assert(result.checks.includes('voice playback bytes verified'));
  assert(result.checks.includes('sealed film frame opened'));
  assert(result.checks.includes('vault due-date state verified'));
  assert(result.checks.includes('vault file chunks verified'));
  assert(result.checks.includes('missing media detected'));
});

test('rehearsal compares paired answers and requires both devices for a due capsule', async () => {
  const result = await runSyntheticRestoreRehearsal();
  assert.equal(result.pairedDays, 1);
  assert.deepEqual(result.access, { early: 403, alone: 403, joined: 200, expired: 403 });
  assert.equal(result.decodedSamples, 8000);
  assert.ok(result.checks.includes('two-device presence authorization verified'));
  assert.equal(result.decodedPixels, 1);
  assert.ok(result.checks.includes('paired answers restored'));
});

test('missing state, missing bytes and corrupt data fail the same restore verifier', async () => {
  for (const fault of ['state', 'answer', 'photo', 'voice', 'frame', 'vault', 'chunk', 'corrupt', 'corrupt-file']) {
    await assert.rejects(runSyntheticRestoreRehearsal({ fault }), /missing|invalid|mismatch|corrupt/i, fault);
  }
  await assert.rejects(runSyntheticRestoreRehearsal({ destination: 'not-a-destination' }), /synthetic/i);
});

test('rejecting a path or an unsupported fault cannot fall back to a real source', async () => {
  await assert.rejects(runSyntheticRestoreRehearsal({ source: 'not-a-source' }), /synthetic/i);
  await assert.rejects(runSyntheticRestoreRehearsal({ fault: 'unsupported' }), /synthetic/i);
  await assert.rejects(runSyntheticRestoreRehearsal({ destination: 'not-a-destination' }), /synthetic/i);
});
