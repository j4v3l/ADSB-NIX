# ADSBDB route-API bridge for tar1090 route enrichment.
#
# Runs a lightweight Python HTTP server that proxies callsign -> route
# lookups through api.adsbdb.com and caches results in memory.
# Ultrafeeder's tar1090 uses this for flight-route overlays.
#
# Option: services.adsb.adsbdb
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.adsbdb;
  uCfg = config.services.adsb.ultrafeeder;

  routeApiHost =
    if cfg.routeApiHost != null
    then cfg.routeApiHost
    else if uCfg.backend == "podman"
    then "host.containers.internal"
    else "host.docker.internal";

  routeApiUrlInternal = "http://${routeApiHost}:${toString cfg.port}/api/0/routeset";

  # tar1090 fetches route API from the browser, so the URL must be reachable by the
  # client. host.docker.internal is only resolvable inside containers. When Caddy
  # proxies /adsbdb/ to the route bridge, use that public URL.
  caddyCfg =
    config.services.adsb.caddyCrowdsec or {
      enable = false;
      siteAddress = ":80";
    };
  routeApiUrl =
    if cfg.routeApiPublicUrl != null
    then cfg.routeApiPublicUrl
    else if caddyCfg.enable && caddyCfg.siteAddress != null && caddyCfg.siteAddress != ":80"
    then "http://${caddyCfg.siteAddress}/adsbdb/api/0/routeset"
    else routeApiUrlInternal;

  routeBridgeScript = pkgs.writeText "adsbdb-routeapi.py" ''
    #!/usr/bin/env python3
    import collections
    import concurrent.futures
    import json
    import logging
    import os
    import threading
    import time
    import urllib.error
    import urllib.parse
    import urllib.request
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    BASE_URL = os.environ.get("ADSBDB_BASE_URL", "https://api.adsbdb.com/v0").rstrip("/")
    LISTEN_ADDR = os.environ.get("ADSBDB_LISTEN_ADDR", "0.0.0.0")
    PORT = int(os.environ.get("ADSBDB_PORT", "30888"))
    TIMEOUT_SECONDS = float(os.environ.get("ADSBDB_TIMEOUT_SECONDS", "4"))
    CACHE_TTL_SECONDS = int(os.environ.get("ADSBDB_CACHE_TTL_SECONDS", "21600"))
    NEGATIVE_CACHE_TTL_SECONDS = int(os.environ.get("ADSBDB_NEGATIVE_CACHE_TTL_SECONDS", "900"))
    MAX_CACHE_ENTRIES = int(os.environ.get("ADSBDB_MAX_CACHE_ENTRIES", "10000"))
    MAX_WORKERS = int(os.environ.get("ADSBDB_MAX_WORKERS", "8"))
    LOG_LEVEL = os.environ.get("ADSBDB_LOG_LEVEL", "INFO").upper()
    START_TIME = time.time()

    logging.basicConfig(
        level=getattr(logging, LOG_LEVEL, logging.INFO),
        format="%(asctime)s %(levelname)s %(message)s",
    )

    cache_lock = threading.Lock()
    route_cache = collections.OrderedDict()
    endpoint_cache = collections.OrderedDict()
    stats_lock = threading.Lock()
    stats = collections.Counter()


    def inc_stat(key: str, amount: int = 1) -> None:
        with stats_lock:
            stats[key] += amount


    def render_prometheus_metrics() -> bytes:
        with cache_lock:
            cache_size = len(route_cache)
        with stats_lock:
            snapshot = dict(stats)

        lines = [
            "# HELP adsbdb_routeapi_up Route bridge process health (1=up)",
            "# TYPE adsbdb_routeapi_up gauge",
            "adsbdb_routeapi_up 1",
            "# HELP adsbdb_routeapi_cache_entries Current number of in-memory cache entries",
            "# TYPE adsbdb_routeapi_cache_entries gauge",
            f"adsbdb_routeapi_cache_entries {cache_size}",
            "# HELP adsbdb_routeapi_uptime_seconds Bridge process uptime in seconds",
            "# TYPE adsbdb_routeapi_uptime_seconds gauge",
            f"adsbdb_routeapi_uptime_seconds {max(0, int(time.time() - START_TIME))}",
            "# HELP adsbdb_routeapi_stat_total Internal bridge counters by key",
            "# TYPE adsbdb_routeapi_stat_total counter",
        ]

        for key in sorted(snapshot.keys()):
            value = int(snapshot.get(key, 0))
            escaped_key = key.replace("\\", "\\\\").replace('"', '\\"')
            lines.append(f'adsbdb_routeapi_stat_total{{key="{escaped_key}"}} {value}')

        return ("\n".join(lines) + "\n").encode("utf-8")


    def normalize_callsign(value):
        if not isinstance(value, str):
            return None
        callsign = "".join(value.split()).upper()
        return callsign or None


    def cache_get(callsign):
        now = time.time()
        with cache_lock:
            item = route_cache.get(callsign)
            if item is None:
                return "miss", None
            expires_at, item_type, payload = item
            if now >= expires_at:
                route_cache.pop(callsign, None)
                return "expired", None
            route_cache.move_to_end(callsign)
            return item_type, payload


    def cache_set(callsign, item_type, payload, ttl_seconds):
        expires_at = time.time() + max(1, int(ttl_seconds))
        with cache_lock:
            route_cache[callsign] = (expires_at, item_type, payload)
            route_cache.move_to_end(callsign)
            while len(route_cache) > MAX_CACHE_ENTRIES:
                route_cache.popitem(last=False)


    def endpoint_cache_get(cache_key):
        now = time.time()
        with cache_lock:
            item = endpoint_cache.get(cache_key)
            if item is None:
                return "miss", None
            expires_at, item_type, payload = item
            if now >= expires_at:
                endpoint_cache.pop(cache_key, None)
                return "expired", None
            endpoint_cache.move_to_end(cache_key)
            return item_type, payload


    def endpoint_cache_set(cache_key, item_type, payload, ttl_seconds):
        expires_at = time.time() + max(1, int(ttl_seconds))
        with cache_lock:
            endpoint_cache[cache_key] = (expires_at, item_type, payload)
            endpoint_cache.move_to_end(cache_key)
            while len(endpoint_cache) > MAX_CACHE_ENTRIES:
                endpoint_cache.popitem(last=False)


    def airport_from_adsbdb(node):
        if not isinstance(node, dict):
            return None
        icao = (node.get("icao_code") or "").upper()
        iata = (node.get("iata_code") or "").upper()
        name = node.get("name") or ""
        location = (
            node.get("municipality")
            or node.get("name")
            or node.get("country_name")
            or ""
        )
        if not (icao or iata or location):
            return None
        lat = node.get("latitude")
        lon = node.get("longitude")
        elev_m = node.get("elevation")
        elev_ft = int(elev_m * 3.28084) if elev_m is not None else 0
        countryiso2 = (node.get("country_iso_name") or "")[:2].upper()
        return {
            "icao": icao,
            "iata": iata,
            "name": name,
            "location": location,
            "lat": float(lat) if lat is not None else 0.0,
            "lon": float(lon) if lon is not None else 0.0,
            "alt_meters": float(elev_m) if elev_m is not None else 0.0,
            "alt_feet": elev_ft,
            "countryiso2": countryiso2,
        }


    def parse_route_payload(callsign, payload):
        response = payload.get("response")
        if not isinstance(response, dict):
            return None
        flightroute = response.get("flightroute")
        if not isinstance(flightroute, dict):
            return None

        airports = []
        for key in ("origin", "midpoint", "destination"):
            parsed = airport_from_adsbdb(flightroute.get(key))
            if parsed is not None:
                airports.append(parsed)

        if not airports:
            return None

        plausible = True
        if len(airports) >= 2:
            first_icao = airports[0].get("icao")
            last_icao = airports[-1].get("icao")
            if first_icao and last_icao and first_icao == last_icao:
                plausible = False

        airport_codes = "-".join(a.get("icao") or "" for a in airports if a.get("icao"))
        _airport_codes_iata = "-".join(a.get("iata") or "" for a in airports if a.get("iata"))
        airline_code = ""
        ar = flightroute.get("airline")
        if isinstance(ar, dict):
            airline_code = (ar.get("icao") or "")[:3].upper()

        return {
            "callsign": callsign,
            "airport_codes": airport_codes or None,
            "_airport_codes_iata": _airport_codes_iata or None,
            "airline_code": airline_code or None,
            "_airports": airports,
            "plausible": plausible,
        }


    def fetch_route_from_adsbdb(callsign):
        endpoint = "%s/callsign/%s" % (
            BASE_URL,
            urllib.parse.quote(callsign, safe=""),
        )
        req = urllib.request.Request(
            endpoint,
            headers={
                "Accept": "application/json",
                "User-Agent": "adsb-nix-adsbdb-routeapi/1.0",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_SECONDS) as resp:
                body = resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                inc_stat("lookup_not_found")
                cache_set(callsign, "negative", None, NEGATIVE_CACHE_TTL_SECONDS)
                return None
            logging.warning("adsbdb HTTP error for %s: %s", callsign, exc)
            inc_stat("lookup_http_error")
            return None
        except Exception as exc:
            logging.warning("adsbdb request failure for %s: %s", callsign, exc)
            inc_stat("lookup_error")
            return None

        try:
            payload = json.loads(body.decode("utf-8"))
        except Exception as exc:
            logging.warning("adsbdb JSON decode failure for %s: %s", callsign, exc)
            inc_stat("lookup_decode_error")
            return None

        route = parse_route_payload(callsign, payload)
        if route is None:
            inc_stat("lookup_unusable")
            cache_set(callsign, "negative", None, NEGATIVE_CACHE_TTL_SECONDS)
            return None

        cache_set(callsign, "route", route, CACHE_TTL_SECONDS)
        inc_stat("lookup_success")
        return route


    def resolve_callsign(callsign):
        cache_state, payload = cache_get(callsign)
        if cache_state == "route":
            inc_stat("cache_hit")
            return payload
        if cache_state == "negative":
            inc_stat("negative_cache_hit")
            return None
        inc_stat("cache_miss")
        return fetch_route_from_adsbdb(callsign)


    def fetch_cached_adsbdb_endpoint(endpoint_path, cache_key, stat_prefix):
        cache_state, payload = endpoint_cache_get(cache_key)
        if cache_state == "payload":
            inc_stat(f"{stat_prefix}_cache_hit")
            return 200, payload
        if cache_state == "negative":
            inc_stat(f"{stat_prefix}_negative_cache_hit")
            return 404, {"response": "not found"}

        inc_stat(f"{stat_prefix}_cache_miss")
        endpoint = "%s%s" % (BASE_URL, endpoint_path)
        req = urllib.request.Request(
            endpoint,
            headers={
                "Accept": "application/json",
                "User-Agent": "adsb-nix-adsbdb-routeapi/1.0",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=TIMEOUT_SECONDS) as resp:
                body = resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                endpoint_cache_set(cache_key, "negative", None, NEGATIVE_CACHE_TTL_SECONDS)
                inc_stat(f"{stat_prefix}_not_found")
                return 404, {"response": "not found"}
            logging.warning("adsbdb HTTP error for %s: %s", endpoint_path, exc)
            inc_stat(f"{stat_prefix}_http_error")
            return 502, {"error": "upstream request failed"}
        except Exception as exc:
            logging.warning("adsbdb request failure for %s: %s", endpoint_path, exc)
            inc_stat(f"{stat_prefix}_error")
            return 502, {"error": "upstream request failed"}

        try:
            parsed = json.loads(body.decode("utf-8"))
        except Exception as exc:
            logging.warning("adsbdb JSON decode failure for %s: %s", endpoint_path, exc)
            inc_stat(f"{stat_prefix}_decode_error")
            return 502, {"error": "upstream invalid json"}

        endpoint_cache_set(cache_key, "payload", parsed, CACHE_TTL_SECONDS)
        inc_stat(f"{stat_prefix}_success")
        return 200, parsed


    class Handler(BaseHTTPRequestHandler):
        server_version = "adsbdb-routeapi/1.0"
        # CORS: tar1090 fetches route API from the browser; when accessed via
        # tar1090.adsb.local the request to adsb.local is cross-origin (per
        # docker-adsb-ultrafeeder Route Display docs).
        CORS_HEADERS = {
            "Access-Control-Allow-Origin": "*",
            "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
            "Access-Control-Allow-Headers": "Content-Type",
        }

        def _send_json(self, code, payload):
            encoded = json.dumps(payload).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(encoded)))
            for k, v in self.CORS_HEADERS.items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(encoded)

        def _send_text(self, code, payload, content_type):
            self.send_response(code)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(payload)))
            for k, v in self.CORS_HEADERS.items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(payload)

        def do_OPTIONS(self):
            self.send_response_only(204)
            for k, v in self.CORS_HEADERS.items():
                self.send_header(k, v)
            self.end_headers()

        def do_GET(self):
            path, _, query = self.path.partition("?")

            if path == "/healthz":
                self._send_json(200, {"status": "ok"})
                return
            if path == "/stats":
                with cache_lock:
                    cache_size = len(route_cache)
                    endpoint_cache_size = len(endpoint_cache)
                with stats_lock:
                    snapshot = dict(stats)
                self._send_json(
                    200,
                    {
                        "cache_entries": cache_size,
                        "endpoint_cache_entries": endpoint_cache_size,
                        "stats": snapshot,
                    },
                )
                return
            if path == "/metrics":
                self._send_text(200, render_prometheus_metrics(), "text/plain; version=0.0.4; charset=utf-8")
                return

            if path.startswith("/api/v0/callsign/"):
                callsign = urllib.parse.unquote(path[len("/api/v0/callsign/"):]).strip()
                if not callsign:
                    self._send_json(400, {"error": "missing callsign"})
                    return
                endpoint_path = "/callsign/%s" % urllib.parse.quote(callsign, safe="")
                status, payload = fetch_cached_adsbdb_endpoint(endpoint_path, "callsign:%s" % callsign.upper(), "callsign")
                self._send_json(status, payload)
                return

            if path.startswith("/api/v0/aircraft/"):
                aircraft = urllib.parse.unquote(path[len("/api/v0/aircraft/"):]).strip()
                if not aircraft:
                    self._send_json(400, {"error": "missing aircraft"})
                    return
                endpoint_path = "/aircraft/%s" % urllib.parse.quote(aircraft, safe="")
                if query:
                    endpoint_path = "%s?%s" % (endpoint_path, query)
                cache_key = "aircraft:%s?%s" % (aircraft.upper(), query)
                status, payload = fetch_cached_adsbdb_endpoint(endpoint_path, cache_key, "aircraft")
                self._send_json(status, payload)
                return

            if path.startswith("/api/v0/airline/"):
                airline = urllib.parse.unquote(path[len("/api/v0/airline/"):]).strip()
                if not airline:
                    self._send_json(400, {"error": "missing airline"})
                    return
                endpoint_path = "/airline/%s" % urllib.parse.quote(airline, safe="")
                status, payload = fetch_cached_adsbdb_endpoint(endpoint_path, "airline:%s" % airline.upper(), "airline")
                self._send_json(status, payload)
                return

            if path.startswith("/api/v0/mode-s/"):
                mode_s = urllib.parse.unquote(path[len("/api/v0/mode-s/"):]).strip()
                if not mode_s:
                    self._send_json(400, {"error": "missing mode-s"})
                    return
                endpoint_path = "/mode-s/%s" % urllib.parse.quote(mode_s, safe="")
                status, payload = fetch_cached_adsbdb_endpoint(endpoint_path, "mode_s:%s" % mode_s.upper(), "mode_s")
                self._send_json(status, payload)
                return

            if path.startswith("/api/v0/n-number/"):
                n_number = urllib.parse.unquote(path[len("/api/v0/n-number/"):]).strip()
                if not n_number:
                    self._send_json(400, {"error": "missing n-number"})
                    return
                endpoint_path = "/n-number/%s" % urllib.parse.quote(n_number, safe="")
                status, payload = fetch_cached_adsbdb_endpoint(endpoint_path, "n_number:%s" % n_number.upper(), "n_number")
                self._send_json(status, payload)
                return

            self._send_json(404, {"error": "not found"})

        def do_POST(self):
            path = self.path.split("?")[0]
            if path != "/api/0/routeset":
                self._send_json(404, {"error": "not found"})
                return

            try:
                content_length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                self._send_json(400, {"error": "invalid content-length"})
                return

            raw = self.rfile.read(content_length)
            try:
                body = json.loads(raw.decode("utf-8"))
            except Exception:
                self._send_json(400, {"error": "invalid JSON"})
                return

            planes = body.get("planes")
            if not isinstance(planes, list):
                self._send_json(400, {"error": "expected body.planes as list"})
                return

            unique_callsigns = []
            seen = set()
            for plane in planes:
                if not isinstance(plane, dict):
                    continue
                callsign = normalize_callsign(plane.get("callsign"))
                if callsign and callsign not in seen:
                    seen.add(callsign)
                    unique_callsigns.append(callsign)

            if not unique_callsigns:
                self._send_json(200, [])
                return

            result_by_callsign = {}
            with concurrent.futures.ThreadPoolExecutor(max_workers=MAX_WORKERS) as pool:
                future_map = {
                    pool.submit(resolve_callsign, callsign): callsign
                    for callsign in unique_callsigns
                }
                for future, callsign in list(future_map.items()):
                    try:
                        route = future.result()
                    except Exception as exc:
                        logging.warning("lookup worker failure for %s: %s", callsign, exc)
                        inc_stat("lookup_worker_error")
                        continue
                    if route is not None:
                        result_by_callsign[callsign] = route

            routes = [
                result_by_callsign[callsign]
                for callsign in unique_callsigns
                if callsign in result_by_callsign
            ]
            self._send_json(200, routes)

        def log_message(self, fmt, *args):
            logging.info("%s - %s", self.address_string(), fmt % args)


    def main():
        logging.info("starting adsbdb route bridge on %s:%s", LISTEN_ADDR, PORT)
        server = ThreadingHTTPServer((LISTEN_ADDR, PORT), Handler)
        server.daemon_threads = True
        server.serve_forever()


    if __name__ == "__main__":
        main()
  '';
