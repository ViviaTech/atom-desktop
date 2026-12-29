"""Track 2B native/shader/config performance hotfix tests:
  - Atom.Native FileWatch: coalesced WatchHub::refresh(), atomic rename re-arming, rapid add/remove safety
  - Atom.Native Memory: QML singleton trim() works cleanly in QML and with null QQmlEngine
  - Aurora GLSL: dark-mode peak approximation matches exact auroraField() within < 1e-4 across all aspects/palettes
  - atom-glass FrostShrink: conservative 120-frame / 4x-area texture shrink without thrashing
  - atom-settings --kconfig-batch + atom/kde.py kde_set() + UrlInterceptor construction-time pre-filtering
"""
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

from atom import changes, kde, util  # noqa: E402


def _pkg_cflags(pkg):
    if not shutil.which("pkg-config"):
        return None
    r = subprocess.run(["pkg-config", "--cflags", "--libs", pkg], capture_output=True, text=True)
    return r.stdout.split() if r.returncode == 0 else None


def _qt_moc():
    for cand in ("/usr/lib/qt6/moc", "/usr/lib/qt6/libexec/moc", shutil.which("moc-qt6"), shutil.which("moc")):
        if cand and Path(cand).is_file():
            return str(cand)
    return None


def _moc_includes(flags):
    return [f for f in flags if f.startswith("-I")]


