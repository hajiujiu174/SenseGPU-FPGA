"""Encode/decode SenseGPU V1 byte streams without third-party dependencies.

Examples: python scripts/ble_frames.py hello
          python scripts/ble_frames.py status --seq 1
          python scripts/ble_frames.py decode A55A...
"""
import argparse
import json
import struct


def crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return crc


def frame(kind, seq=0, payload=b''):
    if len(payload) > 48:
        raise ValueError('payload exceeds 48 bytes')
    body = bytes((1, kind, seq, len(payload))) + payload
    return b'\xa5\x5a' + body + struct.pack('<H', crc16(body))


def decode(stream):
    """Reassemble concatenated/fragmented notifications after joining their bytes."""
    result = []
    while stream:
        start = stream.find(b'\xa5\x5a')
        if start < 0:
            break
        stream = stream[start:]
        if len(stream) < 8:
            raise ValueError('incomplete header')
        ver, kind, seq, length = stream[2:6]
        if ver != 1 or length > 48:
            stream = stream[1:]
            continue
        total = length + 8
        if len(stream) < total:
            raise ValueError('incomplete frame; join all notification fragments')
        raw, stream = stream[:total], stream[total:]
        if crc16(raw[2:-2]) != int.from_bytes(raw[-2:], 'little'):
            raise ValueError('CRC mismatch')
        data = raw[6:-2]
        item = dict(type=f'{kind:02X}', seq=seq, payload=data.hex().upper())
        if kind == 0x81 and length == 19:
            uptime, mode, flags, roll, pitch, temp, rh, board, fps = struct.unpack('<IBHhhhHhH', data)
            item.update(ms=uptime, mode=mode, flags=f'{flags:04X}', roll_deg=roll/100,
                        pitch_deg=pitch/100, temp_c=temp/100, rh_pct=rh/100,
                        board_c=board/100, fps=fps/100)
        elif kind == 0x80 and length == 2:
            item.update(request_type=f'{data[0]:02X}', status=data[1])
        result.append(item)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['hello', 'status', 'ping', 'mode', 'game', 'subscribe', 'phone', 'decode'])
    parser.add_argument('value', nargs='?')
    parser.add_argument('--seq', type=int, default=0)
    parser.add_argument('--x', type=int, default=0, help='Phone X Q12, -4096..4096')
    parser.add_argument('--y', type=int, default=0, help='Phone Y Q12, -4096..4096')
    args = parser.parse_args()
    if args.command == 'decode':
        print(json.dumps(decode(bytes.fromhex(args.value.replace('-', ''))), ensure_ascii=False, indent=2))
    else:
        types = dict(hello=1, status=2, ping=0x16, mode=0x10, game=0x13, subscribe=0x15, phone=0x17)
        data = (struct.pack('<I', int(args.value or 0)) if args.command == 'ping' else
                bytes([int(args.value)]) if args.command in ('mode', 'game', 'subscribe') else b'')
        if args.command == 'phone':
            enabled = int(args.value or 0)
            if enabled not in (0, 1, 2) or not -4096 <= args.x <= 4096 or not -4096 <= args.y <= 4096:
                parser.error('phone requires action 0=release/1=sample/2=takeover and axes -4096..4096')
            data = struct.pack('<Bhh', enabled, args.x, args.y)
        print(frame(types[args.command], args.seq, data).hex().upper())
