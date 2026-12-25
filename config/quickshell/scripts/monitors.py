#!/usr/bin/env python3
"""JoeOS monitor settings: reads and changes your screens for the Monitors tab.

  monitors.py list             every screen, what it can do and what it's set to (JSON)
  monitors.py apply '<json>'   try new settings; they undo themselves after 25 seconds...
  monitors.py keep             ...unless you keep them, which saves them for good
  monitors.py revert           go back to the saved settings now
  monitors.py primary          tell games which screen is the main one

Saved in ~/.config/hypr/config/monitors.lua (what Hyprland loads) and monitors.json (what this reads).
Screens are remembered by their model and serial number, not the port, so moving a cable is fine.
"""
import json, os, re, shutil, subprocess, sys, tempfile, time

CONF = os.environ.get("JOEOS_MON_DIR") or os.path.expanduser("~/.config/hypr/config")
LUA, LEDGER = os.path.join(CONF, "monitors.lua"), os.path.join(CONF, "monitors.json")
PENDING = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "joeos-monitors-pending.json")
UNDO_AFTER = int(os.environ.get("JOEOS_MON_UNDO", "25"))
KEEP = ("id", "label", "enabled", "res", "hz", "scale", "transform", "vrr", "bit10", "hdr", "sdr", "mirror", "x", "y")


def hypr(*args):
    try:
        return subprocess.run(["hyprctl", *args], capture_output=True, text=True, timeout=10).stdout.strip()
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"hyprctl: {e}"