class FileWatchTests(unittest.TestCase):
    """WatchHub::refresh() coalesces bursts of add()/remove()/changedAt() while keeping atomic rename and
    destruction safety intact."""

    @unittest.skipUnless(shutil.which("g++") and _qt_moc() and _pkg_cflags("Qt6Core") and _pkg_cflags("Qt6Qml"),
                         "needs g++, Qt6 moc, Qt6Core, Qt6Qml")
    def test_coalescing_atomic_rename_and_destruction_safety(self):
        flags = _pkg_cflags("Qt6Core") + _pkg_cflags("Qt6Qml")
        moc = _qt_moc()
        src = ROOT / "pkg/atom-native/src"
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            subprocess.run([moc, *_moc_includes(flags), str(src / "filewatch.h"), "-o", str(t / "moc_filewatch.cpp")], check=True)
            (t / "test_fw.cpp").write_text(r"""
#include "filewatch.h"
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <cstdio>
#include <memory>
#include <vector>

static void pump(int ms = 40) {
    QElapsedTimer t;
    t.start();
    while (t.elapsed() < ms) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
    }
}

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const QString dir = QString::fromLocal8Bit(argv[1]);

    // 1. Burst of 50 FileWatch additions in one turn coalesces to a single WatchHub::refresh()!
    const quint64 r0 = FileWatch::refreshCount();
    std::vector<std::unique_ptr<FileWatch>> watches;
    for (int i = 0; i < 50; ++i) {
        const QString p = dir + QStringLiteral("/f%1.json").arg(i);
        QFile f(p);
        f.open(QIODevice::WriteOnly);
        f.write("{}");
        f.close();
        auto w = std::make_unique<FileWatch>();
        w->setPath(p);
        watches.push_back(std::move(w));
    }
    if (FileWatch::refreshCount() != r0) {
        std::fprintf(stderr, "refresh ran synchronously during burst: %llu -> %llu\n",
                     qulonglong(r0), qulonglong(FileWatch::refreshCount()));
        return 1;
    }
    QCoreApplication::processEvents();
    const quint64 r1 = FileWatch::refreshCount();
    if (r1 - r0 != 1) {
        std::fprintf(stderr, "expected 1 coalesced refresh for 50 adds, got %llu\n", qulonglong(r1 - r0));
        return 2;
    }

    // 2. Rapid add + immediate destruction before queued refresh runs: no dangling pointer, single refresh
    const quint64 r2 = FileWatch::refreshCount();
    {
        std::vector<std::unique_ptr<FileWatch>> transient;
        for (int i = 0; i < 40; ++i) {
            auto w = std::make_unique<FileWatch>();
            w->setPath(dir + QStringLiteral("/t%1.json").arg(i));
            transient.push_back(std::move(w));
        }
        // Destroy all 40 BEFORE processing events!
    }
    QCoreApplication::processEvents();
    const quint64 r3 = FileWatch::refreshCount();
    if (r3 - r2 != 1) {
        std::fprintf(stderr, "expected 1 coalesced refresh for transient add/destroy, got %llu\n", qulonglong(r3 - r2));
        return 3;
    }
    watches.clear();
    QCoreApplication::processEvents();

    // 3. Atomic rename detection + re-arming + subsequent in-place write
    const QString target = dir + QStringLiteral("/atomic.json");
    {
        QFile f(target);
        f.open(QIODevice::WriteOnly);
        f.write("v0");
    }
    FileWatch w;
    int changes = 0;
    QObject::connect(&w, &FileWatch::changed, &w, [&] { ++changes; });
    w.setPath(target);
    QCoreApplication::processEvents();
    if (changes != 0 || w.read() != QLatin1String("v0")) {
        std::fprintf(stderr, "initial state wrong: changes=%d read=%s\n", changes, qPrintable(w.read()));
        return 4;
    }

    auto atomicWrite = [&](const char *data) {
        const QString tmpPath = dir + QStringLiteral("/.atomic.tmp");
        QFile f(tmpPath);
        f.open(QIODevice::WriteOnly | QIODevice::Truncate);
        f.write(data);
        f.close();
        ::rename(QFile::encodeName(tmpPath).constData(), QFile::encodeName(target).constData());
    };

    atomicWrite("v1-rename");
    pump(150);
    if (changes < 1 || w.read() != QLatin1String("v1-rename")) {
        std::fprintf(stderr, "first atomic rename missed: changes=%d read=%s\n", changes, qPrintable(w.read()));
        return 5;
    }
    const int after1 = changes;

    atomicWrite("v2-rename-longer");
    pump(150);
    if (changes <= after1 || w.read() != QLatin1String("v2-rename-longer")) {
        std::fprintf(stderr, "second atomic rename missed: changes=%d read=%s\n", changes, qPrintable(w.read()));
        return 6;
    }
    const int after2 = changes;

    // In-place write after rename proves the file watch itself was re-armed
    {
        QFile f(target);
        f.open(QIODevice::WriteOnly | QIODevice::Truncate);
        f.write("v3-inplace-write-ok");
    }
    pump(150);
    if (changes <= after2 || w.read() != QLatin1String("v3-inplace-write-ok")) {
        std::fprintf(stderr, "in-place write after rename missed: changes=%d read=%s\n", changes, qPrintable(w.read()));
        return 7;
    }

    // 4. Write landing BEFORE queued refresh arms inotify is still detected when refresh runs
    const QString early = dir + QStringLiteral("/early.json");
    {
        QFile f(early);
        f.open(QIODevice::WriteOnly);
        f.write("init");
    }
    FileWatch wEarly;
    int earlyChanges = 0;
    QObject::connect(&wEarly, &FileWatch::changed, &wEarly, [&] { ++earlyChanges; });
    wEarly.setPath(early);
    // Write immediately BEFORE pumping events!
    {
        QFile f(early);
        f.open(QIODevice::WriteOnly | QIODevice::Truncate);
        f.write("updated-before-refresh");
    }
    QCoreApplication::processEvents();
    if (earlyChanges != 1 || wEarly.read() != QLatin1String("updated-before-refresh")) {
        std::fprintf(stderr, "early write before refresh missed: changes=%d read=%s\n",
                     earlyChanges, qPrintable(wEarly.read()));
        return 8;
    }

    std::printf("OK refreshes_for_50_adds=%llu\n", qulonglong(r1 - r0));
    return 0;
}
""")
            cmd = ["g++", "-O2", "-std=c++20", "-fPIC", "-I", str(src),
                   str(src / "filewatch.cpp"), str(t / "moc_filewatch.cpp"), str(t / "test_fw.cpp"),
                   "-o", str(t / "test_fw"), *flags]
            built = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            run_dir = t / "watch"
            run_dir.mkdir()
            run = subprocess.run([str(t / "test_fw"), str(run_dir)], capture_output=True, text=True, timeout=30)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn("OK refreshes_for_50_adds=1", run.stdout)


