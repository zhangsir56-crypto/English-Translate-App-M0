"""Convert completed Azure segment data to the saved transcript format."""
import json
import re
from difflib import SequenceMatcher


MAXIMUM_BYTES = 2 * 1024 * 1024


def normalized(token):
    return re.sub(r"[^a-z0-9]", "", token.lower())


def token_key(text):
    # Strip punctuation at edges only. Don't pair e.g. "I'll" with "ill".
    text = text.lower().replace("’", "'").strip('.,!?:;()[]"“”')
    return text if re.fullmatch(r"(?:[a-z0-9]+(?:['-][a-z0-9]+)*|(?:[a-z]\.)+[a-z]|\$[0-9]+(?:\.[0-9]{1,2})?)", text) else None


DIGITS = "zero one two three four five six seven eight nine".split()


def same_spoken_token(token, spoken):
    key, actual = token_key(token), token_key(spoken)
    if not key or not actual:
        return False
    if key == actual:
        return True
    if key.isdigit() and len(key) == 1:
        return actual == DIGITS[int(key)]
    return token.rstrip(",!?").lower() == "mr." and actual == "mister"


def joined_token(token, first, second):
    # Combine two complete intervals only when both pieces are accounted for.
    # Never divide a spoken interval between two display words.
    key = token_key(token)
    left = token_key(first)
    if not key or not left:
        return False
    if key == left + "'s" and second.replace("’", "'").lower().strip(".,!?:;") == "'s":
        return True
    if re.fullmatch("[a-z]+[0-9]", key) and key[:-1] == left:
        return same_spoken_token(key[-1], second)
    return False


def aligned_times(tokens, words):
    result = []
    previous = position = 0
    for token in tokens:
        if position >= len(words):
            return None
        first = words[position]
        position += 1
        if not same_spoken_token(token, first["Word"]):
            if (position >= len(words) or
                    not joined_token(token, first["Word"], words[position]["Word"]) or
                    first["Offset"] + first["Duration"] > words[position]["Offset"]):
                return None
            position += 1
        last = words[position - 1]
        start = first["Offset"] // 10000
        end = (last["Offset"] + last["Duration"]) // 10000
        if start < previous or end <= start:
            return None
        result.append([start, end])
        previous = end
    return result if position == len(words) else None


def export_payload(payload):
    def encode():
        return json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    data = encode()
    if len(data) > MAXIMUM_BYTES:
        # Preserve the existing 2 MiB client limit and prioritize complete captions.
        for cue in payload["captions"]:
            cue.pop("wordTimes", None)
        data = encode()
    if len(data) > MAXIMUM_BYTES:
        raise ValueError("Transcript exceeds the app import limit")
    return data


def captions_for(segment):
    detail = segment["detail"]
    words = detail["Words"]
    tokens = detail["Display"].split()
    display = list(map(normalized, tokens))
    spoken = [normalized(word["Word"]) for word in words]
    boundaries = {}
    for kind, i, j, a, b in SequenceMatcher(None, display, spoken, autojunk=False).get_opcodes():
        if kind in ("delete", "insert"):
            raise ValueError("Unpaired display or spoken tokens")
        boundaries[i], boundaries[j] = a, b
        if kind == "equal":
            boundaries.update((i + k, a + k) for k in range(j - i))
    begin = 0
    for stop, token in enumerate(tokens, 1):
        if stop < len(tokens) and (not token.endswith((".", "?", "!"))
                                   or token.lower() in {"mr.", "mrs.", "ms.", "dr."}):
            continue
        # Never guess an offset inside a many-to-many normalization.
        first, last = boundaries[begin], boundaries[stop]
        group = words[first:last]
        cue = dict(text=" ".join(tokens[begin:stop]), startMs=group[0]["Offset"] // 10000,
                   endMs=(group[-1]["Offset"] + group[-1]["Duration"]) // 10000,
                   wordCount=len(group))
        times = aligned_times(tokens[begin:stop], group)
        if times:
            cue["wordTimes"] = times
        yield cue
        begin = stop


def azure_captions(segments, duration_ms):
    """Return ordered cues bounded by the original media duration."""
    cues = []
    previous_end = 0
    if type(duration_ms) is not int or duration_ms <= 0:
        raise ValueError("Invalid media duration")
    for segment in segments:
        if segment.get("reason") == "ResultReason.NoMatch":
            continue
        try:
            words = segment["detail"]["Words"]
            if not words or not all(
                type(word["Offset"]) is int and word["Offset"] >= 0
                and type(word["Duration"]) is int and word["Duration"] > 0
                and isinstance(word["Word"], str) and word["Word"].strip()
                for word in words
            ):
                raise ValueError("Invalid Azure word times")
            group = list(captions_for(segment))
            if (" ".join(cue["text"] for cue in group) != " ".join(segment["text"].split())
                    or sum(cue["wordCount"] for cue in group) != len(words)):
                raise ValueError("Azure display and word times differ")
        except (KeyError, IndexError, AttributeError, TypeError) as error:
            raise ValueError("Malformed Azure segment") from error
        for cue in group:
            if not previous_end <= cue["startMs"] < cue["endMs"] <= duration_ms:
                raise ValueError("Invalid or overlapping Azure cue times")
            previous_end = cue["endMs"]
        cues.extend(group)
    if not cues:
        raise ValueError("No recognized captions")
    return cues


def encode_azure_transcript(segments, media_sha256, duration_ms):
    """Encode subtitle data after the caller confirms full recognition."""
    if not re.fullmatch(r"[a-f0-9]{64}", media_sha256):
        raise ValueError("Invalid source media fingerprint")
    cues = azure_captions(segments, duration_ms)
    for cue in cues:
        del cue["wordCount"]
    return export_payload({"mediaSHA256": media_sha256, "captions": cues})


def validate_saved_transcript(data, media_sha256, duration_ms):
    """Reject payloads the app cannot safely attach to this original media."""
    if not 0 < len(data) <= MAXIMUM_BYTES:
        raise ValueError("Invalid transcript size")
    payload = json.loads(data)
    if not isinstance(payload, dict) or payload.get("mediaSHA256") != media_sha256:
        raise ValueError("Transcript belongs to another source")
    cues = payload.get("captions")
    if not isinstance(cues, list) or not cues or not all(isinstance(cue, dict) for cue in cues):
        raise ValueError("Invalid caption list")
    bilingual = any(cue.get("translation") is not None for cue in cues)
    end = 0
    for cue in cues:
        first, last = cue.get("startMs"), cue.get("endMs")
        if type(first) is not int or type(last) is not int or not end <= first < last <= duration_ms:
            raise ValueError("Invalid caption time range")
        if not isinstance(cue.get("text"), str) or not cue["text"].strip():
            raise ValueError("Empty caption")
        if bilingual and (not isinstance(cue.get("translation"), str) or not cue["translation"].strip()):
            raise ValueError("Incomplete bilingual subtitles")
        end = last


def add_chinese_translations(english_result, translations):
    """Return a complete bilingual result without changing the saved English data."""
    payload = json.loads(english_result)
    cues = payload["captions"]
    if not isinstance(translations, list) or not cues or len(cues) != len(translations):
        raise ValueError("Each caption must have one translation")
    for cue, text in zip(cues, translations):
        if not isinstance(text, str) or not text.strip():
            raise ValueError("Empty or malformed translation")
        cue["translation"] = text.strip()
    return export_payload(payload)
