"""Translate complete M2 subtitles while keeping each English cue and its timestamps."""
import json
import re
from contextlib import closing
from html import escape, unescape
from http.client import HTTPException, HTTPSConnection
from time import monotonic

from transcript_result import MAXIMUM_BYTES, add_chinese_translations, validate_saved_transcript


HOST = "api.cognitive.microsofttranslator.com"
ROUTE = "/translate?api-version=3.0&from=en&to=zh-Hans&textType=html"
MAXIMUM_BATCH_CHARACTERS = 45_000
MAXIMUM_BATCH_ITEMS = 25
TARGET = re.compile(r"\s*<p>[^<>]*<b>([^<>]*)</b>[^<>]*</p>\s*", re.IGNORECASE)


class TranslationError(RuntimeError):
    pass


class DictionaryLimited(TranslationError):
    pass


def request_azure_batch(entries, timeout, *, key, region, record_usage, aligned=False, plain=False, dictionary=None):
    headers = {"Ocp-Apim-Subscription-Key": key, "Content-Type": "application/json; charset=utf-8"}
    if region:
        headers["Ocp-Apim-Subscription-Region"] = region
    try:
        with closing(HTTPSConnection(HOST, timeout=timeout)) as connection:
            route = ROUTE.replace("textType=html", "textType=plain&includeAlignment=true") if aligned else ROUTE
            if plain:
                route = ROUTE.replace("textType=html", "textType=plain")
            if dictionary in ("lookup", "examples"):
                route = f"/dictionary/{dictionary}?api-version=3.0&from=en&to=zh-Hans"
            connection.request("POST", route, json.dumps(entries, ensure_ascii=False).encode(), headers)
            response = connection.getresponse()
            usage = (response.getheader("X-metered-usage") or "").strip()
            if re.fullmatch(r"[0-9]{1,18}", usage):
                record_usage(int(usage))
            elif response.status == 200:
                record_usage(None)
            if response.status != 200:
                if dictionary and response.status == 429:
                    raise DictionaryLimited()
                raise TranslationError(f"Translator returned HTTP {response.status}")
            data = response.read(MAXIMUM_BYTES + 1)
    except HTTPException as exc:
        raise TranslationError("Could not read the Translator response") from exc
    if len(data) > MAXIMUM_BYTES:
        raise TranslationError("Translator response exceeds the subtitle size limit")
    try:
        return json.loads(data)
    except ValueError as exc:
        raise TranslationError("Translator did not return valid JSON") from exc


def translate_english(data, fingerprint, duration_ms, request_batch, reserve_characters):
    validate_saved_transcript(data, fingerprint, duration_ms)
    cues = json.loads(data)["captions"]
    if any(cue.get("translation") is not None for cue in cues):
        raise ValueError("Expected English-only subtitles")

    source = [escape(cue["text"], quote=False) for cue in cues]
    batches = []
    batch = []
    characters = total = 0
    for index, text in enumerate(source):
        before = source[index - 1] if index else ""
        after = source[index + 1] if index + 1 < len(source) else ""
        html = "<p>" + " ".join(part for part in (before, f"<b>{text}</b>", after) if part) + "</p>"
        count = len(html.encode("utf-16-le")) // 2
        if count > MAXIMUM_BATCH_CHARACTERS:
            raise ValueError("Caption and its context exceed the request limit")
        if len(batch) == MAXIMUM_BATCH_ITEMS or characters + count > MAXIMUM_BATCH_CHARACTERS:
            batches.append(batch)
            batch = []
            characters = 0
        batch.append({"Text": html})
        characters += count
        total += count
    batches.append(batch)
    reserve_characters(total)

    deadline = monotonic() + 110
    translations = []
    for batch in batches:
        remaining = deadline - monotonic()
        if remaining <= 0:
            raise TranslationError("Translation exceeded the allotted time")
        reply = request_batch(batch, min(15, remaining))
        if not isinstance(reply, list) or len(reply) != len(batch):
            raise TranslationError("Missing or extra translated captions")
        for item in reply:
            try:
                translated, = item["translations"]
                match = TARGET.fullmatch(translated["text"]) if translated["to"] == "zh-Hans" else None
                chinese = unescape(match[1]).strip() if match else ""
            except (KeyError, TypeError, ValueError):
                chinese = ""
            if not chinese:
                raise TranslationError("Could not identify exactly one target translation")
            translations.append(chinese)
    return add_chinese_translations(data, translations)