def _native_qml_root():
    for d in (
        Path(os.environ.get("ATOM_NATIVE_QML", "")),
        ROOT / "pkg/atom-native/build/qml",
        Path("/tmp/atom/qml"),
        Path.home() / ".local/lib/qt6/qml",
    ):
        if str(d) and (d / "Atom/Native/libatomnative.so").is_file():
            return d
    return None


def _settings_bin():
    for p in (
        Path(os.environ.get("ATOM_SETTINGS_BIN", "")),
        ROOT / "pkg/atom-settings/build/atom-settings",
        Path("/tmp/atom/bin/atom-settings"),
        Path.home() / ".local/bin/atom-settings",
    ):
        if str(p) and p.is_file():
            return p
    return None


class MemorySingletonTests(unittest.TestCase):
    """Atom.Native Memory.trim() works cleanly in QML and safely when qmlEngine(this) is null."""

    NATIVE_QML = _native_qml_root()

    @unittest.skipUnless(shutil.which("qml6") and _native_qml_root() is not None,
                         "needs qml6 and built Atom.Native")
    def test_memory_trim_in_qml(self):
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            (t / "scene.qml").write_text("""
import QtQuick
import Atom.Native

Item {
    Component.onCompleted: {
        Memory.trim()
        Memory.trim()
    }
    Timer {
        interval: 20
        running: true
        onTriggered: {
            Memory.trim()
            console.warn("MEMORY_TRIM_OK")
            Qt.quit()
        }
    }
}
""")
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_FORCE_STDERR_LOGGING="1",
                       QML_IMPORT_PATH=str(self.NATIVE_QML))
            r = subprocess.run(["qml6", str(t / "scene.qml")], env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("MEMORY_TRIM_OK", r.stderr)
            bad = [ln for ln in r.stderr.splitlines()
                   if "MEMORY_TRIM_OK" not in ln and any(w in ln for w in ("Warning", "Error", "error", "TypeError"))]
            self.assertEqual(bad, [], r.stderr)

    @unittest.skipUnless(shutil.which("g++") and _qt_moc() and _pkg_cflags("Qt6Core") and _pkg_cflags("Qt6Qml"),
                         "needs g++, Qt6 moc, Qt6Core, Qt6Qml")
    def test_memory_trim_without_qml_engine(self):
        flags = _pkg_cflags("Qt6Core") + _pkg_cflags("Qt6Qml")
        moc = _qt_moc()
        src = ROOT / "pkg/atom-native/src"
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            subprocess.run([moc, *_moc_includes(flags), str(src / "memory.h"), "-o", str(t / "moc_memory.cpp")], check=True)
            (t / "test_mem.cpp").write_text("""
#include "memory.h"
int main() {
    Memory m;
    m.trim();
    m.trim();
    return 0;
}
""")
            cmd = ["g++", "-O2", "-std=c++20", "-fPIC", "-I", str(src),
                   str(t / "moc_memory.cpp"), str(t / "test_mem.cpp"),
                   "-o", str(t / "test_mem"), *flags]
            built = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            r = subprocess.run([str(t / "test_mem")], capture_output=True, text=True, timeout=10)
            self.assertEqual(r.returncode, 0, r.stderr)


class AuroraShaderOptimizationTests(unittest.TestCase):
    """aurora/material.glsl eliminates duplicate per-pixel peak evaluation and sqrt/pow calls while
    matching exact auroraField(m, vec2(0.575, 0.35)) to < 1e-4 across all aspects and dark palettes."""

    def test_aurora_source_eliminated_redundant_work(self):
        src = (ROOT / "qml/Atom/materials/aurora/material.glsl").read_text()
        code = re.sub(r"//[^\n]*", "", src)
        # auroraField is called once (never twice per pixel) and uses dot() + r*r instead of 4x length() + pow()
        self.assertEqual(len(re.findall(r"\bauroraField\s*\(", code)), 2)  # definition + single call
        self.assertNotIn("pow(", code)
        self.assertEqual(len(re.findall(r"\blength\s*\(", code)), 1)      # only vig length(w)
        self.assertIn("auroraDarkPeak", code)

    def test_aurora_dark_peak_accuracy(self):
        luma = (0.2126, 0.7152, 0.0722)

        def dot3(a, b):
            return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

        def clamp(x, lo, hi):
            return lo if x < lo else (hi if x > hi else x)

        def mix(a, b, t):
            return a + (b - a) * t

        def mix3(a, b, t):
            return (mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t))

        def boost_sat(c, sat):
            lv = dot3(c, luma)
            return tuple(clamp(lv + (x - lv) * sat, 0.0, 1.0) for x in c)

        def smoothstep(e0, e1, x):
            t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
            return t * t * (3.0 - 2.0 * t)

        def exact_peak(base, p1, p2, p3, ar):
            wx, wy = 0.075 * ar, -0.15
            qx = wx + math.sin(wy * 3.1 + wx * 1.4) * 0.10
            qy = wy + math.cos(wx * 2.6 - wy * 1.7) * 0.09
            d1 = math.hypot((qx - 0.42) * 0.85, (qy + 0.26) * 1.25)
            d2 = math.hypot((qx + 0.46) * 0.80, (qy - 0.30) * 1.20)
            d3 = math.hypot((qx + 0.22) * 0.95, (qy + 0.34) * 1.30)
            d4 = math.hypot((qx - 0.32) * 0.90, (qy - 0.36) * 1.35)
            g1, g2, g3, g4 = (math.exp(-d1 * d1 * 2.35), math.exp(-d2 * d2 * 2.15),
                              math.exp(-d3 * d3 * 2.50), math.exp(-d4 * d4 * 2.80))
            ribbon = math.exp(-pow((qy + qx * 0.44 - math.sin(qx * 2.4) * 0.16) * 3.1, 2.0))
            a, b, c3 = boost_sat(p1, 1.38), boost_sat(p2, 1.38), boost_sat(p3, 1.38)
            c = base
            c = mix3(c, a, clamp(g1 * 0.48 + ribbon * 0.16, 0.0, 0.64))
            c = mix3(c, c3, clamp(g2 * 0.48 * 0.96 + ribbon * 0.12, 0.0, 0.60))
            c = mix3(c, b, clamp(g3 * 0.48 * 0.84 + g4 * 0.48 * 0.55, 0.0, 0.54))
            vig = smoothstep(1.30, 0.22, math.hypot(wx, wy))
            c = mix3(base, c, 0.64 + 0.36 * vig)
            add1 = mix3((1.0, 1.0, 1.0), a, 0.4)
            top = smoothstep(0.75, 0.0, 0.35) * 0.03
            return tuple(c[i] + add1[i] * ribbon * 0.08 + top for i in range(3))

        # Parse coefficients directly from aurora/material.glsl so the test verifies the shipped shader
        src = (ROOT / "qml/Atom/materials/aurora/material.glsl").read_text()
        body = src[src.index("vec3 auroraDarkPeak"):src.index("float auroraLight")]
        vecs = [tuple(float(x) for x in m.groups())
                for m in re.finditer(r"vec4\(\s*([^,]+),\s*([^,]+),\s*([^,]+),\s*([^)]+)\)", body)]
        self.assertEqual(len(vecs), 4)
        mc = re.search(r"float kc = \(\s*([^ ]+)\s*\* u\s*([+-]\s*[^)]+)\)\s*\* u\s*\+\s*([^;]+);", body)
        self.assertIsNotNone(mc, body)
        c2, c1, c0 = float(mc.group(1)), float(mc.group(2).replace(" ", "")), float(mc.group(3))

        def approx_peak(base, p1, p2, p3, ar):
            a, b, c3 = boost_sat(p1, 1.38), boost_sat(p2, 1.38), boost_sat(p3, 1.38)
            u = ar - 1.0
            ks = [(((vecs[0][i] * u + vecs[1][i]) * u + vecs[2][i]) * u + vecs[3][i]) for i in range(4)]
            kc = (c2 * u + c1) * u + c0
            return tuple(ks[0] * base[i] + ks[1] * a[i] + ks[2] * c3[i] + ks[3] * b[i] + kc for i in range(3))

        def hex2rgb(h):
            h = h.lstrip("#")
            return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))

        palettes = [((0.0, 0.0, 0.0), (1.0, 1.0, 1.0), (1.0, 0.0, 0.5), (0.0, 1.0, 0.8))]
        for f in sorted((ROOT / "tests/golden").glob("palette-*.json")):
            for k, p in json.loads(f.read_text()).items():
                if k != "analysis" and p.get("_scheme") != "light":
                    palettes.append((hex2rgb(p["surface_lowest"]), hex2rgb(p["primary"]),
                                     hex2rgb(p["secondary"]), hex2rgb(p["tertiary"])))

        max_err = 0.0
        for base, p1, p2, p3 in palettes:
            for i in range(21):
                ar = i * 0.1
                pe = exact_peak(base, p1, p2, p3, ar)
                pa = approx_peak(base, p1, p2, p3, ar)
                max_err = max(max_err, *(abs(pe[c] - pa[c]) for c in range(3)))
        self.assertLess(max_err, 1e-4, f"auroraDarkPeak max error {max_err:.3e} >= 1e-4")


