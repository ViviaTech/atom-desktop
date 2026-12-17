"""Fake machines for atom/gpus.py and the system rings' GPU reader (tests/test_gpus.py): a /sys, /proc and PCI
database tree per machine, plus a fake nvidia-smi that answers from the tree and logs every call (so a test can
prove a sleeping GPU was never asked).

    root = build(tmp, "laptop")          this machine: an awake RTX 4060 laptop GPU + a Radeon 680M APU
    root = build(tmp, "laptop", nvidia_asleep=True)
    MACHINES: laptop, amd-desktop, intel-laptop, two-nvidia, no-gpu
"""
import os
from pathlib import Path

PCI_IDS = """\
# fake pci.ids
1002  Advanced Micro Devices, Inc. [AMD/ATI]
\t1681  Rembrandt [Radeon 680M]
\t744c  Navi 31 [Radeon RX 7900 XT/7900 XTX/7900 GRE/7900M]
\t\t1da2 e471  Radeon RX 7900 XTX Pulse
10de  NVIDIA Corporation
\t2684  AD102 [GeForce RTX 4090]
\t28e0  AD107M [GeForce RTX 4060 Max-Q / Mobile]
\t2882  AD107 [GeForce RTX 4060]
14e4  Broadcom Inc. and subsidiaries
\t1681  NetXtreme BCM5761 Gigabit Ethernet PCIe
8086  Intel Corporation
\t46a6  Alder Lake-P GT2 [Iris Xe Graphics]
"""

# a fake nvidia-smi: answers --query-gpu from <root>/smi/<pci id>.csv for each id in -i, pmon from smi/pmon.txt;
# logs its argv to <root>/smi/calls.log
SMI = """\
#!/usr/bin/env python3
import sys
from pathlib import Path
root = Path(__file__).resolve().parent
(root / "calls.log").open("a").write(" ".join(sys.argv[1:]) + "\\n")
args = sys.argv[1:]
ids = args[args.index("-i") + 1].split(",") if "-i" in args else [p.stem for p in sorted(root.glob("*.csv"))]
if "pmon" in args:
    print((root / "pmon.txt").read_text(), end="")
elif any(a.startswith("--query-gpu=index") for a in args):
    for n, i in enumerate(sorted(p.stem for p in root.glob("*.csv"))):
        if i in ids:
            row = (root / (i + ".csv")).read_text().strip().split(", ")
            print(", ".join([str(n), row[0], row[7], row[8]]))
else:
    for i in ids:
        print((root / (i + ".csv")).read_text().strip())
"""


def _w(p, text):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text if text.endswith("\n") or text == "" else text + "\n")


def _dev(root, slot, vendor, device, driver, card=None, cls="0x030000", status="active", sub=("0x1043", "0x19dd")):
    d = root / "sys/bus/pci/devices" / slot
    _w(d / "class", cls)
    _w(d / "vendor", vendor)
    _w(d / "device", device)
    _w(d / "subsystem_vendor", sub[0])
    _w(d / "subsystem_device", sub[1])
    _w(d / "power/runtime_status", status)
    if driver:
        (root / "sys/bus/pci/drivers" / driver).mkdir(parents=True, exist_ok=True)
        os.symlink(f"../../../bus/pci/drivers/{driver}", d / "driver")
    if card is not None:
        (d / f"drm/card{card}/card{card}-DP-1").mkdir(parents=True)     # a connector, not a card
        (d / f"drm/renderD{128 + card}").mkdir(parents=True)
    return d


def _nvidia(root, slot, card, model, csv, status="active", device="0x28e0"):
    d = _dev(root, slot, "0x10de", device, "nvidia", card, status=status)
    _w(root / f"proc/driver/nvidia/gpus/{slot}/information", f"Model: \t\t {model}\nIRQ:   \t\t 50\nBus Location: \t {slot}")
    # nvidia-smi's own PCI id format: an 8-digit domain
    _w(root / "smi" / f"{slot}.csv", "0000" + slot.upper() + ", " + csv)
    return d


def _amd(root, slot, device, card, busy, vram, vram_total, gtt=None, gtt_total=None, temps=(("edge", 52000),),
         power=None, vram_vendor=None, metrics_rev=None, status="active", sub=("0x1043", "0x19dd")):
    d = _dev(root, slot, "0x1002", device, "amdgpu", card, status=status, sub=sub)
    _w(d / "gpu_busy_percent", str(busy))
    _w(d / "mem_info_vram_used", str(vram))
    _w(d / "mem_info_vram_total", str(vram_total))
    if gtt is not None:
        _w(d / "mem_info_gtt_used", str(gtt))
        _w(d / "mem_info_gtt_total", str(gtt_total))
    if vram_vendor:
        _w(d / "mem_info_vram_vendor", vram_vendor)
    if metrics_rev:
        (d / "gpu_metrics").write_bytes(bytes([0x40, 0, metrics_rev[0], metrics_rev[1]]) + bytes(60))
    h = d / f"hwmon/hwmon{card + 4}"
    _w(h / "name", "amdgpu")
    for n, (label, v) in enumerate(temps, 1):
        _w(h / f"temp{n}_input", str(v))
        _w(h / f"temp{n}_label", label)
    if power:
        name, v = power
        _w(h / name, str(v))
        _w(h / "power1_label", "PPT")
    return d


