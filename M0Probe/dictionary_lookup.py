"""Explicit Azure dictionary operations. No implicit examples or translation retries."""
from azure_translation import TranslationError
from selection_translation import SelectionTooLong


def dictionary(fields, providers):
    if not isinstance(fields, dict) or set(fields) not in ({"text"}, {"text", "translation"}):
        raise ValueError("Invalid dictionary fields")
    entry = {}
    units = 0
    for name, value in fields.items():
        if not isinstance(value, str) or not value.strip() or not value.isprintable():
            raise ValueError("Invalid dictionary input")
        size = len(value.encode("utf-16-le")) // 2
        if size > 100:
            raise SelectionTooLong()
        units += size
        entry[name.capitalize()] = value
    reserve, batch = providers["dictionary"]
    reserve(units)
    examples = "translation" in fields
    reply = batch([entry], 15, dictionary="examples" if examples else "lookup")
    try:
        row, = reply
        if examples:
            pairs = []
            items = row["examples"]
            if not isinstance(items, list):
                raise TypeError()
            for item in items[:3]:
                pair = {lang: "".join(item[lang + part] for part in ("Prefix", "Term", "Suffix"))
                        for lang in ("source", "target")}
                if not all(v.strip() for v in pair.values()):
                    raise ValueError()
                pairs.append(pair)
            return dict(provider="azure", examples=pairs)
        source = row["normalizedSource"]
        translations = row["translations"]
        if not isinstance(source, str) or not source.strip() or not isinstance(translations, list):
            raise TypeError()
        senses = []
        for item in translations:
            display = item["displayTarget"]
            if not isinstance(display, str) or not display.strip():
                raise TypeError()
            target = item.get("normalizedTarget")
            pos = item.get("posTag")
            available = isinstance(target, str) and bool(target.strip()) and any(
                back.get("normalizedText") == source and type(back.get("numExamples")) is int
                and back["numExamples"] > 0 for back in item.get("backTranslations") or []
            )
            senses.append(dict(meaning=display, pos=pos if isinstance(pos, str) and pos.strip() else None,
                               target=target if available else None))
        return dict(provider="azure", source=source, senses=senses)
    except (KeyError, TypeError, ValueError, AttributeError) as exc:
        raise TranslationError("Invalid dictionary response") from exc