class FrostShrinkTests(unittest.TestCase):
    """Painter's FrostShrink reclaims oversized RGBA16F frost textures after 120 small frames without thrashing."""

    @unittest.skipUnless(shutil.which("g++") and _pkg_cflags("Qt6Core") and Path("/usr/include/kwin/core/rect.h").is_file(),
                         "needs g++, Qt6Core, KWin headers")
    def test_frost_shrink_state_machine(self):
        flags = _pkg_cflags("Qt6Core") + _pkg_cflags("Qt6Gui")
        src = ROOT / "pkg/atom-glass/src"
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            (t / "test_shrink.cpp").write_text(r"""
#include "painter.h"
#include <cstdio>

int main() {
    using AtomGlass::FrostShrink;
    FrostShrink s;
    QSize cur;

    // 1. Initial large 4K window frost request (960x540 -> 1024x640)
    QSize alloc = s.decide(cur, QSize(960, 540));
    if (alloc != QSize(1024, 640)) {
        std::fprintf(stderr, "initial alloc mismatch: %dx%d\n", alloc.width(), alloc.height());
        return 1;
    }
    cur = alloc;
    s.endFrame(cur);

    // 2. Mixed frame (tiny island + large window): must NOT accumulate smallFrames
    for (int f = 0; f < 200; ++f) {
        if (!s.decide(cur, QSize(64, 32)).isEmpty()) return 2;
        if (!s.decide(cur, QSize(960, 540)).isEmpty()) return 3;
        s.endFrame(cur);
    }
    if (s.smallFrames != 0) {
        std::fprintf(stderr, "mixed frame incremented smallFrames=%d\n", s.smallFrames);
        return 4;
    }

    // 3. Large window closes: 119 consecutive small frames (150x60 vs 1024x640 -> area ratio > 4x) must NOT shrink yet
    for (int f = 0; f < 119; ++f) {
        QSize a1 = s.decide(cur, QSize(100, 50));
        QSize a2 = s.decide(cur, QSize(150, 60));
        if (!a1.isEmpty() || !a2.isEmpty()) {
            std::fprintf(stderr, "shrunk prematurely on frame %d\n", f);
            return 5;
        }
        s.endFrame(cur);
    }
    // Frame 120 finishes the hold window; next frame's decide() triggers shrink to quantized windowMax (256x128)
    if (!s.decide(cur, QSize(100, 50)).isEmpty()) return 6;
    s.endFrame(cur);
    QSize shrunk = s.decide(cur, QSize(100, 50));
    if (shrunk != QSize(256, 128)) {
        std::fprintf(stderr, "expected shrink to 256x128, got %dx%d\n", shrunk.width(), shrunk.height());
        return 7;
    }
    cur = shrunk;
    s.endFrame(cur);

    // 4. Minimum 128x128 quantum never reallocates in a loop even when need is tiny (32x32)
    cur = QSize(128, 128);
    for (int f = 0; f < 300; ++f) {
        QSize a = s.decide(cur, QSize(32, 32));
        if (!a.isEmpty()) {
            std::fprintf(stderr, "128x128 reallocated on frame %d to %dx%d\n", f, a.width(), a.height());
            return 8;
        }
        s.endFrame(cur);
    }
    return 0;
}
""")
            cmd = ["g++", "-O2", "-std=c++23", "-Wall", "-Werror",
                   "-I", str(src), "-I", "/usr/include/kwin",
                   str(t / "test_shrink.cpp"), "-o", str(t / "test_shrink"), *flags]
            built = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(built.returncode, 0, built.stderr)
            r = subprocess.run([str(t / "test_shrink")], capture_output=True, text=True, timeout=10)
            self.assertEqual(r.returncode, 0, r.stderr)


