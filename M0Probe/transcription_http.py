"""Loopback HTTP entry point for M2 transcription tasks."""
import argparse
import hashlib
import http.client
import json
import logging
import os
import re
import time
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from subprocess import SubprocessError
from tempfile import TemporaryDirectory
from threading import BoundedSemaphore, Event, Thread

from apns import APNsProvider
import pronunciation
from azure_audio import prepare_azure_audio
from azure_recognition import ConfirmedInterruption, recognize_azure_file
from dictionary_lookup import dictionary
from azure_translation import DictionaryLimited, TranslationError, request_azure_batch, translate_english
from selection_translation import SelectionTooLong, TargetMissing, request_youdao_text, translate_selection
from transcript_result import MAXIMUM_BYTES
from transcription_jobs import QuotaExceeded, RetryUnavailable, TranscriptionJobs, read_translation_meter
from youdao_recognition import POLL_SECONDS, YoudaoRecognition


TASK_PATH = re.compile(r"/v1/tasks/([0-9a-f]{32})(/result|/receipt|/retry)?")
MEDIA_TASK_PATH = re.compile(r"/v1/tasks/by-media/([0-9a-f]{64})")
MEDIA_TYPES = {"audio/mpeg": ".mp3", "video/mp4": ".mp4", "audio/mp4": ".mp4"}
MEDIA_MAX_BYTES = 15_000_000
UPLOAD_SECONDS = 300
MEDIA_MAX_DURATION_MS = 15 * 60_000


