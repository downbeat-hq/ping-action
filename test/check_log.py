"""Checks the pings the action workflow sent to the fake Downbeat:
start, log and a final success, all with this run's rid and link."""
import json
import os
import sys

pings = [json.loads(line) for line in open(sys.argv[1], encoding="utf-8") if line.strip()]
env = os.environ
key = "/ping/AbCdEfGhIjKlMnOpQrStUv/"
rid = f"{env['GITHUB_RUN_ID']}-{env['GITHUB_RUN_ATTEMPT']}"
link = f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{env['GITHUB_RUN_ID']}"
problems = []


def want(name, got, expected):
    if got != expected:
        problems.append(f"{name}: got {got!r}, want {expected!r}")


want("paths", [p["path"] for p in pings], [key + "start", key + "log", key + "0"])
for p in pings:
    want("rid", p["query"].get("rid"), [rid])
    want("run_url", p["query"].get("run_url"), [link])
if len(pings) == 3:
    want("log body", pings[1]["body"], "step 1 of 2")
    want("metrics", pings[2]["query"].get("metric"), ["rows:1200"])
print("\n".join(problems) or "all pings as expected")
sys.exit(1 if problems else 0)
