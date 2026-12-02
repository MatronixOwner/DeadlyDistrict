#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Выстрел и щелчок пустого магазина — синтез, без сэмплов.

    python tools/make_gun_sounds.py

Пишет assets/audio/shot.wav и assets/audio/click.wav (моно, 16 бит, 44100 Гц).
"""
import math
import os
import random
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SR = 44100


def write(name, samples, peak=0.8):
    m = max(abs(x) for x in samples) or 1.0
    data = [x / m * peak for x in samples]
    path = os.path.join(ROOT, 'assets', 'audio', name)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b''.join(struct.pack('<h', int(x * 32767)) for x in data))
    print('%s: %.2f с' % (name, len(data) / SR))


def shot():
    """Выстрел: щелчок удара, широкополосный «взрыв» и длинный спад с реверберацией."""
    rnd = random.Random(20260215)
    dur = 0.5
    n = int(SR * dur)
    out = []
    lp = 0.0
    for i in range(n):
        t = i / SR
        s = 0.0
        if t < 0.12:
            # взрыв: белый шум с резким спадом
            s += math.exp(-t / 0.018) * (rnd.uniform(-1, 1)) * 1.4
            # низкочастотный «удар»
            s += math.exp(-t / 0.03) * math.sin(2 * math.pi * (95 - 60 * t / 0.12) * t) * 0.9
            # щелчок механизма в первые миллисекунды
            if t < 0.006:
                s += (rnd.uniform(-1, 1)) * 0.7 * (1.0 - t / 0.006)
        # хвост с реверберацией: приглушённый шум, затухающий полсекунды
        x = rnd.uniform(-1, 1)
        lp += 0.22 * (x - lp)
        s += lp * math.exp(-maxf(t - 0.05, 0.0) / 0.16) * 0.5
        if t > dur - 0.02:
            s *= (dur - t) / 0.02
        out.append(max(-1.0, min(1.0, s)))
    return out


def maxf(a, b):
    return a if a > b else b


def click():
    """Пустой магазин: сухой стук затвора с металлическим призвуком."""
    rnd = random.Random(42)
    dur = 0.09
    n = int(SR * dur)
    out = []
    for i in range(n):
        t = i / SR
        s = 0.0
        if t < 0.03:
            s += math.exp(-t / 0.004) * (rnd.uniform(-1, 1)) * 0.9
        for f, tau, amp in ((1750, 0.010, 0.28), (2600, 0.008, 0.22), (3900, 0.006, 0.14), (950, 0.014, 0.12)):
            s += amp * math.exp(-t / tau) * math.sin(2 * math.pi * f * t + f)
        if 0.042 < t < 0.075:
            tt = t - 0.042
            s += math.exp(-tt / 0.005) * (rnd.uniform(-1, 1)) * 0.35
            s += 0.18 * math.exp(-tt / 0.007) * math.sin(2 * math.pi * 3100 * tt)
        s *= math.exp(-t / 0.05)
        if t > dur - 0.01:
            s *= (dur - t) / 0.01
        out.append(max(-1.0, min(1.0, s)))
    return out


if __name__ == '__main__':
    write('shot.wav', shot(), peak=0.85)
    write('click.wav', click(), peak=0.72)
