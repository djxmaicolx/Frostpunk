"""Replay ChecksBlockCore programs in the bundled VM."""
import json
import subprocess
import sys
from pathlib import Path


def simulate(request):
    task = subprocess.run([sys.argv[1]], input=json.dumps(request).encode(),
                          capture_output=True, check=True, timeout=8)
    reply = json.loads(task.stdout)
    assert not reply["errors"], reply["errors"]
    for frame in reply["results"]:
        assert not frame["errors"], frame["errors"]
    return reply["results"]


def counters(frame):
    entities = frame["state"]["mods"]["ciudad"]["entities"]
    return {key: obj["e"]["value"] for key, obj in entities.items()}


def check(folder):
    for file, target in [("events.json", "$city"), ("building-events.json", "demo_1")]:
        program = json.loads((folder / file).read_bytes())
        first, second = simulate(program)
        assert first["messages"] == ["Apertura"] and counters(first) == {target: 0}
        assert second["messages"] == ["Clima", "Producción"] and counters(second) == {target: 2}
        action = second["panels"][0]["buttons"][0]
        assert action["label"] == "Abastecer"
        # Press the button on only the first of two instances of the same type.
        frames = program["frames"]
        if target != "$city":
            for frame in frames:
                frame["entities"].append(dict(frame["entities"][0], id="demo_2"))
        press = dict(frames[-1], action=dict(id=target, mod="ciudad", event=action["event"]))
        frames.extend([dict(press, wood=1), dict(press, canSpend=False), dict(press, coal=100), press])
        initial = {target: 2} if target == "$city" else {target: 2, "demo_2": 2}
        _, _, empty, unavailable, enough, ok = simulate(program)
        for result in [empty, unavailable]:
            assert counters(result) == initial and not result.get("change") and not result["messages"]
        assert counters(enough) == initial and not enough.get("change") and enough["messages"] == ["Fin"]
        assert ok["change"] == dict(name="wood", delta=-3) and ok["messages"] == ["Fin"]
        initial[target] = 0
        assert counters(ok) == initial
        if target != "$city":
            # Restoring state must not repeat consumption.
            frame = dict(frames[1], restore=ok["state"], entities=[frames[1]["entities"][1]])
            restored, = simulate(dict(program, frames=[frame]))
            assert counters(restored) == {"demo_2": 2} and restored["messages"] == ["Retirado"]
            assert not restored.get("change")
        print("BLOCK_EVENTS_OK ·", file)


if __name__ == "__main__":
    check(Path(sys.argv[2]))
