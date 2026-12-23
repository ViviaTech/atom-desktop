#include "liveglass.h"

#include "atom-glass-shader.h"
#include "qwayland-atom-glass-v1.h"

#include <QColor>
#include <QGuiApplication>
#include <QHash>
#include <QLoggingCategory>
#include <QMutexLocker>
#include <QPointF>
#include <QRectF>
#include <QSizeF>
#include <QVector2D>
#include <QVector3D>
#include <QVector4D>
#include <QWaylandClientExtensionTemplate>
#include <qpa/qplatformnativeinterface.h>

#include <cmath>

Q_LOGGING_CATEGORY(ATOM_LIVEGLASS, "atom.liveglass", QtWarningMsg)

namespace
{

int fieldIndex(const char *name)
{
    int at = 0;
    for (const AtomGlass::Field &f : AtomGlass::kFields) {
        if (qstrcmp(f.name, name) == 0) {
            return at;
        }
        at += f.floats;
    }
    return -1;
}

// Where some inputs sit in a record's uniforms (for the reach of what the glass reads).
const int kUnit = fieldIndex("unit");
const int kRefraction = fieldIndex("refraction");
const int kFrostBlur = fieldIndex("frostBlur");
const int kMirrorSoft = fieldIndex("mirrorSoft");
const int kMirrorReach = fieldIndex("mirrorReach");

// The global (one per process). Active while KWin's atom_glass effect is loaded.
class Manager : public QWaylandClientExtensionTemplate<Manager, &QtWayland::atom_glass_manager_v1::destroy>,
                public QtWayland::atom_glass_manager_v1
{
public:
    Manager()
        : QWaylandClientExtensionTemplate(2)
    {
        initialize();
        connect(this, &QWaylandClientExtension::activeChanged, this, [this] { ++generation; });
    }
    static Manager *instance()
    {
        static Manager *manager = QGuiApplication::platformName().startsWith(QLatin1String("wayland")) ? new Manager : nullptr;
        return manager;
    }
    // bumped whenever the global comes or goes: glass objects made before belong to the old one
    std::atomic<int> generation{0};
};

// One window's glass: its shapes, sent in each frame's sync when they changed.
class GlassWindow : public QObject
{
public:
    static GlassWindow *of(QQuickWindow *window)
    {
        static QHash<QQuickWindow *, GlassWindow *> windows;
        GlassWindow *&w = windows[window];
        if (!w) {
            w = new GlassWindow(window);
            connect(w, &QObject::destroyed, w, [window] { windows.remove(window); }, Qt::DirectConnection);
        }
        return w;
    }

    void add(GlassShape *shape)
    {
        QMutexLocker lock(&m_mutex);
        if (!m_shapes.contains(shape)) {
            m_shapes.append(shape);
        }
    }
    void remove(GlassShape *shape)
    {
        QMutexLocker lock(&m_mutex);
        m_shapes.removeAll(shape);
    }

private:
    explicit GlassWindow(QQuickWindow *window)
        : QObject(window)
        , m_window(window)
    {
        connect(window, &QQuickWindow::beforeSynchronizing, this, &GlassWindow::sync, Qt::DirectConnection);
    }
    ~GlassWindow() override
    {
        drop();
    }

    void drop()
    {
        if (m_glass.object()) {
            m_glass.destroy();
        }
        m_surface = nullptr;
        m_sent.clear();
    }

