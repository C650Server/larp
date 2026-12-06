#!/usr/bin/env python3
import argparse
import signal
import sys
import time

try:
    from pypresence import Presence
except ImportError:
    # Exit silently if pypresence isn't installed so the game still launches normally
    sys.exit(0)

CLIENT_ID = "1579160572996616363"

parser = argparse.ArgumentParser(description="Discord Rich Presence for larp CNF")
parser.add_argument(
    "--profile",
    default="Series X Profile",
    help="Console profile displayed in Discord status",
)
args = parser.parse_args()

rpc = Presence(CLIENT_ID)

def shutdown(signum, frame):
    try:
        rpc.clear()
        rpc.close()
    except Exception:
        pass
    sys.exit(0)

signal.signal(signal.SIGTERM, shutdown)
signal.signal(signal.SIGINT, shutdown)
if hasattr(signal, "SIGBREAK"):
    signal.signal(signal.SIGBREAK, shutdown)

# Wait silently until Discord Desktop is running
while True:
    try:
        rpc.connect()
        break
    except Exception:
        time.sleep(5)

rpc.update(
    details="In-Game",
    state=args.profile,
    large_image="image",
    large_text="Grand Theft Auto VI",
    start=int(time.time()),
)

while True:
    time.sleep(15)
