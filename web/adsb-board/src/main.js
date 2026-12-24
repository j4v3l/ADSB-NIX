import Alpine from "alpinejs";
import "./style.css";

const defaultConfig = {
  readsbApiUrl: "/readsb/?all_with_pos",
  adsbdbApiUrl: "/adsbdb",
  refreshSeconds: 5,
  maxRows: 80,
  enableAdsbdbEnrichment: true,
  enrichmentLimit: 8,
  themeDefault: "dark",
  receiverLocation: null,
};

const demoAircraft = [
  { hex: "c05054", flight: "ACA1320", r: "C-GEKX", t: "B38M", alt_baro: 37000, gs: 456, track: 353, seen: 0, messages: 2051, lat: null, lon: null },
  { hex: "a30daf", flight: "VJA296", r: "N296VR", t: "C56X", alt_baro: 6700, gs: 245, track: 167, seen: 0, messages: 1801 },
  { hex: "a36ea8", flight: "DAL1458", r: "N320DN", t: "A321", alt_baro: 3050, gs: 213, track: 272, seen: 0, messages: 1461 },
  { hex: "c07e33", flight: "ACA1209", r: "C-GVUO", t: "BCS3", alt_baro: 19100, gs: 385, track: 356, seen: 0, messages: 982 },
  { hex: "a4c9d5", flight: "JBU2010", r: "N4076J", t: "A21N", alt_baro: 3700, gs: 221, track: 93, seen: 0, messages: 5504 },
  { hex: "a05c59", flight: "AAL2218", r: "N122NN", t: "A321", alt_baro: 17075, gs: 361, track: 312, seen: 1, messages: 6475 },
  { hex: "a41ee6", flight: "N365AG", r: "N365AG", t: "F2TH", alt_baro: 5700, gs: 215, track: 336, seen: 1, messages: 176 },
  { hex: "abf9d5", flight: "SWA1940", r: "N87080", t: "B38M", alt_baro: 23075, gs: 354, track: 313, seen: 1, messages: 953 },
  { hex: "a99afb", flight: "NKS828", r: "N718NK", t: "A21N", alt_baro: 9700, gs: 319, track: 88, seen: 2, messages: 230 },
  { hex: "a3c5ea", flight: "DAL2168", r: "N342NB", t: "A319", alt_baro: 35000, gs: 451, track: 348, seen: 2, messages: 1651 },
  { hex: "abf6a5", flight: "N870DD", r: "N870DD", t: "A169", alt_baro: 700, gs: 152, track: 95, seen: 3, messages: 980 },
  { hex: "ae4d6a", flight: "FAMUS09", r: "10-0217", t: "C17", alt_baro: 23700, gs: 438, track: 351, seen: 3, messages: 2808 },
  { hex: "a1b0da", flight: "N208MM", r: "N208MM", t: "PRM1", alt_baro: 28725, gs: 283, track: 316, seen: 4, messages: 483 },
  { hex: "a214e5", flight: "AAY406", r: "N233NV", t: "A320", alt_baro: 12850, gs: 326, track: 330, seen: 5, messages: 3738 },
  { hex: "406b22", flight: "BAW5E", r: "G-XLEI", t: "A388", alt_baro: 17175, gs: 318, track: 198, seen: 6, messages: 286 },
  { hex: "c06515", flight: "CGMHG", r: "C-GMHG", t: "LJ75", alt_baro: 15700, gs: 461, track: 53, seen: 6, messages: 189 },
  { hex: "4b1884", flight: "SWR67G", r: "HB-JHK", t: "A333", alt_baro: 16325, gs: 481, track: 55, seen: 14, messages: 490 },
  { hex: "495275", flight: "AZU8730", r: "CS-TSU", t: "B763", alt_baro: 33725, gs: 342, track: 285, seen: 35, messages: 123 },
];

const demoRoutes = {
  ACA1320: "LIR-YYZ",
  DAL1458: "ATL-PBI-ATL",
  ACA1209: "MIA-YUL",
  JBU2010: "LAX-PBI",
  AAL2218: "DFW-PBI-DFW",
  SWA1940: "FLL-STL",
  NKS828: "FLL-EWR",
  DAL2168: "ATL-EYW-ATL",
  AAY406: "PBI-CVG",
  BAW5E: "LHR-MIA",
  SWR67G: "MIA-ZRH",
  AZU8730: "CNF-MCO",
};