    // The render thread, GUI thread blocked: every item is as this frame draws it.
    void sync()
    {
        Manager *manager = Manager::instance();
        if (!manager || !manager->isActive() || !manager->object()) {
            m_surface = nullptr;    // (its glass object went with the old global)
            m_sent.clear();
            return;
        }
        std::vector<float> records;
        int count = 0;
        {
            QMutexLocker lock(&m_mutex);
            for (const QPointer<GlassShape> &shape : std::as_const(m_shapes)) {
                if (shape && shape->record(records)) {
                    ++count;
                }
            }
        }
        if (count == 0 && !m_glass.object()) {
            return;                 // never had glass: nothing to say
        }
        auto *native = QGuiApplication::platformNativeInterface();
        auto *surface = static_cast<struct ::wl_surface *>(native ? native->nativeResourceForWindow("surface", m_window) : nullptr);
        if (!surface) {
            return;
        }
        const int generation = manager->generation;
        if (surface != m_surface || generation != m_generation) {
            if (m_glass.object()) {
                m_glass.destroy();      // (one made under a global that left is ignored by KWin: still freed)
            }
            m_glass.init(manager->get_glass(surface));
            m_surface = surface;
            m_generation = generation;
            m_sent.clear();
        }
        std::vector<float> message{float(AtomGlass::kLayout), float(AtomGlass::kStride), float(count)};
        message.insert(message.end(), records.begin(), records.end());
        const QByteArray bytes(reinterpret_cast<const char *>(message.data()), qsizetype(message.size() * sizeof(float)));
        if (bytes == m_sent) {
            return;
        }
        m_glass.set_shapes(bytes);      // applied by the commit this frame ends with
        m_sent = bytes;
    }

    QQuickWindow *m_window;
    QMutex m_mutex;                     // m_shapes: changed in the GUI thread, read in the sync
    QList<QPointer<GlassShape>> m_shapes;
    QtWayland::atom_glass_v1 m_glass;
    struct ::wl_surface *m_surface = nullptr;
    int m_generation = -1;
    QByteArray m_sent;
};

// A property value -> floats (the shader's float / vec2 / vec3 / vec4).
int append(std::vector<float> &out, const QVariant &v)
{
    switch (v.typeId()) {
    case QMetaType::Double:
    case QMetaType::Float:
    case QMetaType::Int:
    case QMetaType::Bool:
        out.push_back(v.toFloat());
        return 1;
    case QMetaType::QSizeF:
    case QMetaType::QSize: {
        const QSizeF s = v.toSizeF();
        out.insert(out.end(), {float(s.width()), float(s.height())});
        return 2;
    }
    case QMetaType::QPointF:
    case QMetaType::QPoint: {
        const QPointF p = v.toPointF();
        out.insert(out.end(), {float(p.x()), float(p.y())});
        return 2;
    }
    case QMetaType::QVector2D: {
        const QVector2D p = v.value<QVector2D>();
        out.insert(out.end(), {p.x(), p.y()});
        return 2;
    }
    case QMetaType::QVector3D: {
        const QVector3D p = v.value<QVector3D>();
        out.insert(out.end(), {p.x(), p.y(), p.z()});
        return 3;
    }
    case QMetaType::QVector4D: {
        const QVector4D p = v.value<QVector4D>();
        out.insert(out.end(), {p.x(), p.y(), p.z(), p.w()});
        return 4;
    }
    case QMetaType::QRectF:
    case QMetaType::QRect: {
        const QRectF r = v.toRectF();
        out.insert(out.end(), {float(r.x()), float(r.y()), float(r.width()), float(r.height())});
        return 4;
    }
    case QMetaType::QColor: {
        const QColor c = v.value<QColor>();
        out.insert(out.end(), {float(c.redF()), float(c.greenF()), float(c.blueF()), float(c.alphaF())});
        return 4;
    }
    default:
        return 0;
    }
}

} // namespace

LiveGlass::LiveGlass(QObject *parent)
    : QObject(parent)
{
    if (Manager *manager = Manager::instance()) {
        connect(manager, &QWaylandClientExtension::activeChanged, this, &LiveGlass::availableChanged);
        connect(manager, &QWaylandClientExtension::versionChanged, this, &LiveGlass::availableChanged);
    }
}

bool LiveGlass::available() const
{
    Manager *manager = Manager::instance();
    return manager && manager->isActive();
}

bool LiveGlass::lockScreen() const
{
    Manager *manager = Manager::instance();
    return manager && manager->isActive() && manager->QWaylandClientExtension::version() >= 2;
}

