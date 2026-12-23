/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "material.h"
#include "atom-material-shader.h"
#include "glasseffect.h"

#include "core/output.h"
#include "core/renderbackend.h"
#include "core/rendertarget.h"
#include "core/renderviewport.h"
#include "effect/effect.h"
#include "effect/effecthandler.h"
#include "effect/effectwindow.h"
#include "opengl/eglcontext.h"
#include "opengl/glframebuffer.h"
#include "opengl/glshader.h"
#include "opengl/glshadermanager.h"
#include "opengl/gltexture.h"
#include "opengl/glvertexbuffer.h"
#include "scene/surfaceitem.h"
#include "scene/windowitem.h"
#include "window.h"

#include <QColor>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QMatrix4x4>
#include <QMetaEnum>
#include <QVector2D>

#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <optional>
#include <tuple>
#include <vector>

namespace AtomGlass
{

using namespace KWin;

namespace
{

constexpr int kSupportedFormat = 1;
constexpr qint64 kMaxShaderBytes = 256LL * 1024;    // a material's GLSL file, at most (atom/material_kit.py: 64 KiB)

// the contract's legacy modes (before materials were plugins): the built-ins by number
const char *builtinForMode(int mode)
{
    static const char *const ids[] = {"solid", "satin", "aurora", "matte", "none"};
    return mode >= 0 && mode < 5 ? ids[mode] : nullptr;
}

const char *builtinFragment(const QString &id)
{
    for (const BuiltinMaterial &b : kBuiltinMaterials) {
        if (id == QLatin1String(b.id)) {
            return b.fragment;
        }
    }
    return nullptr;
}

QVector4D parseParams(const QJsonObject &obj)
{
    const QJsonArray a = obj.value(QStringLiteral("params")).toArray();
    float v[4] = {0.0f, 0.0f, 0.0f, 0.0f};
    for (int i = 0; i < 4 && i < a.size(); ++i) {
        const double d = a.at(i).toDouble(0.0);
        v[i] = std::isfinite(d) ? float(d) : 0.0f;
    }
    return QVector4D(v[0], v[1], v[2], v[3]);
}

QString resolveContractPath()
{
    const QString envPath = qEnvironmentVariable("ATOM_WINDOW_MATERIALS");
    if (!envPath.isEmpty()) {
        return QFileInfo(envPath).absoluteFilePath();
    }
    QString stateHome = qEnvironmentVariable("XDG_STATE_HOME");
    if (stateHome.isEmpty()) {
        stateHome = QDir::homePath() + QStringLiteral("/.local/state");
    }
    return QFileInfo(stateHome + QStringLiteral("/rice/window-materials.json")).absoluteFilePath();
}

float parseFiniteFloat(const QJsonObject &obj, QStringView key, float fallback)
{
    const QJsonValue v = obj.value(key);
    if (!v.isDouble()) {
        return fallback;
    }
    const double d = v.toDouble();
    return std::isfinite(d) ? float(d) : fallback;
}

QVector4D parseColor(const QJsonObject &obj, QStringView key)
{
    const QJsonValue v = obj.value(key);
    if (v.isString()) {
        const QColor c = QColor::fromString(v.toString());
        if (c.isValid()) {
            return QVector4D(float(c.redF()), float(c.greenF()), float(c.blueF()), 1.0f);
        }
    }
    return QVector4D(0.0f, 0.0f, 0.0f, 1.0f);
}


// The contract's `fade`: {"ms": its length before KWin's animation speed, "curve": a QML Easing name (QEasingCurve's
// types by the same names)}: how Plasma's image wallpaper fades to a new picture (atom/kde.py reads it from Plasma).
void parseFade(const QJsonObject &root, int *ms, QEasingCurve *curve)
{
    const QJsonObject fade = root.value(QStringLiteral("fade")).toObject();
    *ms = std::clamp(int(std::lround(parseFiniteFloat(fade, u"ms", 1000.0f))), 0, 5000);
    const QByteArray name = fade.value(QStringLiteral("curve")).toString().toLatin1();
    bool ok = false;
    const int type = QMetaEnum::fromType<QEasingCurve::Type>().keyToValue(name.isEmpty() ? "Linear" : name.constData(), &ok);
    *curve = QEasingCurve(ok && type >= 0 && type < QEasingCurve::Custom ? QEasingCurve::Type(type) : QEasingCurve::Linear);
}

bool isExcludedWindowType(const EffectWindow *w)
{
    return w->isDesktop() || w->isDock() || w->isPopupWindow() || w->isPopupMenu()
        || w->isDropdownMenu() || w->isMenu() || w->isTooltip() || w->isNotification()
        || w->isCriticalNotification() || w->isOnScreenDisplay() || w->isSplash()
        || w->isAppletPopup() || w->isComboBox() || w->isDNDIcon()
        || w->isLockScreen() || w->isInputMethod() || w->isOutline();
}

bool isCornerCandidate(const EffectWindow *w)
{
    if (!w || w->isDeleted() || !w->isVisible() || w->isMinimized()) {
        return false;
    }
    if (!w->isNormalWindow() && !w->isDialog()) {
        return false;
    }
    if (isExcludedWindowType(w)) {
        return false;
    }
    const RectF f = w->frameGeometry();
    return f.isValid() && !f.isEmpty();
}

bool windowHasAlpha(const EffectWindow *w)
{
    // Server-side decorations with alpha (e.g. Klassy's translucent titlebars) need the underlay
    // even when the client surface itself is opaque.
    if (w->hasDecoration() && w->decorationHasAlpha()) {
        return true;
    }
    const WindowItem *item = w->windowItem();
    const SurfaceItem *surface = item ? item->surfaceItem() : nullptr;
    if (!surface || !surface->hasAlphaChannel()) {
        return false;
    }
    // Skip clients whose buffer has an alpha channel but explicitly mark their entire surface opaque.
    const RectF r = surface->rect();
    if (!r.isEmpty() && surface->opaque().contains(r)) {
        return false;
    }
    return true;
}

// How much of a picture goes up to its texture per step (~0.3-0.8 ms of KWin's thread), and how far apart the
// steps are (about one per frame: the GPU takes each band in before the next comes). A 4K picture: 8 steps.
constexpr qsizetype kUploadStepBytes = 4 << 20;
constexpr int kUploadStepMs = 8;

// The one place a picture's pixels get their texture format, picked so GLTexture::update takes them as they
// are (no conversion on KWin's thread). A picture is 8-bit sRGB on every screen: the material's shader turns what
// it draws into the screen's own colours (screen.glsl).
QImage::Format uploadFormat(bool alpha, bool bgra)
{
    if (bgra) {
        return alpha ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32;
    }
    return alpha ? QImage::Format_RGBA8888_Premultiplied : QImage::Format_RGBX8888;
}

} // namespace

// Where one window's underlay goes, the same for each layer drawn there (its vertices are bound).
struct DrawGeometry
{
    const RenderViewport *viewport = nullptr;
    const ScreenColours *colours = nullptr;
    GLVertexBuffer *vbo = nullptr;
    int vertices = 0;
    RectF item;             // the window as drawn, logical px
    QPointF screenPos;      // its top-left on its screen
    QSizeF screenSize;
    double scale = 1.0;
    float radius = -1.0f;
};

// One picture decoding on a worker thread. The worker reads and writes only this, never the MaterialUnderlay;
// the main thread reads the result once the worker has posted it back.
struct PictureJob
{
    QString path;
    QSize limit;                    // the output in device px: never decoded bigger (picTex covers the screen)
    bool bgra = false;              // the GL context takes BGRA textures (KWin's own upload format then)
    std::atomic_bool cancelled{false};
    QImage image;                   // the result, in uploadFormat()
    QString error;
    qint64 size = -1;
    QDateTime modified;
    qint64 decodeNs = 0;
};

namespace
{

// Runs on a worker thread.
void decodePicture(PictureJob &job)
{
    if (job.cancelled.load()) {
        return;
    }
    QElapsedTimer timer;
    timer.start();
    const QFileInfo fi(job.path);
    job.size = fi.size();
    job.modified = fi.lastModified();

    QImageReader reader(job.path);
    reader.setAutoTransform(true);
    const QSize stored = reader.size();
    if (stored.isValid() && !job.limit.isEmpty()) {
        QSize limit = job.limit;
        if (reader.transformation() & QImageIOHandler::TransformationRotate90) {
            limit.transpose();
        }
        // each side on its own: the shader stretches the picture over the screen anyway
        if (stored.width() > limit.width() || stored.height() > limit.height()) {
            reader.setScaledSize(stored.boundedTo(limit));
        }
    }
    QImage img = reader.read();
    if (img.isNull()) {
        job.error = reader.errorString();
        return;
    }
    if (job.cancelled.load()) {
        return;
    }
    const QImage::Format format = uploadFormat(img.hasAlphaChannel(), job.bgra);
    if (img.format() != format) {
        img.convertTo(format);
    }
    job.image = std::move(img);
    job.decodeNs = timer.nsecsElapsed();
}

} // namespace

MaterialUnderlay::MaterialUnderlay(const std::shared_ptr<EglContext> &context)
    : m_context(context)
    , m_contractPath(resolveContractPath())
{
    m_reloadTimer.setSingleShot(true);
    m_reloadTimer.setInterval(20);
    connect(&m_reloadTimer, &QTimer::timeout, this, [this]() {
        reload(false);
    });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &MaterialUnderlay::scheduleReload);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &MaterialUnderlay::scheduleReload);

    // Two decoders at most (several screens' pictures at login); idle threads end after 30 s.
    m_decoders.setMaxThreadCount(2);
    m_decoders.setObjectName(QStringLiteral("atom-glass pictures"));
    // Each step yields to KWin's event loop, so a frame waits for one step at most.
    m_uploadTimer.setSingleShot(true);
    m_uploadTimer.setInterval(kUploadStepMs);
    connect(&m_uploadTimer, &QTimer::timeout, this, &MaterialUnderlay::uploadStep);
    // The fades end between frames: this wakes when the next one is due.
    m_fadeTimer.setSingleShot(true);
    m_fadeTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_fadeTimer, &QTimer::timeout, this, &MaterialUnderlay::updateFades);

    reload(true);
}