GIB = 1 << 30
MIB = 1 << 20
MACHINES = ("laptop", "amd-desktop", "intel-laptop", "two-nvidia", "no-gpu")


def build(tmp, machine, nvidia_asleep=False, smi_present=True):
    """A fake machine under tmp/<machine>; returns its root. Values chosen so each reads to round numbers."""
    root = Path(tmp) / machine
    root.mkdir(parents=True)
    _w(root / "usr/share/hwdata/pci.ids", PCI_IDS)
    (root / "proc").mkdir()
    _dev(root, "0000:00:00.0", "0x1022", "0x14b5", None, cls="0x060000")     # a host bridge: not a GPU
    _dev(root, "0000:04:00.0", "0x14e4", "0x1681", "tg3", cls="0x020000")    # NIC with a GPU's device id elsewhere
    nv_status = "suspended" if nvidia_asleep else "active"
    if machine == "laptop":
        # the RTX at 1800 of 3000 MHz, 50 % busy: weighted 50 * min(1, 1800 / 1800) = 50
        _nvidia(root, "0000:01:00.0", 1, "NVIDIA GeForce RTX 4060 Laptop GPU",
                "NVIDIA GeForce RTX 4060 Laptop GPU, 50, 2048, 8188, 45, 18.50, 1800, 3000", status=nv_status)
        _amd(root, "0000:36:00.0", "0x1681", 2, busy=7, vram=256 * MIB, vram_total=512 * MIB, gtt=768 * MIB,
             gtt_total=7 * GIB + 512 * MIB, temps=(("edge", 58000),), power=("power1_input", 23000000),
             metrics_rev=(2, 2))
    elif machine == "amd-desktop":
        _amd(root, "0000:03:00.0", "0x744c", 0, busy=63, vram=6 * GIB, vram_total=24 * GIB,
             temps=(("edge", 61000), ("junction", 75000), ("mem", 70000)), power=("power1_average", 212000000),
             vram_vendor="samsung", metrics_rev=(1, 3), sub=("0x1da2", "0xe471"))
    elif machine == "intel-laptop":
        d = _dev(root, "0000:00:02.0", "0x8086", "0x46a6", "i915", 0, sub=("0x17aa", "0x3a2b"))
        card = d / "drm/card0"
        for f, v in (("gt_act_freq_mhz", 700), ("gt_RPn_freq_mhz", 100), ("gt_RP0_freq_mhz", 1300),
                     ("gt_min_freq_mhz", 100), ("gt_max_freq_mhz", 1300)):
            _w(card / f, str(v))
    elif machine == "two-nvidia":
        _nvidia(root, "0000:01:00.0", 0, "NVIDIA GeForce RTX 4090",
                "NVIDIA GeForce RTX 4090, 90, 20480, 24564, 71, 410.00, 2700, 3000", device="0x2684")
        _nvidia(root, "0000:02:00.0", 1, "NVIDIA GeForce RTX 4060",
                "NVIDIA GeForce RTX 4060, 10, 1024, 8188, 40, 20.00, 900, 3000", device="0x2882", status=nv_status)
    elif machine == "no-gpu":
        # a GPU handed to a virtual machine: vfio-pci, no DRM card
        _dev(root, "0000:05:00.0", "0x10de", "0x2684", "vfio-pci")
    if smi_present:
        _w(root / "smi/nvidia-smi", SMI)
        (root / "smi/nvidia-smi").chmod(0o755)
        _w(root / "smi/pmon.txt", "# gpu         pid   type     sm    mem    enc    dec    jpg    ofa    command\n"
                                  "# Idx           #    C/G      %      %      %      %      %      %    name\n"
                                  "    0       4242     G      40      5      -      -      -      -    game bin\n"
                                  "    0       4343     G      -      -      -      -      -      -    kwin_wayland\n"
                                  "    0       4444     G       0      0      -      -      -      -    Xwayland\n")
    return root


def smi_path(root):
    p = Path(root) / "smi/nvidia-smi"
    return str(p) if p.exists() else ""


def smi_calls(root):
    p = Path(root) / "smi/calls.log"
    return p.read_text().splitlines() if p.exists() else []


def add_drm_client(root, pid, comm, fd, pdev, engines, target="/dev/dri/renderD129"):
    """A process with a DRM client: /proc/<pid>/fd/<fd> -> target, its fdinfo with these engine ns."""
    p = Path(root) / "proc" / str(pid)
    (p / "fd").mkdir(parents=True, exist_ok=True)
    _w(p / "comm", comm)
    link = p / "fd" / str(fd)
    if not link.is_symlink():
        os.symlink(target, link)
    lines = ["pos:\t0", "flags:\t02100002", "drm-driver:\tamdgpu", f"drm-client-id:\t{pid}{fd}", f"drm-pdev:\t{pdev}"]
    lines += [f"drm-engine-{e}:\t{ns} ns" for e, ns in engines.items()]
    _w(p / "fdinfo" / str(fd), "\n".join(lines))
