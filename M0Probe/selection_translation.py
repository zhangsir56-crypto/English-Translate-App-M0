"""One explicit selection translation. Context never appears in a successful API result."""
import hashlib
import json
import re
import time
from contextlib import closing
from html import escape, unescape
from http.client import HTTPSConnection
from urllib.parse import urlencode
from uuid import uuid4

from azure_translation import TARGET, TranslationError


class TargetMissing(TranslationError):
    pass


class SelectionTooLong(ValueError):
    pass


def aligned_target(query, start, text, translation):
    """Require lexical coverage and an exclusive, contiguous target span."""
    output = translation.get("text")
    alignment = translation.get("alignment")
    if not isinstance(output, str) or not output or len(output) > 16384 or not isinstance(alignment, dict):
        raise TargetMissing()
    proj = alignment.get("proj")
    if not isinstance(proj, str) or not proj or len(proj) > 65536:
        raise TargetMissing()
    # Do not guess whether non-BMP offsets use code points or UTF-16 units.
    if any(ord(c) > 0xffff for c in query + output):
        raise TargetMissing()
    end = start + len(text)
    covered = set()
    inside, outside = [], []
    keep_conveys_restraint = False
    for link in proj.split():
        match = re.fullmatch(r"([0-9]{1,5}):([0-9]{1,5})-([0-9]{1,5}):([0-9]{1,5})", link)
        if not match:
            raise TargetMissing()
        a, b, x, y = map(int, match.groups())
        if not (a <= b < len(query) and x <= y < len(output)):
            raise TargetMissing()
        if b < start or a >= end:
            outside.append((x, y))
        elif a >= start and b < end:
            inside.append((x, y))
            covered.update(range(a, b + 1))
            if a == start and b == start + 3 and output[x:y + 1] in {"控制", "压低", "降低"}:
                keep_conveys_restraint = True
        elif (a < start and b == end - 1 and query[a:start].lower() == "the "
              and (a == 0 or not query[a - 1].isalnum()) and re.fullmatch(r"[a-zA-Z]+", text)
              and re.fullmatch(r"[\u3400-\u9fff]{1,6}", output[x:y + 1])
              and not output[x:y + 1].startswith(("这", "那", "该", "此", "一"))):
            # A definite article can share one link with its noun in Chinese.
            inside.append((x, y))
            covered.update(range(start, end))
        else:
            raise TargetMissing()
    if not inside:
        raise TargetMissing()
    # An untranslated internal possessive may have no separate Chinese word.
    # Only allow an implicit final "down" when keep itself conveys restraint.
    implicit_down = (
        keep_conveys_restraint and re.fullmatch(r"keep (?:[a-z]+ ){1,4}down", text, re.I)
        and any(i in covered for i in range(start + 5, end - 5))
    )
    for word in re.finditer(r"[^\W_]+(?:['’][^\W_]+)*", text):
        offsets = range(start + word.start(), start + word.end())
        if all(i in covered for i in offsets):
            continue
        if implicit_down and word.end() == len(text) and not any(i in covered for i in offsets):
            continue
        if (word.group().lower() in {"my", "our", "your", "his", "her", "its", "their"}
                and word.start() > 0 and word.end() < len(text)
                and text[word.start()-1].isspace() and text[word.end()].isspace()
                and not any(i in covered for i in offsets)):
            continue
        raise TargetMissing()
    inside.sort()
    spans = [inside[0]]
    for x, y in inside[1:]:
        left, right = spans[-1]
        if output[right + 1:x].strip():
            spans.append((x, y))
        else:
            spans[-1] = (left, max(right, y))
    if len(spans) > 2:
        raise TargetMissing()
    for left, right in spans:
        if any(x <= right and y >= left for x, y in outside):
            raise TargetMissing()
    left, right = spans[0]
    value = output[left:right + 1].strip()
    if len(spans) > 1:
        # A repeated noun may be rendered again as a reference after a verb.
        if not re.fullmatch(r"[A-Za-z]+", text):
            raise TargetMissing()
        x, y = spans[1]
        if (not re.fullmatch(r"[\u3400-\u9fff]{2,6}", value)
                or output[x:y + 1] not in ("了那里", "了这里", "了" + value)):
            raise TargetMissing()
    if not (output[:left] + output[right + 1:]).strip():
        raise TargetMissing()
    return value