MaterialUnderlay::~MaterialUnderlay()
{
    // A decode in flight never touches this object, but it posts its result back here: let it end first
    // (the ones not started yet never run). What it posts dies with this object, unread.
    int decoding = 0;
    int uploading = 0;
    for (auto &[path, pic] : m_pictures) {
        if (pic.job) {
            pic.job->cancelled = true;
            ++decoding;
        }
        uploading += pic.image.isNull() ? 0 : 1;
    }
    QElapsedTimer waited;
    waited.start();
    m_decoders.clear();
    m_decoders.waitForDone();
    if (decoding || uploading) {
        qCDebug(ATOM_GLASS).noquote() << QStringLiteral("unloading with %1 picture(s) decoding and %2 going up; waited %3 ms")
                                             .arg(decoding)
                                             .arg(uploading)
                                             .arg(waited.nsecsElapsed() / 1e6, 0, 'f', 1);
    }

    if (!m_pictures.empty() || m_dummy || m_warmTarget || !m_programs.empty()) {
        std::ignore = m_context->makeCurrent();
        m_pictures.clear();
        m_dummy.reset();
        m_warmFramebuffer.reset();
        m_warmTarget.reset();
        m_programs.clear();
    }
}

void MaterialUnderlay::updateWatches()
{
    const QFileInfo fi(m_contractPath);
    const QString targetDir = fi.absolutePath();

    // Watch the contract file itself when present (atomic renames drop the old inode watch).
    if (fi.exists() && !m_watcher.files().contains(m_contractPath)) {
        m_watcher.addPath(m_contractPath);
    }

    // Watch the contract's directory, or its nearest existing ancestor if not created yet.
    QDir dir(targetDir);
    while (!dir.exists()) {
        if (!dir.cdUp()) {
            return;
        }
    }
    const QString existingDir = dir.absolutePath();
    if (!m_watcher.directories().contains(existingDir)) {
        m_watcher.addPath(existingDir);
    }
    // Drop any ancestor watches once the exact target directory exists and is watched.
    if (existingDir == targetDir) {
        const QStringList watchedDirs = m_watcher.directories();
        for (const QString &d : watchedDirs) {
            if (d != targetDir) {
                m_watcher.removePath(d);
            }
        }
    }
}

void MaterialUnderlay::scheduleReload()
{
    updateWatches();
    m_reloadTimer.start();
}

void MaterialUnderlay::clearContract()
{
    m_radius = 14.0f;
    m_fadeMs = 1000;
    m_fadeCurve = QEasingCurve(QEasingCurve::Linear);
    m_exclude.clear();
    m_outputs.clear();
    m_hasActive = false;
    m_hasLiquid = false;
}