class TranscriptionServer(ThreadingHTTPServer):
    def __init__(self, port, jobs, quota_ms=None, *, translate=None, youdao=None, youdao_quota_ms=None,
                 selection_providers=None):
        self.selection_providers = selection_providers or {}
        self.speech_slot = BoundedSemaphore(1)
        self.selection_slots = BoundedSemaphore(2)
        self.upload_slots = BoundedSemaphore(3)
        self.conversion_slot = BoundedSemaphore(1)
        self.work_event = Event()
        self.notice_event = Event()
        self.jobs = jobs
        self.quota_ms = quota_ms
        self.translate = translate
        self.youdao = youdao
        self.youdao_quota_ms = youdao_quota_ms if youdao is not None else None
        super().__init__(("127.0.0.1", port), TranscriptionHandler)

    def process_one(self, recognize):
        task = self.jobs.claim(with_audio=True, allow_youdao=self.youdao_quota_ms is not None,
                               azure_limit=self.quota_ms, youdao_limit=self.youdao_quota_ms)
        if task is None:
            return False
        task_id = task["id"]
        retry_no = task["retry_no"]
        try:
            if task["provider"] == "youdao":
                result = self.youdao_result(task)
                if result is None:
                    return True
            else:
                with BytesIO(task["wav"]) as wav:
                    result = recognize(wav, task["fingerprint"], task["media_duration_ms"])
            if task["bilingual"] and self.translate is not None:
                self.jobs.finish(task_id, result, pending_translation=True, retry_no=retry_no)
                try:
                    result = self.translate(result, task["fingerprint"], task["media_duration_ms"])
                except Exception as exc:
                    logging.warning("Task %s is retaining English (%s)", task_id, type(exc).__name__)
            self.jobs.finish(task_id, result, retry_no=retry_no)
        except ConfirmedInterruption:
            self.jobs.mark_interrupted(task_id, retry_no)
        except Exception as exc:
            self.jobs.mark_unknown(task_id, retry_no)
            logging.error("Transcription task %s requires review (%s)", task_id, type(exc).__name__)
        return True

    def youdao_result(self, task):
        task_id, retry_no = task["id"], task["retry_no"]
        def poll_after():
            return int(time.time()) + POLL_SECONDS
        if task["remote_id"] is None:
            try:
                self.youdao.submit(task["wav"], lambda remote_id: self.jobs.remember_youdao_task(
                    task_id, retry_no, remote_id, poll_after(),
                ))
            except Exception:
                if not self.jobs.defer_youdao_poll(task_id, retry_no, poll_after()):
                    raise
                # Upload or merge may have reached Youdao. Query the known ID after the interruption.
                logging.warning("Youdao submission review for task %s with a saved provider ID", task_id)
            else:
                self.jobs.defer_youdao_poll(task_id, retry_no, poll_after())
            return None
        try:
            result = self.youdao.poll(task["remote_id"], task["fingerprint"], task["media_duration_ms"])
        except (OSError, http.client.HTTPException):
            result = None
        if result is None:
            self.jobs.defer_youdao_poll(task_id, retry_no, poll_after())
        return result

    def run_worker(self, stop, recognize):
        self._run_queue(stop, self.work_event, lambda: self.process_one(recognize), speech=True)

    def _run_queue(self, stop, wake, process, *, speech=False):
        # One speech consumer owns recovery. Never replay a claimed provider call.
        name = "speech" if speech else ("notice" if wake is self.notice_event else "expiry")
        recover = speech
        backoff = 1
        while not stop.is_set():
            try:
                # Clear before checking SQLite so a concurrent commit cannot lose its wakeup.
                wake.clear()
                if recover:
                    self.jobs.recover_running()
                    self.notice_event.set()
                    recover = False
                processed = process()
                if processed and speech:
                    self.notice_event.set()
                delay = 300
                if not processed and speech and self.youdao_quota_ms is not None:
                    due = self.jobs.next_poll()
                    if due is not None:
                        delay = min(delay, max(1, due - time.time()))
                if backoff > 1:
                    logging.info("%s worker recovered", name)
                backoff = 1
                if not processed and not stop.is_set():
                    wake.wait(delay)
            except Exception as exc:
                logging.error("%s worker failed (%s), retrying journal in %ds",
                              name, type(exc).__name__, backoff)
                recover = speech
                stop.wait(backoff)
                backoff = min(60, backoff * 2)


    def process_notice(self, send):
        notice = self.jobs.claim_notice()
        if notice is None:
            return False
        try:
            status, reason = send(notice)
        except Exception as exc:
            state = "unknown"
            logging.warning("APNs attempt %s is unconfirmed (%s)", notice["task_id"], type(exc).__name__)
        else:
            if status == 200:
                state = "accepted"
            elif status == 410 or (status == 400 and reason == "BadDeviceToken"):
                state = "invalid_token"
            else:
                state = "rejected"
                logging.warning("APNs rejected task %s (HTTP %s)", notice["task_id"], status)
        self.jobs.finish_notice(notice, state)
        return True

    def run_notice_worker(self, stop, send):
        self._run_queue(stop, self.notice_event, lambda: self.process_notice(send))