def read_json(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write(path, text, mode=0o644):
    """Swap the file in one go. Works even when the old one is read-only, and follows links."""
    path = os.path.realpath(path)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".monitors-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def ledger():
    d = read_json(LEDGER, {})
    return {"main": d.get("main", ""), "screens": d.get("screens", {}), "old": d.get("old", None)}


# ---------- reading ----------
def raw_monitors():
    try:
        return [m for m in json.loads(hypr("-j", "monitors", "all")) if m.get("name")]
    except ValueError:
        return []


def modes_of(m):
    """{"1920x1080": ["280.00", "240.00", ...]}, biggest resolution and fastest rate first."""
    out = {}
    for s in m.get("availableModes", []):
        hit = re.match(r"(\d+)x(\d+)@([\d.]+)", s)
        if hit:
            rates = out.setdefault(f"{hit[1]}x{hit[2]}", [])
            if hit[3] not in rates:
                rates.append(hit[3])
    size = lambda r: [int(n) for n in r.split("x")]
    return {r: sorted(out[r], key=float, reverse=True)
            for r in sorted(out, key=lambda r: (size(r)[0] * size(r)[1], size(r)[0]), reverse=True)}


def screens():
    raw, saved = raw_monitors(), ledger()
    descs = [m.get("description", "") for m in raw]
    names = {str(m.get("id")): m["name"] for m in raw}
    try:
        vrr_default = int(json.loads(hypr("-j", "getoption", "misc:vrr")).get("int", 0))
    except (ValueError, AttributeError, TypeError):
        vrr_default = 0
    out = []
    for m in raw:
        desc = m.get("description", "").strip()
        # two identical screens without serial numbers can only be told apart by their port
        ident = "desc:" + desc if desc and descs.count(m.get("description", "")) == 1 else m["name"]
        s = saved["screens"].get(ident, {})
        modes = modes_of(m)
        on = not m.get("disabled", False)
        res, live = f'{m.get("width", 0)}x{m.get("height", 0)}', float(m.get("refreshRate") or 0)
        if not on and s.get("res") in modes:
            res, live = s["res"], float(s["hz"])
        if res not in modes:
            if on and live and not res.startswith("0x"):
                modes[res] = [f"{live:.2f}"]                       # a custom mode
            elif modes:
                res = next(iter(modes)); live = float(modes[res][0])
            else:
                res, modes, live = "1920x1080", {"1920x1080": ["60.00"]}, 60.0
        hw = m.get("hardwareDetails") or {}
        mirror = str(m.get("mirrorOf", "none"))
        out.append({
            "name": m["name"], "id": ident,
            "label": (m.get("model") or "").strip() or desc or m["name"],
            "enabled": on, "res": res, "hz": min(modes[res], key=lambda h: abs(float(h) - live)),
            "scale": round(float(m.get("scale") or 1), 6) if on else s.get("scale", 1),
            "transform": int(m.get("transform") or 0) if on else s.get("transform", 0),
            "vrr": s.get("vrr", vrr_default),
            "bit10": "2101010" in m.get("currentFormat", ""),
            "hdr": str(m.get("colorManagementPreset", "")).startswith("hdr"),
            "sdr": round(float(m.get("sdrBrightness") or 1), 2),
            "mirror": "" if mirror in ("none", "-1", "") else names.get(mirror, ""),
            "x": int(m.get("x") or 0), "y": int(m.get("y") or 0),
            "modes": [{"res": r, "hz": h} for r, h in modes.items()],
            "canHdr": bool(hw.get("hdr")), "canVrr": bool(hw.get("vrrCapable", True)),
            "main": False,
        })
        # the speed you saved yourself, so the menu doesn't nag about faster ones
        out[-1]["chosen"] = out[-1]["hz"] == s.get("hz")
    lit = [s for s in out if s["enabled"] and not s["mirror"]]
    if lit:
        main = next((s for s in lit if s["id"] == saved["main"]), None) or max(lit, key=lambda s: float(s["hz"]))
        main["main"] = True
    return sorted(out, key=lambda s: (not s["enabled"], s["x"], s["y"], s["name"]))


# ---------- writing ----------
def q(text):
    return '"' + str(text).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ") + '"'


def size_on_desktop(s):
    w, h = (int(n) for n in s["res"].split("x"))
    if int(s.get("transform", 0)) % 2:
        w, h = h, w
    return w / float(s["scale"]), h / float(s["scale"])


def rule(s, by_name, auto=False):
    # every setting is written out, so nothing is left over from before
    scale = f'{float(s["scale"]):.6f}'.rstrip("0").rstrip(".")
    place = "auto" if auto else f'{int(s["x"])}x{int(s["y"])}'
    mirror = by_name.get(s.get("mirror") or "", s.get("mirror") or "")
    return (f'hl.monitor({{ output = {q(s["id"])}, mode = "{s["res"]}@{s["hz"]}", position = "{place}", '
            f'scale = "{scale}", transform = {int(s["transform"])}, vrr = {int(s["vrr"])}, '
            f'bitdepth = {10 if s["bit10"] or s["hdr"] else 8}, cm = "{"hdr" if s["hdr"] else "srgb"}", '
            f'sdrbrightness = {float(s["sdr"]) if s["hdr"] else 1.0}, mirror = {q(mirror)}, '
            f'disabled = {"false" if s["enabled"] else "true"} }})')


def check(want):
    """Never pass anything odd on to Hyprland."""
    live = {s["id"]: s for s in screens()}
    good = []
    for s in want:
        now = live.get(s.get("id"))
        if not now:
            continue
        rates = next((m["hz"] for m in now["modes"] if m["res"] == s["res"]), None)
        if not rates or s["hz"] not in rates:
            raise ValueError(f'{now["label"]} doesn\'t offer {s["res"]} at {s["hz"]} Hz')
        if not 0.25 <= float(s["scale"]) <= 10 or int(s["transform"]) not in range(8) or int(s["vrr"]) not in range(-1, 4):
            raise ValueError(f'Those settings don\'t work for {now["label"]}')
        good.append({**now, **{k: s[k] for k in KEEP if k in s}, "name": now["name"], "main": bool(s.get("main"))})
    if not any(s["enabled"] and not s["mirror"] for s in good):
        raise ValueError("At least one screen has to stay on")
    return good


def old_rules(connected):
    """Hand-written rules from before this menu, kept for screens that aren't plugged in now."""
    try:
        with open(LUA, encoding="utf-8") as f:
            text = "\n".join(l for l in f.read().splitlines() if not l.lstrip().startswith("--"))
    except OSError:
        return []
    keep = []
    for r in re.findall(r"hl\.monitor\(\{.*?\}\)", text, re.S):
        port = re.search(r'output\s*=\s*"([^"]+)"', r)
        if port and port[1] not in connected:
            r = re.sub(r'position\s*=\s*"[^"]*"', 'position = "auto"', r)
            keep.append(re.sub(r"\s+", " ", r))
    return keep


def save(want):
    book = ledger()
    if book["old"] is None:
        book["old"] = old_rules({s["name"] for s in want})
    here = {s["id"] for s in want}
    by_name = {s["name"]: s["id"] for s in want}
    boxes = [(s["x"], s["y"], *size_on_desktop(s)) for s in want if s["enabled"] and not s["mirror"]]

    def clashes(s):
        w, h = size_on_desktop(s)
        return any(s["x"] < x + bw and x < s["x"] + w and s["y"] < y + bh and y < s["y"] + h for x, y, bw, bh in boxes)

    away = [s for i, s in book["screens"].items() if i not in here]
    lines = ["-- Written by the Monitors tab in JoeOS. Change your screens there, not here.",
             "", "-- any screen that isn't listed below: its best resolution at its fastest refresh rate",
             'hl.monitor({ output = "", mode = "highres", position = "auto", scale = "auto" })']
    if book["old"]:
        lines += ["", "-- older settings, for screens that weren't plugged in"] + book["old"]
    if away:
        lines += ["", "-- screens that aren't plugged in right now"]
        for s in away:
            lines += [f'-- {s.get("label", "")}', rule({**s, "mirror": ""}, {}, auto=clashes(s))]
    lines += ["", "-- your screens"]
    for s in want:
        lines += [f'-- {s["label"]} (on {s["name"]})', rule(s, by_name)]
    book["main"] = next((s["id"] for s in want if s["main"]), book["main"])
    if book["main"]:
        lines += ["", "-- games open on your main screen",
                  'hl.on("hyprland.start", function() hl.exec_cmd("sh -c \'sleep 4; python3 '
                  '\\"$HOME/.config/quickshell/scripts/monitors.py\\" primary\'") end)']
    for s in want:
        book["screens"][s["id"]] = {k: s[k] for k in KEEP}
    write(LEDGER, json.dumps(book, indent=2, ensure_ascii=False) + "\n")
    write(LUA, "\n".join(lines) + "\n", 0o444)     # read-only, so other display apps can't undo it


def primary():
    if not shutil.which("xrandr"):
        return
    main = next((s for s in screens() if s["main"]), None)
    if main:
        subprocess.run(["xrandr", "--output", main["name"], "--primary"], capture_output=True)


def differences(want):
    """What Hyprland didn't do, in plain words."""
    now, out = {s["id"]: s for s in screens()}, []
    for s in want:
        n = now.get(s["id"])
        if not n:
            continue
        if n["enabled"] != s["enabled"]:
            out.append(f'{s["label"]} didn\'t turn {"on" if s["enabled"] else "off"}.')
        elif s["enabled"] and not s["mirror"]:
            if n["res"] != s["res"] or abs(float(n["hz"]) - float(s["hz"])) > 1:
                out.append(f'{s["label"]} refused {s["res"].replace("x", "×")} at {float(s["hz"]):.0f} Hz '
                           f'and is running {n["res"].replace("x", "×")} at {float(n["hz"]):.0f} Hz.')
            if (s["bit10"] or s["hdr"]) and not n["bit10"]:
                out.append(f'{s["label"]} refused 10-bit colour at this speed.')
    return out


# ---------- commands ----------
def drop_pending(token=None):
    p = read_json(PENDING, None)
    if p is None or (token and p.get("token") != token):
        return None
    try:
        os.unlink(PENDING)
    except OSError:
        return None
    return p


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "list":
        return {"screens": screens()}
    if cmd == "primary":
        return primary()
    if cmd == "apply":
        want = check(json.loads(argv[2]))
        token = f"{os.getpid()}-{time.time()}"
        write(PENDING, json.dumps({"token": token, "screens": want}), 0o600)
        # the safety net runs on its own, so it works even if the screen or the bar is gone
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "watchdog", token], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        by_name = {s["name"]: s["id"] for s in want}
        # screens being turned on go first, so there's never a moment with none
        reply = hypr("eval", "; ".join(rule(s, by_name) for s in sorted(want, key=lambda s: not s["enabled"])))
        if reply.splitlines()[-1:] != ["ok"]:
            drop_pending(token)
            hypr("reload")
            raise ValueError(f"Hyprland said no: {reply[:200]}")
        wrong = []
        for _ in range(10):
            time.sleep(0.5)
            wrong = differences(want)
            if not wrong:
                break
        return {"problems": wrong}
    if cmd == "keep":
        p = drop_pending()
        if not p:
            raise ValueError("Too late, the old settings are already back")
        save(p["screens"])
        primary()
        return {"screens": screens()}
    if cmd == "revert":
        drop_pending()
        hypr("reload")
        time.sleep(1.5)
        return {"screens": screens()}
    if cmd == "watchdog":
        time.sleep(UNDO_AFTER)
        if drop_pending(argv[2]):
            hypr("reload")
        return None
    print(__doc__)


if __name__ == "__main__":
    try:
        answer = main(sys.argv)
    except (ValueError, KeyError, IndexError, OSError) as e:
        answer = {"error": str(e) or type(e).__name__}
    if answer is not None:
        print(json.dumps(answer, ensure_ascii=False))
