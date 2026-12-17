"""Validate an uploaded MP3/MP4 and prepare bounded PCM for Azure Speech."""
import hashlib
import json
import math
import subprocess
import wave
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from tempfile import TemporaryDirectory


SAMPLE_RATE = 16000
FORMATS = {".mp3": "mp3", ".mp4": "mov"}


@dataclass(frozen=True)
class PreparedAudio:
    path: Path
    fingerprint: str
    duration_ms: int
    pcm_duration_ms: int


@contextmanager
def prepare_azure_audio(source, fingerprint, maximum_bytes, maximum_duration_ms, *, upload_digest=None):
    source = Path(source).resolve(strict=True)
    demuxer = FORMATS.get(source.suffix.lower())
    if demuxer is None or not source.is_file() or not 0 < source.stat().st_size <= maximum_bytes:
        raise ValueError("Unsupported input format or file size")
    # Only the private upload spool can supply a digest computed while receiving the body.
    if upload_digest is None:
        with source.open("rb") as audio:
            upload_digest = hashlib.file_digest(audio, "sha256")
    if upload_digest.hexdigest() != fingerprint:
        raise ValueError("Media fingerprint mismatch")

    input_options = ["-protocol_whitelist", "file", "-f", demuxer]
    probe = subprocess.run(
        ["ffprobe", "-v", "error", *input_options, "-select_streams", "a:0",
         "-show_entries", "format=duration:stream=codec_type", "-of", "json", str(source)],
        check=True, timeout=20, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
    )
    details = json.loads(probe.stdout)
    streams = details.get("streams", [])
    if len(streams) != 1 or streams[0].get("codec_type") != "audio":
        raise ValueError("Input has no audio stream")
    seconds = float(details.get("format", {}).get("duration", "nan"))
    if not math.isfinite(seconds) or not 0 < seconds <= maximum_duration_ms / 1000:
        raise ValueError("Input duration exceeds the permitted audio range")
    duration_ms = math.ceil(seconds * 1000)

    with TemporaryDirectory(prefix="m2-pcm-") as temporary:
        pcm = Path(temporary) / "audio.wav"
        subprocess.run(
            ["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-copyts", "-start_at_zero",
             "-threads", "1", "-filter_threads", "1", *input_options, "-i", str(source), "-map", "0:a:0",
             "-af", f"aresample={SAMPLE_RATE}:async=1:first_pts=0",
             "-ac", "1", "-c:a", "pcm_s16le",
             "-t", str(maximum_duration_ms / 1000 + 1), str(pcm)],
            check=True, timeout=120, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        with wave.open(str(pcm), "rb") as audio:
            if (audio.getnchannels(), audio.getsampwidth(), audio.getframerate()) != (1, 2, SAMPLE_RATE):
                raise ValueError("Invalid prepared PCM format")
            pcm_duration_ms = math.ceil(audio.getnframes() * 1000 / SAMPLE_RATE)
        if not 0 < pcm_duration_ms <= maximum_duration_ms:
            raise ValueError("Prepared audio exceeds the permitted duration")
        yield PreparedAudio(pcm, fingerprint, duration_ms, pcm_duration_ms)