class TranscriptionHandler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(10)
        super().setup()

    def log_message(self, *_):
        # Device codes, credentials, and request data must stay out of HTTP logs.
        pass

    def write_response(self, status, body, digest=None, *, content_type="application/json; charset=utf-8"):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        if digest is not None:
            self.send_header("X-Result-SHA256", digest)
        self.end_headers()
        self.wfile.write(body)

    def json_response(self, status, **fields):
        self.write_response(status, json.dumps(fields).encode("utf-8"))

    def json_field(self, key, pattern):
        sizes = self.headers.get_all("Content-Length", [])
        if self.headers.get("Transfer-Encoding") or len(sizes) != 1 or not re.fullmatch(r"[0-9]{1,4}", sizes[0]):
            raise ValueError("Invalid request length")
        size = int(sizes[0])
        if not 0 < size <= 1024:
            raise ValueError("Invalid request length")
        data = json.loads(self.rfile.read(size))
        value = data.get(key) if isinstance(data, dict) else None
        if not isinstance(value, str) or not re.fullmatch(pattern, value):
            raise ValueError("Invalid request field")
        return value

    def owner(self):
        header = self.headers.get("Authorization", "")
        if not re.fullmatch(r"Bearer [A-Za-z0-9_-]{43}", header):
            raise LookupError("Missing or invalid credential")
        return self.server.jobs.authenticate(header[7:])

    def content_length(self):
        lengths = self.headers.get_all("Content-Length", [])
        if (self.headers.get_all("Transfer-Encoding") or len(lengths) != 1
                or not re.fullmatch(r"[0-9]{1,10}", lengths[0])):
            raise ValueError("Invalid request length")
        return int(lengths[0])

    def media_fingerprint(self):
        fingerprint = self.headers.get("X-Media-SHA256", "")
        if not re.fullmatch(r"[0-9a-f]{64}", fingerprint):
            raise ValueError("Invalid fingerprint")
        return fingerprint

    def upload(self, owner, retry_task=None):
        provider, previous = "azure", None
        if retry_task is not None:
            provider = self.headers.get("X-Retry-Provider", "")
            number = self.headers.get("X-Retry-Number", "")
            if provider not in ("azure", "youdao") or not re.fullmatch(r"[0-9]{1,9}", number):
                raise ValueError("Invalid retry selection")
            previous = int(number)
        quota_ms = self.server.youdao_quota_ms if provider == "youdao" else self.server.quota_ms
        if retry_task is None and quota_ms is None:
            return self.json_response(503, error="upload_unavailable")
        size = self.content_length()
        if not 0 < size <= MEDIA_MAX_BYTES:
            return self.json_response(413, error="media_size")
        suffix = MEDIA_TYPES.get(self.headers.get("Content-Type"))
        if suffix is None:
            return self.json_response(415, error="media_type")
        fingerprint = self.media_fingerprint()
        language = self.headers.get("X-Subtitle-Language", "en")
        if language not in ("en", "en-zh"):
            raise ValueError("Invalid subtitle language")

        if not self.server.upload_slots.acquire(blocking=False):
            return self.json_response(503, error="upload_unavailable")
        try:
            digest = hashlib.sha256()
            with TemporaryDirectory(prefix="m2-upload-") as temporary:
                source = Path(temporary) / ("media" + suffix)
                with source.open("wb") as file:
                    remaining = size
                    deadline = time.monotonic() + UPLOAD_SECONDS
                    while remaining:
                        if time.monotonic() >= deadline:
                            raise TimeoutError("Upload deadline reached")
                        chunk = self.rfile.read1(min(remaining, 64 * 1024))
                        if not chunk:
                            raise ValueError("Truncated upload")
                        digest.update(chunk)
                        file.write(chunk)
                        remaining -= len(chunk)
                if digest.hexdigest() != fingerprint:
                    raise ValueError("Media fingerprint mismatch")
                if not self.server.conversion_slot.acquire(timeout=10):
                    return self.json_response(503, error="upload_unavailable")
                try:
                    if self.owner() != owner:
                        raise LookupError("Device credential changed")
                    try:
                        task_id = self.server.jobs.reusable_upload(owner, fingerprint, retry_task, previous)
                    except LookupError:
                        return self.json_response(404, error="not_found")
                    if task_id is None:
                        task_id = self.queue_audio(source, digest, owner, fingerprint, retry_task,
                                                   previous, provider, quota_ms, language)
                finally:
                    self.server.conversion_slot.release()
        except LookupError:
            return self.json_response(401, error="invalid_device")
        except QuotaExceeded:
            return self.json_response(409, error="speech_quota_exceeded")
        except RetryUnavailable:
            return self.json_response(412, error="retry_unavailable")
        except SubprocessError:
            return self.json_response(422, error="invalid_media")
        except TimeoutError:
            return self.json_response(408, error="upload_timeout")
        except OSError:
            return self.json_response(503, error="upload_unavailable")
        finally:
            self.server.upload_slots.release()
        self.server.work_event.set()
        return self.json_response(202, taskId=task_id)

    def queue_audio(self, source, digest, owner, fingerprint, retry_task, previous, provider, quota_ms, language):
        with prepare_azure_audio(source, fingerprint, MEDIA_MAX_BYTES, MEDIA_MAX_DURATION_MS,
                                 upload_digest=digest) as prepared:
            if self.owner() != owner:
                raise LookupError("Device credential changed")
            duration_ms = max(prepared.duration_ms, prepared.pcm_duration_ms)
            audio = (prepared.duration_ms, prepared.path.read_bytes())
            if retry_task is None:
                return self.server.jobs.reserve(
                    owner, fingerprint, duration_ms, quota_ms, audio=audio, bilingual=(language == "en-zh"),
                )
            return self.server.jobs.reserve_retry(
                owner, retry_task, fingerprint, previous, provider, quota_ms, duration_ms, audio,
            )

    def pronunciation(self):
        provider = self.server.selection_providers.get("tts")
        if provider is None:
            return self.json_response(503, error="speech_disabled")
        if self.headers.get_content_type() != "application/json":
            return self.json_response(415, error="speech_type")
        text = self.json_field("text", pronunciation.TEXT)
        if not self.server.speech_slot.acquire(blocking=False):
            return self.json_response(429, error="speech_busy")
        try:
            audio = provider(text)
        except QuotaExceeded:
            return self.json_response(409, error="speech_quota")
        except (OSError, http.client.HTTPException):
            return self.json_response(502, error="speech_failed")
        finally:
            self.server.speech_slot.release()
        return self.write_response(200, audio, content_type="audio/wav")

    def selection(self, *, lookup=False):
        size = self.content_length()
        if not 0 < size <= 32768:
            return self.json_response(413, error="selection_size")
        if self.headers.get_content_type() != "application/json":
            return self.json_response(415, error="selection_type")
        raw = self.rfile.read(size)
        if len(raw) != size:
            raise ValueError("Truncated selection")
        fields = json.loads(raw)
        if not self.server.selection_slots.acquire(blocking=False):
            return self.json_response(429, error="translation_busy")
        try:
            operation = dictionary if lookup else translate_selection
            result = operation(fields, self.server.selection_providers)
        except DictionaryLimited:
            return self.json_response(429, error="dictionary_limited")
        except SelectionTooLong:
            return self.json_response(413, error="selection_size")
        except QuotaExceeded:
            return self.json_response(409, error="translation_quota_exceeded")
        except TargetMissing:
            return self.json_response(422, error="target_unavailable")
        except LookupError:
            return self.json_response(503, error="provider_disabled")
        except (TranslationError, OSError, http.client.HTTPException):
            return self.json_response(502, error="translation_failed")
        finally:
            self.server.selection_slots.release()
        return self.json_response(200, **result)

    def supplement(self):
        if self.server.translate is None:
            return self.json_response(503, error="translation_unavailable")
        size = self.content_length()
        if not 0 < size <= MAXIMUM_BYTES:
            return self.json_response(413, error="subtitle_size")
        if self.headers.get_content_type() != "application/json":
            return self.json_response(415, error="subtitle_type")
        fingerprint = self.media_fingerprint()
        duration = self.headers.get("X-Media-Duration-Ms", "")
        if not re.fullmatch(r"[1-9][0-9]{0,14}", duration):
            raise ValueError("Invalid media duration")
        try:
            data = self.rfile.read(size)
            if len(data) != size:
                raise ValueError("Truncated subtitles")
            result = self.server.translate(data, fingerprint, int(duration))
        except QuotaExceeded:
            return self.json_response(409, error="translation_quota_exceeded")
        except (TranslationError, OSError):
            return self.json_response(502, error="translation_failed")
        return self.write_response(200, result, digest=hashlib.sha256(result).hexdigest())

    def dispatch(self, method):
        jobs = self.server.jobs
        if method == "POST" and self.path == "/v1/devices/bind":
            code = self.json_field("code", r"[A-Za-z0-9_-]{22}")
            try:
                device, token = jobs.bind(code)
            except LookupError:
                return self.json_response(401, error="invalid_binding")
            return self.json_response(201, deviceId=device, token=token)

        route = TASK_PATH.fullmatch(self.path)
        media_route = MEDIA_TASK_PATH.fullmatch(self.path) if method == "GET" else None
        is_upload = method == "POST" and self.path == "/v1/tasks"
        is_speech = method == "POST" and self.path == "/v1/pronunciation"
        is_dictionary = method == "POST" and self.path == "/v1/dictionary"
        is_selection = method == "POST" and self.path == "/v1/selection-translations"
        is_supplement = method == "POST" and self.path == "/v1/translations"
        is_push_registration = method == "POST" and self.path == "/v1/devices/notifications"
        if route is None and media_route is None and not (is_upload or is_supplement or is_push_registration or is_selection or is_dictionary or is_speech):
            return self.json_response(404, error="not_found")
        try:
            owner = self.owner()
        except LookupError:
            return self.json_response(401, error="invalid_device")
        if is_push_registration:
            token = self.json_field("token", r"(?:[0-9a-f]{2}){0,256}")
            try:
                jobs.set_push_token(owner, token)
                self.server.notice_event.set()
            except LookupError:
                return self.json_response(401, error="invalid_device")
            return self.json_response(200, registered=bool(token))
        if is_speech:
            return self.pronunciation()
        if is_upload:
            return self.upload(owner)
        if is_selection or is_dictionary:
            return self.selection(lookup=is_dictionary)
        if is_supplement:
            return self.supplement()
        if media_route is not None:
            task_id = jobs.task_for_media(owner, media_route[1])
            if task_id is None:
                return self.json_response(404, error="media_task_not_found")
            return self.json_response(200, taskId=task_id)
        task_id, action = route.groups()
        if method == "POST" and action == "/retry":
            return self.upload(owner, retry_task=task_id)
        if method == "GET" and action is None:
            try:
                status = jobs.status(owner, task_id, self.server.quota_ms, self.server.youdao_quota_ms)
            except LookupError:
                return self.json_response(404, error="not_found")
            return self.json_response(200, **status)
        if method == "GET" and action == "/result":
            try:
                task = jobs.read(owner, task_id)
            except LookupError:
                return self.json_response(404, error="not_found")
            if task["state"] == "ready":
                return self.write_response(200, task["result"], digest=task["digest"])
            status = 410 if task["state"] in ("expired", "delivered") else 409
            return self.json_response(status, state=task["state"])

        if method == "POST" and action == "/receipt":
            digest = self.json_field("sha256", r"[0-9a-f]{64}")
            if jobs.acknowledge(owner, task_id, digest):
                return self.json_response(200, state="delivered")
            return self.json_response(404, error="no_matching_receipt")
        return self.json_response(405, error="method_not_allowed")

    def handle_request(self, method):
        try:
            self.dispatch(method)
        except ValueError:
            self.json_response(400, error="invalid_request")

    def do_GET(self):
        self.handle_request("GET")

    def do_POST(self):
        self.handle_request("POST")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", required=True)
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--quota-ms", type=int, help="Enable Azure uploads within this monthly Speech allowance.")
    parser.add_argument("--youdao-quota-ms", type=int, help="Enable Youdao retries within a monthly audio allowance.")
    parser.add_argument("--tts-quota-chars", type=int, help="Enable US Speech with an independent monthly cap.")
    parser.add_argument("--translation-quota-chars", type=int, help="Enable Translator within this monthly allowance.")
    parser.add_argument("--youdao-text-quota-chars", type=int, help="Enable explicit Youdao selection translations.")
    parser.add_argument("command", choices=["serve", "bind-code", "translation-meter"])
    args = parser.parse_args()
    if args.command == "translation-meter":
        print(json.dumps(read_translation_meter(args.db, quota=args.translation_quota_chars)))
        raise SystemExit(0)
    jobs = TranscriptionJobs(args.db)
    if args.command == "bind-code":
        print(jobs.issue_binding())
    else:
        recognize = None
        if args.quota_ms is not None:
            key = os.environ.get("AZURE_SPEECH_KEY")
            region = os.environ.get("AZURE_SPEECH_REGION")
            if args.quota_ms < 0 or not key or not region:
                parser.error("Azure uploads require a nonnegative quota and server-side Speech credentials.")
            import azure.cognitiveservices.speech as speech
            config = speech.SpeechConfig(subscription=key, region=region)
            recognize = partial(recognize_azure_file, speech_config=config)
        youdao = None
        if args.youdao_quota_ms is not None:
            app_id = os.environ.get("YOUDAO_ASR_APP_ID")
            secret = os.environ.get("YOUDAO_ASR_SECRET")
            if args.quota_ms is None or args.youdao_quota_ms < 0 or not app_id or not secret:
                parser.error("Youdao retries require Azure enabled, a nonnegative allowance and server credentials.")
            youdao = YoudaoRecognition(app_id, secret)
        selection_providers = {}
        if args.tts_quota_chars is not None:
            speech_key = os.environ.get("AZURE_SPEECH_KEY")
            speech_region = os.environ.get("AZURE_SPEECH_REGION", "")
            if args.tts_quota_chars <= 0 or not speech_key or not re.fullmatch("[a-z0-9]+", speech_region):
                parser.error("Speech needs a positive cap and server-side credentials.")
            selection_providers["tts"] = partial(pronunciation.synthesize, jobs=jobs,
                                                  limit=args.tts_quota_chars, region=speech_region, key=speech_key)
        if args.youdao_text_quota_chars is not None:
            text_id = os.environ.get("YOUDAO_TEXT_APP_ID")
            text_secret = os.environ.get("YOUDAO_TEXT_SECRET")
            if args.youdao_text_quota_chars < 0 or not text_id or not text_secret:
                parser.error("Youdao text requires a monthly allowance and separate credentials.")
            selection_providers["youdao"] = (
                partial(jobs.reserve_translation, quota=args.youdao_text_quota_chars, youdao_text=True),
                partial(request_youdao_text, app_id=text_id, secret=text_secret),
            )
        translate = None
        if args.translation_quota_chars is not None:
            key = os.environ.get("AZURE_TRANSLATOR_KEY")
            region = os.environ.get("AZURE_TRANSLATOR_REGION")
            if args.translation_quota_chars < 0 or not key:
                parser.error("Translation requires a nonnegative allowance and server-side Translator credentials.")
            batch = partial(request_azure_batch, key=key, region=region, record_usage=jobs.record_translation_usage)
            reserve = partial(jobs.reserve_translation, quota=args.translation_quota_chars)
            translate = partial(translate_english, request_batch=batch, reserve_characters=reserve)
            selection_providers["dictionary"] = (reserve, batch)
            selection_providers["azure"] = (
                reserve, lambda query, *, aligned=False, plain=False: batch([{"Text": query}], 15, aligned=aligned, plain=plain),
            )
        push = None
        if key_file := os.environ.get("APNS_KEY_FILE"):
            try:
                push = APNsProvider(
                    key_file, os.environ.get("APNS_KEY_ID"), os.environ.get("APNS_TEAM_ID"),
                    os.environ.get("APNS_ENVIRONMENT"),
                )
            except (ImportError, OSError, TypeError, ValueError):
                parser.error("APNs requires an installed HTTP/2 client, a signing key, IDs and an environment.")
        with TranscriptionServer(args.port, jobs, args.quota_ms, translate=translate,
                                 youdao=youdao, youdao_quota_ms=args.youdao_quota_ms,
                                 selection_providers=selection_providers) as server:
            stop = Event()
            if recognize is not None:
                Thread(target=server.run_worker, args=(stop, recognize), daemon=True).start()
            else:
                # Downloads can remain enabled when new Speech work is disabled.
                Thread(target=server._run_queue, args=(stop, server.work_event, jobs.expire), daemon=True).start()
            if push is not None:
                Thread(target=server.run_notice_worker, args=(stop, push), daemon=True).start()
            try:
                server.serve_forever()
            finally:
                stop.set()
                server.work_event.set()
                server.notice_event.set()