const demoAdsbdb = {
  c05054: {
    response: {
      aircraft: {
        type: "Boeing 737 MAX 8",
        icao_type: "B38M",
        manufacturer: "Boeing",
        mode_s: "C05054",
        registration: "C-GEKX",
        registered_owner_country_name: "Canada",
        registered_owner_operator_flag_code: "ACA",
        registered_owner: "Air Canada",
      },
      flightroute: {
        callsign: "ACA1320",
        airline: { name: "Air Canada", icao: "ACA", iata: "AC", country: "Canada" },
        origin: { iata_code: "LIR", icao_code: "MRLB", municipality: "Liberia", name: "Daniel Oduber Quiros International" },
        destination: { iata_code: "YYZ", icao_code: "CYYZ", municipality: "Toronto", name: "Toronto Pearson International" },
      },
    },
  },
  a36ea8: {
    response: {
      aircraft: {
        type: "Airbus A321",
        icao_type: "A321",
        manufacturer: "Airbus",
        mode_s: "A36EA8",
        registration: "N320DN",
        registered_owner_country_name: "United States",
        registered_owner_operator_flag_code: "DAL",
        registered_owner: "Delta Air Lines",
      },
      flightroute: {
        callsign: "DAL1458",
        airline: { name: "Delta Air Lines", icao: "DAL", iata: "DL", country: "United States" },
        origin: { iata_code: "ATL", icao_code: "KATL", municipality: "Atlanta", name: "Hartsfield Jackson Atlanta International" },
        destination: { iata_code: "PBI", icao_code: "KPBI", municipality: "West Palm Beach", name: "Palm Beach International" },
      },
    },
  },
  "406b22": {
    response: {
      aircraft: {
        type: "Airbus A380-800",
        icao_type: "A388",
        manufacturer: "Airbus",
        mode_s: "406B22",
        registration: "G-XLEI",
        registered_owner_country_name: "United Kingdom",
        registered_owner_operator_flag_code: "BAW",
        registered_owner: "British Airways",
      },
      flightroute: {
        callsign: "BAW5E",
        airline: { name: "British Airways", icao: "BAW", iata: "BA", country: "United Kingdom" },
        origin: { iata_code: "LHR", icao_code: "EGLL", municipality: "London", name: "London Heathrow" },
        destination: { iata_code: "MIA", icao_code: "KMIA", municipality: "Miami", name: "Miami International" },
      },
    },
  },
};

const icons = {
  radar: svg("0 0 24 24", '<path d="M12 19a7 7 0 1 0 0-14 7 7 0 0 0 0 14Z"/><path d="M12 12 20 4"/><path d="M4 20h16"/>'),
  database: svg("0 0 24 24", '<ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v6c0 1.7 3.6 3 8 3s8-1.3 8-3V5"/><path d="M4 11v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6"/>'),
  route: svg("0 0 24 24", '<circle cx="6" cy="6" r="2"/><circle cx="18" cy="18" r="2"/><path d="M8 6h4a4 4 0 0 1 0 8h-1a4 4 0 0 0 0 8h5"/>'),
  info: svg("0 0 24 24", '<circle cx="12" cy="12" r="10"/><path d="M12 16v-4"/><path d="M12 8h.01"/>'),
  sync: svg("0 0 24 24", '<path d="M20 11a8 8 0 0 0-14.3-4.9L4 8"/><path d="M4 4v4h4"/><path d="M4 13a8 8 0 0 0 14.3 4.9L20 16"/><path d="M20 20v-4h-4"/>'),
  pause: svg("0 0 24 24", '<path d="M8 5v14"/><path d="M16 5v14"/>'),
  play: svg("0 0 24 24", '<path d="m8 5 11 7-11 7Z"/>'),
  sun: svg("0 0 24 24", '<circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/>'),
  moon: svg("0 0 24 24", '<path d="M20 14.5A8.5 8.5 0 0 1 9.5 4 7 7 0 1 0 20 14.5Z"/>'),
  filter: svg("0 0 24 24", '<path d="M4 5h16l-6 7v5l-4 2v-7Z"/>'),
  clear: svg("0 0 24 24", '<path d="M18 6 6 18"/><path d="m6 6 12 12"/>'),
  rows: svg("0 0 24 24", '<path d="M4 6h16"/><path d="M4 12h16"/><path d="M4 18h16"/>'),
  columns: svg("0 0 24 24", '<rect x="4" y="5" width="16" height="14" rx="1"/><path d="M9 5v14"/><path d="M15 5v14"/>'),
  sortAsc: svg("0 0 24 24", '<path d="M12 5v14"/><path d="m7 10 5-5 5 5"/>'),
  sortDesc: svg("0 0 24 24", '<path d="M12 5v14"/><path d="m7 14 5 5 5-5"/>'),
  alert: svg("0 0 24 24", '<path d="m12 3 10 18H2Z"/><path d="M12 9v4"/><path d="M12 17h.01"/>'),
  dot: svg("0 0 24 24", '<circle cx="12" cy="12" r="3"/>'),
  eye: svg("0 0 24 24", '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12Z"/><circle cx="12" cy="12" r="3"/>'),
};

function svg(viewBox, body) {
  return `<svg aria-hidden="true" viewBox="${viewBox}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`;
}

function cleanFlight(value) {
  const flight = String(value || "").trim();
  return flight || "--";
}

function numberOrNull(value) {
  if (value === null || value === undefined || value === "") return null;
  const number = Number(value);
  return Number.isFinite(number) ? number : null;
}

function formatHeading(value) {
  const heading = numberOrNull(value);
  if (heading === null) return "--";
  return String(Math.round((heading + 360) % 360)).padStart(3, "0");
}

