"""The machine's GPUs, for the bar's system rings (plasmoids/com.viviatech.sysstats): found at runtime, any number
and vendor, and read without waking one that sleeps.

    discover(root)         every GPU: a PCI display controller (class 0x03) with a DRM card or the NVIDIA driver
    find(root)             discover() plus how to ask nvidia-smi: what `bin/gpus.py find` prints for the widget
    sample(found, ...)     one reading of each (`bin/gpus.py read`, and the reference the widget's tests compare with)
    top(found, ...)        the processes using the GPUs most right now (the popup's "Most GPU")

Each GPU found is a dict:
    id          its PCI address ("0000:01:00.0"): stable across boots, unlike cardN, which is never kept
    vendor      nvidia | amd | intel | other (the PCI vendor), driver: the kernel driver (nvidia, amdgpu, i915, xe, ...)
    name/short  "NVIDIA GeForce RTX 4060 Laptop GPU" / "RTX 4060": the system's PCI database (the part in brackets),
                the NVIDIA driver's own name once it has been seen awake, remembered in ~/.cache/rice/gpu-names.json
    integrated  graphics that share the system's memory (an APU's, Intel's)
    status      its runtime-PM file (power/runtime_status). "suspended" means asleep: then nothing else of it is read,
                because reading a sleeping GPU wakes it (nvidia-smi always; amdgpu's sysfs on older kernels)
    files       what is readable without root, {field: path or [paths, summed]}, in fixed units:
                load (busy %), freq/freqMin/freqMax (MHz), mem/memTotal (bytes: VRAM, or for an AMD APU its
                carve-out plus GTT), temp (millidegrees C), power (microwatts), energy (microjoules, power from two reads)
    smi         NVIDIA: load, memory, temperature, power and clock come from nvidia-smi, run only while it's awake
    estimate    the load is estimated from the clock (Intel: its busy % needs root, perf/PMU)
    missing     what this GPU can't tell ("load", "memory", "temperature", "power")

How the widget reads them (plasmoids/com.viviatech.sysstats/contents/ui/Gpus.qml, the same rules as sample()):
  - every tick, each GPU's status file first; the other files only while it's awake, with XMLHttpRequest (no process)
  - NVIDIA: `nvidia-smi --query-gpu ... -i <awake ids>`, never for a sleeping one. An awake but idle one is read at most
    every NV_IDLE_GAP seconds, so the reads themselves don't keep it from falling asleep (the driver powers it off a
    little after its last client goes); a busy one at the widget's rate
  - NVIDIA load is busy % weighted by the clock: at its idle clock a few compositor frames read 100 % busy. The
    weight is clock / the highest clock seen, starting from 60 % of its top clock (nvidia_load)
  - Intel: (clock - min) / (max - min) (intel_load; 0 while the GT sleeps in RC6)
  - AMD: gpu_busy_percent (the widget takes the median of its last three: an APU throws single 100 % readings as
    it wakes from GFXOFF)
Nothing is hardcoded about a machine: no PCI ids, no card numbers, no vendor's name lists.
"""
import json
import os
import re
import shutil
import subprocess
import time
from pathlib import Path

VENDORS = {"0x10de": "nvidia", "0x1002": "amd", "0x8086": "intel"}
ASLEEP = ("suspended", "suspending")
NV_IDLE_GAP = 20            # s between reads of an awake, idle NVIDIA GPU (the widget's rule too)
NV_BUSY = 10                # % (clock-weighted) from which an NVIDIA GPU counts as busy: read at the widget's rate
NV_TOP_START = 0.6          # the clock weighting starts from this share of the top clock
# what the widget asks nvidia-smi, in this order (memory MiB, temperature C, power W, clocks MHz)
SMI_FIELDS = [("id", "pci.bus_id"), ("name", "name"), ("load", "utilization.gpu"), ("mem", "memory.used"),
              ("memTotal", "memory.total"), ("temp", "temperature.gpu"), ("power", "power.draw"),
              ("clock", "clocks.gr"), ("clockMax", "clocks.max.gr")]
PCI_IDS = ("usr/share/hwdata/pci.ids", "usr/share/misc/pci.ids", "usr/share/pci.ids")
GIB = 1 << 30
RINGS = ("busiest", "each")     # settings bar.gpus: the bar's one ring for the busiest awake GPU, or one per GPU


