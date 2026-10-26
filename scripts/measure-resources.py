"""Read-only macOS process sampling. CPU 100% means one fully occupied core."""
import json
import subprocess
import sys
import time

pids = [int(value) for value in sys.argv[1:]]
if not pids:
    raise SystemExit("Usage: python3 scripts/measure-resources.py MAIN_PID BACKEND_PID")

def sample():
    rows = subprocess.check_output(
        ["ps", "-p", ",".join(map(str, pids)), "-o", "pid=,time=,rss="], text=True
    ).splitlines()
    result = {}
    for row in rows:
        pid, duration, rss = row.split()
        seconds = 0
        for component in duration.split(":"):
            seconds = seconds * 60 + float(component)
        result[int(pid)] = (seconds, int(rss) / 1024)
    return result

start = time.monotonic()
first = sample()
samples = [first]
for _ in range(15):
    time.sleep(1)
    samples.append(sample())
elapsed = time.monotonic() - start
print(json.dumps({"durationSeconds": round(elapsed, 2), "processes": [
    {"pid": pid, "averageCPUPercent": round((samples[-1][pid][0] - first[pid][0]) / elapsed * 100, 2),
     "meanRSSMiB": round(sum(s[pid][1] for s in samples) / len(samples), 1),
     "maxRSSMiB": round(max(s[pid][1] for s in samples), 1)}
    for pid in pids if all(pid in s for s in samples)
]}, indent=2))
