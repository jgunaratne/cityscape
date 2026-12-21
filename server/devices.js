import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, rmSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

// The displayed identifier is not the browser credential. The owner approves
// it locally; neither registration nor revocation is exposed over HTTP/WS.
export function deviceId(proof) {
  if (typeof proof !== 'string' || !/^([0-9a-f]{64})$/.test(proof)) return '';
  return createHash('sha256')
    .update('cityscape-browser-v1:' + proof)
    .digest('hex')
    .slice(0, 24);
}
const valid = (id) => typeof id === 'string' && /^[a-f0-9]{24}$/.test(id);
export const deviceDirectory = join(homedir(), '.local', 'state', 'cityscape', 'devices');
export function approved(directory, id) {
  return !!directory && valid(id) && existsSync(join(directory, id));
}
export function manageDevice(directory, action, id) {
  if (!valid(id) || !['approve', 'revoke'].includes(action))
    throw new Error('Use the browser ID shown by Cityscape.');
  if (action === 'revoke') {
    rmSync(join(directory, id), { force: true });
    return;
  }
  mkdirSync(directory, { recursive: true, mode: 0o700 });
  writeFileSync(join(directory, id), 'Cityscape: Gemini access\n', { mode: 0o600, flag: 'wx' });
}
if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [, , action, id] = process.argv;
  try {
    manageDevice(deviceDirectory, action, id);
    console.log(
      action === 'approve'
        ? 'Browser approved. Return to Cityscape and try again.'
        : 'Browser access revoked.',
    );
  } catch (error) {
    if (error.code === 'EEXIST') console.log('This browser is already approved.');
    else {
      console.error('Check the 24-character browser ID and storage access.');
      process.exitCode = 1;
    }
  }
}
