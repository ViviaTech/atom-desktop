/*
    Window material underlays: reads window-materials.json (atom/materials.py) and draws each
    output's material behind translucent app windows. A material is a plugin (qml/Atom/materials/README.md):
    the built-in ones are compiled in (atom-material-shader.h, generated from qml/Atom/materials/), the ones
    people add are compiled here at runtime from the GLSL file the contract names (an output's "shader"). A
    shader that doesn't build draws nothing (logged once); nothing else changes.

    The materials that show the wallpaper (Sanded glass's frost, Clear's sharp picture; a plugin may read
    either or both) draw from picture files, which never load inside KWin's paint: the first draw that
    wants one asks a worker
    thread to decode it (a 4K JPEG takes ~50 ms, which inside the paint was one long frame on every
    screen), and the main thread then uploads it to a texture a band of rows at a time between
    frames (see uploadStep).
    Until it's there, the output keeps showing what it showed before (the old wallpaper, colours and
    all), so a new wallpaper never flashes a frame of nothing under the windows.

    Then the new material fades in over the old one, as Plasma's image wallpaper fades its new picture in over
    the old (the contract's `fade`: its length before KWin's animation speed, and its curve). Each output keeps a
    short stack of what it shows (Layer, bottom to top), and every material, yours included, fades the same way:
    each layer is drawn with its own shader, pictures and colours, at its share of the fade. A change during a
    fade starts from what's on screen: the fading layer stops where it is and the new one fades in over both.
    While a fade runs, only the windows on its output are repainted each frame; when it ends, the layers under
    it and their pictures go. Nothing fading costs nothing.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "screen.h"

#include "core/rect.h"
#include "core/region.h"

#include <QByteArray>
#include <QDateTime>
#include <QEasingCurve>
#include <QFileSystemWatcher>
#include <QHashFunctions>
#include <QImage>
#include <QObject>
#include <QSet>
#include <QSize>
#include <QString>
#include <QThreadPool>
#include <QTimer>
#include <QVector4D>

#include <chrono>
#include <memory>
#include <unordered_map>
#include <unordered_set>

namespace KWin
{
class EffectWindow;
class EglContext;
class GLFramebuffer;
class GLShader;
class GLTexture;
class LogicalOutput;
class OutputFrame;
class RenderTarget;
class RenderViewport;
class WindowPaintData;
}

namespace AtomGlass
{

struct PictureJob;
struct DrawGeometry;

class MaterialUnderlay : public QObject
{
    Q_OBJECT

public:
    // For the screens one GPU draws: its shaders and pictures live in `context`.
    explicit MaterialUnderlay(const std::shared_ptr<KWin::EglContext> &context);
    ~MaterialUnderlay() override;

    bool isActive() const
    {
        return m_hasActive;
    }

    // Recomputes maximized/tiled corner states if windows or outputs changed since the last frame, and takes the
    // frame's time (the fades' clock) for the output about to be painted.
    void prepareFrame(KWin::LogicalOutput *screen, const KWin::OutputFrame *frame);
    // Whether a material fades on some output now, and the repaint of the windows it lies under (after a frame).
    bool fading() const
    {
        return m_running > 0;
    }
    void repaintFades();

    // Window / screen lifecycle notifications (keep maximized/tiled corner state in sync).
    void watchWindow(KWin::EffectWindow *w);
    void forgetWindow(KWin::EffectWindow *w);
    void markCornersDirty();

    // Draws this output's material underlay behind w (before w itself is drawn).
    void paint(const KWin::RenderTarget &renderTarget, const KWin::RenderViewport &viewport, KWin::LogicalOutput *screen,
               KWin::EffectWindow *w, const KWin::Region &deviceRegion, const KWin::WindowPaintData &data);

    // Liquid glass or transparent (Clear) windows: the output wears "Liquid glass" (`liquid` in the contract)
    // or "Clear" (`transparent: true`), and GlassEffect captures the sharp background in paintWindow (before
    // KWin's blur runs) and draws the liquid glass or the sharp transparent passthrough in drawWindow.
    struct LiquidLook
    {
        bool dark = true;
        float radius = 14.0f;       // logical px, as the window is drawn (< 0: square corners)
        bool pane = true;           // legacy: the pane (card.h), else the card
        bool glass = false;         // a control's glass ("glass" in the contract)
        bool clear = false;         // Clear ("transparent": true in contract): sharp blur-bypass passthrough
        float frost = -1.0f;        // the place's own frost (logical px), how much tint, its colour (alpha 0: the
        float amount = -1.0f;       // glass's own; < 0: the same)
        QVector4D colour{0, 0, 0, 0};
        QVector4D tint{0, 0, 0, 0}; // a layer over it (rgb, alpha)
    };
    // Whether w wears capture-backed liquid glass or transparent Clear on this output now, and how.
    bool liquidFor(KWin::LogicalOutput *screen, KWin::EffectWindow *w, double scale, LiquidLook *look) const;
    // Whether w could wear liquid glass or transparent Clear on some output (for the repaint helper GlassEffect keeps).
    bool liquidCandidate(KWin::EffectWindow *w) const;
    bool hasLiquid() const
    {
        return m_hasLiquid;
    }

Q_SIGNALS:
    // The contract was read again.
    void changed();

private:
    struct OutputMaterial
    {
        int mode = -1;          // (the contract's legacy mode: 0..4 = a built-in)
        QString program;        // which shader: "builtin:<id>" or "file:<path>" ("" = none)
        bool liquid = false;
        bool liquidPane = true;
        bool liquidGlass = false;
        bool transparent = false;
        float liquidFrost = -1.0f;      // (LiquidLook's frost, amount, colour)
        float liquidAmount = -1.0f;
        QVector4D liquidColour{0.0f, 0.0f, 0.0f, 0.0f};
        bool light = false;
        bool opaque = true;         // it hides what's behind it (opaque/wallpaper kinds): what fades under it stays
        float veil = 0.0f;
        float grain = 0.0f;
        bool readsFrost = false;    // its shader samples the frosted wallpaper (atomFrost: frostTex) ...
        bool readsWall = false;     // ... or the sharp one (atomWallpaper: wallTex); the contract names them
        QString frost;
        QString wallpaper;
        QVector4D params{0.0f, 0.0f, 0.0f, 0.0f};
        QVector4D tint{0.0f, 0.0f, 0.0f, 0.0f};
        QVector4D baseColor{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D highColor{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colA{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colB{0.0f, 0.0f, 0.0f, 1.0f};
        QVector4D colC{0.0f, 0.0f, 0.0f, 1.0f};

        bool operator==(const OutputMaterial &) const = default;
    };

    // One material an output shows, as a layer of a cross-fade.
    struct Layer
    {
        OutputMaterial mat;
        bool none = false;          // the contract wants no material here (fades what's under it out, then goes)
        bool empty = false;         // draws nothing (none, or its picture or shader failed): fades what's under it out
        bool started = false;       // it has begun to show (its pictures were up)
        bool running = false;       // its fade runs now (only ever the top layer's)
        float progress = 0.0f;      // how far its fade has come, 0..1 (stays where it was when another came over it)
        std::chrono::steady_clock::time_point start;
        std::chrono::milliseconds duration{0};
        QEasingCurve curve;
        int frames = 0;             // frames drawn while it faded (the debug log)
    };
    static constexpr size_t kMaxLayers = 3;

    // A material picture: decoding on a worker (job), then going up to its texture between frames (image),
    // then ready to draw from.
    struct CachedPicture
    {
        std::unique_ptr<KWin::GLTexture> texture;
        QImage image;                       // decoded, rows [uploaded, height) not in the texture yet
        int uploaded = 0;
        std::shared_ptr<PictureJob> job;    // the decode in flight
        qint64 size = -1;                   // the file as it was decoded (reload drops a picture that changed)
        QDateTime modified;
        qint64 decodeNs = 0;                // for the debug log
        qint64 uploadNs = 0;
        qint64 longestStepNs = 0;
        int steps = 0;

        bool ready() const
        {
            return texture && image.isNull();
        }
    };

    void updateWatches();
    void scheduleReload();
    void reload(bool initial = false);
    void clearContract();
    void recomputeCorners();
    bool shouldPaint(KWin::EffectWindow *w) const;
    bool canWear(KWin::EffectWindow *w) const;

    // Whether every picture a material reads is up, and whether each has come or failed.
    bool picturesReady(const OutputMaterial &mat) const;
    bool picturesSettled(const OutputMaterial &mat) const;
    // A material's two pictures for a draw on this output (frost, wallpaper; the 1 px dummy for one it doesn't
    // read), asking for the ones not up yet. false: not both up. The one place a draw's pictures are picked (a live
    // blur as the frost would come in here).
    bool picturesFor(const OutputMaterial &mat, KWin::LogicalOutput *screen, double scale, KWin::GLTexture **frost,
                     KWin::GLTexture **wall);

    // The cross-fade, between frames. retarget: what an output shows moves toward what the contract wants (reload,
    // and when a fade ends). updateFades: a new layer whose pictures came (or failed) begins to fade in, and a fade
    // that has ended drops the layers under it. Painting reads the clock at the frame's time.
    void retarget(const QString &name, bool initial);
    void updateFades();
    void begin(Layer &layer, const QString &name, size_t under, std::chrono::steady_clock::time_point now);
    static float progressAt(const Layer &layer, std::chrono::steady_clock::time_point now);
    static void freeze(Layer &layer, std::chrono::steady_clock::time_point now);
    static void resume(Layer &layer, std::chrono::steady_clock::time_point now);
    void scheduleFadeEnd();
    void updateActive();
    void drawLayer(const DrawGeometry &geo, const OutputMaterial &mat, KWin::GLTexture *frost, KWin::GLTexture *wall,
                   float opacity);
    // The picture's texture once it's ready; the first ask starts its decode (at most `limit` device px).
    KWin::GLTexture *pictureFor(const QString &path, const QSize &limit);
    // The picture's texture if it's ready (never starts a decode).
    KWin::GLTexture *readyPicture(const QString &path) const;
    void pictureDecoded(const std::shared_ptr<PictureJob> &job);
    void uploadStep();
    void warm(KWin::GLTexture *texture);
    // Ends the holds whose new picture came (or failed), drops the pictures nothing shows, repaints.
    void settlePictures();
    void evictUnused();
    KWin::GLTexture *dummyTexture();

    const std::shared_ptr<KWin::EglContext> m_context;
    QString m_contractPath;
    QFileSystemWatcher m_watcher;
    QTimer m_reloadTimer;
    bool m_hadFile = false;
    QByteArray m_lastRaw;

    float m_radius = 14.0f;
    int m_fadeMs = 1000;            // the contract's `fade` (before KWin's animation speed) ...
    QEasingCurve m_fadeCurve{QEasingCurve::Linear};    // ... and its curve
    QSet<QString> m_exclude;
    std::unordered_map<QString, OutputMaterial> m_outputs;
    bool m_hasActive = false;
    bool m_hasLiquid = false;

    // one compiled material: a built-in, or a file someone added (compiled when the contract is read, between
    // frames; kept until nothing names it; one that failed stays failed, so it's never retried each frame)
    struct Program
    {
        std::unique_ptr<KWin::GLShader> shader;
        bool failed = false;
        int mvp = -1;
        int opacity = -1;
        int boxSize = -1;
        int screenPos = -1;
        int screenSize = -1;
        int dpr = -1;
        int isLight = -1;
        int veil = -1;
        int grain = -1;
        int sheen = -1;
        int radius = -1;
        int rimAlpha = -1;
        int circle = -1;
        int origin = -1;
        int baseColor = -1;
        int highColor = -1;
        int colA = -1;
        int colB = -1;
        int colC = -1;
        int rimA = -1;
        int rimB = -1;
        int time = -1;
        int params = -1;
        int tint = -1;
        int frostTex = -1;
        int wallTex = -1;
        ScreenUniforms screen;
    };
    // Builds it (once) if it isn't built: only from reload. programOf: the built one, or nullptr (paint).
    Program *programFor(const QString &key);
    const Program *programOf(const QString &key) const;
    std::unordered_map<QString, Program> m_programs;

    std::unordered_map<QString, CachedPicture> m_pictures;
    QSet<QString> m_failedPictures;
    // Per output (connector): what it shows, bottom to top (one layer when nothing fades; a new one waits on top,
    // unseen, until its pictures are up).
    std::unordered_map<QString, std::vector<Layer>> m_shown;
    int m_running = 0;              // fades running
    QTimer m_fadeTimer;             // when the next one ends
    std::chrono::steady_clock::time_point m_frameTime;  // the frame being painted
    QThreadPool m_decoders;
    QTimer m_uploadTimer;
    std::unique_ptr<KWin::GLTexture> m_warmTarget;          // 1 px, for warm()
    std::unique_ptr<KWin::GLFramebuffer> m_warmFramebuffer;
    std::unique_ptr<KWin::GLTexture> m_dummy;

    bool m_cornersDirty = true;
    std::unordered_set<const KWin::EffectWindow *> m_squareCorners;
};

} // namespace AtomGlass
