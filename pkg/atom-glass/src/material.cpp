/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "material.h"
#include "atom-material-shader.h"
#include "glasseffect.h"

#include "core/output.h"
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
#include <QVector2D>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <vector>

namespace AtomGlass
{

using namespace KWin;

namespace
{

constexpr int kSupportedFormat = 1;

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

float parseFiniteFloat(const QJsonObject &obj, QStringView key, float fallback)
{
    const QJsonValue v = obj.value(key);
    if (!v.isDouble()) {
        return fallback;
    }
    const double d = v.toDouble();
    return std::isfinite(d) ? float(d) : fallback;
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
// are (no conversion on KWin's thread). A float or wide-gamut path for HDR would start here, with the texture's
// GL_RGBA8 storage in uploadStep.
QImage::Format uploadFormat(bool alpha, bool bgra)
{
    if (bgra) {
        return alpha ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32;
    }
    return alpha ? QImage::Format_RGBA8888_Premultiplied : QImage::Format_RGBX8888;
}

} // namespace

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

MaterialUnderlay::MaterialUnderlay(QObject *parent)
    : QObject(parent)
    , m_contractPath(resolveContractPath())
{
    m_shader = ShaderManager::instance()->generateCustomShader(ShaderTrait::MapTexture,
                                                               QByteArray(kMaterialVertexSource),
                                                               QByteArray(kMaterialFragmentSource));
    if (!m_shader) {
        qCWarning(ATOM_GLASS) << "the material shader didn't build: no window material underlays";
        return;
    }

    m_loc.mvp = m_shader->uniformLocation("modelViewProjectionMatrix");
    m_loc.opacity = m_shader->uniformLocation("qt_Opacity");
    m_loc.boxSize = m_shader->uniformLocation("boxSize");
    m_loc.screenPos = m_shader->uniformLocation("screenPos");
    m_loc.screenSize = m_shader->uniformLocation("screenSize");
    m_loc.dpr = m_shader->uniformLocation("dpr");
    m_loc.mode = m_shader->uniformLocation("mode");
    m_loc.isLight = m_shader->uniformLocation("isLight");
    m_loc.veil = m_shader->uniformLocation("veil");
    m_loc.grain = m_shader->uniformLocation("grain");
    m_loc.sheen = m_shader->uniformLocation("sheen");
    m_loc.radius = m_shader->uniformLocation("radius");
    m_loc.rimAlpha = m_shader->uniformLocation("rimAlpha");
    m_loc.circle = m_shader->uniformLocation("circle");
    m_loc.origin = m_shader->uniformLocation("origin");
    m_loc.baseColor = m_shader->uniformLocation("baseColor");
    m_loc.highColor = m_shader->uniformLocation("highColor");
    m_loc.colA = m_shader->uniformLocation("colA");
    m_loc.colB = m_shader->uniformLocation("colB");
    m_loc.colC = m_shader->uniformLocation("colC");
    m_loc.rimA = m_shader->uniformLocation("rimA");
    m_loc.rimB = m_shader->uniformLocation("rimB");
    m_loc.picTex = m_shader->uniformLocation("picTex");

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

    if (!m_pictures.empty() || m_dummy || m_warmTarget) {
        effects->makeOpenGLContextCurrent();
        m_pictures.clear();
        m_dummy.reset();
        m_warmFramebuffer.reset();
        m_warmTarget.reset();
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

    // What each output shows now: drawn on while its new picture loads (never a frame of nothing under windows)
    std::unordered_map<QString, OutputMaterial> shown;
    for (const auto &[name, mat] : m_outputs) {
        if (mat.mode < 0) {
            continue;
        }
        if (!usesPicture(mat) || readyPicture(mat.picture)) {
            shown.emplace(name, mat);
        } else if (const auto held = m_held.find(name); held != m_held.end()) {
            shown.emplace(name, held->second);
        }
    }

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
                    // Liquid glass: {"liquid": {"glass": "pane" | "card"}} (mode -1: no underlay)
                    const QJsonValue liquidVal = o.value(QStringLiteral("liquid"));
                    const bool liquid = liquidVal.isObject() || (liquidVal.isBool() && liquidVal.toBool());
                    const QJsonValue modeVal = o.value(QStringLiteral("mode"));
                    int mode = -1;
                    if (!liquid) {
                        if (!modeVal.isDouble()) {
                            continue;
                        }
                        const double modeD = modeVal.toDouble();
                        if (!std::isfinite(modeD)) {
                            continue;
                        }
                        mode = int(std::lround(modeD));
                        if (mode < 0 || mode > 4) {
                            continue;
                        }
                    }

                    OutputMaterial mat;
                    mat.mode = mode;
                    mat.liquid = liquid;
                    if (liquid && liquidVal.isObject()) {
                        mat.liquidPane = liquidVal.toObject().value(QStringLiteral("glass")).toString() != QStringLiteral("card");
                    }
                    m_hasLiquid |= liquid;
                    mat.light = o.value(QStringLiteral("light")).toBool(false);
                    mat.veil = std::clamp(parseFiniteFloat(o, u"veil", 0.0f), 0.0f, 1.0f);
                    mat.grain = std::clamp(parseFiniteFloat(o, u"grain", 0.0f), 0.0f, 1.0f);
                    mat.picture = o.value(QStringLiteral("picture")).toString();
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

    // Pictures whose file changed since they were decoded go (decoded again when next drawn; never checked per
    // frame). The shell names each new picture anew, so this is rare.
    for (auto it = m_pictures.begin(); it != m_pictures.end();) {
        const CachedPicture &cached = it->second;
        const QFileInfo fi(it->first);
        if (!cached.job && (!fi.exists() || fi.size() != cached.size || fi.lastModified() != cached.modified)) {
            if (cached.texture) {
                effects->makeOpenGLContextCurrent();
            }
            it = m_pictures.erase(it);
        } else {
            ++it;
        }
    }
    m_failedPictures.clear();

    // An output whose new picture isn't ready yet keeps showing what it showed.
    m_held.clear();
    for (const auto &[name, mat] : m_outputs) {
        if (!usesPicture(mat) || readyPicture(mat.picture)) {
            continue;
        }
        if (const auto s = shown.find(name); s != shown.end()) {
            m_held.emplace(name, std::move(s->second));
        }
    }
    evictUnused();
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

void MaterialUnderlay::prepareFrame()
{
    if (m_cornersDirty) {
        recomputeCorners();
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

    for (const LogicalOutput *screen : effects->screens()) {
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
    if (oit == m_outputs.end() || !oit->second.liquid) {
        return false;
    }
    if (look) {
        const OutputMaterial &mat = oit->second;
        look->dark = !mat.light;
        look->radius = (m_radius < 0.0f || m_squareCorners.contains(w)) ? -1.0f : float(m_radius * scale);
        look->pane = mat.liquidPane;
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

bool MaterialUnderlay::usesPicture(const OutputMaterial &mat)
{
    return mat.mode == 3 || mat.mode == 4;
}

const MaterialUnderlay::OutputMaterial *MaterialUnderlay::materialToShow(LogicalOutput *screen, double scale, GLTexture **tex)
{
    const auto oit = m_outputs.find(screen->name());
    if (oit == m_outputs.end() || oit->second.mode < 0) {
        return nullptr;
    }
    const OutputMaterial &want = oit->second;
    if (!usesPicture(want)) {
        *tex = dummyTexture();
        return *tex ? &want : nullptr;
    }
    const RectF g = screen->geometryF();
    const QSize limit(int(std::ceil(g.width() * scale)), int(std::ceil(g.height() * scale)));
    if ((*tex = pictureFor(want.picture, limit))) {
        return &want;
    }
    // its picture is on its way: what the output showed before, until it's there
    const auto held = m_held.find(screen->name());
    if (held == m_held.end()) {
        return nullptr;
    }
    *tex = usesPicture(held->second) ? readyPicture(held->second.picture) : dummyTexture();
    return *tex ? &held->second : nullptr;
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
    effects->makeOpenGLContextCurrent();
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
    for (auto it = m_held.begin(); it != m_held.end();) {
        const auto oit = m_outputs.find(it->first);
        const bool settled = oit == m_outputs.end() || !usesPicture(oit->second)
            || m_failedPictures.contains(oit->second.picture) || readyPicture(oit->second.picture);
        it = settled ? m_held.erase(it) : std::next(it);
    }
    evictUnused();
    effects->addRepaintFull();
}

// Drops every picture no output draws or holds (a decode in flight for one is ignored when it lands).
void MaterialUnderlay::evictUnused()
{
    QSet<QString> needed;
    for (const auto *materials : {&m_outputs, &m_held}) {
        for (const auto &[name, mat] : *materials) {
            if (usesPicture(mat) && !mat.picture.isEmpty()) {
                needed.insert(mat.picture);
            }
        }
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
            effects->makeOpenGLContextCurrent();
        }
        it = m_pictures.erase(it);
    }
}

void MaterialUnderlay::paint(const RenderViewport &viewport, LogicalOutput *screen, EffectWindow *w,
                             const Region &deviceRegion, const WindowPaintData &data)
{
    if (!m_shader || !m_hasActive || !screen || !shouldPaint(w)) {
        return;
    }
    GLTexture *tex = nullptr;
    const OutputMaterial *shown = materialToShow(screen, viewport.scale(), &tex);
    if (!shown) {
        return;
    }
    const OutputMaterial &mat = *shown;

    const double windowOpacity = w->opacity() * data.opacity();
    if (windowOpacity <= 0.0) {
        return;
    }

    const double scale = viewport.scale();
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
    const float radius = square ? -1.0f : float(m_radius * std::min(sx, sy));
    const QPointF outputOrigin = outRect.isEmpty() ? viewRect.topLeft() : outRect.topLeft();
    const QSizeF outputSize = outRect.isEmpty() ? viewRect.size() : outRect.size();

    ShaderManager::instance()->pushShader(m_shader.get());
    m_shader->setUniform(m_loc.mvp, viewport.projectionMatrix());
    m_shader->setUniform(m_loc.opacity, float(windowOpacity));
    m_shader->setUniform(m_loc.boxSize, QVector2D(item.width(), item.height()));
    m_shader->setUniform(m_loc.screenPos, QVector2D(item.x() - outputOrigin.x(), item.y() - outputOrigin.y()));
    m_shader->setUniform(m_loc.screenSize, QVector2D(outputSize.width(), outputSize.height()));
    m_shader->setUniform(m_loc.dpr, float(scale));
    m_shader->setUniform(m_loc.mode, float(mat.mode));
    m_shader->setUniform(m_loc.isLight, mat.light ? 1.0f : 0.0f);
    m_shader->setUniform(m_loc.veil, mat.veil);
    m_shader->setUniform(m_loc.grain, mat.grain);
    m_shader->setUniform(m_loc.sheen, 0.0f);
    m_shader->setUniform(m_loc.radius, radius);
    m_shader->setUniform(m_loc.rimAlpha, 0.0f);
    m_shader->setUniform(m_loc.circle, -1.0f);
    if (m_loc.origin >= 0) {
        m_shader->setUniform(m_loc.origin, QVector2D(0.0f, 0.0f));
    }
    m_shader->setUniform(m_loc.baseColor, mat.baseColor);
    m_shader->setUniform(m_loc.highColor, mat.highColor);
    m_shader->setUniform(m_loc.colA, mat.colA);
    m_shader->setUniform(m_loc.colB, mat.colB);
    m_shader->setUniform(m_loc.colC, mat.colC);
    if (m_loc.rimA >= 0) {
        m_shader->setUniform(m_loc.rimA, QVector4D(0.0f, 0.0f, 0.0f, 0.0f));
    }
    if (m_loc.rimB >= 0) {
        m_shader->setUniform(m_loc.rimB, QVector4D(0.0f, 0.0f, 0.0f, 0.0f));
    }
    m_shader->setUniform(m_loc.picTex, 0);
    glActiveTexture(GL_TEXTURE0);
    tex->bind();

    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    vbo->draw(GL_TRIANGLES, 0, int(vertices.size()));
    glDisable(GL_BLEND);

    ShaderManager::instance()->popShader();
    vbo->unbindArrays();
}

} // namespace AtomGlass

#include "moc_material.cpp"