function formatAltitude(value) {
  if (value === "ground") return "GND";
  const altitude = numberOrNull(value);
  return altitude === null ? "--" : String(Math.round(altitude));
}

function formatNumber(value) {
  const number = numberOrNull(value);
  return number === null ? "--" : String(Math.round(number));
}

function formatCoord(value) {
  const number = numberOrNull(value);
  return number === null ? "--" : number.toFixed(4);
}

function routeFromAdsbdb(payload) {
  const route = payload?.response?.flightroute;
  if (!route || typeof route !== "object") return null;
  const codes = ["origin", "midpoint", "destination"]
    .map((key) => route[key])
    .filter(Boolean)
    .map((airport) => airport.iata_code || airport.icao_code || airport.icao || airport.iata)
    .filter(Boolean);
  return codes.length >= 2 ? codes.join("-") : null;
}

function airportCode(airport) {
  if (!airport || typeof airport !== "object") return "--";
  return airport.iata_code || airport.icao_code || airport.iata || airport.icao || "--";
}

function airportName(airport) {
  if (!airport || typeof airport !== "object") return "unknown";
  return airport.municipality || airport.name || airport.country_name || "unknown";
}

function compactAirline(airline) {
  if (!airline || typeof airline !== "object") return null;
  const code = [airline.icao, airline.iata].filter(Boolean).join("/");
  return [airline.name, code ? `(${code})` : ""].filter(Boolean).join(" ");
}

function summarizeAdsbdbPayload(payload, source = "adsbdb") {
  const response = payload?.response;
  if (!response || typeof response !== "object") return { status: "not_found", source };

  const aircraft = response.aircraft && typeof response.aircraft === "object" ? response.aircraft : {};
  const route = response.flightroute && typeof response.flightroute === "object" ? response.flightroute : {};
  const routeLabel = routeFromAdsbdb(payload);
  const hasAircraft = Object.keys(aircraft).length > 0;
  const hasRoute = Object.keys(route).length > 0;

  if (!hasAircraft && !hasRoute) return { status: "not_found", source };

  return {
    status: "found",
    source,
    registration: aircraft.registration || null,
    type: aircraft.icao_type || aircraft.type || null,
    typeLong: aircraft.type || null,
    manufacturer: aircraft.manufacturer || null,
    owner: aircraft.registered_owner || null,
    ownerCountry: aircraft.registered_owner_country_name || aircraft.registered_owner_country_iso_name || null,
    ownerOperator: aircraft.registered_owner_operator_flag_code || null,
    photo: aircraft.url_photo || null,
    photoThumbnail: aircraft.url_photo_thumbnail || null,
    airlineName: compactAirline(route.airline),
    airlineCode: route.airline?.icao || route.airline?.iata || null,
    origin: route.origin || null,
    midpoint: route.midpoint || null,
    destination: route.destination || null,
    route: routeLabel,
  };
}

function adsbdbEndpoint(baseUrl, hex, flight) {
  const endpoint = `${baseUrl.replace(/\/$/, "")}/api/v0/aircraft/${encodeURIComponent(hex)}`;
  if (!flight || flight === "--") return endpoint;
  return `${endpoint}?${new URLSearchParams({ callsign: flight })}`;
}

function haversineNm(from, to) {
  const earthNm = 3440.065;
  const deg = Math.PI / 180;
  const dLat = (to.lat - from.lat) * deg;
  const dLon = (to.lon - from.lon) * deg;
  const lat1 = from.lat * deg;
  const lat2 = to.lat * deg;
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLon / 2) ** 2;
  return earthNm * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function bearingDeg(from, to) {
  const deg = Math.PI / 180;
  const lat1 = from.lat * deg;
  const lat2 = to.lat * deg;
  const dLon = (to.lon - from.lon) * deg;
  const y = Math.sin(dLon) * Math.cos(lat2);
  const x = Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(dLon);
  return (Math.atan2(y, x) / deg + 360) % 360;
}

function countryFromAircraft(hex, reg) {
  const id = String(hex || "").toLowerCase();
  const registration = String(reg || "").toUpperCase();
  if (id.startsWith("c") || registration.startsWith("C-")) return { code: "CA", label: "Canada" };
  if (id.startsWith("4b") || registration.startsWith("HB-")) return { code: "CH", label: "Switzerland" };
  if (id.startsWith("4") || registration.startsWith("G-")) return { code: "GB", label: "United Kingdom" };
  if (/^(PP|PR|PS|PT|PU)-/.test(registration) || /^e[4-7]/.test(id)) return { code: "BR", label: "Brazil" };
  if (id.startsWith("49") || registration.startsWith("CS-")) return { code: "PT", label: "Portugal" };
  if (id.startsWith("a") || registration.startsWith("N")) return { code: "US", label: "United States" };
  return { code: "--", label: "Unknown" };
}