void MaterialUnderlay::reload(bool initial)
{
    updateWatches();

    QFile file(m_contractPath);
    const bool exists = file.exists();
    QByteArray raw;
    if (exists && file.open(QIODevice::ReadOnly)) {
        raw = file.readAll();
    }

    if (!initial && exists == m_hadFile && raw == m_lastRaw) {
        return;
    }
    m_hadFile = exists;
    m_lastRaw = raw;

    clearContract();

    if (exists && !raw.isEmpty()) {
        QJsonParseError err{};
        const QJsonDocument doc = QJsonDocument::fromJson(raw, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject()) {
            qCWarning(ATOM_GLASS) << "bad window-materials.json:" << err.errorString();
        } else {
            const QJsonObject root = doc.object();
            const QJsonValue fmt = root.value(QStringLiteral("format"));
            if (!fmt.isDouble() || fmt.toDouble() != double(kSupportedFormat)) {
                qCWarning(ATOM_GLASS) << "unsupported window-materials.json format:" << fmt;
            } else {
                m_radius = parseFiniteFloat(root, u"radius", 14.0f);
                parseFade(root, &m_fadeMs, &m_fadeCurve);

                const QJsonArray excl = root.value(QStringLiteral("exclude")).toArray();
                for (const QJsonValue &v : excl) {
                    if (v.isString()) {
                        const QString s = v.toString().trimmed().toLower();
                        if (!s.isEmpty()) {
                            m_exclude.insert(s);
                        }
                    }
                }

                const QJsonObject outputs = root.value(QStringLiteral("outputs")).toObject();
                for (auto it = outputs.constBegin(); it != outputs.constEnd(); ++it) {
                    if (!it.value().isObject()) {
                        continue;
                    }
                    const QJsonObject o = it.value().toObject();
                    // Liquid glass: {"liquid": {"glass": "glass" | "pane" | "card", ...}} (mode -1: no underlay)
                    // Clear (true transparency): {"transparent": true} (mode -1: sharp passthrough over KWin blur)
                    const QJsonValue liquidVal = o.value(QStringLiteral("liquid"));
                    const bool liquid = liquidVal.isObject() || (liquidVal.isBool() && liquidVal.toBool());
                    const bool transparent = !liquid && o.value(QStringLiteral("transparent")).toBool(false);
                    const QJsonValue modeVal = o.value(QStringLiteral("mode"));
                    int mode = -1;
                    if (modeVal.isDouble() && std::isfinite(modeVal.toDouble())) {
                        mode = int(std::lround(modeVal.toDouble()));
                    }
                    // which shader: a material someone added (its GLSL file), else a built-in by id (or, from an
                    // older contract, by mode); mode -1 and no shader: nothing under the windows (Blur)
                    QString program;
                    if (!liquid && !transparent) {
                        const QString shader = o.value(QStringLiteral("shader")).toString();
                        const QString id = o.value(QStringLiteral("material")).toString();
                        if (!shader.isEmpty()) {
                            program = QStringLiteral("file:") + QFileInfo(shader).absoluteFilePath();
                        } else if (mode >= 0 && builtinFragment(id)) {
                            program = QStringLiteral("builtin:") + id;
                        } else if (const char *byMode = builtinForMode(mode)) {
                            program = QStringLiteral("builtin:") + QLatin1String(byMode);
                        } else {
                            continue;
                        }
                    }

                    OutputMaterial mat;
                    mat.mode = mode;
                    mat.program = program;
                    mat.liquid = liquid;
                    mat.transparent = transparent;
                    const float tintAlpha = std::clamp(parseFiniteFloat(o, u"tintAlpha", 0.0f), 0.0f, 1.0f);
                    if (tintAlpha > 0.001f && o.contains(QStringLiteral("tint"))) {
                        const QVector4D tc = parseColor(o, u"tint");
                        mat.tint = QVector4D(tc.x(), tc.y(), tc.z(), tintAlpha);
                    }
                    if (liquid && liquidVal.isObject()) {
                        const QJsonObject lo = liquidVal.toObject();
                        const QString kind = lo.value(QStringLiteral("glass")).toString();
                        mat.liquidGlass = (kind == QStringLiteral("glass"));
                        mat.liquidPane = (kind != QStringLiteral("card") && !mat.liquidGlass);
                        // the place's own colour, amount and frost, where it has them
                        mat.liquidFrost = std::clamp(parseFiniteFloat(lo, u"frost", -1.0f), -1.0f, 24.0f);
                        mat.liquidAmount = std::clamp(parseFiniteFloat(lo, u"amount", -1.0f), -1.0f, 1.0f);
                        if (lo.contains(QStringLiteral("color"))) {
                            mat.liquidColour = parseColor(lo, u"color");
                            mat.liquidColour.setW(1.0f);
                        }
                        const float lta = std::clamp(parseFiniteFloat(lo, u"tintAlpha", 0.0f), 0.0f, 1.0f);
                        if (lta > 0.001f && lo.contains(QStringLiteral("tint"))) {
                            const QVector4D tc = parseColor(lo, u"tint");
                            mat.tint = QVector4D(tc.x(), tc.y(), tc.z(), lta);
                        }
                    }
                    m_hasLiquid |= (liquid || transparent);
                    mat.light = o.value(QStringLiteral("light")).toBool(false);
                    mat.opaque = o.value(QStringLiteral("opaque")).toBool(true);
                    mat.veil = std::clamp(parseFiniteFloat(o, u"veil", 0.0f), 0.0f, 1.0f);
                    mat.grain = std::clamp(parseFiniteFloat(o, u"grain", 0.0f), 0.0f, 1.0f);
                    // its pictures by name (which ones it reads, its shader says: below); an older contract had
                    // one, `picture` (the frost for mode 3, the wallpaper for mode 4)
                    const QString picture = o.value(QStringLiteral("picture")).toString();
                    mat.frost = o.contains(QStringLiteral("frost")) ? o.value(QStringLiteral("frost")).toString() : picture;
                    mat.wallpaper = o.contains(QStringLiteral("wallpaper")) ? o.value(QStringLiteral("wallpaper")).toString()
                                                                            : picture;
                    mat.params = parseParams(o);
                    mat.baseColor = parseColor(o, u"surface_lowest");
                    mat.highColor = parseColor(o, u"surface_high");
                    mat.colA = parseColor(o, u"primary");
                    mat.colB = parseColor(o, u"secondary");
                    mat.colC = parseColor(o, u"tertiary");

                    m_outputs.emplace(it.key(), std::move(mat));
                    m_hasActive = true;
                }
            }
        }
    }

    // Each material's shader, built here between frames (never inside a paint): which pictures it samples says
    // which it reads. One that doesn't build draws nothing (logged once, not tried again while it's named).
    for (auto &[name, mat] : m_outputs) {
        const Program *prog = programFor(mat.program);
        mat.readsFrost = prog && prog->frostTex >= 0;
        mat.readsWall = prog && prog->wallTex >= 0;
    }

    // Pictures whose file changed since they were decoded go (decoded again when next drawn; never checked per
    // frame). The shell names each new picture anew, so this is rare.
    for (auto it = m_pictures.begin(); it != m_pictures.end();) {
        const CachedPicture &cached = it->second;
        const QFileInfo fi(it->first);
        if (!cached.job && (!fi.exists() || fi.size() != cached.size || fi.lastModified() != cached.modified)) {
            if (cached.texture) {
                std::ignore = m_context->makeCurrent();
            }
            it = m_pictures.erase(it);
        } else {
            ++it;
        }
    }
    m_failedPictures.clear();

    // What each output shows moves toward what the contract wants: a new layer over what's there, unseen until
    // its pictures are up, then fading in (or at once: the effect's first read).
    QSet<QString> names;
    for (const auto &[name, mat] : m_outputs) {
        names.insert(name);
    }
    for (const auto &[name, stack] : m_shown) {
        names.insert(name);
    }
    for (const QString &name : std::as_const(names)) {
        retarget(name, initial);
    }
    updateFades();
    evictUnused();
    updateActive();
    m_cornersDirty = true;

    qCDebug(ATOM_GLASS) << "window materials loaded from" << m_contractPath
                        << "active outputs:" << m_outputs.size() << "radius:" << m_radius;

    if (!initial) {
        effects->addRepaintFull();
    }
    Q_EMIT changed();
}

void MaterialUnderlay::watchWindow(EffectWindow *w)
{
    if (!w) {
        return;
    }
    connect(w, &EffectWindow::windowFrameGeometryChanged, this, &MaterialUnderlay::markCornersDirty, Qt::UniqueConnection);
    connect(w, &EffectWindow::minimizedChanged, this, &MaterialUnderlay::markCornersDirty, Qt::UniqueConnection);
    connect(w, &EffectWindow::windowMaximizedStateChanged, this, &MaterialUnderlay::markCornersDirty, Qt::UniqueConnection);
    markCornersDirty();
}

