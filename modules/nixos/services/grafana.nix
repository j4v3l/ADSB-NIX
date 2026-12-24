# Grafana + Prometheus metrics visualization stack.
#
# Deploys Prometheus to scrape ultrafeeder metrics endpoints and Grafana
# to visualise aircraft count, message rate, range, and signal quality.
# A provisioned ADS-B dashboard is included out of the box.
#
# Option: services.adsb.grafana
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.adsb.grafana;
  uCfg = config.services.adsb.ultrafeeder;
  uatEnabled = uCfg.sidecars.enable && uCfg.sidecars.dump978.enable;
  mlCfg =
    lib.attrByPath ["services" "adsb" "ml"]
    {
      enable = false;
      listenPort = 9101;
      pollIntervalSeconds = 5;
    }
    config;
  aiCfg =
    lib.attrByPath ["services" "adsb" "ai"]
    {
      enable = false;
      listenPort = 9102;
      pollIntervalSeconds = 60;
    }
    config;
  adsbdbCfg = config.services.adsb.adsbdb;
  gpsdDeviceCondition =
    if uCfg.gpsd.devices != []
    then let
      deviceChecks =
        lib.concatMapStringsSep " -o " (d: "-e ${lib.escapeShellArg d}") uCfg.gpsd.devices;
      conditionCmd = "test ${deviceChecks}";
    in "${pkgs.runtimeShell} -c ${lib.escapeShellArg conditionCmd}"
    else null;
  uatExporterPort = 9979;
  uatWebPort =
    if uCfg.sidecars.dump978.webPort != null
    then uCfg.sidecars.dump978.webPort
    else 30980;
  uatExporterSource = pkgs.writeText "adsb-uat-exporter.py" (
    builtins.readFile ../../../ml/uat_exporter.py
  );
  uatPythonEnv = pkgs.python3.withPackages (p: [p."prometheus-client"]);

  # Reference by name only; we omit uid in datasource provisioning (Grafana 12 bug)
  promDs = {
    type = "prometheus";
    name = "Prometheus";
  };

  dashboardJson = pkgs.writeText "adsb-dashboard.json" (
    builtins.toJSON {
      annotations.list = [];
      editable = true;
      fiscalYearStartMonth = 0;
      graphTooltip = 0;
      links = [];
      liveNow = true;
      panels =
        [
          # Row 1: Key stats at a glance
          {
            datasource = promDs;
            title = "Aircraft Tracked";
            type = "stat";
            gridPos = {
              h = 6;
              w = 4;
              x = 0;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_aircraft_total";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 10;
                  }
                  {
                    color = "green";
                    value = 50;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "With Position";
            type = "stat";
            gridPos = {
              h = 6;
              w = 4;
              x = 4;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_aircraft_with_position";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 5;
                  }
                  {
                    color = "green";
                    value = 20;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "Messages / min";
            type = "stat";
            gridPos = {
              h = 6;
              w = 4;
              x = 8;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_messages_valid";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 100;
                  }
                  {
                    color = "green";
                    value = 500;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "Max Range (mi)";
            type = "stat";
            gridPos = {
              h = 6;
              w = 4;
              x = 12;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_distance_max / 1609.344";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              unit = "mi";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 50;
                  }
                  {
                    color = "green";
                    value = 150;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "Signal Strength";
            type = "gauge";
            gridPos = {
              h = 6;
              w = 4;
              x = 16;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_signal_avg";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              unit = "dBFS";
              min = -50;
              max = 0;
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = -20;
                  }
                  {
                    color = "green";
                    value = -5;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "SDR Gain (dB)";
            type = "gauge";
            gridPos = {
              h = 6;
              w = 4;
              x = 20;
              y = 0;
            };
            targets = [
              {
                expr = "readsb_sdr_gain";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              unit = "dB";
              min = 0;
              max = 50;
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "blue";
                    value = null;
                  }
                  {
                    color = "green";
                    value = 20;
                  }
                  {
                    color = "orange";
                    value = 40;
                  }
                ];
              };
            };
          }

          # Row 2: Aircraft history (full width timeseries)
          {
            datasource = promDs;
            title = "Aircraft History";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 24;
              x = 0;
              y = 6;
            };
            targets = [
              {
                expr = "readsb_aircraft_total";
                legendFormat = "Total Tracked";
                refId = "A";
              }
              {
                expr = "readsb_aircraft_with_position";
                legendFormat = "With Position";
                refId = "B";
              }
              {
                expr = "readsb_aircraft_mlat";
                legendFormat = "MLAT";
                refId = "C";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
                pointSize = 5;
                showPoints = "auto";
              };
            };
            options.tooltip.mode = "multi";
          }

          # Row 3: Messages and signal
          {
            datasource = promDs;
            title = "Messages / min";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 0;
              y = 16;
            };
            targets = [
              {
                expr = "readsb_messages_valid";
                legendFormat = "Valid";
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              custom = {
                fillOpacity = 15;
                lineWidth = 2;
                gradientMode = "scheme";
              };
            };
            options.tooltip.mode = "multi";
          }
          {
            datasource = promDs;
            title = "Signal Quality (dBFS)";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 12;
              y = 16;
            };
            targets = [
              {
                expr = "readsb_signal_avg";
                legendFormat = "Average";
                refId = "A";
              }
              {
                expr = "readsb_signal_peak";
                legendFormat = "Peak";
                refId = "B";
              }
              {
                expr = "readsb_signal_noise";
                legendFormat = "Noise Floor";
                refId = "C";
              }
            ];
            fieldConfig.defaults = {
              unit = "dBFS";
              decimals = 1;
              custom = {
                fillOpacity = 5;
                lineWidth = 2;
              };
            };
            options.tooltip.mode = "multi";
          }

          # Row 4: Range and strong signals
          {
            datasource = promDs;
            title = "Range (mi)";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 0;
              y = 26;
            };
            targets = [
              {
                expr = "readsb_distance_max / 1609.344";
                legendFormat = "Max Range";
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              unit = "mi";
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
                gradientMode = "scheme";
              };
            };
          }
          {
            datasource = promDs;
            title = "Strong Signals (> -3 dBFS)";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 12;
              y = 26;
            };
            targets = [
              {
                expr = "readsb_signal_strong";
                legendFormat = "Strong Signals";
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              custom = {
                fillOpacity = 20;
                lineWidth = 2;
                drawStyle = "bars";
              };
            };
          }

          # Row 5: Feed connections and positions
          {
            datasource = promDs;
            title = "Feed Connection Uptime";
            type = "bargauge";
            gridPos = {
              h = 10;
              w = 12;
              x = 0;
              y = 36;
            };
            targets = [
              {
                # Exclude gpsd (host.docker.internal:2947) - it's position input, not a feed; uptime is not meaningful
                expr = "readsb_net_connector_status{host!=\"host.docker.internal\"}";
                legendFormat = "{{host}}";
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "dtdurations";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 60;
                  }
                  {
                    color = "green";
                    value = 300;
                  }
                ];
              };
            };
            options = {
              displayMode = "gradient";
              orientation = "horizontal";
              showUnfilled = true;
            };
          }
          {
            datasource = promDs;
            title = "Position Reports";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 12;
              y = 36;
            };
            targets = [
              {
                expr = "readsb_position_count_total";
                legendFormat = "Total Positions";
                refId = "A";
              }
              {
                expr = "readsb_position_count_adsb_icao";
                legendFormat = "ADS-B";
                refId = "B";
              }
              {
                expr = "readsb_position_count_mlat";
                legendFormat = "MLAT";
                refId = "C";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
              };
            };
            options.tooltip.mode = "multi";
          }

          # Row 6: ADSBDB route bridge
          {
            datasource = promDs;
            title = "ADSBDB Cache Entries";
            type = "stat";
            gridPos = {
              h = 6;
              w = 8;
              x = 0;
              y = 46;
            };
            targets = [
              {
                expr = "adsbdb_routeapi_cache_entries";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "none";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "green";
                    value = null;
                  }
                  {
                    color = "orange";
                    value = 5000;
                  }
                  {
                    color = "red";
                    value = 9000;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "ADSBDB Uptime";
            type = "stat";
            gridPos = {
              h = 6;
              w = 8;
              x = 8;
              y = 46;
            };
            targets = [
              {
                expr = "adsbdb_routeapi_uptime_seconds";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              unit = "s";
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 300;
                  }
                  {
                    color = "green";
                    value = 1800;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "ADSBDB Cache Hit Ratio (5m)";
            type = "stat";
            gridPos = {
              h = 6;
              w = 8;
              x = 16;
              y = 46;
            };
            targets = [
              {
                expr = "100 * ((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit)$|(_cache_hit|_negative_cache_hit)$\"}[5m])) or vector(0)) / clamp_min((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit|cache_miss)$|(_cache_hit|_negative_cache_hit|_cache_miss)$\"}[5m])) or vector(0)), 0.0001))";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              unit = "percent";
              min = 0;
              max = 100;
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "yellow";
                    value = 50;
                  }
                  {
                    color = "green";
                    value = 80;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "ADSBDB Lookup Rate (req/s)";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 0;
              y = 52;
            };
            targets = [
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"lookup_success\"}[5m]))";
                legendFormat = "success";
                refId = "A";
              }
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"lookup_not_found\"}[5m]))";
                legendFormat = "not_found";
                refId = "B";
              }
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"lookup_http_error|lookup_error|lookup_decode_error|lookup_worker_error\"}[5m])) or vector(0)";
                legendFormat = "errors";
                refId = "C";
              }
            ];
            fieldConfig.defaults = {
              unit = "reqps";
              decimals = 2;
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
              };
            };
            options.tooltip.mode = "multi";
          }
          {
            datasource = promDs;
            title = "ADSBDB Cache Activity (req/s)";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 12;
              x = 12;
              y = 52;
            };
            targets = [
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"cache_hit\"}[5m]))";
                legendFormat = "cache_hit";
                refId = "A";
              }
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"negative_cache_hit\"}[5m]))";
                legendFormat = "negative_cache_hit";
                refId = "B";
              }
              {
                expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"cache_miss\"}[5m]))";
                legendFormat = "cache_miss";
                refId = "C";
              }
            ];
            fieldConfig.defaults = {
              unit = "reqps";
              decimals = 2;
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
              };
            };
            options.tooltip.mode = "multi";
          }
        ]
        ++ lib.optionals uatEnabled [
          {
            datasource = promDs;
            title = "UAT Decoder";
            description = "Health of the dedicated dump978 JSON data path.";
            type = "stat";
            gridPos = {
              h = 6;
              w = 6;
              x = 0;
              y = 62;
            };
            targets = [
              {
                expr = "uat_exporter_up";
                instant = true;
                legendFormat = "up";
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              min = 0;
              max = 1;
              mappings = [
                {
                  options = {
                    "0" = {
                      color = "red";
                      text = "Down";
                    };
                    "1" = {
                      color = "green";
                      text = "Online";
                    };
                  };
                  type = "value";
                }
              ];
              thresholds = {
                mode = "absolute";
                steps = [
                  {
                    color = "red";
                    value = null;
                  }
                  {
                    color = "green";
                    value = 1;
                  }
                ];
              };
            };
          }
          {
            datasource = promDs;
            title = "UAT Aircraft";
            type = "stat";
            gridPos = {
              h = 6;
              w = 6;
              x = 6;
              y = 62;
            };
            targets = [
              {
                expr = "uat_aircraft_total";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              min = 0;
              unit = "none";
            };
          }
          {
            datasource = promDs;
            title = "UAT With Position";
            type = "stat";
            gridPos = {
              h = 6;
              w = 6;
              x = 12;
              y = 62;
            };
            targets = [
              {
                expr = "uat_aircraft_with_position";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              min = 0;
              unit = "none";
            };
          }
          {
            datasource = promDs;
            title = "UAT Messages / min";
            type = "stat";
            gridPos = {
              h = 6;
              w = 6;
              x = 18;
              y = 62;
            };
            targets = [
              {
                expr = "sum(rate(uat_messages_seen[5m])) * 60 or vector(0)";
                instant = true;
                refId = "A";
              }
            ];
            fieldConfig.defaults = {
              decimals = 1;
              min = 0;
              unit = "none";
            };
          }
          {
            datasource = promDs;
            title = "UAT Traffic History";
            type = "timeseries";
            gridPos = {
              h = 10;
              w = 24;
              x = 0;
              y = 68;
            };
            targets = [
              {
                expr = "uat_aircraft_total";
                legendFormat = "Aircraft";
                refId = "A";
              }
              {
                expr = "uat_aircraft_with_position";
                legendFormat = "With position";
                refId = "B";
              }
            ];
            fieldConfig.defaults = {
              decimals = 0;
              min = 0;
              unit = "none";
              custom = {
                fillOpacity = 10;
                lineWidth = 2;
              };
            };
            options.tooltip.mode = "multi";
          }
        ];
      schemaVersion = 39;
      tags = [
        "adsb"
        "readsb"
        "ultrafeeder"
      ];
      templating.list = [];
      time = {
        from = "now-15m";
        to = "now";
      };
      refresh = "1s";
      timezone = "America/New_York";
      title = "ADS-B Station";
      uid = "adsb-station";
    }
  );

  adsbdbDashboardJson = pkgs.writeText "adsbdb-dashboard.json" (
    builtins.toJSON {
      annotations.list = [];
      editable = true;
      fiscalYearStartMonth = 0;
      graphTooltip = 0;
      links = [];
      liveNow = true;
      panels = [
        {
          datasource = promDs;
          title = "Bridge Up";
          type = "stat";
          gridPos = {
            h = 6;
            w = 6;
            x = 0;
            y = 0;
          };
          targets = [
            {
              expr = "adsbdb_routeapi_up";
              instant = true;
              refId = "A";
            }
          ];
          fieldConfig.defaults = {
            unit = "none";
            min = 0;
            max = 1;
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "red";
                  value = null;
                }
                {
                  color = "green";
                  value = 1;
                }
              ];
            };
          };
        }
        {
          datasource = promDs;
          title = "Cache Entries";
          type = "stat";
          gridPos = {
            h = 6;
            w = 6;
            x = 6;
            y = 0;
          };
          targets = [
            {
              expr = "adsbdb_routeapi_cache_entries";
              instant = true;
              refId = "A";
            }
          ];
          fieldConfig.defaults.unit = "none";
        }
        {
          datasource = promDs;
          title = "Uptime";
          type = "stat";
          gridPos = {
            h = 6;
            w = 6;
            x = 12;
            y = 0;
          };
          targets = [
            {
              expr = "adsbdb_routeapi_uptime_seconds";
              instant = true;
              refId = "A";
            }
          ];
          fieldConfig.defaults.unit = "s";
        }
        {
          datasource = promDs;
          title = "Cache Hit Ratio (5m)";
          type = "stat";
          gridPos = {
            h = 6;
            w = 6;
            x = 18;
            y = 0;
          };
          targets = [
            {
              expr = "100 * ((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit)$|(_cache_hit|_negative_cache_hit)$\"}[5m])) or vector(0)) / clamp_min((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit|cache_miss)$|(_cache_hit|_negative_cache_hit|_cache_miss)$\"}[5m])) or vector(0)), 0.0001))";
              instant = true;
              refId = "A";
            }
          ];
          fieldConfig.defaults = {
            decimals = 1;
            unit = "percent";
            min = 0;
            max = 100;
          };
        }
        {
          datasource = promDs;
          title = "Lookup Outcomes (req/s)";
          type = "timeseries";
          gridPos = {
            h = 10;
            w = 12;
            x = 0;
            y = 6;
          };
          targets = [
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"lookup_success\"}[5m]))";
              legendFormat = "success";
              refId = "A";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"lookup_not_found\"}[5m]))";
              legendFormat = "not_found";
              refId = "B";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"lookup_http_error|lookup_error|lookup_decode_error|lookup_worker_error\"}[5m])) or vector(0)";
              legendFormat = "errors";
              refId = "C";
            }
          ];
          fieldConfig.defaults = {
            unit = "reqps";
            decimals = 2;
            custom = {
              lineWidth = 2;
              fillOpacity = 10;
            };
          };
          options.tooltip.mode = "multi";
        }
        {
          datasource = promDs;
          title = "Cache Activity (req/s)";
          type = "timeseries";
          gridPos = {
            h = 10;
            w = 12;
            x = 12;
            y = 6;
          };
          targets = [
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"cache_hit\"}[5m]))";
              legendFormat = "cache_hit";
              refId = "A";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"negative_cache_hit\"}[5m]))";
              legendFormat = "negative_cache_hit";
              refId = "B";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=\"cache_miss\"}[5m]))";
              legendFormat = "cache_miss";
              refId = "C";
            }
          ];
          fieldConfig.defaults = {
            unit = "reqps";
            decimals = 2;
            custom = {
              lineWidth = 2;
              fillOpacity = 10;
            };
          };
          options.tooltip.mode = "multi";
        }
        {
          datasource = promDs;
          title = "Endpoint Proxy Outcomes (req/s)";
          type = "timeseries";
          gridPos = {
            h = 10;
            w = 24;
            x = 0;
            y = 16;
          };
          targets = [
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"callsign_success|aircraft_success|airline_success|mode_s_success|n_number_success\"}[5m]))";
              legendFormat = "proxy_success";
              refId = "A";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"callsign_not_found|aircraft_not_found|airline_not_found|mode_s_not_found|n_number_not_found\"}[5m]))";
              legendFormat = "proxy_not_found";
              refId = "B";
            }
            {
              expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"callsign_http_error|callsign_error|callsign_decode_error|aircraft_http_error|aircraft_error|aircraft_decode_error|airline_http_error|airline_error|airline_decode_error|mode_s_http_error|mode_s_error|mode_s_decode_error|n_number_http_error|n_number_error|n_number_decode_error\"}[5m])) or vector(0)";
              legendFormat = "proxy_errors";
              refId = "C";
            }
          ];
          fieldConfig.defaults = {
            unit = "reqps";
            decimals = 2;
            custom = {
              lineWidth = 2;
              fillOpacity = 10;
            };
          };
          options.tooltip.mode = "multi";
        }
      ];
      schemaVersion = 39;
      tags = [
        "adsb"
        "adsbdb"
      ];
      templating.list = [];
      time = {
        from = "now-30m";
        to = "now";
      };
      refresh = "5s";
      timezone = "America/New_York";
      title = "ADSBDB Bridge";
      uid = "adsbdb-bridge";
      version = 1;
    }
  );

  inherit (cfg) prometheusPort;
  readsbPrometheusPort =
    if uCfg.ports.prometheusReadsb != null
    then uCfg.ports.prometheusReadsb
    else 9274;

  gpsdExporterPort = 9978;
  gpsdPort = config.services.gpsd.port or 2947;

  gpsdExporter = pkgs.buildGoModule {
    pname = "gpsd-exporter";
    version = "0.0.3";
    src = pkgs.fetchFromGitHub {
      owner = "natesales";
      repo = "gpsd-exporter";
      rev = "v0.0.3";
      hash = "sha256-LdT+NIbjp6sjmVZxI8srU6jIvWTbZcaTtPlXUSwxuWg=";
    };
    vendorHash = "sha256-Sh1ezMMwoWjIQyquffud4upuZkukBLsVZAVdJyDWqrQ=";
    doCheck = false;
    # Reduce memory pressure when building on resource-constrained targets (Raspberry Pi)
    preBuild = "export GOMAXPROCS=1 CGO_ENABLED=0";
  };

  gpsDashboardJson = pkgs.writeText "gps-vk172-dashboard.json" (
    builtins.toJSON {
      annotations.list = [];
      editable = true;
      fiscalYearStartMonth = 0;
      graphTooltip = 0;
      links = [];
      liveNow = true;
      panels = [
        {
          gridPos = {
            h = 1;
            w = 24;
            x = 0;
            y = 0;
          };
          id = 18;
          title = "VK-172 Overview";
          type = "row";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            color.mode = "thresholds";
            mappings = [
              {
                options = {
                  "0" = {
                    color = "yellow";
                    text = "Unknown";
                  };
                  "1" = {
                    color = "red";
                    text = "No Fix";
                  };
                  "2" = {
                    color = "blue";
                    text = "2D Fix";
                  };
                  "3" = {
                    color = "green";
                    text = "3D Fix";
                  };
                };
                type = "value";
              }
            ];
          };
          gridPos = {
            h = 4;
            w = 3;
            x = 0;
            y = 1;
          };
          id = 16;
          options = {
            colorMode = "background";
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_mode";
              instant = true;
              refId = "A";
            }
          ];
          title = "Fix Mode";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 0;
            mappings = [
              {
                options = {
                  "0" = {
                    color = "gray";
                    text = "No fix";
                  };
                };
                type = "value";
              }
            ];
            # 12-hour format: "7:19:25 PM" (Grafana expects ms since epoch)
            unit = "time:h:mm:ss A";
          };
          gridPos = {
            h = 4;
            w = 3;
            x = 3;
            y = 1;
          };
          id = 9;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
            textMode = "value";
            text = {
              valueSize = 32;
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_time";
              instant = true;
              refId = "A";
            }
          ];
          title = "GPS Time";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "red";
                  value = null;
                }
                {
                  color = "green";
                  value = 4;
                }
              ];
            };
          };
          gridPos = {
            h = 4;
            w = 3;
            x = 6;
            y = 1;
          };
          id = 13;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              # Use nSat when >0, else uSat (NMEA receivers often report nSat=0)
              expr = "(gpsd_sky_nSat > 0) or gpsd_sky_uSat";
              instant = true;
              refId = "A";
            }
          ];
          title = "Satellites Visible";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "red";
                  value = null;
                }
                {
                  color = "green";
                  value = 4;
                }
              ];
            };
          };
          gridPos = {
            h = 4;
            w = 3;
            x = 9;
            y = 1;
          };
          id = 14;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_sky_uSat";
              instant = true;
              refId = "A";
            }
          ];
          title = "Satellites Used";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 6;
            unit = "degree";
          };
          gridPos = {
            h = 4;
            w = 4;
            x = 12;
            y = 1;
          };
          id = 30;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_lat";
              instant = true;
              refId = "A";
            }
          ];
          title = "Latitude";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 6;
            unit = "degree";
          };
          gridPos = {
            h = 4;
            w = 4;
            x = 16;
            y = 1;
          };
          id = 31;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_lon";
              instant = true;
              refId = "A";
            }
          ];
          title = "Longitude";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 1;
            unit = "lengthm";
          };
          gridPos = {
            h = 4;
            w = 4;
            x = 20;
            y = 1;
          };
          id = 32;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_altMSL";
              instant = true;
              refId = "A";
            }
          ];
          title = "Altitude MSL";
          type = "stat";
        }
        {
          gridPos = {
            h = 1;
            w = 24;
            x = 0;
            y = 5;
          };
          id = 11;
          title = "Satellites";
          type = "row";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 2;
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 2;
                }
                {
                  color = "orange";
                  value = 5;
                }
                {
                  color = "red";
                  value = 10;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 0;
            y = 6;
          };
          id = 5;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_sky_hdop";
              instant = true;
              refId = "A";
            }
          ];
          title = "HDOP";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 2;
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 3;
                }
                {
                  color = "orange";
                  value = 6;
                }
                {
                  color = "red";
                  value = 10;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 4;
            y = 6;
          };
          id = 50;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_sky_pdop";
              instant = true;
              refId = "A";
            }
          ];
          title = "PDOP";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 2;
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 3;
                }
                {
                  color = "orange";
                  value = 5;
                }
                {
                  color = "red";
                  value = 8;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 8;
            y = 6;
          };
          id = 51;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_sky_vdop";
              instant = true;
              refId = "A";
            }
          ];
          title = "VDOP";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 2;
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 4;
                }
                {
                  color = "orange";
                  value = 8;
                }
                {
                  color = "red";
                  value = 12;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 12;
            y = 6;
          };
          id = 52;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_sky_gdop";
              instant = true;
              refId = "A";
            }
          ];
          title = "GDOP";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 1;
            unit = "lengthm";
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 50;
                }
                {
                  color = "orange";
                  value = 100;
                }
                {
                  color = "red";
                  value = 200;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 16;
            y = 6;
          };
          id = 53;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_eph";
              instant = true;
              refId = "A";
            }
          ];
          title = "H Error (2D)";
          type = "stat";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            decimals = 1;
            unit = "lengthm";
            thresholds = {
              mode = "absolute";
              steps = [
                {
                  color = "green";
                  value = null;
                }
                {
                  color = "yellow";
                  value = 80;
                }
                {
                  color = "orange";
                  value = 150;
                }
                {
                  color = "red";
                  value = 300;
                }
              ];
            };
          };
          gridPos = {
            h = 6;
            w = 4;
            x = 20;
            y = 6;
          };
          id = 54;
          options = {
            reduceOptions = {
              calcs = ["lastNotNull"];
            };
          };
          targets = [
            {
              expr = "gpsd_tpv_epv";
              instant = true;
              refId = "A";
            }
          ];
          title = "V Error";
          type = "stat";
        }
        {
          gridPos = {
            h = 1;
            w = 24;
            x = 0;
            y = 16;
          };
          id = 25;
          title = "DOP and Error";
          type = "row";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {};
          gridPos = {
            h = 10;
            w = 12;
            x = 0;
            y = 17;
          };
          id = 20;
          targets = [
            {
              expr = "gpsd_sky_gdop";
              legendFormat = "GDOP";
              refId = "A";
            }
            {
              expr = "gpsd_sky_hdop";
              legendFormat = "HDOP";
              refId = "B";
            }
            {
              expr = "gpsd_sky_pdop";
              legendFormat = "PDOP";
              refId = "C";
            }
            {
              expr = "gpsd_sky_vdop";
              legendFormat = "VDOP";
              refId = "D";
            }
          ];
          title = "Dilution of Precision";
          type = "timeseries";
        }
        {
          datasource = promDs;
          fieldConfig.defaults = {
            unit = "lengthm";
          };
          gridPos = {
            h = 10;
            w = 12;
            x = 12;
            y = 17;
          };
          id = 23;
          targets = [
            {
              expr = "gpsd_tpv_eph";
              legendFormat = "Horizontal (2D)";
              refId = "A";
            }
            {
              expr = "gpsd_tpv_epv";
              legendFormat = "Vertical";
              refId = "B";
            }
            {
              expr = "gpsd_tpv_epx";
              legendFormat = "Longitude";
              refId = "C";
            }
            {
              expr = "gpsd_tpv_epy";
              legendFormat = "Latitude";
              refId = "D";
            }
          ];
          title = "Position Error Estimate";
          type = "timeseries";
        }
      ];
      schemaVersion = 39;
      tags = [
        "adsb"
        "gps"
        "gpsVk172"
        "vk172"
      ];
      templating.list = [];
      time = {
        from = "now-15m";
        to = "now";
        refresh = "1s";
      };
      timezone = "America/New_York";
      title = "VK-172 GPS";
      uid = "gps-vk172";
      version = 1;
    }
  );
  mlDashboardJson = pkgs.writeText "adsb-ml-dashboard.json" (builtins.readFile ../../../grafana/provisioning/dashboards/adsb-ml-dashboard.json);
