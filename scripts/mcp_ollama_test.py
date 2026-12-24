import json
import subprocess

p = subprocess.Popen(["adsb-ai-mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def send(msg):
    body = json.dumps(msg).encode("utf-8")
    p.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode("ascii") + body)
    p.stdin.flush()


def recv():
    headers = {}
    while True:
        line = p.stdout.readline()
        if not line:
            raise RuntimeError("MCP server closed stream")
        if line in (b"\r\n", b"\n"):
            break
        key, value = line.decode("ascii").split(":", 1)
        headers[key.strip().lower()] = value.strip()
    n = int(headers.get("content-length", "0"))
    payload = p.stdout.read(n)
    return json.loads(payload.decode("utf-8"))


send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
_ = recv()

context = json.dumps(
    {
        "aircraft_count": 26,
        "top_airlines": ["JetBlue Airways", "American Airlines", "Spirit Airlines"],
        "max_altitude_ft": 52200,
        "max_ground_speed_kt": 1361.8,
    }
)

send(
    {
        "jsonrpc": "2.0",
        "id": 2,
        "method": "tools/call",
        "params": {
            "name": "ollama_summarize",
            "arguments": {
                "prompt": "Summarize station health in 2 sentences and provide one immediate operator action.",
                "context": context,
            },
        },
    }
)

resp = recv()
if "error" in resp:
    print("ERROR", resp["error"])
else:
    print(resp["result"]["content"][0]["text"])

p.kill()