void MaterialUnderlay::forgetWindow(EffectWindow *w)
{
    m_squareCorners.erase(w);
    markCornersDirty();
}

void MaterialUnderlay::markCornersDirty()
{
    m_cornersDirty = true;
}

void MaterialUnderlay::prepareFrame(LogicalOutput *screen, const OutputFrame *frame)
{
    if (m_cornersDirty) {
        recomputeCorners();
    }
    // the fades' clock: when this frame shows (a frame without one, or a time gone by: now)
    const auto now = std::chrono::steady_clock::now();
    m_frameTime = frame ? frame->targetPageflipTime() : now;
    if (m_frameTime < now - std::chrono::milliseconds(100)) {
        m_frameTime = now;
    }
    if (m_running > 0 && screen) {
        if (const auto it = m_shown.find(screen->name()); it != m_shown.end() && !it->second.empty() && it->second.back().running) {
            ++it->second.back().frames;
        }
    }
}

// Every window on an output whose material fades is drawn again next frame (and nothing else).
void MaterialUnderlay::repaintFades()
{
    Region region;
    const QList<LogicalOutput *> screens = effects->screens();
    const QList<EffectWindow *> windows = effects->stackingOrder();
    for (EffectWindow *w : windows) {
        if (!shouldPaint(w)) {
            continue;
        }
        const RectF frame = w->frameGeometry().adjusted(-1, -1, 1, 1);
        for (LogicalOutput *screen : screens) {
            const auto it = m_shown.find(screen->name());
            if (it == m_shown.end() || it->second.empty() || !it->second.back().running) {
                continue;
            }
            const RectF part = frame.intersected(screen->geometryF());
            if (!part.isEmpty()) {
                region = region.united(part.roundedOut());
            }
        }
    }
    if (!region.isEmpty()) {
        effects->addRepaint(region);
    }
}

void MaterialUnderlay::recomputeCorners()
{
    m_cornersDirty = false;
    m_squareCorners.clear();

    const QList<EffectWindow *> stack = effects->stackingOrder();
    std::vector<const EffectWindow *> candidates;
    candidates.reserve(size_t(stack.size()));

    constexpr qreal tol = 1.0;
    for (const EffectWindow *w : stack) {
        if (!isCornerCandidate(w)) {
            continue;
        }
        candidates.push_back(w);
        if (w->isFullScreen()) {
            m_squareCorners.insert(w);
            continue;
        }
        const Window *win = w->window();
        if (win && win->maximizeMode() == MaximizeFull) {
            m_squareCorners.insert(w);
            continue;
        }
        const RectF frame = w->frameGeometry();
        const RectF maxArea = effects->clientArea(MaximizeArea, w);
        if (std::abs(frame.x() - maxArea.x()) <= tol
            && std::abs(frame.y() - maxArea.y()) <= tol
            && std::abs(frame.width() - maxArea.width()) <= tol
            && std::abs(frame.height() - maxArea.height()) <= tol) {
            m_squareCorners.insert(w);
        }
    }

    // Mirror ShapeCorners::TileChecker: a chain of >= 2 windows spanning a screen's
    // MaximizeArea horizontally or vertically (gap <= 40 logical px) has square corners.
    constexpr int maxDepth = 5;
    constexpr qreal maxGap = 40.0;

    const QList<LogicalOutput *> screens = effects->screens();
    for (const LogicalOutput *screen : screens) {
        const RectF area = effects->clientArea(MaximizeArea, screen);
        if (area.isEmpty()) {
            continue;
        }
        std::vector<const EffectWindow *> onScreen;
        for (const EffectWindow *w : candidates) {
            if (w->frameGeometry().intersects(area)) {
                onScreen.push_back(w);
            }
        }
        if (onScreen.size() < 2) {
            continue;
        }

        auto checkAxis = [&](bool vertical) {
            const qreal areaStart = vertical ? area.y() : area.x();
            const qreal areaEnd = vertical ? area.bottom() : area.right();

            auto recurse = [&](auto &self, qreal pos, qreal gap, int depth) -> bool {
                if (std::abs(pos - areaEnd) <= tol) {
                    return depth >= 2;
                }
                if (pos > areaEnd + tol || depth > maxDepth) {
                    return false;
                }
                bool found = false;
                for (const EffectWindow *w : onScreen) {
                    const RectF f = w->frameGeometry();
                    const qreal wx = vertical ? f.y() : f.x();
                    const qreal ww = vertical ? f.height() : f.width();
                    if (ww <= 0.0) {
                        continue;
                    }
                    qreal useGap = gap;
                    qreal expected = pos;
                    if (depth == 0) {
                        const qreal rawGap = wx - pos;
                        if (rawGap < -tol || rawGap > maxGap) {
                            continue;
                        }
                        useGap = std::max(0.0, rawGap);
                        expected = pos + useGap;
                    }
                    if (std::abs(wx - expected) <= tol) {
                        if (self(self, expected + ww + useGap, useGap, depth + 1)) {
                            m_squareCorners.insert(w);
                            found = true;
                        }
                    }
                }
                return found;
            };
            recurse(recurse, areaStart, 0.0, 0);
        };

        checkAxis(false);
        checkAxis(true);
    }
}

bool MaterialUnderlay::shouldPaint(EffectWindow *w) const
{
    if (!canWear(w)) {
        return false;
    }
    if (!w->isVisible() || w->isMinimized() || w->isFullScreen()) {
        return false;
    }
    return windowHasAlpha(w);
}

// What doesn't change while a window lives: its type, and whether the contract leaves it out.
bool MaterialUnderlay::canWear(EffectWindow *w) const
{
    if (!w) {
        return false;
    }
    if (!w->isNormalWindow() && !w->isDialog()) {
        return false;
    }
    if (isExcludedWindowType(w)) {
        return false;
    }
    if (!m_exclude.isEmpty()) {
        if (const Window *win = w->window()) {
            const QString rc = win->resourceClass().toLower();
            const QString rn = win->resourceName().toLower();
            if ((!rc.isEmpty() && m_exclude.contains(rc))
                || (!rn.isEmpty() && m_exclude.contains(rn))) {
                return false;
            }
        } else {
            const QStringList parts = w->windowClass().toLower().split(QLatin1Char(' '), Qt::SkipEmptyParts);
            for (const QString &part : parts) {
                if (m_exclude.contains(part)) {
                    return false;
                }
            }
        }
    }
    return true;
}

bool MaterialUnderlay::liquidCandidate(EffectWindow *w) const
{
    return hasLiquid() && canWear(w) && !w->isMinimized();
}

bool MaterialUnderlay::liquidFor(LogicalOutput *screen, EffectWindow *w, double scale, LiquidLook *look) const
{
    if (!hasLiquid() || !screen || !shouldPaint(w)) {
        return false;
    }
    const auto oit = m_outputs.find(screen->name());
    if (oit == m_outputs.end() || (!oit->second.liquid && !oit->second.transparent)) {
        return false;
    }
    if (look) {
        const OutputMaterial &mat = oit->second;
        look->dark = !mat.light;
        look->radius = (m_radius < 0.0f || m_squareCorners.contains(w)) ? -1.0f : float(m_radius * scale);
        look->pane = mat.liquidPane;
        look->glass = mat.liquidGlass;
        look->clear = mat.transparent;
        look->frost = mat.liquidFrost;
        look->amount = mat.liquidAmount;
        look->colour = mat.liquidColour;
        look->tint = mat.tint;
    }
    return true;
}

