"""Validate variable nRF Connect captures as complete V1 frames, including CRC."""
import argparse
import json
import re
from pathlib import Path
from ble_frames import decode

p = argparse.ArgumentParser()
p.add_argument('report', type=Path)
p.add_argument('--control', action='store_true')
p.add_argument('--output', type=Path)
a = p.parse_args()
report = a.report.read_text(encoding='utf-8-sig')
if re.search(r'\.\.\.FAIL|(?m:^\s*FAIL:)|Notification not received', report):
    raise SystemExit('FAIL: operation failed or notification fragment is missing')
required = ['PING exact echo and CRC', 'Duplicate PING exact replay',
            'Bad subscription argument', 'Bad CRC rejected without reply',
            'Parser resynchronizes after bad CRC', 'Heartbeat expiry denies STATUS',
            'PING after new session']
if a.control:
    required += ['Select GAME', 'Restart game', 'Resume game', 'Pause game',
                 'Reset manual view', 'Select TWIN',
                 'Apply default thresholds through sensor ACK',
                 'Enable 5 Hz telemetry', 'Disable telemetry']
stream='Enable 10 Hz stream...' in report
if stream:required+=['Enable 10 Hz stream','Stop 10 Hz stream','Stream stopped without further notifications','PING before expiry check']
for name in required:
    if name + '...' not in report:
        raise SystemExit('FAIL: missing operation ' + name)
fragments = re.findall(r"Value of the characteristic '([0-9A-Fa-f]+)'", report)
frames = decode(bytes.fromhex(''.join(fragments)))
expected_types=['84']+['81']*(11 if stream else 1)+['84']
if [f['type'] for f in frames] != expected_types:
    raise SystemExit('FAIL: expected HELLO, complete STATUS, HELLO captures')
status = frames[1]
if not int(status['flags'], 16) & 0x40:
    raise SystemExit('FAIL: STATUS is not online')
if a.control and not int(status['flags'], 16) & 0x80:
    raise SystemExit('FAIL: remote authorization is off')
result = {'result': 'PASS', 'exact_response_checks': required,
          'captured_frames_crc_valid': frames,
          'status_fragments': fragments[1:-1]}
if stream:
    times=[f['ms'] for f in frames[2:-1]]
    intervals=[(b-c)&0xffffffff for c,b in zip(times,times[1:])]
    if any(not 90<=v<=110 for v in intervals):
        raise SystemExit('FAIL: telemetry timestamps do not match 10 Hz')
    result.update(telemetry_status_count=len(times),telemetry_intervals_ms=intervals)
encoded = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
if a.output:
    a.output.parent.mkdir(parents=True, exist_ok=True)
    a.output.write_text(encoded, encoding='utf-8')
print(encoded)
