"""Short US-English recordings. Never persist text or synthesized audio."""
import http.client
import re
import time
import wave
from datetime import datetime
from io import BytesIO
from xml.sax.saxutils import escape

from transcription_jobs import CHINA, QuotaExceeded

MAX_BYTES = 1440100
TEXT = r"[A-Za-z0-9 '’&.,!?():;-]{1,100}"


def reserve(jobs, count, limit, now=None):
    month = datetime.fromtimestamp(time.time() if now is None else now, CHINA).strftime("%Y-%m")
    with jobs.transaction() as db:
        db.execute("CREATE TABLE IF NOT EXISTS tts_usage (month TEXT PRIMARY KEY, characters INTEGER NOT NULL)")
        row = db.execute("SELECT characters FROM tts_usage WHERE month=?", (month,)).fetchone()
        total = count + (row[0] if row else 0)
        if total > limit:
            raise QuotaExceeded("Speech allowance exhausted")
        db.execute("INSERT OR REPLACE INTO tts_usage VALUES (?,?)", (month, total))


def synthesize(text, *, jobs, limit, region, key):
    if not re.fullmatch(TEXT, text) or not re.search("[a-zA-Z]", text):
        raise ValueError("English text required")
    body = ('<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="en-US">'
            '<voice name="en-US-JennyNeural">' + escape(text) + '</voice></speak>').encode()
    reserve(jobs, len(text), limit)
    connection = http.client.HTTPSConnection(region + ".tts.speech.microsoft.com", timeout=12)
    try:
        connection.request("POST", "/cognitiveservices/v1", body, {
            "Ocp-Apim-Subscription-Key": key, "Content-Type": "application/ssml+xml",
            "X-Microsoft-OutputFormat": "riff-24khz-16bit-mono-pcm", "User-Agent": "EnglishLearningApp"})
        response = connection.getresponse()
        if response.status != 200:
            raise OSError("Speech unavailable")
        data = response.read(MAX_BYTES + 1)
    finally:
        connection.close()
    try:
        with wave.open(BytesIO(data)) as wav:
            frames = wav.getnframes()
            if (len(data) > MAX_BYTES or not 0 < frames <= 720000
                    or wav.getparams()[:3] != (1, 2, 24000) or len(wav.readframes(frames)) != frames * 2):
                raise OSError("Unexpected Speech format")
    except (wave.Error, EOFError) as exc:
        raise OSError("Invalid Speech audio") from exc
    return data