GLTexture *MaterialUnderlay::dummyTexture()
{
    if (!m_dummy) {
        QImage px(1, 1, QImage::Format_RGBA8888);
        px.fill(Qt::black);
        m_dummy = GLTexture::upload(px);
        if (m_dummy) {
            m_dummy->setFilter(GL_NEAREST);
            m_dummy->setWrapMode(GL_CLAMP_TO_EDGE);
        }
    }
    return m_dummy.get();
}

bool MaterialUnderlay::picturesReady(const OutputMaterial &mat) const
{
    return (!mat.readsFrost || readyPicture(mat.frost)) && (!mat.readsWall || readyPicture(mat.wallpaper));
}

bool MaterialUnderlay::picturesSettled(const OutputMaterial &mat) const
{
    const auto settled = [this](bool reads, const QString &path) {
        return !reads || m_failedPictures.contains(path) || readyPicture(path);
    };
    return settled(mat.readsFrost, mat.frost) && settled(mat.readsWall, mat.wallpaper);
}

bool MaterialUnderlay::picturesFor(const OutputMaterial &mat, LogicalOutput *screen, double scale, GLTexture **frost,
                                   GLTexture **wall)
{
    const RectF g = screen->geometryF();
    const QSize limit(int(std::ceil(g.width() * scale)), int(std::ceil(g.height() * scale)));
    // (both asked for before either is checked: they decode side by side)
    *frost = mat.readsFrost ? pictureFor(mat.frost, limit) : dummyTexture();
    *wall = mat.readsWall ? pictureFor(mat.wallpaper, limit) : dummyTexture();
    return *frost && *wall;
}

void MaterialUnderlay::retarget(const QString &name, bool initial)
{
    const auto oit = m_outputs.find(name);
    const OutputMaterial *want = oit != m_outputs.end() && !oit->second.program.isEmpty() ? &oit->second : nullptr;
    const auto now = std::chrono::steady_clock::now();
    std::vector<Layer> &stack = m_shown[name];

    // a layer that hasn't begun to show goes (nothing on screen changes), and the fade under it goes on
    if (!stack.empty() && !stack.back().started) {
        stack.pop_back();
        if (!stack.empty()) {
            resume(stack.back(), now);
        }
    }
    const bool same = stack.empty() ? !want : want ? !stack.back().none && stack.back().mat == *want : stack.back().none;
    if (!same) {
        if (initial) {
            // the effect's first read: what the contract wants, at once (nothing to fade from)
            stack.clear();
            if (want) {
                Layer layer;
                layer.mat = *want;
                layer.started = true;
                layer.progress = 1.0f;
                stack.push_back(std::move(layer));
            }
        } else if (stack.size() < kMaxLayers) {
            // the new one fades in from what's on screen now: a fade under it stops where it is
            if (!stack.empty() && stack.back().running) {
                freeze(stack.back(), now);
                qCDebug(ATOM_GLASS).noquote() << QStringLiteral("material fade on %1 halted at %2: another comes over it")
                                                     .arg(name)
                                                     .arg(stack.back().progress, 0, 'f', 3);
            }
            Layer layer;
            if (want) {
                layer.mat = *want;
            }
            layer.none = !want;
            layer.empty = !want || !programOf(want->program);  // (a shader that didn't build draws nothing)
            stack.push_back(std::move(layer));
        }
        // (three already: the top one fades on, and this one follows when it's done: updateFades)
    }
    if (stack.empty()) {
        m_shown.erase(name);
    }
}

float MaterialUnderlay::progressAt(const Layer &layer, std::chrono::steady_clock::time_point now)
{
    if (!layer.running) {
        return layer.progress;
    }
    if (layer.duration.count() <= 0) {
        return 1.0f;
    }
    const double p = std::chrono::duration<double>(now - layer.start) / std::chrono::duration<double>(layer.duration);
    return float(std::clamp(p, 0.0, 1.0));
}

void MaterialUnderlay::freeze(Layer &layer, std::chrono::steady_clock::time_point now)
{
    if (layer.running) {
        layer.progress = progressAt(layer, now);
        layer.running = false;
    }
}

void MaterialUnderlay::resume(Layer &layer, std::chrono::steady_clock::time_point now)
{
    if (layer.started && !layer.running && layer.progress < 1.0f && layer.duration.count() > 0) {
        layer.start = now - std::chrono::duration_cast<std::chrono::steady_clock::duration>(layer.duration * double(layer.progress));
        layer.running = true;
    }
}

// The top layer's pictures came (or one failed: it draws nothing, and what's under it fades out): its fade begins,
// as long as Plasma's wallpaper fade and at KWin's animation speed (instant when animations are off).
void MaterialUnderlay::begin(Layer &layer, const QString &name, size_t under, std::chrono::steady_clock::time_point now)
{
    if (!layer.empty) {
        layer.empty = !picturesReady(layer.mat);
    }
    layer.started = true;
    layer.progress = 0.0f;
    layer.frames = 0;
    layer.curve = m_fadeCurve;
    layer.duration = Effect::animationTime(std::chrono::milliseconds(m_fadeMs));
    if (layer.duration.count() <= 1) {
        layer.progress = 1.0f;
    } else {
        layer.start = now;
        layer.running = true;
    }
    qCDebug(ATOM_GLASS).noquote() << QStringLiteral("material fade on %1: %2 over %3 layer(s), %4 ms, %5")
                                         .arg(name, layer.empty ? QStringLiteral("nothing") : QStringLiteral("a material"))
                                         .arg(under)
                                         .arg(layer.duration.count())
                                         .arg(QString::fromLatin1(QMetaEnum::fromType<QEasingCurve::Type>().valueToKey(layer.curve.type())));
}

void MaterialUnderlay::updateFades()
{
    const auto now = std::chrono::steady_clock::now();
    QStringList names;
    for (const auto &[name, stack] : m_shown) {
        names.append(name);
    }
    bool ended = false;
    for (const QString &name : std::as_const(names)) {
        // (a fade that ends lets the next begin: the contract may have moved on while three layers were up)
        for (int pass = 0; pass < 3; ++pass) {
            const auto it = m_shown.find(name);
            if (it == m_shown.end() || it->second.empty()) {
                break;
            }
            std::vector<Layer> &stack = it->second;
            Layer &top = stack.back();
            if (!top.started) {
                if (!top.empty && !picturesSettled(top.mat)) {
                    break;      // its pictures are on their way
                }
                begin(top, name, stack.size() - 1, now);
                effects->addRepaintFull();
            }
            const bool wasRunning = top.running;
            top.progress = progressAt(top, now);
            if (top.progress < 1.0f || (stack.size() == 1 && !top.none && !wasRunning)) {
                break;
            }
            // it's done: what's under it goes
            top.running = false;
            const qint64 took = wasRunning ? std::chrono::duration_cast<std::chrono::milliseconds>(now - top.start).count() : 0;
            qCDebug(ATOM_GLASS).noquote() << QStringLiteral("material fade on %1 done: %2 ms, %3 frames, %4 layer(s) dropped")
                                                 .arg(name)
                                                 .arg(took)
                                                 .arg(top.frames)
                                                 .arg(top.none ? stack.size() : stack.size() - 1);
            if (top.none) {
                stack.clear();
            } else {
                stack.erase(stack.begin(), stack.end() - 1);
            }
            if (stack.empty()) {
                m_shown.erase(it);
            }
            ended = true;
            retarget(name, false);
        }
    }
    m_running = 0;
    for (const auto &[name, stack] : m_shown) {
        m_running += !stack.empty() && stack.back().running ? 1 : 0;
    }
    if (ended) {
        evictUnused();
        updateActive();
        effects->addRepaintFull();
    }
    scheduleFadeEnd();
}

