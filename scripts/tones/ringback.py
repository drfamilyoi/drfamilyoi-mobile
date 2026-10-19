"""Tiếng tút chờ của cuộc gọi tư vấn (DFOI-303): 425 Hz, 1 giây kêu, 4 giây lặng — âm hồi chuông
chuẩn ở Việt Nam. Tự sinh nên không vướng bản quyền. Lặp vô hạn bằng MediaPlayer.setLooping.

    python scripts/tones/ringback.py   # ghi android/app/src/main/res/raw/call_ringback.wav
"""
import math
import struct
import wave
from pathlib import Path

RATE, FREQ, ON, OFF, AMP, FADE = 8000, 425, 1.0, 4.0, 0.35, 0.01
out = Path(__file__).resolve().parents[2] / "android/app/src/main/res/raw/call_ringback.wav"

frames = bytearray()
on, total, fade = int(RATE * ON), int(RATE * (ON + OFF)), int(RATE * FADE)
for i in range(total):
    gain = 0.0 if i >= on else min(1.0, i / fade, (on - i) / fade)  # vào/ra 10 ms: không tách tiếng
    frames += struct.pack("<h", int(32767 * AMP * gain * math.sin(2 * math.pi * FREQ * i / RATE)))

with wave.open(str(out), "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(bytes(frames))

assert out.stat().st_size == 44 + total * 2, out.stat().st_size
print(f"{out} {out.stat().st_size} bytes")
