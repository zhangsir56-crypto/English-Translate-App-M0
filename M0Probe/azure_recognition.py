"""Run one Azure Speech session after the task service reserves its quota."""
import json
import wave
from os import PathLike
from threading import Event, Lock
from time import monotonic

from transcript_result import encode_azure_transcript


class IncompleteRecognition(RuntimeError):
    """The task has not produced a complete, deliverable result."""


class ConfirmedInterruption(IncompleteRecognition):
    """Azure canceled the original session with a connection failure."""


def recognize_pcm(audio, stream, recognizer):
    """Read the entire prepared WAV and require normal Azure EOF and session stop."""
    if (audio.getnchannels(), audio.getsampwidth(), audio.getframerate(), audio.getcomptype()) != (1, 2, 16000, "NONE"):
        raise ValueError("Expected mono 16-bit PCM at 16000 Hz")
    frames = audio.getnframes()
    if frames <= 0:
        raise ValueError("Empty audio")

    lock = Lock()
    activity = Event()
    stopped = False
    canceled = None
    malformed = False
    segments = []

    def on_recognized(event):
        nonlocal malformed
        result = event.result
        if result.reason.name != "RecognizedSpeech":
            return
        with lock:
            try:
                detail = json.loads(result.json)["NBest"][0]
                segments.append({"text": result.text, "detail": detail})
            except (KeyError, IndexError, TypeError, ValueError):
                malformed = True
                activity.set()

    def on_stopped(_):
        nonlocal stopped
        with lock:
            stopped = True
            activity.set()

    def on_canceled(event):
        nonlocal canceled
        details = event.cancellation_details
        with lock:
            canceled = (details.reason.name, details.code.name)
            activity.set()

    recognizer.session_stopped.connect(on_stopped)
    recognizer.canceled.connect(on_canceled)
    recognizer.recognized.connect(on_recognized)
    sent = 0
    closed = False
    try:
        recognizer.start_continuous_recognition_async().get()
        while sent < frames and not activity.is_set():
            count = min(4000, frames - sent)
            data = audio.readframes(count)
            if len(data) != count * 2:
                raise IncompleteRecognition("Truncated audio input")
            stream.write(data)
            sent += count
            activity.wait(count / 16000)
        with lock:
            if canceled == ("Error", "ConnectionFailure"):
                raise ConfirmedInterruption("Azure canceled before input EOF")
            if sent != frames or stopped or canceled is not None or malformed:
                raise IncompleteRecognition("Recognition ended before input EOF")
            activity.clear()
        stream.close()
        closed = True
        deadline = monotonic() + 20
        while True:
            with lock:
                if canceled == ("Error", "ConnectionFailure"):
                    raise ConfirmedInterruption("Azure canceled before completing the result")
                if malformed or (canceled is not None and canceled != ("EndOfStream", "NoError")):
                    raise IncompleteRecognition("Azure did not end normally")
                if stopped and canceled == ("EndOfStream", "NoError"):
                    return list(segments)
                activity.clear()
            if not activity.wait(max(0, deadline - monotonic())):
                raise IncompleteRecognition("Azure completion could not be verified")
    finally:
        if not closed:
            stream.close()
        recognizer.stop_continuous_recognition_async().get()


def recognize_azure_file(wav_path, media_sha256, duration_ms, speech_config):
    """Recognize a prepared WAV path or stream and bind the result to its original media."""
    import azure.cognitiveservices.speech as speech

    speech_config.speech_recognition_language = "en-US"
    speech_config.output_format = speech.OutputFormat.Detailed
    speech_config.request_word_level_timestamps()
    source = str(wav_path) if isinstance(wav_path, PathLike) else wav_path
    with wave.open(source, "rb") as audio:
        stream = speech.audio.PushAudioInputStream(
            stream_format=speech.audio.AudioStreamFormat(samples_per_second=16000))
        recognizer = speech.SpeechRecognizer(
            speech_config=speech_config, audio_config=speech.audio.AudioConfig(stream=stream))
        segments = recognize_pcm(audio, stream, recognizer)
    return encode_azure_transcript(segments, media_sha256, duration_ms)