// Wakes when the next fade is due to end (fades are drawn from the frame's clock; this only ends them).
void MaterialUnderlay::scheduleFadeEnd()
{
    const auto now = std::chrono::steady_clock::now();
    std::optional<std::chrono::steady_clock::duration> next;
    for (const auto &[name, stack] : m_shown) {
        if (!stack.empty() && stack.back().running) {
            const auto left = stack.back().start + stack.back().duration - now;
            next = next ? std::min(*next, left) : left;
        }
    }
    if (!next) {
        m_fadeTimer.stop();
        return;
    }
    const auto ms = std::chrono::ceil<std::chrono::milliseconds>(std::max(*next, std::chrono::steady_clock::duration::zero()));
    m_fadeTimer.start(int(ms.count()) + 1);
}

void MaterialUnderlay::updateActive()
{
    m_hasActive = !m_outputs.empty() || !m_shown.empty();
}

GLTexture *MaterialUnderlay::readyPicture(const QString &path) const
{
    const auto it = m_pictures.find(path);
    return it != m_pictures.end() && it->second.ready() ? it->second.texture.get() : nullptr;
}

GLTexture *MaterialUnderlay::pictureFor(const QString &path, const QSize &limit)
{
    if (path.isEmpty() || m_failedPictures.contains(path)) {
        return nullptr;
    }
    if (const auto it = m_pictures.find(path); it != m_pictures.end()) {
        return it->second.ready() ? it->second.texture.get() : nullptr;
    }

    // The first ask: a worker decodes it, never this paint.
    auto job = std::make_shared<PictureJob>();
    job->path = path;
    job->limit = limit;
    if (const EglContext *context = EglContext::currentContext()) {
        job->bgra = context->supportsARGB32Textures();
    }
    m_pictures[path].job = job;
    m_decoders.start([this, job]() {
        decodePicture(*job);
        if (!job->cancelled.load()) {
            // (this object outlives every decode: its destructor waits for them)
            QMetaObject::invokeMethod(this, [this, job]() {
                pictureDecoded(job);
            }, Qt::QueuedConnection);
        }
    });
    return nullptr;
}

void MaterialUnderlay::pictureDecoded(const std::shared_ptr<PictureJob> &job)
{
    const auto it = m_pictures.find(job->path);
    if (it == m_pictures.end() || it->second.job != job) {
        return;     // dropped since, or asked for again
    }
    CachedPicture &pic = it->second;
    pic.job.reset();
    if (job->image.isNull()) {
        qCWarning(ATOM_GLASS) << "couldn't read material picture" << job->path << job->error;
        m_failedPictures.insert(job->path);
        m_pictures.erase(it);
        settlePictures();
        return;
    }
    pic.image = std::move(job->image);
    pic.uploaded = 0;
    pic.size = job->size;
    pic.modified = job->modified;
    pic.decodeNs = job->decodeNs;
    m_uploadTimer.start();
}

// One step of one decoded picture up to its texture, between KWin's frames (on its thread, its context current).
// Measured on a 4K picture (tools/nested/test-material-decode.sh): uploaded in one go, then drawn, the driver
// takes the texture in at that first draw: 3-5 ms inside the paint and a dropped frame. So the empty texture is
// drawn from once first (warm), then a band goes up per step, flushed, about one per frame: no frame comes late.
void MaterialUnderlay::uploadStep()
{
    const auto it = std::find_if(m_pictures.begin(), m_pictures.end(), [](const auto &entry) {
        return !entry.second.image.isNull();
    });
    if (it == m_pictures.end()) {
        return;
    }
    CachedPicture &pic = it->second;
    QElapsedTimer timer;
    timer.start();
    std::ignore = m_context->makeCurrent();
    if (!pic.texture) {
        pic.texture = GLTexture::allocate(GL_RGBA8, pic.image.size());
        if (!pic.texture) {
            qCWarning(ATOM_GLASS) << "couldn't upload material picture" << it->first;
            m_failedPictures.insert(it->first);
            m_pictures.erase(it);
            settlePictures();
            return;
        }
        pic.texture->setFilter(GL_LINEAR);
        pic.texture->setWrapMode(GL_CLAMP_TO_EDGE);
        warm(pic.texture.get());
    }
    const QImage &img = pic.image;
    const int rows = std::clamp(int(kUploadStepBytes / std::max<qsizetype>(img.bytesPerLine(), 1)), 1,
                                img.height() - pic.uploaded);
    pic.texture->update(img, Region(Rect(0, pic.uploaded, img.width(), rows)));
    pic.uploaded += rows;
    glFlush();      // the band goes to the GPU now, not with the next frame

    const qint64 ns = timer.nsecsElapsed();
    pic.uploadNs += ns;
    pic.longestStepNs = std::max(pic.longestStepNs, ns);
    ++pic.steps;
    if (pic.uploaded >= img.height()) {
        qCDebug(ATOM_GLASS).noquote()
            << QStringLiteral("material picture %1 (%2x%3): decoded in %4 ms on a worker, uploaded in %5 steps "
                              "(%6 ms, the longest %7 ms)")
                   .arg(it->first)
                   .arg(img.width())
                   .arg(img.height())
                   .arg(pic.decodeNs / 1e6, 0, 'f', 1)
                   .arg(pic.steps)
                   .arg(pic.uploadNs / 1e6, 0, 'f', 2)
                   .arg(pic.longestStepNs / 1e6, 0, 'f', 2);
        pic.image = QImage();
        settlePictures();
    }
    if (std::any_of(m_pictures.begin(), m_pictures.end(), [](const auto &entry) {
            return !entry.second.image.isNull();
        })) {
        m_uploadTimer.start();
    }
}

// Draws one pixel from a new texture into a 1 px framebuffer: the driver sets it up in video memory now,
// between frames, instead of at the first paint that uses it.
void MaterialUnderlay::warm(GLTexture *texture)
{
    if (!m_warmFramebuffer) {
        m_warmTarget = GLTexture::allocate(GL_RGBA8, QSize(1, 1));
        if (!m_warmTarget) {
            return;
        }
        m_warmFramebuffer = std::make_unique<GLFramebuffer>(m_warmTarget.get());
    }
    if (!m_warmFramebuffer->valid()) {
        return;
    }
    GLFramebuffer::pushFramebuffer(m_warmFramebuffer.get());
    {
        ShaderBinder binder(ShaderTrait::MapTexture);
        QMatrix4x4 mvp;
        mvp.ortho(0, 1, 0, 1, -1, 1);
        binder.shader()->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, mvp);
        texture->render(QSizeF(1, 1));
    }
    GLFramebuffer::popFramebuffer();
}

