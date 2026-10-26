"""Sample the isolated native rendering fixture; no real conversations are read."""
import json, subprocess, time, select
from pathlib import Path
root = Path(__file__).resolve().parent.parent
sources = sorted(str(p) for p in (root / 'skins/native').glob('*.swift'))
binary = root / '.ontheway/measure-skin-renderers'
subprocess.run(['xcrun', 'swiftc', '-module-cache-path', str(root / '.ontheway/swift-cache'), '-framework', 'AppKit', *sources, str(root / 'scripts/measure-skin-renderers.swift'), '-o', str(binary)], check=True)
process = subprocess.Popen([str(binary)], stdout=subprocess.PIPE, text=True)
phase, samples = None, []
try:
    while process.poll() is None:
        if select.select([process.stdout], [], [], 1)[0]:
            line = process.stdout.readline().strip()
            if line:
                phase = line
                print(phase, flush=True)
        if phase:
            row = subprocess.run(['ps', '-p', str(process.pid), '-o', 'time=,rss='], capture_output=True, text=True).stdout.split()
            if len(row) == 2 and int(row[1]) > 0:
                cpu = 0
                for part in row[0].split(':'): cpu = cpu * 60 + float(part)
                samples.append(dict(phase=phase, at=time.monotonic(), cpu=cpu, rssMiB=int(row[1])/1024))
finally:
    if process.poll() is None: process.terminate()
    process.wait()
summary = []
for name in dict.fromkeys(s['phase'] for s in samples):
    group = [s for s in samples if s['phase'] == name][2:]  # Skip initial allocation/transition.
    if len(group) < 2: continue
    a, b = group[0], group[-1]
    summary.append(dict(phase=name, seconds=round(b['at']-a['at'],1), cpuPercent=round(100*(b['cpu']-a['cpu'])/(b['at']-a['at']),2), firstRSSMiB=round(a['rssMiB'],2), lastRSSMiB=round(b['rssMiB'],2), maxRSSMiB=round(max(s['rssMiB'] for s in group),2)))
result = dict(rows=6, summary=summary, limitations=['Rendering fixture only; excludes task backend, GPU and WindowServer work.', 'Short measurement does not establish multi-day leak freedom.'])
(root / '.ontheway/skin-resource-report.json').write_text(json.dumps(result, indent=2)+'\n')
print(json.dumps(result, indent=2), flush=True)
