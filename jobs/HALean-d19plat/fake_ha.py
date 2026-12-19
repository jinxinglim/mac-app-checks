"""Stand-in for Home Assistant's WebSocket API (engine checks). Not Home Assistant.

Listens on 127.0.0.1:18123. Answers auth (any token), subscribe_events, get_config (UTC, RUNNING),
get_states (sensor.u = "ÄÖ", sensor.t = "20", light.x = "off", binary_sensor.front_door = "off",
light.porch = "off"), call_service and fire_event. After get_states it sends: +2 s event `go`,
+3 s sensor.t 20 -> 21.5, +4 s binary_sensor.front_door off -> on, +5 s event `go` again.
Every call_service message is logged exactly as received (raw text), to argv[1]. Stops after argv[2] s.
"""
import asyncio, json, sys, time
from datetime import UTC, datetime
from websockets.asyncio.server import serve

LOG = open(sys.argv[1], "a", buffering=1, encoding="utf-8")
T0 = time.monotonic()
def log(*a): LOG.write(f"{time.monotonic() - T0:6.1f} " + " ".join(str(x) for x in a) + "\n")
def iso(): return datetime.now(UTC).isoformat()
def st(e, s):
    n = iso(); return {"entity_id": e, "state": s, "attributes": {}, "last_changed": n, "last_updated": n, "context": {"id": "c-" + e}}
def change(e, a, b): return {"event_type": "state_changed", "data": {"entity_id": e, "old_state": st(e, a), "new_state": st(e, b)}}

async def later(ws, sub_id, delay, ev):
    await asyncio.sleep(delay)
    ev = dict(ev, origin="LOCAL", time_fired=iso(), context={"id": "c-ev"})
    try:
        await ws.send(json.dumps({"id": sub_id, "type": "event", "event": ev}, ensure_ascii=False)); log("sent", ev["event_type"], json.dumps(ev.get("data", {}), ensure_ascii=False)[:120])
    except Exception as e: log("send failed", type(e).__name__)

async def handler(ws):
    sub = None
    try:
        await ws.send(json.dumps({"type": "auth_required", "ha_version": "2026.10.4"}))
        auth = json.loads(await ws.recv()); log("auth with token of length", len(auth.get("access_token") or ""))
        await ws.send(json.dumps({"type": "auth_ok", "ha_version": "2026.10.4"}))
        async for raw in ws:
            m = json.loads(raw); t, i = m.get("type"), m.get("id"); res = None
            if t == "subscribe_events": sub = i; log("subscribe_events")
            elif t == "get_config": res = {"time_zone": "UTC", "latitude": 52.0, "longitude": 4.0, "elevation": 0, "state": "RUNNING"}
            elif t == "get_states":
                res = [st("sensor.u", "ÄÖ"), st("sensor.t", "20"), st("light.x", "off"), st("binary_sensor.front_door", "off"), st("light.porch", "off")]
                for d, ev in ((2, {"event_type": "go", "data": {}}), (3, change("sensor.t", "20", "21.5")),
                              (4, change("binary_sensor.front_door", "off", "on")), (5, {"event_type": "go", "data": {}})):
                    asyncio.ensure_future(later(ws, sub, d, ev))
            elif t == "call_service":
                log("CALL_SERVICE raw:", raw if isinstance(raw, str) else raw.decode("utf-8")); res = {"context": {"id": "x"}, "response": None}
            elif t == "fire_event": log("FIRE_EVENT raw:", raw)
            else: log("other request", t)
            await ws.send(json.dumps({"id": i, "type": "result", "success": True, "result": res}))
    except Exception as e: log("connection ended:", type(e).__name__)

async def main():
    async with serve(handler, "127.0.0.1", 18123):
        log("fake HA up"); await asyncio.sleep(float(sys.argv[2]))
    log("fake HA end")
asyncio.run(main())
