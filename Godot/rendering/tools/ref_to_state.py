"""Trims a reference dump (<name>.json, optionally <particles>.json) to the transforms demo.tscn needs.
usage: ref_to_state.py game_turn8.json out.json [game_particles.json]"""
import json
import sys


def r(v):
    return [round(float(x), 7) for x in v]


def main():
    d = json.load(open(sys.argv[1]))
    out = {"screen": d["screen"], "camera": {"position": d["camera"]["position"], "rotation": d["camera"]["rotation"], "size": d["camera"]["orthographicSize"]}, "objects": [], "particles": []}
    emitters = {}
    for o in d["objects"]:
        emitters[o["path"]] = o
        if o.get("rendererEnabled") and "MeshRenderer" in o["components"]:
            mats = [m.split("#")[0] for m in o["materials"]]
            out["objects"].append({"path": o["path"], "position": r(o["position"]), "euler": r(o["euler"]), "scale": r(o["lossyScale"]), "materials": mats})
    if len(sys.argv) > 3:
        p = json.load(open(sys.argv[3]))
        for path, system in p.items():
            if path == "time":
                continue
            e = emitters.get(path, {"position": [0, 0, 0], "euler": [0, 0, 0]})
            out["particles"].append({"path": path, "world": system["simSpace"] == "World", "position": e["position"], "euler": e["euler"],
                                     "list": [{"pos": r(q["pos"]), "size": round(q["size"], 6), "rot": q["rot"]} for q in system["list"]]})
    json.dump(out, open(sys.argv[2], "w"), separators=(",", ":"))


if __name__ == "__main__":
    main()
