import json
import subprocess

p = subprocess.Popen(["adsb-ai-mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def send(msg):
    body = json.dumps(msg).encode("utf-8")
    p.stdin.write(("Content-Length: %d\r\n\r\n" % len(body)).encode("ascii") + body)
    p.stdin.flush()


def recv():
    headers = {}
    while True:
        line = p.stdout.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        key, value = line.decode("ascii").split(":", 1)
        headers[key.strip().lower()] = value.strip()
    n = int(headers.get("content-length", "0"))
    payload = p.stdout.read(n)
    return json.loads(payload.decode("utf-8"))


def tool(name, args, msg_id):
    send({
        "jsonrpc": "2.0",
        "id": msg_id,
        "method": "tools/call",
        "params": {
            "name": name,
            "arguments": args,
        },
    })
    return recv()


send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
_ = recv()
count = tool("readsb_count", {}, 2)
snapshot = tool("readsb_snapshot", {"limit": 3}, 3)
tables = tool("skystats_tables", {}, 4)

print("READSB_COUNT", count["result"]["content"][0]["text"])

snap = json.loads(snapshot["result"]["content"][0]["text"])
print("READSB_TOP3")
for index, aircraft in enumerate(snap.get("aircraft", [])[:3], 1):
    print(index, {
        "hex": aircraft.get("hex"),
        "flight": aircraft.get("flight"),
        "alt_baro": aircraft.get("alt_baro"),
        "gs": aircraft.get("gs"),
        "rssi": aircraft.get("rssi"),
    })

tables_payload = json.loads(tables["result"]["content"][0]["text"])
rows = tables_payload.get("rows", [])
print("SKYSTATS_TABLE_COUNT", tables_payload.get("rowCount"))
print("SKYSTATS_TABLES", [row[0] for row in rows[:10] if row])


def run_sql(msg_id: int, label: str, query: str, limit: int = 20):
    try:
        result = tool("skystats_query", {"query": query, "limit": limit}, msg_id)
        payload = json.loads(result["result"]["content"][0]["text"])
        print(label, payload)
    except Exception as exc:
        print(label, {"error": str(exc)})

if rows and rows[0]:
    table_name = rows[0][0]
    sample = tool("skystats_query", {"query": f"SELECT COUNT(*) FROM {table_name}", "limit": 10}, 5)
    print("SKYSTATS_SAMPLE", table_name, sample["result"]["content"][0]["text"])

run_sql(
    6,
    "TOP_AIRLINES",
    "SELECT COALESCE(airline_name,'UNKNOWN') AS airline, COUNT(*) AS seen_count FROM route_data GROUP BY COALESCE(airline_name,'UNKNOWN') ORDER BY seen_count DESC LIMIT 10",
)
run_sql(
    7,
    "TOP_CALLSIGNS",
    "SELECT route_callsign, COUNT(*) AS seen_count FROM route_data WHERE route_callsign IS NOT NULL AND route_callsign <> '' GROUP BY route_callsign ORDER BY seen_count DESC LIMIT 10",
)
run_sql(
    8,
    "LATEST_INTERESTING_AIRCRAFT",
    "SELECT icao, registration, operator, type, first_seen, last_seen FROM interesting_aircraft_seen ORDER BY last_seen DESC LIMIT 10",
)
run_sql(
    9,
    "FASTEST_AIRCRAFT",
    "SELECT hex, registration, type, ground_speed, true_air_speed, last_seen FROM fastest_aircraft ORDER BY COALESCE(ground_speed,0) DESC LIMIT 10",
)
run_sql(
    10,
    "HIGHEST_AIRCRAFT",
    "SELECT hex, registration, type, altitude, last_seen FROM highest_aircraft ORDER BY COALESCE(altitude,0) DESC LIMIT 10",
)

p.kill()