def translate_selection(fields, providers):
    if not isinstance(fields, dict) or set(fields) != {"provider", "before", "text", "after"}:
        raise ValueError("Invalid selection")
    if not all(isinstance(v, str) and "\0" not in v for v in fields.values()):
        raise ValueError("Invalid selection fields")
    provider = fields["provider"]
    before, text, after = (fields[k].strip() for k in ("before", "text", "after"))
    if not text or provider not in ("azure", "youdao"):
        raise ValueError("Missing target or provider")
    if provider not in providers:
        raise LookupError("Provider disabled")
    reserve, request = providers[provider]
    # Build 20 still supplies context. Youdao receives and reserves only the selection.
    if provider == "youdao":
        before = after = ""
    partial = bool(before or after) and not re.search(r"[.!?。！？]", text)
    aligned = provider == "azure" and partial
    marked = not aligned and (provider == "azure" or bool(before or after))
    if aligned:
        query = " ".join(filter(None, (before, text, after)))
        if any(ord(c) > 0xffff for c in query):
            raise TargetMissing()
    elif marked:
        parts = [escape(v, quote=False) for v in (before, text, after)]
        parts[1] = "<b>" + parts[1] + "</b>"
        query = "<p>" + " ".join(filter(None, parts)) + "</p>"
    else:
        query = text
    size = len(query.encode("utf-16-le")) // 2
    if size > 4096:
        raise SelectionTooLong()
    reserve(size)
    reply = request(query, aligned=True) if aligned else request(query)
    if provider == "azure":
        try:
            item, = reply
            translated, = item["translations"]
            if not isinstance(translated, dict) or translated.get("to") != "zh-Hans":
                raise TargetMissing()
            start = len(before) + int(bool(before))
            value = aligned_target(query, start, text, translated) if aligned else translated["text"]
        except (KeyError, TypeError, ValueError):
            raise TargetMissing() from None
    else:
        value = reply
    if not isinstance(value, str) or len(value) > 16384:
        raise TargetMissing()
    if marked:
        match = TARGET.fullmatch(value)
        if not match:
            raise TargetMissing()
        # A provider can move the marker around the entire context. Fail closed.
        if (before or after) and re.fullmatch(r"\s*<p>\s*<b>[^<>]*</b>\s*</p>\s*", value, re.I):
            raise TargetMissing()
        value = unescape(match[1])
    value = value.strip()
    if not value or not re.search(r"[\u3400-\u9fff]", value):
        raise TargetMissing()
    if partial and re.fullmatch(r"[A-Za-z]+(?:['-][A-Za-z]+)*", text):
        # Reject orphan particles and displaced demonstratives, not valid "there"/"here".
        if re.fullmatch(r"[了的着过](?:这儿|那儿|这里|那里|那边|这边)?[。！？]*", value):
            raise TargetMissing()
        if value in {"这里", "那里", "这儿", "那儿"} and text.lower() not in {"there", "here"}:
            raise TargetMissing()
    return {"provider": provider, "translation": value}


def request_youdao_text(query, *, app_id, secret):
    salt, timestamp = uuid4().hex, str(int(time.time()))
    short = query if len(query) <= 20 else f"{query[:10]}{len(query)}{query[-10:]}"
    sign = hashlib.sha256((app_id + short + salt + timestamp + secret).encode()).hexdigest()
    body = urlencode({"q": query, "from": "en", "to": "zh-CHS", "appKey": app_id,
                      "salt": salt, "curtime": timestamp, "signType": "v3", "sign": sign})
    with closing(HTTPSConnection("openapi.youdao.com", timeout=15)) as conn:
        conn.request("POST", "/api", body, {"Content-Type": "application/x-www-form-urlencoded"})
        response = conn.getresponse()
        raw = response.read(65537)
        if response.status != 200 or len(raw) > 65536:
            raise TranslationError("Youdao text request failed")
    try:
        data = json.loads(raw)
        if data["errorCode"] != "0" or not isinstance(data["translation"], list):
            raise TranslationError("Youdao text unavailable")
        value, = data["translation"]
        return value
    except (KeyError, TypeError, ValueError):
        raise TranslationError("Invalid Youdao response") from None
