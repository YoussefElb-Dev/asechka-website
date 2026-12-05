#!/usr/bin/env node
import { readFile } from 'node:fs/promises';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');

export async function readReleaseNotes(targetVersion = '') {
  let version = String(targetVersion || '').trim();
  if (!version) {
    const gradle = await readFile(resolve(root, 'mobile/android/app/build.gradle'), 'utf8');
    const match = gradle.match(/versionName\s+'([^']+)'/);
    version = match ? match[1] : '';
  }
  const changelog = await readFile(resolve(root, 'CHANGELOG.md'), 'utf8');
  const escaped = version.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const sectionRe = version
    ? new RegExp(`## \\[${escaped}\\][^\\n]*\\n([\\s\\S]*?)(?=\\n## \\[|$)`)
    : /## \[([^\]]+)\][^\n]*\n([\s\S]*?)(?=\n## \[|$)/;
  const match = changelog.match(sectionRe);
  if (!match) {
    return `Asechka ${version || 'update'}: improvements and reliability fixes.`;
  }
  const body = version ? match[1] : match[2];
  const resolvedVersion = version || match[1];
  const bullets = body
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.startsWith('- '))
    .map((line) => line.slice(2).replace(/`/g, '').trim())
    .filter(Boolean);
  if (!bullets.length) {
    return `Asechka ${resolvedVersion}: improvements and reliability fixes.`;
  }
  const summary = `Asechka ${resolvedVersion}: ${bullets.slice(0, 4).join(' ')}`;
  return summary.length > 420 ? `${summary.slice(0, 417)}...` : summary;
}

const invokedDirectly = process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  const notes = await readReleaseNotes(process.argv[2] || '');
  process.stdout.write(notes + '\n');
}
