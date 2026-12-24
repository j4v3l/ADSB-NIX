import { assignments, feeds, missingReceivers, required, type Snapshot } from './model';

// Report the installed profile separately from edits still waiting for review.
export function setupStatus(station: Snapshot) {
  const { settings, inventory, keys } = station;
  const needsUsb = assignments(settings).length > 0;
  const radios = inventory?.devices.length ?? 0;
  const disconnected = missingReceivers(settings, inventory).length;
  const networks = Object.keys(feeds).filter((k) => settings[k]).length;
  const position = ['latitude', 'longitude', 'altitude_meters'].filter((k) =>
    keys.includes('adsb_location_' + k),
  ).length;
  const missing = required(settings).filter((k) => !keys.includes(k));
  return {
    missingRadio: needsUsb && (!radios || !!disconnected),
    missingPosition: position < 3,
    radios: !needsUsb
      ? 'Network Beast input'
      : inventory?.source === 'unavailable'
        ? 'USB scan unavailable'
        : disconnected
          ? disconnected + ' assigned radio' + (disconnected === 1 ? ' is' : 's are') + ' missing'
          : radios
            ? radios + ' USB ' + (radios === 1 ? 'receiver' : 'receivers') + ' detected'
            : 'No USB receivers detected',
    position:
      (settings.gps ? 'GPS enabled · ' : '') +
      (position === 3 ? 'Fallback position saved' : position + ' of 3 position values saved'),
    networks: networks
      ? networks + ' ' + (networks === 1 ? 'network' : 'networks') + ' enabled'
      : 'Sharing is off',
    credentials: !station.keyReady
      ? 'Secret editing locked'
      : missing.length
        ? missing.length +
          ' required ' +
          (missing.length === 1 ? 'value missing' : 'values missing')
        : 'Required values saved',
    missing,
  };
}