class KConfigBatchAndInterceptorTests(unittest.TestCase):
    """atom-settings --kconfig-batch matches kwriteconfig6, integrates with kde_set() with fallback, and
    UrlInterceptor pre-filters local paths at construction time."""

    BIN = _settings_bin()

    def test_url_interceptor_pre_filters_at_construction(self):
        src = (ROOT / "pkg/atom-settings/src/urlinterceptor.cpp").read_text()
        ctor = src[:src.index("QUrl UrlInterceptor::intercept")]
        intercept = src[src.index("QUrl UrlInterceptor::intercept"):]
        self.assertIn("QFileInfo::exists", ctor)
        self.assertNotIn("QFileInfo::exists", intercept)

    @unittest.skipUnless(_settings_bin() is not None and shutil.which("kwriteconfig6"),
                         "needs built atom-settings and kwriteconfig6")
    def test_kconfig_batch_matches_kwriteconfig6(self):
        groups = {
            ("General",): {
                "FlagTrue": True,
                "FlagFalse": False,
                "Count": 42,
                "Escaped": "a\\b\nc\td",
                "LeadingSpace": "  padded",
                "CommaList": "10,20,30",
                "Keep": "still-here",
            },
            ("Greeter", "Wallpaper", "org.kde.image", "General"): {
                "Image": "file:///tmp/wall paper.png",
                "PreviewImage": "file:///tmp/wall paper.png",
            },
        }
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            rc_batch = t / "nested/dir/batchrc"
            rc_kwrite = t / "nested/dir/kwriterc"
            rc_kwrite.parent.mkdir(parents=True)

            # Seed an existing key to delete
            seed = "[General]\nDropMe=old\nKeep=before\n"
            rc_batch.write_text(seed)
            rc_kwrite.write_text(seed)

            payload = {
                "file": str(rc_batch),
                "notify": False,
                "groups": [
                    [list(g), {k: (str(v).lower() if isinstance(v, bool) else str(v)) for k, v in ks.items()}
                     | ({"DropMe": None, "NeverExisted": None} if g == ("General",) else {})]
                    for g, ks in groups.items()
                ],
            }
            r = subprocess.run([str(self.BIN), "--kconfig-batch"], input=json.dumps(payload),
                               capture_output=True, text=True, timeout=30)
            self.assertEqual(r.returncode, 0, r.stderr)

            # Apply identical operations via kwriteconfig6
            for g, ks in groups.items():
                for k, v in ks.items():
                    cmd = ["kwriteconfig6", "--file", str(rc_kwrite)]
                    for part in g:
                        cmd += ["--group", part]
                    cmd += ["--key", k, str(v).lower() if isinstance(v, bool) else str(v)]
                    subprocess.run(cmd, check=True, capture_output=True)
            for dk in ("DropMe", "NeverExisted"):
                subprocess.run(["kwriteconfig6", "--file", str(rc_kwrite), "--group", "General", "--key", dk, "--delete"],
                               check=True, capture_output=True)

            self.assertEqual(kde.kde_read(rc_batch), kde.kde_read(rc_kwrite))
            self.assertNotIn("DropMe", kde.kde_read(rc_batch).get(("General",), {}))

            # notify=True works cleanly headless
            r_notify = subprocess.run([str(self.BIN), "--kconfig-batch"],
                                      input=json.dumps({"file": str(rc_batch), "notify": True,
                                                        "groups": [[["General"], {"Notified": "yes"}]]}),
                                      capture_output=True, text=True, timeout=30)
            self.assertEqual(r_notify.returncode, 0, r_notify.stderr)
            self.assertEqual(kde.kde_read(rc_batch)[("General",)]["Notified"], "yes")

            # Invalid payloads fail non-zero cleanly
            for bad in ("not json", "{}", json.dumps({"file": str(rc_batch), "groups": [[[], {"a": "1"}]]})):
                r_bad = subprocess.run([str(self.BIN), "--kconfig-batch"], input=bad,
                                       capture_output=True, text=True, timeout=30)
                self.assertNotEqual(r_bad.returncode, 0, bad)

    @unittest.skipUnless(_settings_bin() is not None, "needs built atom-settings")
    def test_kde_set_uses_batch_and_falls_back_on_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            state = home / ".local/state/rice"
            bin_dir = home / ".local/bin"
            bin_dir.mkdir(parents=True)
            (bin_dir / "atom-settings").symlink_to(self.BIN)

            with mock.patch.object(util, "HOME", home), mock.patch.object(util, "STATE", state), \
                    mock.patch.object(kde, "HOME", home), mock.patch.object(util, "run") as mock_run:
                changed = kde.kde_set("testrc", {
                    "Round-Corners": {
                        "OutlineColor": "10,20,30",
                        "OutlineColor2": "15,25,35",
                        "OutlineThickness": 2,
                    },
                    ("Round-Corners", "Output DP-1"): {
                        "OutlineColor": "40,50,60",
                        "InactiveOutlineColor": "70,80,90",
                    },
                })
                self.assertTrue(changed)
                # Batch succeeded: kwriteconfig6 (util.run) was NOT spawned at all!
                mock_run.assert_not_called()
                got = kde.kde_read(home / ".config/testrc")
                self.assertEqual(got[("Round-Corners",)]["OutlineColor"], "10,20,30")
                self.assertEqual(got[("Round-Corners",)]["OutlineThickness"], "2")
                self.assertEqual(got[("Round-Corners", "Output DP-1")]["OutlineColor"], "40,50,60")
                # changes.json recorded the prior values
                rec = json.loads((state / "changes.json").read_text())
                self.assertEqual(rec["keys"]["~/.config/testrc"]["Round-Corners"]["OutlineThickness"], [None, "2"])

            # Small writes below BATCH_MIN_KEYS use kwriteconfig6 directly (lower spawn latency)
            with mock.patch.object(util, "HOME", home), mock.patch.object(util, "STATE", state), \
                    mock.patch.object(kde, "HOME", home), mock.patch.object(util, "run") as mock_run:
                changed = kde.kde_set("smallrc", {"General": {"OnlyOne": "1"}})
                self.assertTrue(changed)
                self.assertEqual(mock_run.call_count, 1)
                self.assertEqual(mock_run.call_args_list[0].args[0], "kwriteconfig6")

            # Now replace helper with a failing script and confirm clean fallback to kwriteconfig6
            (bin_dir / "atom-settings").unlink()
            fake = bin_dir / "atom-settings"
            fake.write_text("#!/bin/sh\nexit 1\n")
            fake.chmod(0o755)
            with mock.patch.object(util, "HOME", home), mock.patch.object(util, "STATE", state), \
                    mock.patch.object(kde, "HOME", home), mock.patch.object(util, "warn"), \
                    mock.patch.object(util, "run") as mock_run:
                changed = kde.kde_set("testrc", {"General": {f"K{i}": str(i) for i in range(kde.BATCH_MIN_KEYS)}})
                self.assertTrue(changed)
                self.assertEqual(mock_run.call_count, kde.BATCH_MIN_KEYS)
                self.assertEqual(mock_run.call_args_list[0].args[0], "kwriteconfig6")


if __name__ == "__main__":
    unittest.main()