function countryIcon(country) {
  const code = country?.code || "--";
  const label = country?.label || "Unknown";
  const flags = {
    US: '<rect width="46" height="30" fill="#f8fafc"/><path d="M0 0h46v3H0zm0 6h46v3H0zm0 6h46v3H0zm0 6h46v3H0zm0 6h46v3H0" fill="#b91c1c"/><rect width="21" height="16" fill="#1e3a8a"/><g fill="#f8fafc"><circle cx="4" cy="4" r="1"/><circle cx="10" cy="4" r="1"/><circle cx="16" cy="4" r="1"/><circle cx="7" cy="9" r="1"/><circle cx="13" cy="9" r="1"/></g>',
    CA: '<rect width="46" height="30" fill="#f8fafc"/><rect width="11" height="30" fill="#dc2626"/><rect x="35" width="11" height="30" fill="#dc2626"/><path d="M23 7 25 13h5l-4 3 2 6-5-4-5 4 2-6-4-3h5z" fill="#dc2626"/>',
    GB: '<rect width="46" height="30" fill="#1e3a8a"/><path d="M0 0 46 30M46 0 0 30" stroke="#f8fafc" stroke-width="7"/><path d="M0 0 46 30M46 0 0 30" stroke="#dc2626" stroke-width="3"/><path d="M23 0v30M0 15h46" stroke="#f8fafc" stroke-width="10"/><path d="M23 0v30M0 15h46" stroke="#dc2626" stroke-width="5"/>',
    CH: '<rect width="46" height="30" fill="#dc2626"/><path d="M20 6h6v7h8v5h-8v7h-6v-7h-8v-5h8z" fill="#f8fafc"/>',
    PT: '<rect width="18" height="30" fill="#166534"/><rect x="18" width="28" height="30" fill="#dc2626"/><circle cx="18" cy="15" r="5" fill="#facc15"/><circle cx="18" cy="15" r="3" fill="#1d4ed8"/>',
    BR: '<rect width="46" height="30" fill="#15803d"/><path d="M23 4 40 15 23 26 6 15z" fill="#facc15"/><circle cx="23" cy="15" r="6" fill="#1d4ed8"/><path d="M17 14c4 2 8 2 12 0" stroke="#f8fafc" stroke-width="1.4"/>',
  };
  const body =
    flags[code] ||
    `<rect x="1" y="1" width="44" height="28" rx="2" fill="none" stroke="currentColor" stroke-width="2"/><path d="M9 8h28M9 22h28" stroke="currentColor" stroke-width="1" opacity="0.45"/><text x="23" y="19" text-anchor="middle" font-size="10" font-family="monospace" font-weight="700" fill="currentColor">${code}</text>`;
  return `<svg class="flag-svg" viewBox="0 0 46 30" role="img" aria-label="${label}">${body}</svg>`;
}

function demoPayload() {
  const tick = Math.floor(Date.now() / 5000);
  const messageStep = tick % 120;
  return demoAircraft.map((plane, index) => ({
    ...plane,
    seen: Math.max(0, (plane.seen || 0) + ((tick + index) % 4)),
    messages: (plane.messages || 0) + messageStep * (index + 3),
  }));
}

function buildRows(aircraft, config) {
  const receiver = config.receiverLocation;
  return aircraft.map((plane, index) => {
    const hex = String(plane.hex || `demo-${index}`).toLowerCase();
    const flight = cleanFlight(plane.flight);
    const reg = plane.r || plane.reg || "--";
    const country = countryFromAircraft(hex, reg);
    const lat = numberOrNull(plane.lat);
    const lon = numberOrNull(plane.lon);
    const hasReceiver = receiver && Number.isFinite(Number(receiver.lat)) && Number.isFinite(Number(receiver.lon)) && lat !== null && lon !== null;
    const geo = hasReceiver
      ? {
          dist: Math.round(haversineNm({ lat: Number(receiver.lat), lon: Number(receiver.lon) }, { lat, lon })),
          brg: Math.round(bearingDeg({ lat: Number(receiver.lat), lon: Number(receiver.lon) }, { lat, lon })),
        }
      : { dist: null, brg: null };

    return {
      country,
      fav: "",
      flight,
      reg,
      type: plane.t || plane.type || "--",
      route: demoRoutes[flight] || "--",
      alt: formatAltitude(plane.alt_baro ?? plane.alt_geom),
      gs: formatNumber(plane.gs),
      trk: formatHeading(plane.track),
      lat: formatCoord(lat),
      lon: formatCoord(lon),
      dist: geo.dist === null ? "--" : String(geo.dist),
      brg: geo.brg === null ? "--" : String(geo.brg).padStart(3, "0"),
      seen: Math.round(numberOrNull(plane.seen) ?? 0),
      msgs: Math.round(numberOrNull(plane.messages) ?? 0),
      hex,
      manufacturer: null,
      owner: null,
      ownerCountry: null,
      airlineName: null,
      airlineCode: null,
      origin: null,
      destination: null,
      midpoint: null,
      typeLong: null,
      photoThumbnail: null,
      adsbdb: {
        status: config.enableAdsbdbEnrichment ? "queued" : "off",
        source: null,
      },
      alert: (numberOrNull(plane.seen) ?? 0) > 25 || !flight || flight === "--",
      raw: plane,
    };
  });
}

