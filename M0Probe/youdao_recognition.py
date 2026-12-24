"""Submit full prepared audio once and query the persisted Youdao task ID."""
import hashlib
import http.client
import json
import re
import time
from urllib.parse import urlencode
from uuid import uuid4

from transcript_result import MAXIMUM_BYTES, encode_azure_transcript


SLICE_BYTES = 10_000_000
POLL_SECONDS = 600
FINAL_WORD_OVERFLOW_MS = 30


class YoudaoRecognition:
    def __init__(self, app_id, secret):
        self.app_id = app_id
        self.secret = secret

    def request(self, stage, fields, audio=None):
        salt, timestamp = str(uuid4()), str(int(time.time()))
        signature = hashlib.sha256((self.app_id + salt + timestamp + self.secret).encode()).hexdigest()
        form = dict(fields, appKey=self.app_id, salt=salt, curtime=timestamp, signType="v4", sign=signature)
        if audio is None:
            body = urlencode(form).encode()
            content_type = "application/x-www-form-urlencoded"
        else:
            boundary = uuid4().hex
            body = b"".join(
                f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"\r\n\r\n{value}\r\n'.encode()
                for key, value in form.items()
            )
            body += (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="lesson.wav"\r\n'
                     'Content-Type: application/octet-stream\r\n\r\n').encode()
            body += audio + f"\r\n--{boundary}--\r\n".encode()
            content_type = f"multipart/form-data; boundary={boundary}"
        connection = http.client.HTTPSConnection("openapi.youdao.com", timeout=30)
        try:
            connection.request("POST", "/api/audio/" + stage, body, {"Content-Type": content_type})
            response = connection.getresponse()
            if response.status != 200:
                raise OSError("Youdao HTTP request did not complete successfully")
            payload = response.read(MAXIMUM_BYTES * 4 + 1)
        finally:
            connection.close()
        if len(payload) > MAXIMUM_BYTES * 4:
            raise ValueError("Youdao response is too large")
        result = json.loads(payload)
        if not isinstance(result, dict) or str(result.get("errorCode")) != "0" or "result" not in result:
            raise ValueError("Youdao response did not confirm success")
        return result["result"]

    def submit(self, audio, remember):
        slices = (len(audio) + SLICE_BYTES - 1) // SLICE_BYTES
        if len(audio) < 1024:
            raise ValueError("Prepared audio is below the Youdao minimum size")
        task_id = self.request("prepare", dict(type="1", sliceNum=str(slices), name="lesson.wav",
                                               fileSize=str(len(audio)), langType="en", format="wav"))
        if not isinstance(task_id, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", task_id):
            raise ValueError("Missing or invalid Youdao task ID")
        remember(task_id)
        for index in range(slices):
            self.request("upload", dict(q=task_id, sliceId=str(index + 1), type="1"),
                         audio[index * SLICE_BYTES:(index + 1) * SLICE_BYTES])
        self.request("merge", dict(q=task_id))

    def poll(self, task_id, media_sha256, duration_ms):
        progress = self.request("get_progress", {"q": task_id})
        if (not isinstance(progress, list) or len(progress) != 1 or not isinstance(progress[0], dict)
                or progress[0].get("taskId") != task_id):
            raise ValueError("Youdao progress does not identify this task")
        status = str(progress[0].get("status"))
        if status in {"0", "1", "2", "3", "4", "5"}:
            return None
        if status != "9":
            raise ValueError("Youdao has no confirmed complete result")
        rows = self.request("get_result", {"q": task_id})
        return encode_youdao_transcript(rows, media_sha256, duration_ms)


def encode_youdao_transcript(rows, media_sha256, duration_ms):
    if not isinstance(rows, list) or not rows or not all(isinstance(row, dict) for row in rows):
        raise ValueError("Missing Youdao segments")
    if rows[-1].get("partial") is not False:
        raise ValueError("Youdao result is still partial")
    segments = []
    previous_end = 0
    for row_index, row in enumerate(rows):
        words, starts, ends = (row.get(key) for key in ("words", "word_timestamps", "word_timestamps_eds"))
        sentence = row.get("sentence")
        if (type(row.get("partial")) is not bool or not isinstance(sentence, str)
                or not all(isinstance(field, list) for field in (words, starts, ends))
                or not words or len(words) != len(starts) or len(words) != len(ends)):
            raise ValueError("Malformed Youdao word timing")
        timed_words = []
        for word_index, (word, first, last) in enumerate(zip(words, starts, ends)):
            if (not isinstance(word, str) or not word.strip() or type(first) is not int
                    or type(last) is not int):
                raise ValueError("Invalid Youdao word time")
            if (row_index == len(rows) - 1 and word_index == len(words) - 1
                    and duration_ms < last <= duration_ms + FINAL_WORD_OVERFLOW_MS):
                last = duration_ms
            if not previous_end <= first < last <= duration_ms:
                raise ValueError("Invalid Youdao word time")
            previous_end = last
            # The shared sentence splitter consumes 100 ns ticks.
            timed_words.append(dict(Word=word, Offset=first * 10_000, Duration=(last - first) * 10_000))
        segments.append(dict(text=sentence, detail=dict(Display=sentence, Words=timed_words)))
    return encode_azure_transcript(segments, media_sha256, duration_ms)