def _read(p):
    """A sysfs/proc file's text, stripped ("" when unreadable: EIO, EPERM, gone)."""
    try:
        return Path(p).read_text(errors="replace").strip()
    except OSError:
        return ""


def _num(p):
    try:
        return float(_read(p))
    except ValueError:
        return None


def asleep(gpu, status=None):
    """Whether the GPU is runtime-suspended (power/runtime_status). Reading that file never wakes it."""
    s = _read(gpu["status"]) if status is None else status
    return s in ASLEEP


# ---------------------------------------------------------------- names
def _pci_ids(root):
    for rel in PCI_IDS:
        p = Path(root) / rel
        if p.is_file():
            return p
    return None


def pci_name(root, vendor, device, sub_vendor="", sub_device=""):
    """The PCI database's name for a device (its subsystem's when listed), or ""."""
    ids = _pci_ids(root)
    if not ids:
        return ""
    v, d = vendor.lower().removeprefix("0x"), device.lower().removeprefix("0x")
    sv, sd = sub_vendor.lower().removeprefix("0x"), sub_device.lower().removeprefix("0x")
    found, in_vendor, in_device = "", False, False
    with open(ids, encoding="utf-8", errors="replace") as f:
        for line in f:
            if not line.strip() or line.startswith("#"):
                continue
            if not line.startswith("\t"):
                if in_vendor:
                    break                       # past our vendor
                in_vendor = line[:4].lower() == v
                continue
            if not in_vendor:
                continue
            if line.startswith("\t\t"):
                if in_device and sv and line[2:11].lower() == f"{sv} {sd}":
                    return line[11:].strip()
                continue
            if in_device:
                break                           # past our device without a subsystem match
            in_device = line[1:5].lower() == d
            if in_device:
                found = line[5:].strip()
    return found


def marketing(name):
    """The bracketed part of a PCI database name ("AD107M [GeForce RTX 4060 Max-Q / Mobile]" -> the bracket)."""
    m = re.search(r"\[([^\]]+)\]\s*$", name)
    return m.group(1).strip() if m else name.strip()


_DROP = re.compile(r"\b(NVIDIA|AMD|ATI|Intel|GeForce|Corporation|Laptop GPU|Max-Q|Mobile|Graphics)\b|\(R\)|\(TM\)|[®™]",
                   re.IGNORECASE)


def short_name(name, vendor=""):
    """A few words for the bar's tooltip: "RTX 4060", "Radeon 680M", "Iris Xe", "UHD 620", "Arc A770"."""
    s = name.split("/")[0]                                  # a list of models ("RX 7600/7600 XT/..."): the first
    s = re.sub(r"\s+", " ", _DROP.sub(" ", s)).strip(" -")
    return s or {"nvidia": "NVIDIA GPU", "amd": "AMD GPU", "intel": "Intel Graphics"}.get(vendor, "GPU")


def _names_cache():
    return Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "rice/gpu-names.json"


def _load_names(cache):
    try:
        return json.loads(Path(cache).read_text()) if cache else {}
    except (OSError, ValueError):
        return {}


# ---------------------------------------------------------------- discovery
def _hwmon(dev):
    """The device's hwmon folder (amdgpu, nouveau, Intel discrete), or None."""
    for h in sorted(Path(dev).glob("hwmon/hwmon*")):
        if h.is_dir():
            return h
    return None


def _temp_file(h):
    """The GPU's own temperature: "edge" when labelled (amdgpu), else the first one."""
    temps = sorted(h.glob("temp*_input"))
    for t in temps:
        if _read(t.with_name(t.name.replace("_input", "_label"))).lower() == "edge":
            return str(t)
    return str(temps[0]) if temps else None


def _amd_integrated(dev, awake):
    """An APU: no VRAM vendor (dedicated VRAM has one), or gpu_metrics in its v2+ (APU) layout, or a small carve-out."""
    if (dev / "mem_info_vram_vendor").exists():
        return False
    if awake:
        try:
            head = (dev / "gpu_metrics").read_bytes()[:4]
            if len(head) == 4:
                return head[2] >= 2                 # format_revision: 1 discrete, 2-3 APU
        except OSError:
            pass
    total = _num(dev / "mem_info_vram_total")
    return total is not None and total <= 2 * GIB


