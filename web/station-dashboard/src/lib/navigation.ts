import {
  LayoutDashboard,
  RadioTower,
  Satellite,
  Radio,
  Server,
  KeyRound,
  Activity,
  Bell,
  DatabaseBackup,
  BrainCircuit,
  PackageOpen,
  PanelsTopLeft,
  History,
  GitPullRequest,
  Users,
  BookOpen,
  MapPin,
  Monitor,
  Boxes,
  SlidersHorizontal,
  UserRoundCog,
} from '@lucide/svelte';

import { fields, secrets } from './model';

export const nav: { label: string; items: Record<string, typeof Activity> }[] = [
  {
    label: 'Station',
    items: {
      Overview: LayoutDashboard,
      Receiver: RadioTower,
      GPS: Satellite,
      Feeders: Radio,
      Services: Server,
      Secrets: KeyRound,
    },
  },
  {
    label: 'Operations',
    items: {
      Monitoring: Activity,
      Notifications: Bell,
      Backups: DatabaseBackup,
      'AI & ML': BrainCircuit,
      Updates: PackageOpen,
      Applications: PanelsTopLeft,
    },
  },
  {
    label: 'Administration',
    items: { Changes: GitPullRequest, Activity: History, Users, Setup: BookOpen },
  },
];
export type Destination = {
  page: string;
  target?: string;
  alternate?: boolean;
};
type Match = Destination & {
  label: string;
  detail: string;
  icon: typeof Activity;
  key?: string;
  terms?: string;
};
const pages: Match[] = nav.flatMap((group) =>
  Object.entries(group.items).map(([page, icon]) => ({
    page,
    icon,
    label: page,
    detail: group.label,
    terms:
      page === 'GPS' ? 'gnss usb satellite sky view gpsd fix signal location u-blox' : undefined,
  })),
);

// Only index the catalogue. No station data, account names or entered values.
const settings: Match[] = [
  {
    page: 'My account',
    label: 'My account',
    detail: 'Preferences & sign-in',
    icon: UserRoundCog,
    terms:
      'user profile display name preferences theme appearance units clock motion radar range history password session sign out',
  },

  {
    page: 'Overview',
    label: 'Radar source',
    detail: 'ADSB.fi Open Data',
    icon: RadioTower,
    target: 'radar-source',
    terms: 'adsbfi nearby readsb api',
  },
  { page: 'Receiver', label: 'Location & GPS', detail: 'Receiver', icon: MapPin, alternate: true },
  { page: 'Updates', label: 'Image versions', detail: 'Updates', icon: Boxes, alternate: true },
  {
    page: 'Notifications',
    label: 'Browser notifications',
    detail: 'Notifications',
    icon: Monitor,
    target: 'show-toasts',
    terms: 'clear pop-ups toast history',
  },
  ...Object.entries(fields).map(([key, field]) => ({
    page: field.section,
    key,
    label: field.label,
    icon: SlidersHorizontal,
    detail: field.repository
      ? 'Image versions'
      : field.section === 'Receiver'
        ? field.group
        : field.section,
    terms: field.group + ' ' + (field.repository ?? ''),
    target: 'edit-' + key,
    alternate: !!field.repository || field.group === fields.gps.group,
  })),
  ...Object.entries(secrets).map(([key, label]) => ({
    page: key.startsWith('adsb_location_') ? 'Receiver' : 'Secrets',
    key,
    label,
    detail: key.startsWith('adsb_location_') ? 'Location & GPS' : 'Secrets',
    alternate: key.startsWith('adsb_location_'),
    icon: KeyRound,
    target: 'sec-' + key,
    terms: 'credentials ' + key.replaceAll('_', ' '),
  })),
];

export function fieldDestination(key: string) {
  return settings.find((item) => item.key === key);
}

export function findDestinations(query: string, allowed: (page: string) => boolean) {
  const text = query.toLowerCase().trim();
  if (!text) return pages.filter((item) => allowed(item.page));
  const words = text.split(/\s+/);
  const score = (label: string) =>
    label === text ? 0 : label.startsWith(text) ? 1 : label.includes(text) ? 2 : 3;
  return [...pages, ...settings]
    .filter((item) => {
      if (item.target === 'radar-source' && !allowed('Secrets')) return false;
      if (item.target && item.page === 'Applications' && !allowed('Receiver')) return false;
      if (!allowed(item.page) || (item.target?.startsWith('sec-') && !allowed('Secrets')))
        return false;
      const search = [item.label, item.detail, item.page, item.terms].join(' ').toLowerCase();
      return words.every((word) => search.includes(word));
    })
    .sort((a, b) => score(a.label.toLowerCase()) - score(b.label.toLowerCase()));
}