void MaterialUnderlay::settlePictures()
{
    updateFades();
    evictUnused();
    effects->addRepaintFull();
}

// Drops every picture and shader no output draws or holds (a decode in flight for a picture is ignored when it
// lands; a shader file that failed is tried again if it comes back).
void MaterialUnderlay::evictUnused()
{
    QSet<QString> needed;
    QSet<QString> programs;
    const auto need = [&](const OutputMaterial &mat) {
        if (mat.readsFrost && !mat.frost.isEmpty()) {
            needed.insert(mat.frost);
        }
        if (mat.readsWall && !mat.wallpaper.isEmpty()) {
            needed.insert(mat.wallpaper);
        }
        if (!mat.program.isEmpty()) {
            programs.insert(mat.program);
        }
    };
    for (const auto &[name, mat] : m_outputs) {
        need(mat);
    }
    for (const auto &[name, stack] : m_shown) {
        for (const Layer &layer : stack) {
            if (!layer.empty) {
                need(layer.mat);
            }
        }
    }
    for (auto it = m_programs.begin(); it != m_programs.end();) {
        if (programs.contains(it->first)) {
            ++it;
            continue;
        }
        if (it->second.shader) {
            std::ignore = m_context->makeCurrent();
        }
        it = m_programs.erase(it);
    }
    for (auto it = m_pictures.begin(); it != m_pictures.end();) {
        if (needed.contains(it->first)) {
            ++it;
            continue;
        }
        if (it->second.job) {
            it->second.job->cancelled = true;
        }
        if (it->second.texture) {
            std::ignore = m_context->makeCurrent();
        }
        it = m_pictures.erase(it);
    }
}

const MaterialUnderlay::Program *MaterialUnderlay::programOf(const QString &key) const
{
    const auto it = m_programs.find(key);
    return it != m_programs.end() && !it->second.failed ? &it->second : nullptr;
}

MaterialUnderlay::Program *MaterialUnderlay::programFor(const QString &key)
{
    if (key.isEmpty()) {
        return nullptr;
    }
    if (const auto it = m_programs.find(key); it != m_programs.end()) {
        return it->second.failed ? nullptr : &it->second;
    }
    Program &prog = m_programs[key];
    prog.failed = true;
    std::ignore = m_context->makeCurrent();

    QByteArray fragment;
    if (key.startsWith(QLatin1String("builtin:"))) {
        if (const char *src = builtinFragment(key.mid(8))) {
            fragment = QByteArray(src);
        }
    } else if (key.startsWith(QLatin1String("file:"))) {
        QFile file(key.mid(5));
        if (!file.open(QIODevice::ReadOnly)) {
            qCWarning(ATOM_GLASS) << "material shader" << key.mid(5) << "can't be read:" << file.errorString()
                                  << "- nothing drawn under windows";
            return nullptr;
        }
        if (file.size() > kMaxShaderBytes) {
            qCWarning(ATOM_GLASS) << "material shader" << key.mid(5) << "is too big - nothing drawn under windows";
            return nullptr;
        }
        fragment = file.readAll();
    }
    if (fragment.isEmpty()) {
        qCWarning(ATOM_GLASS) << "no material shader" << key << "- nothing drawn under windows";
        return nullptr;
    }

    prog.shader = ShaderManager::instance()->generateCustomShader(ShaderTrait::MapTexture,
                                                                  QByteArray(kMaterialVertexSource),
                                                                  QByteArray(kMaterialLead) + fragment + kMaterialTail);
    // (a shader that didn't compile or link has no projection to set: KWin logged why)
    const int mvp = prog.shader ? prog.shader->uniformLocation("modelViewProjectionMatrix") : -1;
    if (!prog.shader || mvp < 0) {
        prog.shader.reset();
        qCWarning(ATOM_GLASS) << "the material shader" << key << "didn't build - nothing drawn under windows";
        return nullptr;
    }
    GLShader *sh = prog.shader.get();
    prog.mvp = mvp;
    prog.opacity = sh->uniformLocation("qt_Opacity");
    prog.boxSize = sh->uniformLocation("boxSize");
    prog.screenPos = sh->uniformLocation("screenPos");
    prog.screenSize = sh->uniformLocation("screenSize");
    prog.dpr = sh->uniformLocation("dpr");
    prog.isLight = sh->uniformLocation("isLight");
    prog.veil = sh->uniformLocation("veil");
    prog.grain = sh->uniformLocation("grain");
    prog.sheen = sh->uniformLocation("sheen");
    prog.radius = sh->uniformLocation("radius");
    prog.rimAlpha = sh->uniformLocation("rimAlpha");
    prog.circle = sh->uniformLocation("circle");
    prog.origin = sh->uniformLocation("origin");
    prog.baseColor = sh->uniformLocation("baseColor");
    prog.highColor = sh->uniformLocation("highColor");
    prog.colA = sh->uniformLocation("colA");
    prog.colB = sh->uniformLocation("colB");
    prog.colC = sh->uniformLocation("colC");
    prog.rimA = sh->uniformLocation("rimA");
    prog.rimB = sh->uniformLocation("rimB");
    prog.time = sh->uniformLocation("time");
    prog.params = sh->uniformLocation("params");
    prog.tint = sh->uniformLocation("tint");
    prog.frostTex = sh->uniformLocation("frostTex");
    prog.wallTex = sh->uniformLocation("wallTex");
    prog.screen.find(sh);
    prog.failed = false;
    qCDebug(ATOM_GLASS) << "material shader built:" << key;
    return &prog;
}