def _intel_freq(dev, card):
    """Intel's clock files (MHz): i915's on the card (or its gt0), xe's under tile0/gt0/freq0."""
    if card and (card / "gt_act_freq_mhz").exists():
        f = {"freq": card / "gt_act_freq_mhz", "freqMin": card / "gt_RPn_freq_mhz", "freqMax": card / "gt_RP0_freq_mhz"}
        if not f["freqMax"].exists():
            f["freqMax"] = card / "gt_max_freq_mhz"
        if not f["freqMin"].exists():
            f["freqMin"] = card / "gt_min_freq_mhz"
        return f
    if card:
        for gt in sorted(card.glob("gt/gt*")):
            if (gt / "rps_act_freq_mhz").exists():
                return {"freq": gt / "rps_act_freq_mhz", "freqMin": gt / "rps_RPn_freq_mhz",
                        "freqMax": gt / "rps_RP0_freq_mhz"}
    for fr in sorted(Path(dev).glob("tile*/gt*/freq*")):
        if (fr / "act_freq").exists():
            return {"freq": fr / "act_freq", "freqMin": fr / "rpn_freq", "freqMax": fr / "rp0_freq"}
    return {}


def discover(root="/", cache=None):
    """Every GPU of the machine under `root` (a fake tree in the tests), in PCI order. `cache`: the names file
    (None: the user's, "" for none)."""
    root = Path(root)
    cache = _names_cache() if cache is None else cache
    names = _load_names(cache)
    out, learned = [], False
    for dev in sorted((root / "sys/bus/pci/devices").glob("*")):
        if not _read(dev / "class").startswith("0x03"):
            continue
        try:
            driver = os.path.basename(os.readlink(dev / "driver"))
        except OSError:
            driver = ""
        cards = sorted((c for c in dev.glob("drm/card*") if re.fullmatch(r"card\d+", c.name)),
                       key=lambda c: int(c.name[4:]))
        if not cards and driver != "nvidia":
            continue                            # no driver for it here (vfio for a VM, none at all)
        card = cards[0] if cards else None
        vid, did = _read(dev / "vendor"), _read(dev / "device")
        sv, sd = _read(dev / "subsystem_vendor"), _read(dev / "subsystem_device")
        vendor = VENDORS.get(vid, "other")
        status = dev / "power/runtime_status"
        awake = _read(status) not in ASLEEP
        gid = dev.name
        key = ":".join(x.removeprefix("0x") for x in (vid, did, sv, sd))
        files, missing, integrated, smi, estimate = {}, [], False, False, False
        h = _hwmon(dev)

        # its name: what's remembered, the NVIDIA driver's own while awake (reading it asleep could wake it),
        # amdgpu's product name (from the board), else the PCI database
        name = (names.get(key) or {}).get("name", "")
        if driver == "nvidia" and awake and (names.get(key) or {}).get("from") != "nvidia":
            m = re.search(r"^Model:\s*(.+)$", _read(root / f"proc/driver/nvidia/gpus/{gid}/information"), re.M)
            if m:
                name = m.group(1).strip()
                names[key] = {"name": name, "from": "nvidia"}
                learned = True
        if not name and driver == "amdgpu":
            name = _read(dev / "product_name")
        if not name:
            name = marketing(pci_name(root, vid, did, sv, sd))
            if name:
                names[key] = {"name": name, "from": "pci.ids"}
                learned = True

        if driver == "nvidia":
            smi = True
        elif driver == "amdgpu":
            integrated = _amd_integrated(dev, awake)
            if (dev / "gpu_busy_percent").exists():
                files["load"] = dev / "gpu_busy_percent"
            if (dev / "mem_info_vram_used").exists():
                if integrated and (dev / "mem_info_gtt_used").exists():
                    files["mem"] = [dev / "mem_info_vram_used", dev / "mem_info_gtt_used"]
                    files["memTotal"] = [dev / "mem_info_vram_total", dev / "mem_info_gtt_total"]
                else:
                    files["mem"], files["memTotal"] = dev / "mem_info_vram_used", dev / "mem_info_vram_total"
            if h:
                t = _temp_file(h)
                if t:
                    files["temp"] = t
                # an APU's hwmon power is the whole package's (CPU included): not the GPU's own
                if not integrated:
                    for p in ("power1_average", "power1_input"):
                        if (h / p).exists():
                            files["power"] = h / p
                            break
        elif driver in ("i915", "xe"):
            integrated = h is None              # i915/xe register a hwmon only for discrete cards
            estimate = True
            files.update(_intel_freq(dev, card))
            if h:
                t = _temp_file(h)
                if t:
                    files["temp"] = t
                for p in ("power1_input", "power1_average"):
                    if (h / p).exists():
                        files["power"] = h / p
                        break
                else:
                    if (h / "energy1_input").exists():
                        files["energy"] = h / "energy1_input"
        elif h:                                 # nouveau, radeon, others: what their hwmon has
            t = _temp_file(h)
            if t:
                files["temp"] = t
            for p in ("power1_input", "power1_average"):
                if (h / p).exists():
                    files["power"] = h / p
                    break

        # only files that are there (a fallback name that isn't would read as "gone" and send the widget finding
        # them again every minute)
        files = {k: v for k, v in files.items() if all(Path(x).exists() for x in (v if isinstance(v, list) else [v]))}
        if not smi:
            if "load" not in files and not estimate:
                missing.append("load")
            if estimate and ("freq" not in files or "freqMax" not in files):
                missing.append("load")              # no clock or no top clock: nothing to estimate from
                estimate = False
            if "mem" not in files and not integrated:
                missing.append("memory")
            if "temp" not in files:
                missing.append("temperature")
            if "power" not in files and "energy" not in files:
                missing.append("power")
        if not name:
            name = {"nvidia": "NVIDIA GPU", "amd": "AMD GPU", "intel": "Intel Graphics"}.get(vendor, "GPU")
        out.append({
            "id": gid, "vendor": vendor, "driver": driver, "name": name, "short": short_name(name, vendor),
            "integrated": integrated, "status": str(status),
            "files": {k: [str(x) for x in v] if isinstance(v, list) else str(v) for k, v in files.items()},
            "smi": smi, "estimate": estimate, "missing": missing,
        })
    if learned and cache:
        try:
            Path(cache).parent.mkdir(parents=True, exist_ok=True)
            tmp = Path(str(cache) + ".tmp")
            tmp.write_text(json.dumps(names, indent=1, sort_keys=True))
            tmp.replace(cache)
        except OSError:
            pass
    return out