in {
  options.services.adsb.adsbdb = {
    enable = lib.mkEnableOption "ADSBDB route-api bridge for tar1090/ultrafeeder enrichment";

    baseUrl = lib.mkOption {
      type = with lib.types; str;
      default = "https://api.adsbdb.com/v0";
      description = "ADSBDB API base URL used for route lookups.";
    };

    listenAddress = lib.mkOption {
      type = with lib.types; str;
      default = "0.0.0.0";
      description = "Address to bind the local route API bridge to.";
    };

    port = lib.mkOption {
      type = with lib.types; port;
      default = 30888;
      description = "Local ADSBDB route API bridge port.";
    };

    routeApiHost = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Host presented to ultrafeeder tar1090 for route API access. Null chooses host.docker.internal for docker and host.containers.internal for podman.";
    };

    routeApiPublicUrl = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = ''
        Public URL for the route API reachable from browsers. tar1090 fetches
        routes client-side, so the URL must be reachable from the user's browser,
        not from inside the container. When null, auto-derived from
        caddyCrowdsec.siteAddress when Caddy proxies /adsbdb/ (e.g.
        http://adsb.local/adsbdb/api/0/routeset). Set explicitly when using
        a different hostname or path.
      '';
    };

    useForTar1090RouteApi = lib.mkOption {
      type = with lib.types; bool;
      default = true;
      description = "Point ultrafeeder tar1090 routeApi.url at the local ADSBDB bridge.";
    };

    timeoutSeconds = lib.mkOption {
      type = with lib.types; ints.between 1 30;
      default = 4;
      description = "HTTP timeout per ADSBDB API lookup.";
    };

    cacheTtlSeconds = lib.mkOption {
      type = with lib.types; ints.between 60 86400;
      default = 21600;
      description = "Positive lookup cache TTL in seconds.";
    };

    negativeCacheTtlSeconds = lib.mkOption {
      type = with lib.types; ints.between 30 3600;
      default = 900;
      description = "Negative lookup cache TTL in seconds.";
    };

    maxCacheEntries = lib.mkOption {
      type = with lib.types; ints.between 100 200000;
      default = 10000;
      description = "Maximum in-memory cache entries.";
    };

    maxWorkers = lib.mkOption {
      type = with lib.types; ints.between 1 32;
      default = 8;
      description = "Concurrent worker count for ADSBDB lookups.";
    };

    logLevel = lib.mkOption {
      type = with lib.types;
        enum [
          "DEBUG"
          "INFO"
          "WARNING"
          "ERROR"
        ];
      default = "INFO";
      description = "Log level for the ADSBDB route bridge.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !cfg.useForTar1090RouteApi || uCfg.enable;
        message = "services.adsb.adsbdb.useForTar1090RouteApi requires services.adsb.ultrafeeder.enable = true.";
      }
      {
        assertion = !cfg.useForTar1090RouteApi || cfg.listenAddress != "127.0.0.1";
        message = "services.adsb.adsbdb.listenAddress=127.0.0.1 is not reachable from ultrafeeder containers; use 0.0.0.0 or another host-reachable address.";
      }
    ];

    services.adsb.ultrafeeder.tar1090.routeApi.enable = lib.mkIf cfg.useForTar1090RouteApi (
      lib.mkDefault true
    );

    services.adsb.ultrafeeder.tar1090.routeApi.url = lib.mkIf cfg.useForTar1090RouteApi (
      lib.mkDefault routeApiUrl
    );

    services.adsb.ultrafeeder.extraOptions = lib.mkIf (
      cfg.useForTar1090RouteApi && uCfg.backend == "docker" && routeApiHost == "host.docker.internal"
    ) (lib.mkAfter ["--add-host=host.docker.internal:host-gateway"]);

    systemd.services.adsbdb-routeapi = {
      description = "ADSBDB route-api bridge";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "simple";
        ExecStart = "${pkgs.python3}/bin/python3 ${routeBridgeScript}";
        Restart = "always";
        RestartSec = "3s";
        DynamicUser = true;
        StateDirectory = "adsb/adsbdb";
        WorkingDirectory = "/var/lib/adsb/adsbdb";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
      environment = {
        ADSBDB_BASE_URL = cfg.baseUrl;
        ADSBDB_LISTEN_ADDR = cfg.listenAddress;
        ADSBDB_PORT = toString cfg.port;
        ADSBDB_TIMEOUT_SECONDS = toString cfg.timeoutSeconds;
        ADSBDB_CACHE_TTL_SECONDS = toString cfg.cacheTtlSeconds;
        ADSBDB_NEGATIVE_CACHE_TTL_SECONDS = toString cfg.negativeCacheTtlSeconds;
        ADSBDB_MAX_CACHE_ENTRIES = toString cfg.maxCacheEntries;
        ADSBDB_MAX_WORKERS = toString cfg.maxWorkers;
        ADSBDB_LOG_LEVEL = cfg.logLevel;
      };
    };
  };
}
