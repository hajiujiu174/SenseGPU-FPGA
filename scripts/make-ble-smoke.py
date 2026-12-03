"""Create an nRF Connect automated test using the actual V1 frame encoder."""
from pathlib import Path
import argparse
import struct
from xml.etree import ElementTree as ET
from ble_frames import frame

parser = argparse.ArgumentParser()
parser.add_argument('output', type=Path)
parser.add_argument('--control', action='store_true', help='Requires SW2 ON')
parser.add_argument('--notify', action='store_true', help='Use notifications instead of acknowledged indications')
parser.add_argument('--telemetry', action='store_true', help='Capture ten complete STATUS frames at 10 Hz')
args = parser.parse_args()
service = '49535343-fe7d-4ae5-8fa9-9fafd205e455'
uplink = '49535343-1e4d-4bd9-ba61-23c647249616'
downlink = '49535343-8841-43f4-a8d4-ecbe34729bb3'
suite = ET.Element('test-suite', description='SenseGPU FPGA V1 over real phone BLE')
ET.SubElement(suite, 'target', id='board', name='SenseGPU', address='${EXTRA_ADDRESS}')
test = ET.SubElement(suite, 'test', id='smoke', description='V1 protocol smoke test', target='board')
ET.SubElement(test, 'connect', timeout='10000')
ET.SubElement(test, 'refresh')
ET.SubElement(test, 'discover-services')
ET.SubElement(test, 'write-descriptor', uuid='00002902-0000-1000-8000-00805f9b34fb',
              **{'service-uuid': service, 'characteristic-uuid': uplink,
                 'value': '0100' if args.notify else '0200'})

def exchange(description, request, response=None, timeout=1500, expected=None):
    attrs = {'description': description, 'service-uuid': service,
             'characteristic-uuid': uplink, 'timeout': str(timeout)}
    if expected:
        attrs['expected'] = expected
    assertion = ET.SubElement(test, 'assert-notification', attrs)
    if request is not None:
        ET.SubElement(assertion, 'write',
                      **{'service-uuid': service, 'characteristic-uuid':downlink,
                         'value': request.hex().upper()})
    if response is not None:
        ET.SubElement(assertion, 'assert-value', value=response.hex().upper())
    elif expected != 'FAIL':
        # Log variable session/status bytes. A warning is intentional here.
        ET.SubElement(assertion, 'assert-value', value='', expected='SUCCESS_WARNING_ON_FAIL')

exchange('HELLO session', frame(1, 1))
ping = frame(0x16, 2, bytes.fromhex('12345678'))
exchange('PING exact echo and CRC', ping, ping)
exchange('Duplicate PING exact replay', ping, ping)
exchange('Bad subscription argument', frame(0x15, 3, b'\x14'), frame(0x80, 3, b'\x15\x01'))
bad_crc = bytearray(frame(2, 4))
bad_crc[-1] ^= 1
exchange('Bad CRC rejected without reply', bad_crc, timeout=400, expected='FAIL')
ping = frame(0x16, 5, b'\x01\x02\x03\x04')
exchange('Parser resynchronizes after bad CRC', ping, ping)
exchange('STATUS first fragment', frame(2, 6))
exchange('STATUS continuation if fragmented', None, timeout=400, expected='SUCCESS_WARNING_ON_FAIL')
if args.control:
    for seq, kind, payload, description in (
        (7, 0x10, b'\x01', 'Select GAME'),
        (8, 0x13, b'\x02', 'Restart game'),
        (9, 0x13, b'\x01', 'Resume game'),
        (10, 0x13, b'\x00', 'Pause game'),
        (11, 0x12, bytes(4), 'Reset manual view'),
        (12, 0x10, b'\x00', 'Select TWIN'),
        (13, 0x14, struct.pack('<hhHH',3500,3300,8000,7500), 'Apply default thresholds through sensor ACK'),
        (14, 0x15, b'\x05', 'Enable 5 Hz telemetry'),
        (15, 0x15, b'\x00', 'Disable telemetry'),
    ):
        exchange(description, frame(kind, seq, payload), frame(0x80, seq, bytes((kind, 0))))
if args.telemetry:
    exchange('Enable 10 Hz stream',frame(0x15,50,b'\x0a'),frame(0x80,50,b'\x15\x00'))
    for n in range(20):
        exchange(f'Telemetry fragment {n+1}',None,timeout=600)
    # An already queued telemetry frame can precede this command's ACK.
    # Drain it, then verify silence and an exact solicited PING response.
    ET.SubElement(test,'write',description='Stop 10 Hz stream',**{
        'service-uuid':service,'characteristic-uuid':downlink,
        'value':frame(0x15,51,b'\x00').hex().upper()})
    ET.SubElement(test,'sleep',timeout='200')
    exchange('Stream stopped without further notifications',None,timeout=200,expected='FAIL')
    ping=frame(0x16,52,b'\x11\x22\x33\x44')
    exchange('PING before expiry check',ping,ping)
ET.SubElement(test, 'sleep', timeout='3200')
exchange('Heartbeat expiry denies STATUS', frame(2, 20), frame(0x80, 20, b'\x02\x03'))
exchange('HELLO restores session', frame(1, 21))
ping = frame(0x16, 22, b'\x55\xaa\x33\xcc')
exchange('PING after new session', ping, ping)
ET.SubElement(test, 'disconnect')
ET.SubElement(suite, 'run-test', ref='smoke', description='Run V1 smoke test')
ET.indent(suite)
args.output.parent.mkdir(parents=True, exist_ok=True)
ET.ElementTree(suite).write(args.output, encoding='utf-8', xml_declaration=True)
print(args.output)
