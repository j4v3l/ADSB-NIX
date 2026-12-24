import { readFileSync, readlinkSync, realpathSync } from 'node:fs';

// A test activation changes /run/current-system but does not advance the
// persistent profile until confirmation. Never label it with the old generation.
export function runningSystem() {
  try {
    const profile = '/nix/var/nix/profiles/system';
    const current = realpathSync('/run/current-system');
    const version = readFileSync(current + '/nixos-version', 'utf8').trim();
    const generation = /system-(\d+)-link$/.exec(readlinkSync(profile))?.[1];
    const temporary = realpathSync(profile) !== current;
    return {
      version,
      temporary,
      generation: !temporary && generation ? Number(generation) : undefined,
    };
  } catch {
    return undefined;
  }
}
