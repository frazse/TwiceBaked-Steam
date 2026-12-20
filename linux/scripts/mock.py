#!/usr/bin/env python3
"""Send synthetic run-state for testing; never reads any game files."""
import argparse, json, os, socket, time
p = argparse.ArgumentParser()
p.add_argument("--port", type=int, default=19428)
a = p.parse_args()
token = os.environ.get("TWICEBAKED_TOKEN")
if not token:
    p.error("set TWICEBAKED_TOKEN to match the panel")
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
for tick in range(120):
    rows = [[{"label": k, "value": str(v), "color": "a6e3a1"} for k,v in col] for col in [
        [("Max HP", 25), ("Damage", 12), ("Attack Speed", 8), ("Life Steal", 4)],
        [("Armor", 6), ("Dodge", 10), ("Speed", 4), ("Luck", 3)]
    ]]
    state = {"v":1,"token":token,"scene":"run","wave_label":"WAVE 4","wave_time_left":max(0,30-tick//4),
             "hp":25-tick%17,"max_hp":25,"weapons":[{"label":"Demo weapon","tier":1}],
             "primary":rows,"secondary":[[],[]],
             "items":[{"label":f"Demo {i+1}","tier":i%4,"count":1+i%3} for i in range(30)],"item_count":60}
    sock.sendto(json.dumps(state).encode(),("127.0.0.1",a.port))
    time.sleep(.25)