GlassShape::GlassShape(QQuickItem *parent)
    : QQuickItem(parent)
{
}

GlassShape::~GlassShape()
{
    attach(nullptr);
}

void GlassShape::setGlass(QQuickItem *glass)
{
    if (m_glass == glass) {
        return;
    }
    if (m_glass) {
        disconnect(m_glass, nullptr, this, nullptr);
    }
    m_glass = glass;
    m_props.clear();
    if (m_glass) {
        const QMetaObject *mo = m_glass->metaObject();
        const int touchedSlot = metaObject()->indexOfSlot("touched()");
        for (const AtomGlass::Field &f : AtomGlass::kFields) {
            const int i = mo->indexOfProperty(f.name);
            if (i < 0) {
                qCWarning(ATOM_LIVEGLASS) << "GlassShape: the glass has no property" << f.name << "(not a LiquidGlass?)";
                m_props.clear();
                break;
            }
            const QMetaProperty p = mo->property(i);
            m_props.push_back(p);
            // a changed input means a new frame (the item itself may not change at all)
            if (p.hasNotifySignal()) {
                QMetaObject::connect(m_glass, p.notifySignalIndex(), this, touchedSlot);
            }
        }
    }
    Q_EMIT glassChanged();
    touched();
}

void GlassShape::touched()
{
    if (m_window) {
        m_window->update();
    }
}

void GlassShape::itemChange(ItemChange change, const ItemChangeData &value)
{
    if (change == ItemSceneChange) {
        attach(value.window);
    }
    QQuickItem::itemChange(change, value);
}

void GlassShape::attach(QQuickWindow *window)
{
    if (m_window == window) {
        return;
    }
    if (m_window) {
        GlassWindow::of(m_window)->remove(this);
        m_window->update();             // the next frame says it's gone
    }
    m_window = window;
    if (m_window) {
        GlassWindow::of(m_window)->add(this);
        m_window->update();
    }
}

bool GlassShape::record(std::vector<float> &out) const
{
    QQuickItem *g = m_glass;
    if (!g || m_props.empty() || !g->isVisible() || g->width() <= 0 || g->height() <= 0) {
        return false;
    }
    double opacity = 1;
    for (QQuickItem *i = g; i; i = i->parentItem()) {
        opacity *= i->opacity();
    }
    if (opacity <= 0.002) {
        return false;
    }
    const QRectF rect = g->mapRectToScene(QRectF(0, 0, g->width(), g->height()));
    const double k = rect.width() / g->width();     // its scale on the window (the glass scales as a whole)

    std::vector<float> u;
    u.reserve(AtomGlass::kStride);
    for (size_t i = 0; i < m_props.size(); ++i) {
        const int want = AtomGlass::kFields[i].floats;
        const int got = append(u, m_props[i].read(g));
        if (got != want) {
            u.resize(u.size() - got);
            u.insert(u.end(), want, 0.0f);
        }
    }
    if (kUnit >= 0) {
        u[kUnit] *= float(k);
    }
    for (float &v : u) {
        if (!std::isfinite(v)) {
            v = 0;
        }
    }
    // What it reads reaches past it: the rim's mirror looks out, the frost spreads (u -> logical px).
    const auto at = [&](int i) { return i >= 0 ? double(u[i]) : 0.0; };
    const double reach = std::max(at(kMirrorReach) + 2 * at(kMirrorSoft), 2.5 * at(kFrostBlur) + std::abs(at(kRefraction)));
    const double margin = reach * at(kUnit) + 8;
    const QRectF sample = rect.adjusted(-margin, -margin, margin, margin);

    out.insert(out.end(), {float(rect.x()), float(rect.y()), float(rect.width()), float(rect.height()),
                           float(sample.x()), float(sample.y()), float(sample.width()), float(sample.height()),
                           float(std::clamp(opacity, 0.0, 1.0))});
    out.insert(out.end(), u.begin(), u.end());
    return true;
}