in {
  options.services.adsb.grafana = {
    enable = lib.mkEnableOption "Grafana + Prometheus ADS-B metrics visualization";

    grafanaPort = lib.mkOption {
      type = with lib.types; port;
      default = 3000;
      description = "Port for the Grafana web interface.";
    };

    prometheusPort = lib.mkOption {
      type = with lib.types; port;
      default = 9090;
      description = "Port for the Prometheus server.";
    };

    retentionDays = lib.mkOption {
      type = with lib.types; ints.between 1 365;
      default = 30;
      description = "Prometheus data retention period in days.";
    };

    domain = lib.mkOption {
      type = with lib.types; str;
      default = "localhost";
      description = "Grafana server domain.";
    };

    secretKeyFile = lib.mkOption {
      type = with lib.types; str;
      default = "/var/lib/adsb/grafana/secret_key";
      description = "Path to a file containing the Grafana secret key used for signing and encryption. Auto-generated on first boot if missing.";
    };

    anonymousOrgRole = lib.mkOption {
      type = with lib.types;
        enum [
          "Viewer"
          "Editor"
          "Admin"
        ];
      default = "Viewer";
      description = "Role assigned to anonymous Grafana users. Keep Viewer unless you explicitly trust every client.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = uCfg.enable;
        message = "services.adsb.grafana requires services.adsb.ultrafeeder.enable = true.";
      }
      {
        assertion = !uatEnabled || uCfg.sidecars.dump978.webPort != null;
        message = "Grafana UAT metrics require services.adsb.ultrafeeder.sidecars.dump978.webPort to be set.";
      }
    ];

    services.adsb.ultrafeeder.metrics.prometheus.enable = lib.mkDefault true;
    services.adsb.ultrafeeder.ports.prometheusReadsb = lib.mkDefault 9274;

    systemd.services.grafana-secret-key = {
      description = "Initialize local Grafana credentials";
      before = ["grafana.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        StateDirectory = "adsb-grafana";
        StateDirectoryMode = "0700";
      };
      path = [pkgs.coreutils pkgs.openssl];
      script = ''
        set -eu
        key_file=${lib.escapeShellArg cfg.secretKeyFile}
        mkdir -p "$(dirname "$key_file")"
        umask 077

        generate_if_missing() {
          if [ ! -s "$1" ]; then
            pending=$(mktemp "$1.XXXXXX")
            openssl rand -hex 32 > "$pending"
            mv -f "$pending" "$1"
          fi
        }

        # Preserve the existing signing key and never put credentials in the store.
        generate_if_missing "$key_file"
        chown grafana:grafana "$key_file"
        chmod 0400 "$key_file"
        generate_if_missing "$STATE_DIRECTORY/initial-password"
        chmod 0400 "$STATE_DIRECTORY/initial-password"
      '';
    };

    services.prometheus = {
      enable = true;
      port = prometheusPort;
      retentionTime = "${toString cfg.retentionDays}d";

      scrapeConfigs =
        [
          {
            job_name = "readsb";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString readsbPrometheusPort}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "1s";
            scrape_timeout = "1s";
          }
        ]
        ++ lib.optionals mlCfg.enable [
          {
            job_name = "adsb-ml";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString mlCfg.listenPort}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "${toString mlCfg.pollIntervalSeconds}s";
            scrape_timeout = "3s";
          }
        ]
        ++ lib.optionals aiCfg.enable [
          {
            job_name = "adsb-ai";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString aiCfg.listenPort}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "${toString aiCfg.pollIntervalSeconds}s";
            scrape_timeout = "3s";
          }
        ]
        ++ lib.optionals config.services.adsb.adsbdb.enable [
          {
            job_name = "adsbdb-routeapi";
            metrics_path = "/metrics";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString config.services.adsb.adsbdb.port}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "5s";
            scrape_timeout = "3s";
          }
        ]
        ++ lib.optionals uatEnabled [
          {
            job_name = "dump978";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString uatExporterPort}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "5s";
            scrape_timeout = "3s";
          }
        ]
        ++ lib.optionals uCfg.gpsd.enable [
          {
            job_name = "gpsd-exporter";
            static_configs = [
              {
                targets = ["127.0.0.1:${toString gpsdExporterPort}"];
                labels.instance = config.networking.hostName;
              }
            ];
            scrape_interval = "1s";
            scrape_timeout = "1s";
          }
        ];

      rules = let
        alertGroups =
          [
            {
              name = "adsb-readsb";
              rules = [
                {
                  alert = "ADSBReadsbNoAircraftWithPosition";
                  expr = "max_over_time(readsb_aircraft_with_position[10m]) < 1";
                  for = "10m";
                  labels = {
                    severity = "warning";
                    service = "readsb";
                  };
                  annotations = {
                    summary = "No aircraft with position";
                    description = "readsb has reported no aircraft with position for 10 minutes";
                  };
                }
                {
                  alert = "ADSBReadsbMessageRateLow";
                  expr = "avg_over_time(readsb_messages_valid[10m]) < 50";
                  for = "15m";
                  labels = {
                    severity = "warning";
                    service = "readsb";
                  };
                  annotations = {
                    summary = "readsb message rate is low";
                    description = "Average readsb message rate is below 50 messages/min for 15 minutes";
                  };
                }
              ];
            }
          ]
          ++ lib.optionals uatEnabled [
            {
              name = "adsb-uat";
              rules = [
                {
                  alert = "ADSBUATExporterDown";
                  expr = "max_over_time(uat_exporter_up[5m]) < 1";
                  for = "5m";
                  labels = {
                    severity = "warning";
                    service = "dump978";
                  };
                  annotations = {
                    summary = "dump978 UAT data unavailable";
                    description = "The station has not been able to read SkyAware978 aircraft data for five minutes";
                  };
                }
              ];
            }
          ]
          ++ lib.optionals uCfg.gpsd.enable [
            {
              name = "adsb-gps";
              rules = [
                {
                  alert = "ADSBGPSNo3DFix";
                  expr = "max_over_time(gpsd_tpv_mode[10m]) < 3";
                  for = "15m";
                  labels = {
                    severity = "warning";
                    service = "gpsd";
                  };
                  annotations = {
                    summary = "GPS has no 3D fix";
                    description = "gpsd has not reported mode=3 in the last 15 minutes";
                  };
                }
                {
                  alert = "ADSBGPSSatellitesLow";
                  expr = "max_over_time(gpsd_sky_uSat[10m]) < 4";
                  for = "15m";
                  labels = {
                    severity = "warning";
                    service = "gpsd";
                  };
                  annotations = {
                    summary = "Low GPS satellites in use";
                    description = "gpsd_sky_uSat stayed below 4 for 15 minutes";
                  };
                }
              ];
            }
          ]
          ++ lib.optionals mlCfg.enable [
            {
              name = "adsb-ml";
              rules = [
                {
                  alert = "ADSBMLPipelineDown";
                  expr = "min_over_time(adsb_ml_pipeline_up[5m]) < 1";
                  for = "5m";
                  labels = {
                    severity = "critical";
                    service = "adsb-ml";
                  };
                  annotations = {
                    summary = "ADSB ML pipeline down";
                    description = "adsb_ml_pipeline_up has been below 1 for 5 minutes";
                  };
                }
                {
                  alert = "ADSBMLInferenceLatencyP95High";
                  expr = "histogram_quantile(0.95, sum(rate(adsb_ml_inference_latency_seconds_bucket[5m])) by (le)) > 1.0";
                  for = "10m";
                  labels = {
                    severity = "warning";
                    service = "adsb-ml";
                  };
                  annotations = {
                    summary = "ADSB ML inference latency p95 high";
                    description = "P95 ML inference latency exceeded 1s for 10 minutes";
                  };
                }
                {
                  alert = "ADSBMLAnomalyBurst";
                  expr = "sum(increase(adsb_ml_anomaly_event_total[15m])) > 25";
                  for = "10m";
                  labels = {
                    severity = "warning";
                    service = "adsb-ml";
                  };
                  annotations = {
                    summary = "ADSB ML anomaly burst detected";
                    description = "More than 25 anomaly events were observed in 15 minutes";
                  };
                }
              ];
            }
          ]
          ++ lib.optionals adsbdbCfg.enable [
            {
              name = "adsbdb-routeapi";
              rules = [
                {
                  alert = "ADSBDBBridgeDown";
                  expr = "max_over_time(adsbdb_routeapi_up[2m]) < 1";
                  for = "2m";
                  labels = {
                    severity = "critical";
                    service = "adsbdb-routeapi";
                  };
                  annotations = {
                    summary = "ADSBDB route bridge is down";
                    description = "adsbdb-routeapi has not reported up=1 in the last 2 minutes";
                  };
                }
                {
                  alert = "ADSBDBLookupErrorRateHigh";
                  expr = "sum(rate(adsbdb_routeapi_stat_total{key=~\"lookup_http_error|lookup_error|lookup_decode_error|lookup_worker_error\"}[5m])) > 0.2";
                  for = "10m";
                  labels = {
                    severity = "warning";
                    service = "adsbdb-routeapi";
                  };
                  annotations = {
                    summary = "ADSBDB lookup error rate is elevated";
                    description = "Lookup errors are above 0.2 req/s for 10 minutes";
                  };
                }
                {
                  alert = "ADSBDBCacheHitRatioLow";
                  expr = "((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit)$|(_cache_hit|_negative_cache_hit)$\"}[10m])) or vector(0)) / clamp_min((sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit|cache_miss)$|(_cache_hit|_negative_cache_hit|_cache_miss)$\"}[10m])) or vector(0)), 0.001)) < 0.40 and (sum(rate(adsbdb_routeapi_stat_total{key=~\"^(cache_hit|negative_cache_hit|cache_miss)$|(_cache_hit|_negative_cache_hit|_cache_miss)$\"}[10m])) or vector(0)) > 0.5";
                  for = "15m";
                  labels = {
                    severity = "warning";
                    service = "adsbdb-routeapi";
                  };
                  annotations = {
                    summary = "ADSBDB cache hit ratio is low";
                    description = "Cache hit ratio has stayed below 40% under active load for 15 minutes";
                  };
                }
              ];
            }
          ];
      in [(lib.generators.toYAML {} {groups = alertGroups;})];
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_port = cfg.grafanaPort;
          inherit (cfg) domain;
          root_url = "%(protocol)s://%(domain)s/";
        };
        live = {
          max_connections = 100;
        };
        security = {
          admin_user = "admin";
          # Only seeds a new database. Existing accounts keep their passwords.
          admin_password = "$__file{/run/credentials/grafana.service/initial-password}";
          secret_key = "$__file{${cfg.secretKeyFile}}";
        };
        "auth.anonymous" = {
          enabled = true;
          org_role = cfg.anonymousOrgRole;
        };
        unified_alerting = {
          enabled = true;
          execute_alerts = true;
        };
      };

      provision = {
        enable = true;
        # Path-based datasource YAML avoids NixOS module defaults (prune/deleteDatasources)
        # that can cause "data source not found" with stale DB state. Explicit uid and
        # orgId ensure Grafana 11+ resolves refs.
        # Grafana 12.x has a known bug: provisioning with explicit uid can fail with
        # "data source not found". Omit uid so Grafana auto-generates one.
        datasources.path = pkgs.writeText "grafana-datasources.yaml" ''
          apiVersion: 1
          datasources:
            - name: Prometheus
              type: prometheus
              access: proxy
              url: http://127.0.0.1:${toString prometheusPort}
              isDefault: true
              orgId: 1
              editable: false
              jsonData:
                timeInterval: "1s"
        '';
        dashboards.settings.providers = [
          {
            name = "ADS-B";
            type = "file";
            options.path = pkgs.runCommand "grafana-dashboards" {} ''
              mkdir -p $out
              cp ${dashboardJson} $out/adsb-dashboard.json
              ${lib.optionalString uCfg.gpsd.enable "cp ${gpsDashboardJson} $out/gps-vk172-dashboard.json"}
              cp ${mlDashboardJson} $out/adsb-ml-dashboard.json
              ${lib.optionalString adsbdbCfg.enable "cp ${adsbdbDashboardJson} $out/adsbdb-dashboard.json"}
            '';
          }
        ];
      };
    };

    # Ensure Grafana starts after Prometheus so datasource URL is reachable on first load
    systemd.services.grafana = {
      after = lib.mkAfter ["prometheus.service" "grafana-secret-key.service"];
      requires = ["grafana-secret-key.service"];
      serviceConfig.LoadCredential = ["initial-password:/var/lib/adsb-grafana/initial-password"];
      wants = lib.mkAfter ["prometheus.service"];
    };

    systemd.services.adsb-uat-exporter = lib.mkIf uatEnabled {
      description = "Prometheus exporter for dump978 UAT traffic";
      wantedBy = ["multi-user.target"];
      after = [
        "docker-dump978.service"
        "podman-dump978.service"
        "network-online.target"
      ];
      wants = ["network-online.target"];
      restartTriggers = [uatExporterSource];
      environment = {
        ADSB_UAT_LISTEN_PORT = toString uatExporterPort;
        ADSB_UAT_AIRCRAFT_URL = "http://127.0.0.1:${toString uatWebPort}/skyaware978/data/aircraft.json";
        ADSB_UAT_POLL_INTERVAL_SECONDS = "5";
        ADSB_UAT_TIMEOUT_SECONDS = "3";
      };
      serviceConfig = {
        ExecStart = "${uatPythonEnv}/bin/python3 ${uatExporterSource}";
        Restart = "on-failure";
        RestartSec = "5s";
        DynamicUser = true;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        MemoryDenyWriteExecute = true;
      };
    };

    # gpsd-exporter: Prometheus exporter for gpsd (TPV, SKY, satellite metrics).
    # Required for the VK-172 GPS dashboard; connects to local gpsd and exports on 9978.
    systemd.services.gpsd-exporter = lib.mkIf uCfg.gpsd.enable {
      description = "Prometheus exporter for gpsd";
      after = [
        "gpsd.service"
        "network-online.target"
      ];
      # A USB receiver may be connected after boot, when the original
      # exporter start was skipped by ExecCondition.
      wantedBy = ["multi-user.target" "gpsd.service"];
      wants = [
        "gpsd.service"
        "network-online.target"
      ];
      serviceConfig =
        {
          Type = "simple";
          Restart = "on-failure";
          RestartSec = "5s";
        }
        // lib.optionalAttrs (gpsdDeviceCondition != null) {
          ExecCondition = [gpsdDeviceCondition];
        };
      script = ''
        exec ${gpsdExporter}/bin/gpsd-exporter \
          -d 127.0.0.1:${toString gpsdPort} \
          -l :${toString gpsdExporterPort}
      '';
    };
  };
}
