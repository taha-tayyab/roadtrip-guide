#!/usr/bin/env python3
"""Roadtrip Guide voice server: turns story text into natural speech with the same Kokoro voice
("Heart") as the recorded stops, so Wikipedia stories sound like the hand-written ones (A3).

    POST /v1/speech   {"text": "...", "speed": 1.0}  ->  audio/mpeg
        X-Duration:        length in seconds
        X-Sentence-Starts: comma-separated seconds where each sentence starts (for resuming
                           after a navigation prompt, as with docs/audio/timings.json)
    GET  /healthz     -> ok

Each sentence is made separately and joined with a short pause, so sentence starts are exact.
Results are cached on disk by text, so a story is only ever made once.

No third-party service and no per-character cost: Kokoro runs on this machine's CPU.
Optional ROADTRIP_VOICE_TOKEN: if set, requests need "Authorization: Bearer <token>". Requests
are also limited per address, and text is capped, so an open server can't be used as a free TTS API.

Environment: KOKORO_MODELS (folder with kokoro-v1.0.onnx and voices-v1.0.bin), PORT (8080),
VOICE_CACHE (./cache), ROADTRIP_VOICE_TOKEN, RATE_LIMIT_PER_HOUR (600).
"""
import hashlib, hmac, json, os, re, subprocess, threading, time
from collections import defaultdict, deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np

VOICE = "af_heart"
MAX_CHARS = 1500
GAP_SECONDS = 0.3
MODELS = os.environ.get("KOKORO_MODELS", os.path.join(os.path.dirname(os.path.abspath(__file__)), "models"))
CACHE = os.environ.get("VOICE_CACHE", os.path.join(os.path.dirname(os.path.abspath(__file__)), "cache"))
TOKEN = os.environ.get("ROADTRIP_VOICE_TOKEN", "")
RATE = int(os.environ.get("RATE_LIMIT_PER_HOUR", "600"))

_kokoro = None
_synth_lock = threading.Lock()   # one synthesis at a time: the model uses every core anyway
_rate_lock = threading.Lock()
_requests = defaultdict(deque)


def kokoro():
    global _kokoro
    if _kokoro is None:
        from kokoro_onnx import Kokoro
        _kokoro = Kokoro(os.path.join(MODELS, "kokoro-v1.0.onnx"), os.path.join(MODELS, "voices-v1.0.bin"))
    return _kokoro


# A sentence ends at . ! or ? followed by a space (so "1.5 miles" stays whole), unless the word
# before is an abbreviation such as "St.", "Mt." or "D.C." (short and capitalized, as the app's
# ContentClassifier.firstSentence decides).
_END = re.compile(r"[.!?]+[\"')\]]*(?=\s|$)")


def sentences(text):
    text = " ".join(text.split())
    out, start = [], 0
    for m in _END.finditer(text):
        piece = text[start:m.end()].strip()
        last = piece.rstrip("\"')]").rstrip(".!?").split(" ")[-1]
        abbreviation = text[m.start()] == "." and len(last.replace(".", "")) <= 3 and last[:1].isupper() \
            and m.end() < len(text)
        if not abbreviation and len(piece) >= 2:
            out.append(piece)
            start = m.end()
    rest = text[start:].strip()
    if rest:
        out.append(rest)
    return out


def synthesize(text, speed):
    """MP3 bytes and the start time of each sentence."""
    k = kokoro()
    chunks, starts, t, rate = [], [], 0.0, 24000
    with _synth_lock:
        for sentence in sentences(text):
            samples, rate = k.create(sentence, voice=VOICE, speed=speed, lang="en-us")
            if chunks:
                gap = np.zeros(int(rate * GAP_SECONDS), dtype=np.float32)
                chunks.append(gap)
                t += GAP_SECONDS
            starts.append(round(t, 2))
            chunks.append(samples.astype(np.float32))
            t += len(samples) / rate
    pcm = (np.clip(np.concatenate(chunks), -1, 1) * 32767).astype("<i2").tobytes()
    mp3 = subprocess.run(["ffmpeg", "-loglevel", "error", "-f", "s16le", "-ar", str(rate), "-ac", "1", "-i", "pipe:0",
                          "-b:a", "48k", "-f", "mp3", "pipe:1"], input=pcm, capture_output=True, check=True).stdout
    return mp3, round(t, 2), starts


def speech(text, speed):
    key = hashlib.sha256(f"{VOICE}|{speed:.2f}|{text}".encode()).hexdigest()
    mp3_path, meta_path = os.path.join(CACHE, key + ".mp3"), os.path.join(CACHE, key + ".json")
    if os.path.exists(mp3_path) and os.path.exists(meta_path):
        meta = json.load(open(meta_path))
        return open(mp3_path, "rb").read(), meta["d"], meta["s"]
    mp3, duration, starts = synthesize(text, speed)
    os.makedirs(CACHE, exist_ok=True)
    tmp = mp3_path + f".{threading.get_ident()}.tmp"
    open(tmp, "wb").write(mp3)
    os.replace(tmp, mp3_path)
    json.dump({"d": duration, "s": starts}, open(meta_path, "w"))
    return mp3, duration, starts


def allowed(address):
    now = time.time()
    with _rate_lock:
        q = _requests[address]
        while q and now - q[0] > 3600:
            q.popleft()
        if len(q) >= RATE:
            return False
        q.append(now)
        return True


class Handler(BaseHTTPRequestHandler):
    server_version = "RoadtripVoice/1.0"

    def do_GET(self):
        if self.path == "/healthz":
            return self.reply(200, b"ok", "text/plain")
        self.error(404, "not found")

    def do_POST(self):
        if self.path != "/v1/speech":
            return self.error(404, "not found")
        if TOKEN and not hmac.compare_digest(self.headers.get("Authorization", ""), f"Bearer {TOKEN}"):
            return self.error(401, "missing or wrong token")
        address = self.headers.get("X-Forwarded-For", self.client_address[0]).split(",")[0].strip()
        if not allowed(address):
            return self.error(429, "too many requests")
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if length > 16_384:
                return self.error(413, "too large")
            body = json.loads(self.rfile.read(length) or b"{}")
            text = " ".join(str(body.get("text", "")).split())
            speed = float(body.get("speed", 1.0))
        except (ValueError, TypeError):
            return self.error(400, "expected JSON: {\"text\": ..., \"speed\": ...}")
        if not text or len(text) > MAX_CHARS:
            return self.error(400, f"text must be 1 to {MAX_CHARS} characters")
        if not 0.7 <= speed <= 1.3:
            return self.error(400, "speed must be between 0.7 and 1.3")
        try:
            mp3, duration, starts = speech(text, round(speed, 2))
        except Exception as e:   # keep serving; the app falls back to the phone's voice
            self.log_message("synthesis failed: %s", e)
            return self.error(500, "synthesis failed")
        self.reply(200, mp3, "audio/mpeg", {"X-Duration": str(duration),
                                            "X-Sentence-Starts": ",".join(str(s) for s in starts),
                                            "Cache-Control": "public, max-age=31536000, immutable"})

    def error(self, code, message):
        self.reply(code, json.dumps({"error": message}).encode(), "application/json")

    def reply(self, code, data, kind, headers=None):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8080"))
    kokoro()   # load the model before taking requests
    print(f"Roadtrip voice server on :{port} (voice {VOICE}, cache {CACHE}, token {'on' if TOKEN else 'off'})", flush=True)
    ThreadingHTTPServer(("0.0.0.0", port), Handler).serve_forever()
