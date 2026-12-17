"""Select a fixed manual listening queue. Does not install audio."""
import json
from review_recordings import OUT

TERMS = """
work office speak spoken sound know great example honest convenient dictionary
break broken board brick fly laugh video magazine upstairs knife label dessert
dough noodle sneaker thumb thread twin loudly fist sponge blossom adore arch
biology caffeine chaos competent cranky criterion dean festive flattering funnel
injure insomnia interruption latitude marmalade mayonnaise mesh platter rib
scales stumble subtle swipe trading tulip volleyball wizard algorithm buffer
debug dynamic empirical exquisite fickle groggy headstrong hippopotamus isotope
potassium sapphire storyline streak systemic taxation tweet verbatim yearn
zealous adamant adobe alight barrage bleak bot bullets churn cobalt dreary
fedora gooey lump mummy propane sank sensed
""".split()


def main():
    rows = json.loads((OUT / "review.json").read_text(encoding="utf8"))
    if any(r["status"] == "pending" for r in rows):
        raise ValueError("Finish the Commons metadata review first")
    choices = {r["term"]: r for r in rows if r["status"] == "listen"}
    queue = [choices[word] for word in TERMS]
    if len(queue) != 100 or len({r["metadata"]["sha1"] for r in queue}) != 100:
        raise ValueError("Expected 100 distinct recordings")
    (OUT / "pilot.json").write_text(json.dumps(queue, ensure_ascii=False, indent=2), encoding="utf8")
    print(len(queue), sum(r["metadata"]["size"] for r in queue))


if __name__ == "__main__":
    main()