function parseAircraftPayload(payload) {
  const aircraft = Array.isArray(payload?.aircraft) ? payload.aircraft : [];
  return {
    now: payload?.now || Date.now() / 1000,
    resultCount: Number.isFinite(Number(payload?.resultCount)) ? Number(payload.resultCount) : aircraft.length,
    aircraft,
  };
}

window.flightBoard = function flightBoard() {
  return {
    config: { ...defaultConfig },
    icons,
    rows: [],
    stats: { aircraft: 0, messages: 0, rate: "0.0" },
    sortKey: "seen",
    sortDir: "asc",
    filter: "",
    selectedHex: null,
    modalOpen: false,
    modalHex: null,
    paused: false,
    stale: false,
    lastUpdated: null,
    lastApiNow: null,
    sourceLabel: "demo",
    density: localStorage.getItem("adsb-board-density") || "compact",
    theme: localStorage.getItem("adsb-board-theme") || "dark",
    columnMenu: false,
    visibleColumnKeys: JSON.parse(localStorage.getItem("adsb-board-columns") || "null") || [
      "country",
      "fav",
      "db",
      "flight",
      "reg",
      "type",
      "route",
      "alt",
      "gs",
      "trk",
      "lat",
      "lon",
      "dist",
      "brg",
      "seen",
      "msgs",
      "hex",
    ],
    countdown: 0,
    timer: null,
    tickTimer: null,
    previousMessageTotal: null,
    previousSampleTime: null,
    enrichCache: {},
    changedCells: new Set(),
    updateTimer: null,
    watchedHexes: JSON.parse(localStorage.getItem("adsb-board-watchlist") || "[]"),
    columns: [
      { key: "country", label: "flag", class: "w-[5.5rem]" },
      { key: "fav", label: "*", class: "w-[3.5rem] text-center" },
      { key: "db", label: "db", class: "w-[4.5rem] text-center" },
      { key: "flight", label: "flight", class: "w-[9rem]" },
      { key: "reg", label: "reg", class: "w-[8rem]" },
      { key: "type", label: "type", class: "w-[7rem]" },
      { key: "route", label: "route", class: "w-[12rem]" },
      { key: "alt", label: "alt", class: "w-[7rem] text-right" },
      { key: "gs", label: "gs", class: "w-[7rem] text-right" },
      { key: "trk", label: "trk", class: "w-[7rem] text-right" },
      { key: "lat", label: "lat", class: "w-[9rem] text-right" },
      { key: "lon", label: "lon", class: "w-[9rem] text-right" },
      { key: "dist", label: "dist", class: "w-[7rem] text-right" },
      { key: "brg", label: "brg", class: "w-[7rem] text-right" },
      { key: "seen", label: "seen", class: "w-[7rem] text-right" },
      { key: "msgs", label: "msgs", class: "w-[8rem] text-right" },
      { key: "hex", label: "hex", class: "w-[8rem] text-right" },
    ],

    get activeColumns() {
      return this.columns.filter((column) => this.visibleColumnKeys.includes(column.key));
    },

    get optionalColumns() {
      return this.columns.filter((column) => !["flight", "seen", "hex"].includes(column.key));
    },

    get visibleRows() {
      const needle = this.filter.trim().toLowerCase();
      const filtered = needle
        ? this.rows.filter((row) =>
            [row.flight, row.reg, row.type, row.route, row.hex, row.country.code, row.owner, row.airlineName, row.manufacturer].some((value) =>
              String(value || "").toLowerCase().includes(needle),
            ),
          )
        : [...this.rows];
      const dir = this.sortDir === "asc" ? 1 : -1;
      return filtered.sort((a, b) => {
        const av = a[this.sortKey];
        const bv = b[this.sortKey];
        const an = Number(av);
        const bn = Number(bv);
        if (Number.isFinite(an) && Number.isFinite(bn)) return (an - bn) * dir;
        return String(av).localeCompare(String(bv)) * dir;
      });
    },

    get statusText() {
      if (this.paused) return "PAUSE";
      if (this.stale) return "STALE";
      return this.sourceLabel === "adsb" ? "OK" : "DEMO";
    },

    get statusClass() {
      if (this.paused || this.stale) return "status-warn";
      return this.sourceLabel === "adsb" ? "status-ok" : "status-warn";
    },

    get apiTime() {
      if (!this.lastApiNow) return "--";
      return new Date(this.lastApiNow * 1000).toISOString().replace("T", " ").slice(0, 19);
    },

    get lastUpdatedLabel() {
      if (!this.lastUpdated) return "--";
      return this.lastUpdated.toLocaleTimeString();
    },

    get sortLabel() {
      return `${this.sortKey.toUpperCase()} ${this.sortDir.toUpperCase()}`;
    },

    get refreshCountdown() {
      return Math.max(0, Math.ceil(this.countdown));
    },

    get alertStrip() {
      const stale = this.rows.filter((row) => row.seen > 20).length;
      const nopos = this.rows.filter((row) => row.lat === "--" || row.lon === "--").length;
      return `STALE ${stale}  NOPOS ${nopos}  ALERT ${this.rows.filter((row) => row.alert).length}`;
    },

    get selectedRow() {
      return this.rows.find((row) => row.hex === this.selectedHex) || this.visibleRows[0] || null;
    },

    get selectedModalRow() {
      return this.rows.find((row) => row.hex === this.modalHex) || this.selectedRow;
    },

    get adsbdbSummaryLabel() {
      if (!this.config.enableAdsbdbEnrichment) return "off";
      const found = this.rows.filter((row) => row.adsbdb?.status === "found").length;
      const pending = this.rows.filter((row) => ["queued", "loading"].includes(row.adsbdb?.status)).length;
      const misses = this.rows.filter((row) => ["not_found", "error"].includes(row.adsbdb?.status)).length;
      return `${found} ok / ${pending} wait / ${misses} miss`;
    },

    get selectedAdsbdbNote() {
      const row = this.selectedModalRow;
      if (!row) return "No aircraft selected.";
      if (!this.config.enableAdsbdbEnrichment) return "ADSBDB source: off.";
      const status = row.adsbdb?.status;
      if (status === "found" && row.adsbdb?.source === "demo") return "ADSBDB source: demo fallback.";
      if (status === "found") return "ADSBDB source: local bridge backed by api.adsbdb.com/v0.";
      if (status === "loading" || status === "queued") return "ADSBDB source: pending.";
      if (status === "not_found") return "ADSBDB source: not found.";
      if (status === "error") return "ADSBDB source: error.";
      return "ADSBDB source: pending.";
    },

    async init() {
      await this.loadConfig();
      if (!this.visibleColumnKeys.includes("db")) {
        this.visibleColumnKeys = ["country", "fav", "db", ...this.visibleColumnKeys.filter((key) => !["country", "fav", "db"].includes(key))];
        this.persist();
      }
      if (!localStorage.getItem("adsb-board-theme")) {
        this.theme = this.config.themeDefault === "light" ? "light" : "dark";
      }
      document.body.classList.toggle("light", this.theme === "light");
      document.body.classList.toggle("dark", this.theme === "dark");
      this.$watch("filter", () => this.enrichVisibleRows());
      this.$watch("sortKey", () => this.enrichVisibleRows());
      this.$watch("sortDir", () => this.enrichVisibleRows());
      this.refresh(true);
      this.timer = window.setInterval(() => this.refresh(false), this.config.refreshSeconds * 1000);
      this.countdown = this.config.refreshSeconds;
      this.tickTimer = window.setInterval(() => {
        this.countdown = this.paused ? this.countdown : Math.max(0, this.countdown - 1);
      }, 1000);
    },

    async loadConfig() {
      try {
        const response = await fetch("./config.json", { cache: "no-store" });
        if (!response.ok) return;
        this.config = { ...this.config, ...(await response.json()) };
      } catch {
        this.config = { ...this.config };
      }
    },

    persist() {
      localStorage.setItem("adsb-board-theme", this.theme);
      localStorage.setItem("adsb-board-density", this.density);
      localStorage.setItem("adsb-board-columns", JSON.stringify(this.visibleColumnKeys));
    },

    async refresh(force) {
      if (this.paused && !force) return;
      this.countdown = this.config.refreshSeconds;
      try {
        const response = await fetch(this.config.readsbApiUrl, { cache: "no-store" });
        if (!response.ok) throw new Error(`readsb ${response.status}`);
        const payload = parseAircraftPayload(await response.json());
        this.applyPayload(payload, "adsb");
      } catch {
        this.applyPayload(parseAircraftPayload({ aircraft: demoPayload(), now: Date.now() / 1000 }), "demo");
      }
    },

    applyPayload(payload, source) {
      const previous = this.snapshotRows(this.rows);
      const capped = payload.aircraft.slice(0, this.config.maxRows);
      this.rows = buildRows(capped, this.config);
      this.rows.forEach((row) => this.applyCachedAdsbdb(row));
      this.sourceLabel = source;
      this.lastApiNow = payload.now;
      this.lastUpdated = new Date();
      this.stale = false;
      if (!this.rows.some((row) => row.hex === this.selectedHex)) {
        this.selectedHex = this.rows[0]?.hex || null;
      }
      this.updateStats(payload);
      this.markUpdatedCells(previous, this.rows);
      if (this.config.enableAdsbdbEnrichment) {
        this.enrichVisibleRows();
      }
    },

    updateStats(payload) {
      const messageTotal = this.rows.reduce((sum, row) => sum + (Number(row.msgs) || 0), 0);
      const now = Date.now() / 1000;
      let rate = 0;
      if (this.previousMessageTotal !== null && this.previousSampleTime !== null) {
        const elapsed = Math.max(1, now - this.previousSampleTime);
        rate = Math.max(0, (messageTotal - this.previousMessageTotal) / elapsed);
      }
      this.previousMessageTotal = messageTotal;
      this.previousSampleTime = now;
      this.stats = {
        aircraft: payload.resultCount,
        messages: messageTotal,
        rate: rate.toFixed(1),
      };
    },

    snapshotRows(rows) {
      return Object.fromEntries(
        rows.map((row) => [
          row.hex,
          Object.fromEntries(this.columns.map((column) => [column.key, this.changeValue(row, column.key)])),
        ]),
      );
    },

    changeValue(row, key) {
      if (key === "country") return row.country?.code || "--";
      if (key === "fav") return this.isWatched(row.hex) ? "watch" : row.alert ? "alert" : "";
      if (key === "db") return this.dbCell(row);
      return this.cell(row, key);
    },

    markUpdatedCells(previous, rows, options = {}) {
      const next = options.merge ? new Set(this.changedCells) : new Set();
      rows.forEach((row) => {
        const oldRow = previous[row.hex];
        if (!oldRow) return;
        this.columns.forEach((column) => {
          const key = column.key;
          if (oldRow[key] !== this.changeValue(row, key)) next.add(`${row.hex}:${key}`);
        });
      });
      this.changedCells = next;
      window.clearTimeout(this.updateTimer);
      if (next.size > 0) {
        this.updateTimer = window.setTimeout(() => {
          this.changedCells = new Set();
        }, 650);
      }
    },

    applyAdsbdbSummary(row, summary) {
      row.adsbdb = summary;
      if (summary.status !== "found") return;
      row.reg = summary.registration || row.reg;
      row.type = summary.type || row.type;
      row.route = summary.route || row.route;
      row.manufacturer = summary.manufacturer;
      row.owner = summary.owner;
      row.ownerCountry = summary.ownerCountry;
      row.airlineName = summary.airlineName;
      row.airlineCode = summary.airlineCode;
      row.origin = summary.origin;
      row.destination = summary.destination;
      row.midpoint = summary.midpoint;
      row.typeLong = summary.typeLong;
      row.photoThumbnail = summary.photoThumbnail;
    },

    applyCachedAdsbdb(row) {
      const cacheKey = this.adsbdbCacheKey(row);
      const cached = this.enrichCache[cacheKey];
      if (cached) this.applyAdsbdbSummary(row, cached);
    },

    adsbdbCacheKey(row) {
      return `${row.hex}:${row.flight === "--" ? "" : row.flight}`.toUpperCase();
    },

    async fetchAdsbdb(row) {
      const endpoint = adsbdbEndpoint(this.config.adsbdbApiUrl, row.hex, row.flight);
      try {
        const response = await fetch(endpoint, { cache: "force-cache" });
        if (response.ok) return summarizeAdsbdbPayload(await response.json(), "adsbdb");
        if (response.status === 404) {
          if (this.sourceLabel === "demo" && demoAdsbdb[row.hex]) {
            return summarizeAdsbdbPayload(demoAdsbdb[row.hex], "demo");
          }
          return { status: "not_found", source: "adsbdb" };
        }
      } catch {
        if (this.sourceLabel === "demo") {
          return demoAdsbdb[row.hex] ? summarizeAdsbdbPayload(demoAdsbdb[row.hex], "demo") : { status: "not_found", source: "demo" };
        }
      }
      if (this.sourceLabel === "demo" && demoAdsbdb[row.hex]) {
        return summarizeAdsbdbPayload(demoAdsbdb[row.hex], "demo");
      }
      if (this.sourceLabel === "demo") return { status: "not_found", source: "demo" };
      return { status: "error", source: "adsbdb" };
    },

    async enrichVisibleRows() {
      if (!this.config.enableAdsbdbEnrichment) return;
      const previous = this.snapshotRows(this.rows);
      const targets = this.visibleRows
        .filter((row) => row.hex && row.hex !== "--")
        .slice(0, Math.min(this.config.enrichmentLimit, this.config.maxRows));

      await Promise.all(
        targets.map(async (row) => {
          const cacheKey = this.adsbdbCacheKey(row);
          if (!this.enrichCache[cacheKey]) {
            row.adsbdb = { status: "loading", source: "adsbdb" };
            this.enrichCache[cacheKey] = await this.fetchAdsbdb(row);
          }
          this.applyAdsbdbSummary(row, this.enrichCache[cacheKey]);
        }),
      );
      this.markUpdatedCells(previous, this.rows, { merge: true });
      this.rows = [...this.rows];
    },

    sortBy(key) {
      if (this.sortKey === key) {
        this.sortDir = this.sortDir === "asc" ? "desc" : "asc";
      } else {
        this.sortKey = key;
        this.sortDir = ["seen", "dist", "brg"].includes(key) ? "asc" : "desc";
      }
    },

    toggleTheme() {
      this.theme = this.theme === "dark" ? "light" : "dark";
      document.body.classList.toggle("light", this.theme === "light");
      document.body.classList.toggle("dark", this.theme === "dark");
      this.persist();
    },

    toggleColumn(key) {
      if (this.visibleColumnKeys.includes(key)) {
        this.visibleColumnKeys = this.visibleColumnKeys.filter((item) => item !== key);
      } else {
        this.visibleColumnKeys = [...this.visibleColumnKeys, key];
      }
      this.persist();
    },

    openModal(row) {
      this.selectedHex = row.hex;
      this.modalHex = row.hex;
      this.modalOpen = true;
      window.setTimeout(() => document.querySelector(".flight-modal button")?.focus(), 0);
    },

    closeModal() {
      this.modalOpen = false;
    },

    isWatched(hex) {
      return this.watchedHexes.includes(hex);
    },

    toggleWatch(hex) {
      if (this.isWatched(hex)) {
        this.watchedHexes = this.watchedHexes.filter((item) => item !== hex);
      } else {
        this.watchedHexes = [...this.watchedHexes, hex];
      }
      localStorage.setItem("adsb-board-watchlist", JSON.stringify(this.watchedHexes));
      this.changedCells = new Set([...this.changedCells, `${hex}:fav`]);
      window.clearTimeout(this.updateTimer);
      this.updateTimer = window.setTimeout(() => {
        this.changedCells = new Set();
      }, 650);
    },

    async copyText(value) {
      const text = String(value || "");
      if (!text) return;
      try {
        await navigator.clipboard?.writeText(text);
      } catch {
        const textarea = document.createElement("textarea");
        textarea.value = text;
        textarea.setAttribute("readonly", "");
        textarea.style.position = "fixed";
        textarea.style.opacity = "0";
        document.body.appendChild(textarea);
        textarea.select();
        document.execCommand("copy");
        textarea.remove();
      }
    },

    filterFrom(value) {
      const text = String(value || "").trim();
      if (!text || text === "--") return;
      this.filter = text.replace(/\s*\([^)]*\)\s*$/, "");
      this.closeModal();
    },

    adsbdbLookupUrl(row) {
      return adsbdbEndpoint(this.config.adsbdbApiUrl, row.hex, row.flight);
    },

    async refreshAdsbdb(row) {
      const previous = this.snapshotRows(this.rows);
      const cacheKey = this.adsbdbCacheKey(row);
      delete this.enrichCache[cacheKey];
      row.adsbdb = { status: "loading", source: "adsbdb" };
      this.enrichCache[cacheKey] = await this.fetchAdsbdb(row);
      this.applyAdsbdbSummary(row, this.enrichCache[cacheKey]);
      this.markUpdatedCells(previous, this.rows, { merge: true });
      this.rows = [...this.rows];
    },

    rawJson(row) {
      return JSON.stringify(row?.raw || {}, null, 2);
    },

    handleKey(event) {
      if (event.key === "Escape" && this.modalOpen) {
        this.closeModal();
        return;
      }
      if (event.target?.matches?.("input,textarea,select")) return;
      if (event.key === "t") this.toggleTheme();
      if (event.key === "w") this.paused = !this.paused;
      if (event.key === "r") this.refresh(true);
      if (event.key === "s") this.sortBy("seen");
      if (event.key === "/") {
        event.preventDefault();
        document.getElementById("board-filter")?.focus();
      }
    },

    cell(row, key) {
      if (key === "alt") return row.alt === "--" ? "--" : `${row.alt}>`;
      if (key === "gs") return row.gs === "--" ? "--" : `${row.gs}>`;
      if (key === "trk") return row.trk === "--" ? "--" : `${row.trk}>`;
      return row[key] ?? "--";
    },

    dbCell(row) {
      if (!row) return "--";
      if (!this.config.enableAdsbdbEnrichment) return "off";
      const status = row.adsbdb?.status || "queued";
      if (status === "found") return row.adsbdb?.source === "demo" ? "demo" : "ok";
      if (status === "loading" || status === "queued") return "...";
      if (status === "not_found") return "nf";
      if (status === "error") return "err";
      return "--";
    },

    dbClass(row) {
      const status = row?.adsbdb?.status;
      return {
        "db-ok": status === "found",
        "db-wait": status === "loading" || status === "queued",
        "db-miss": status === "not_found",
        "db-bad": status === "error",
      };
    },

    adsbdbSourceLabel(row) {
      if (!row) return "pending";
      if (!this.config.enableAdsbdbEnrichment) return "off";
      const status = row.adsbdb?.status || "queued";
      if (status === "found") return row.adsbdb?.source === "demo" ? "demo fallback" : "local bridge";
      if (status === "loading" || status === "queued") return "pending";
      if (status === "not_found") return "not found";
      if (status === "error") return "error";
      return "pending";
    },

    adsbdbSourceClass(row) {
      const status = row?.adsbdb?.status || "queued";
      const source = row?.adsbdb?.source;
      return {
        "source-ok": status === "found" && source !== "demo",
        "source-demo": status === "found" && source === "demo",
        "source-wait": status === "loading" || status === "queued",
        "source-miss": status === "not_found",
        "source-bad": status === "error",
        "source-off": !this.config.enableAdsbdbEnrichment,
      };
    },

    cellChanged(row, key) {
      return this.changedCells.has(`${row.hex}:${key}`);
    },

    airportCode,
    airportName,
    countryIcon,
    formatInt(value) {
      return new Intl.NumberFormat("en-US").format(value || 0);
    },
  };
};

window.Alpine = Alpine;
Alpine.start();