void MaterialUnderlay::paint(const RenderTarget &renderTarget, const RenderViewport &viewport, LogicalOutput *screen,
                             EffectWindow *w, const Region &deviceRegion, const WindowPaintData &data)
{
    if (!m_hasActive || !screen || !shouldPaint(w)) {
        return;
    }
    const auto sit = m_shown.find(screen->name());
    if (sit == m_shown.end() || sit->second.empty()) {
        return;
    }
    const std::vector<Layer> &stack = sit->second;
    const double windowOpacity = w->opacity() * data.opacity();
    if (windowOpacity <= 0.0) {
        return;
    }
    const double scale = viewport.scale();

    // Each layer's share, from the top down: its own fade, times what the layers over it leave of it. One that
    // covers (an opaque field) hides what's under it by being drawn over it, as Plasma's new wallpaper covers the
    // old; one that doesn't (a live material, or nothing) fades what's under it out. Once a covering layer is all
    // there, nothing under it is drawn. (The blend happens in the frame's encoding, as Plasma's own fade does: KWin
    // keeps it gamma 2.2 on every screen, HDR too, so a fade looks the same on all of them.)
    std::array<GLTexture *, kMaxLayers> frost{};
    std::array<GLTexture *, kMaxLayers> wall{};
    std::array<float, kMaxLayers> share{};
    bool any = false;
    float leave = 1.0f;
    for (size_t i = stack.size(); i-- > 0 && leave > 0.002f;) {
        const Layer &layer = stack[i];
        // (pictures asked for even while it waits unseen: the first ask starts their decode)
        const bool drawable = !layer.empty && picturesFor(layer.mat, screen, scale, &frost[i], &wall[i])
            && programOf(layer.mat.program);
        if (!layer.started) {
            continue;
        }
        const float op = float(layer.curve.valueForProgress(progressAt(layer, m_frameTime)));
        if (drawable && op > 0.002f) {
            share[i] = leave * op;
            any = true;
        }
        if (!drawable || !layer.mat.opaque) {
            leave *= 1.0f - op;
        } else if (op >= 1.0f) {
            leave = 0.0f;
        }
    }
    if (!any) {
        return;
    }

    const RectF viewRect = viewport.renderRect();
    const RectF outRect = screen->geometryF();
    const RectF frameGeo = w->frameGeometry();
    const double sx = data.xScale();
    const double sy = data.yScale();
    if (frameGeo.isEmpty() || sx <= 0.0 || sy <= 0.0) {
        return;
    }
    const RectF item(frameGeo.x() + data.xTranslation(),
                     frameGeo.y() + data.yTranslation(),
                     frameGeo.width() * sx,
                     frameGeo.height() * sy);
    if (item.isEmpty()) {
        return;
    }

    const RectF viewScaled = viewRect.scaled(scale);
    QList<RectF> clips;
    if (deviceRegion == Region::infinite()) {
        clips.append(viewScaled);
    } else {
        const QPointF toScaled = viewRect.topLeft() * scale - QPointF(viewport.renderOffset());
        for (const Rect &r : deviceRegion.rects()) {
            const RectF c = RectF(r).translated(toScaled).intersected(viewScaled);
            if (!c.isEmpty()) {
                clips.append(c);
            }
        }
    }
    if (clips.isEmpty()) {
        return;
    }

    const RectF itemScaled = item.scaled(scale);
    const auto texcoord = [&](double x, double y) {
        return QVector2D((x / scale - item.x()) / item.width(), (y / scale - item.y()) / item.height());
    };

    std::vector<GLVertex2D> vertices;
    vertices.reserve(size_t(clips.size()) * 6);
    for (const RectF &c : std::as_const(clips)) {
        const RectF q = itemScaled.intersected(c);
        if (q.isEmpty()) {
            continue;
        }
        const float x0 = q.left(), y0 = q.top(), x1 = q.right(), y1 = q.bottom();
        const GLVertex2D a{QVector2D(x0, y0), texcoord(x0, y0)};
        const GLVertex2D b{QVector2D(x1, y0), texcoord(x1, y0)};
        const GLVertex2D c2{QVector2D(x1, y1), texcoord(x1, y1)};
        const GLVertex2D d{QVector2D(x0, y1), texcoord(x0, y1)};
        vertices.insert(vertices.end(), {a, c2, d, a, b, c2});
    }
    if (vertices.empty()) {
        return;
    }

    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setAttribLayout(std::span(GLVertexBuffer::GLVertex2DLayout), sizeof(GLVertex2D));
    if (auto result = vbo->map<GLVertex2D>(vertices.size())) {
        std::copy(vertices.begin(), vertices.end(), result->begin());
        vbo->unmap();
    } else {
        qCWarning(ATOM_GLASS) << "couldn't map the material vertex buffer";
        return;
    }
    vbo->bindArrays();

    const bool square = m_radius < 0.0f || m_squareCorners.contains(w);
    const ScreenColours colours(*renderTarget.colorDescription());
    DrawGeometry geo;
    geo.viewport = &viewport;
    geo.colours = &colours;
    geo.vbo = vbo;
    geo.vertices = int(vertices.size());
    geo.item = item;
    geo.screenPos = (outRect.isEmpty() ? viewRect.topLeft() : outRect.topLeft());
    geo.screenSize = outRect.isEmpty() ? viewRect.size() : outRect.size();
    geo.scale = scale;
    geo.radius = square ? -1.0f : float(m_radius * std::min(sx, sy));

    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    for (size_t i = 0; i < stack.size(); ++i) {
        if (share[i] > 0.002f) {
            drawLayer(geo, stack[i].mat, frost[i], wall[i], float(windowOpacity * share[i]));
        }
    }
    glDisable(GL_BLEND);
    vbo->unbindArrays();
}

// One layer's material under the window (blending on, the vertices bound).
void MaterialUnderlay::drawLayer(const DrawGeometry &geo, const OutputMaterial &mat, GLTexture *frostTex, GLTexture *wallTex,
                                 float opacity)
{
    const Program *prog = programOf(mat.program);
    if (!prog) {
        return;
    }
    GLShader *shader = prog->shader.get();
    ShaderManager::instance()->pushShader(shader);
    shader->setUniform(prog->mvp, geo.viewport->projectionMatrix());
    shader->setUniform(prog->opacity, opacity);
    shader->setUniform(prog->boxSize, QVector2D(geo.item.width(), geo.item.height()));
    shader->setUniform(prog->screenPos, QVector2D(geo.item.x() - geo.screenPos.x(), geo.item.y() - geo.screenPos.y()));
    shader->setUniform(prog->screenSize, QVector2D(geo.screenSize.width(), geo.screenSize.height()));
    shader->setUniform(prog->dpr, float(geo.scale));
    shader->setUniform(prog->isLight, mat.light ? 1.0f : 0.0f);
    shader->setUniform(prog->veil, mat.veil);
    shader->setUniform(prog->grain, mat.grain);
    shader->setUniform(prog->sheen, 0.0f);
    shader->setUniform(prog->radius, geo.radius);
    shader->setUniform(prog->rimAlpha, 0.0f);
    shader->setUniform(prog->circle, -1.0f);
    // (uniforms a material's shader never reads are optimised away: -1, and nothing to set)
    if (prog->origin >= 0) {
        shader->setUniform(prog->origin, QVector2D(0.0f, 0.0f));
    }
    shader->setUniform(prog->baseColor, mat.baseColor);
    shader->setUniform(prog->highColor, mat.highColor);
    shader->setUniform(prog->colA, mat.colA);
    shader->setUniform(prog->colB, mat.colB);
    shader->setUniform(prog->colC, mat.colC);
    if (prog->rimA >= 0) {
        shader->setUniform(prog->rimA, QVector4D(0.0f, 0.0f, 0.0f, 0.0f));
    }
    if (prog->rimB >= 0) {
        shader->setUniform(prog->rimB, QVector4D(0.0f, 0.0f, 0.0f, 0.0f));
    }
    // under windows nothing moves: a moving material stands still at time 0 (a frame per refresh under every
    // see-through window would be too dear)
    if (prog->time >= 0) {
        shader->setUniform(prog->time, 0.0f);
    }
    if (prog->params >= 0) {
        shader->setUniform(prog->params, mat.params);
    }
    if (prog->tint >= 0) {
        shader->setUniform(prog->tint, mat.tint);
    }
    if (prog->frostTex >= 0) {
        shader->setUniform(prog->frostTex, 0);
    }
    if (prog->wallTex >= 0) {
        shader->setUniform(prog->wallTex, 1);
    }
    prog->screen.set(shader, *geo.colours, false);
    glActiveTexture(GL_TEXTURE1);
    wallTex->bind();
    glActiveTexture(GL_TEXTURE0);
    frostTex->bind();

    geo.vbo->draw(GL_TRIANGLES, 0, geo.vertices);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, 0);
    glActiveTexture(GL_TEXTURE0);

    ShaderManager::instance()->popShader();
}

} // namespace AtomGlass

#include "moc_material.cpp"