def find(root="/", cache=None, smi_path=None):
    """What the widget needs: the GPUs and how to ask nvidia-smi about the awake NVIDIA ones (None without one)."""
    gpus = discover(root, cache)
    smi = smi_path if smi_path is not None else shutil.which("nvidia-smi")
    ask = None
    if smi and any(g["smi"] for g in gpus):
        ask = {"cmd": [smi, "--query-gpu=" + ",".join(f for _, f in SMI_FIELDS), "--format=csv,noheader,nounits"],
               "fields": [k for k, _ in SMI_FIELDS]}
    for g in gpus:
        if g["smi"] and not ask:
            g["smi"] = False
            g["missing"] = ["load", "memory", "temperature", "power"]
    return {"gpus": gpus, "smi": ask, "idleGap": NV_IDLE_GAP, "busy": NV_BUSY, "topStart": NV_TOP_START}


# ---------------------------------------------------------------- reading
def pci_id(s):
    """nvidia-smi's "00000000:01:00.0" -> sysfs's "0000:01:00.0"."""
    s = s.strip().lower()
    m = re.fullmatch(r"([0-9a-f]+):([0-9a-f]{2}):([0-9a-f]{2})\.([0-7])", s)
    return f"{int(m.group(1), 16):04x}:{m.group(2)}:{m.group(3)}.{m.group(4)}" if m else s


def parse_smi(text, fields):
    """nvidia-smi CSV (noheader, nounits) -> {pci id: {field: value}}; "[N/A]" and the like -> None."""
    out = {}
    for line in text.splitlines():
        cells = [c.strip() for c in line.split(",")]
        if len(cells) != len(fields):
            continue
        row = {}
        for k, v in zip(fields, cells):
            if k in ("id", "name"):
                row[k] = v
                continue
            try:
                row[k] = float(v)
            except ValueError:
                row[k] = None
        out[pci_id(row["id"])] = row
    return out


def nvidia_load(util, clock, clock_max, top_seen=0):
    """Busy % weighted by the clock against the highest clock seen (from NV_TOP_START of the top clock)."""
    if util is None:
        return None
    if not clock:
        return util
    top = max(top_seen or 0, (clock_max or 0) * NV_TOP_START, clock)
    return util * min(1.0, clock / top) if top else util


