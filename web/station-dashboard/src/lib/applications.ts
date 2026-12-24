import { apps, type Snapshot } from './model';

// Use Caddy's dedicated hosts for services with root-relative assets and redirects.
// The VM can advertise a forwarded host and port while LAN stations use adsb.local.
const routes = [
  ['Aircraft map', '', '', 'Air traffic'],
  ['Flight board', 'board', 'board', 'Air traffic'],
  ['Grafana', 'grafana', 'grafana', 'Operations'],
  ['Prometheus', 'prometheus', 'grafana', 'Operations'],
  ['FlightAware', 'piaware', 'piaware', 'Feeders'],
  ['Flightradar24', 'fr24', 'fr24', 'Feeders'],
  ['Plane Finder', 'planefinder', 'planefinder', 'Feeders'],
  ['PlaneFence', 'planefence', 'planefence', 'Air traffic'],
  ['SkyStats', 'skystats', 'skystats', 'Air traffic'],
  ['UAT map', 'dump978', 'dump978', 'Air traffic'],
  ['Dozzle', 'dozzle', 'dozzle', 'Operations'],
  ['ntfy', 'ntfy', '', 'Operations'],
  ['WUD', 'wud', 'wud', 'Operations'],
];

export function applications({
  settings,
  user,
  applicationHost = 'adsb.local',
}: Pick<Snapshot, 'settings' | 'user' | 'applicationHost'>) {
  const existing = routes
    .filter(([, , setting]) => !setting || settings[setting])
    .map(([label, service, , group]) => {
      const host = (service ? service + '.' : '') + applicationHost;
      return {
        service: service || 'map',
        host,
        group,
        label,
        href: 'http://' + host + '/',
      };
    });
  const privateApps = Object.entries(apps)
    .filter(
      ([key, app]) =>
        settings[key] && app.web && (app.web.access !== 'admin' || user?.role === 'Admin'),
    )
    .map(([key, app]) => ({
      service: key,
      host: 'Signed-in access',
      label: app.label,
      group: app.group,
      href: '/dashboard/apps/' + key,
    }));
  return [...existing, ...privateApps];
}