def intel_load(freq, fmin, fmax):
    """The load estimated from the clock: where it sits between its lowest and highest (0 in RC6 sleep)."""
    if freq is None:
        return None
    if not freq or not fmax:
        return 0.0
    lo = fmin or 0
    return max(0.0, min(100.0, (freq - lo) / max(1.0, fmax - lo) * 100))


def _field(v):
    if isinstance(v, list):
        vals = [_num(p) for p in v]
        return None if any(x is None for x in vals) else sum(vals)
    return _num(v)


def run_smi(ask, ids):
    """nvidia-smi for these GPUs only. The caller has checked they're awake."""
    try:
        return subprocess.run(ask["cmd"] + ["-i", ",".join(ids)], capture_output=True, text=True,
                              timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def sample(found, smi=run_smi, wait=0.25):
    """One reading of every GPU, read-only: a sleeping one is reported asleep and left alone. Each:
    {id, name, short, vendor, integrated, asleep, estimate, missing, load %, mem/memTotal bytes, temp C, power W}
    (None for what isn't known)."""
    gpus, ask = found["gpus"], found.get("smi")
    status = {g["id"]: _read(g["status"]) for g in gpus}
    awake_nv = [g["id"] for g in gpus if g["smi"] and status[g["id"]] not in ASLEEP]
    rows = parse_smi(smi(ask, awake_nv), ask["fields"]) if awake_nv and ask else {}
    energy0 = {g["id"]: (_num(g["files"]["energy"]), time.monotonic()) for g in gpus
               if "energy" in g["files"] and status[g["id"]] not in ASLEEP}
    if energy0:
        time.sleep(wait)
    out = []
    for g in gpus:
        r = {k: g[k] for k in ("id", "name", "short", "vendor", "integrated", "estimate", "missing")}
        r.update(asleep=status[g["id"]] in ASLEEP, load=None, mem=None, memTotal=None, temp=None, power=None)
        if r["asleep"]:
            out.append(r)
            continue
        if g["smi"]:
            row = rows.get(g["id"]) or {}
            r["load"] = nvidia_load(row.get("load"), row.get("clock"), row.get("clockMax"))
            r["mem"] = row["mem"] * 1048576 if row.get("mem") is not None else None
            r["memTotal"] = row["memTotal"] * 1048576 if row.get("memTotal") is not None else None
            r["temp"], r["power"] = row.get("temp"), row.get("power")
        else:
            f = {k: _field(v) for k, v in g["files"].items()}
            r["load"] = intel_load(f.get("freq"), f.get("freqMin"), f.get("freqMax")) if g["estimate"] else f.get("load")
            r["mem"], r["memTotal"] = f.get("mem"), f.get("memTotal")
            r["temp"] = f["temp"] / 1000 if f.get("temp") is not None else None
            if f.get("power") is not None:
                r["power"] = f["power"] / 1e6
            elif g["id"] in energy0 and f.get("energy") is not None and energy0[g["id"]][0] is not None:
                e0, t0 = energy0[g["id"]]
                r["power"] = (f["energy"] - e0) / 1e6 / max(1e-3, time.monotonic() - t0)
        out.append(r)
    return out


def busiest(readings):
    """The awake GPU doing the most work (the bar's one GPU ring), or None."""
    live = [r for r in readings if not r["asleep"] and r["load"] is not None]
    return max(live, key=lambda r: r["load"]) if live else None


# ---------------------------------------------------------------- who uses them
def _drm_fds(root):
    """(pid, fd) of every DRM file the user can see (/proc/<pid>/fd -> /dev/dri/*)."""
    out = []
    for p in Path(root, "proc").iterdir():
        if not p.name.isdigit():
            continue
        try:
            with os.scandir(p / "fd") as it:
                for e in it:
                    try:
                        if os.readlink(e.path).startswith("/dev/dri/"):
                            out.append((p.name, e.name))
                    except OSError:
                        pass
        except OSError:
            pass
    return out


def _engines(root, pid, fd):
    """One DRM client's fdinfo: (pdev, client id, {engine: busy ns / capacity})."""
    text = _read(Path(root, "proc", pid, "fdinfo", fd))
    kv = dict(re.findall(r"^(drm-[\w-]+):\s*(.+)$", text, re.M))
    cap = {k[len("drm-engine-capacity-"):]: float(v) for k, v in kv.items()
           if k.startswith("drm-engine-capacity-") and v.replace(".", "", 1).isdigit()}
    busy = {}
    for k, v in kv.items():
        if k.startswith("drm-engine-") and not k.startswith("drm-engine-capacity-"):
            m = re.match(r"(\d+)\s*ns", v)
            if m:
                e = k[len("drm-engine-"):]
                busy[e] = int(m.group(1)) / max(1.0, cap.get(e, 1.0))
    return kv.get("drm-pdev", ""), kv.get("drm-client-id", ""), busy


def _comm(root, pid):
    return _read(Path(root, "proc", pid, "comm")) or pid


def top(found, root="/", runner=None, wait=0.5, n=3):
    """The processes using the GPUs most: [{name, value (%), gpu (short name)}], busiest first. AMD/Intel from the
    DRM fdinfo engine times (two looks `wait` s apart; only the user's own processes are readable), NVIDIA from
    `nvidia-smi pmon` while it's awake (never woken for this)."""
    gpus = {g["id"]: g for g in found["gpus"]}
    fds = _drm_fds(root)
    first = {(pid, fd): _engines(root, pid, fd) for pid, fd in fds}
    t0 = time.monotonic()
    time.sleep(wait)
    dt = max(1e-3, time.monotonic() - t0) * 1e9
    per = {}                                            # (pid, pdev) -> {client: %}
    for (pid, fd), (pdev, client, busy0) in first.items():
        if not busy0:
            continue
        _, _, busy1 = _engines(root, pid, fd)
        pct = max((busy1.get(e, 0) - b) / dt * 100 for e, b in busy0.items())
        if pct > 0:
            per.setdefault((pid, pdev), {})[client or fd] = pct  # dup'd fds of one client count once
    rows = [{"name": _comm(root, pid), "value": min(100.0, sum(c.values())),
             "gpu": gpus[pdev]["short"] if pdev in gpus else ""} for (pid, pdev), c in per.items()]
    ask = found.get("smi")
    awake_nv = [g for g in found["gpus"] if g["smi"] and not asleep(g)]
    if ask and awake_nv:
        rows += _pmon(ask, awake_nv, runner)
    rows = sorted((r for r in rows if r["value"] >= 0.5), key=lambda r: -r["value"])   # not the idle ones
    return rows[:n]


def _pmon(ask, awake_nv, runner=None):
    """NVIDIA's busiest processes (sm %, clock-weighted like the ring) for the awake GPUs."""
    exe = ask["cmd"][0]
    run = runner or (lambda argv: subprocess.run(argv, capture_output=True, text=True, timeout=10).stdout)
    ids = [g["id"] for g in awake_nv]
    try:
        info = run([exe, "--query-gpu=index,pci.bus_id,clocks.gr,clocks.max.gr", "--format=csv,noheader,nounits",
                    "-i", ",".join(ids)])
        pmon = run([exe, "pmon", "-c", "1", "-s", "u", "-i", ",".join(ids)])
    except (OSError, subprocess.SubprocessError):
        return []
    idx = {}
    for line in info.splitlines():
        c = [x.strip() for x in line.split(",")]
        if len(c) == 4:
            try:
                clock, cmax = float(c[2]), float(c[3])
            except ValueError:
                clock = cmax = 0
            idx[c[0]] = (pci_id(c[1]), clock, cmax)
    short = {g["id"]: g["short"] for g in awake_nv}
    rows, cols = [], 10                 # gpu pid type sm mem enc dec jpg ofa command (fewer on older drivers)
    for line in pmon.splitlines():
        c = line.split()
        if line.startswith("# gpu"):
            cols = len(c) - 1
            continue
        if line.startswith("#") or len(c) < cols or not c[3].isdigit():
            continue                        # "-": not running anything right now
        gid, clock, cmax = idx.get(c[0], ("", 0, 0))
        rows.append({"name": " ".join(c[cols - 1:]), "value": nvidia_load(float(c[3]), clock, cmax),
                     "gpu": short.get(gid, "")})
    return rows


def rings_mode(cfg):
    """settings bar.gpus: "busiest" (the bar's one GPU ring, the busiest awake GPU's: the default) or "each" (a ring
    per GPU that can tell its load, a sleeping one's empty and dimmed)."""
    v = str(((cfg or {}).get("bar") or {}).get("gpus", "busiest")).lower()
    return v if v in RINGS else "busiest"

