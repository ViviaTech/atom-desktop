#include "widgetsettings.h"
#include <Plasma/Applet>
#include <Plasma/Containment>
#include <PlasmaQuick/ConfigView>
#include <QAction>
#include <QApplication>
#include <QSet>

WidgetSettings::WidgetSettings(QQuickItem *parent)
    : QQuickItem(parent)
{
}

WidgetSettings::~WidgetSettings()
{
    close();
}

void WidgetSettings::setApplet(QObject *applet)
{
    if (applet == m_applet) {
        return;
    }
    m_applet = applet;
    Q_EMIT appletChanged();
    if (isComponentComplete()) {
        open();
    }
}

void WidgetSettings::componentComplete()
{
    QQuickItem::componentComplete();
    open();
}

void WidgetSettings::close()
{
    if (!m_view) {
        return;
    }
    if (m_content) {
        m_content->setParentItem(m_view->contentItem());        // (the view takes its page along)
    }
    m_content = nullptr;
    m_view.reset();
}

void WidgetSettings::open()
{
    close();
    if (auto *applet = qobject_cast<Plasma::Applet *>(m_applet)) {
        m_view = std::make_unique<PlasmaQuick::ConfigView>(applet);     // (its init() is what loads KDE's dialog: never called)
        connect(applet, &QObject::destroyed, this, [this] { close(); Q_EMIT contentChanged(); });
        m_view->setSource(m_page);
        m_content = m_view->rootObject();
        if (m_content) {
            m_content->setParentItem(this);
            m_content->setSize(size());
        }
    }
    Q_EMIT contentChanged();
}

void WidgetSettings::geometryChange(const QRectF &now, const QRectF &was)
{
    QQuickItem::geometryChange(now, was);
    if (m_content) {
        m_content->setSize(now.size());
    }
}

QString Controls::kind(QObject *o) const
{
    if (!o) {
        return {};
    }
    // KDE's own first: they're made of a button or a field
    for (const QMetaObject *m = o->metaObject(); m; m = m->superClass()) {
        const QByteArray name(m->className());
        const auto is = [&name](const char *type) { return name == type || name.startsWith(QByteArray(type) + "_Q"); };
        if (is("ColorButton")) {
            return QStringLiteral("colour");
        }
        if (is("KeySequenceItem")) {
            return QStringLiteral("keys");
        }
        if (is("DoubleSpinBox") || is("QQuickDoubleSpinBox")) {
            return QStringLiteral("spin");
        }
        if (is("InlineMessage")) {
            return QStringLiteral("message");
        }
        if (is("ListItemDragHandle")) {
            return QStringLiteral("handle");
        }
        if (is("ContextualHelpButton") || is("QQuickScrollBar") || is("QQuickImage")) {
            return QStringLiteral("skip");
        }
    }
    if (QByteArray(o->metaObject()->className()).startsWith("Choices_Q") && o->property("maxAllowedSensors").isValid()) {
        return QStringLiteral("chooser");
    }
    if (o->property("configFile").isValid() && o->inherits("QQuickAbstractButton")) {
        return QStringLiteral("store");
    }
    static constexpr std::pair<const char *, const char *> all[] = {
        {"QQuickSwitchDelegate", "check"}, {"QQuickCheckDelegate", "check"}, {"QQuickRadioDelegate", "radio"}, {"QQuickSwitch", "check"},
        {"QQuickCheckBox", "check"}, {"QQuickRadioButton", "radio"}, {"QQuickComboBox", "combo"}, {"QQuickSpinBox", "spin"},
        {"QQuickSlider", "slider"}, {"QQuickTextField", "text"}, {"QQuickTextArea", "area"}, {"QQuickItemDelegate", "row"},
        {"QQuickAbstractButton", "button"}, {"QQuickLabel", "label"}, {"QQuickListView", "list"}, {"QQuickTableView", "list"},
        {"QQuickGridView", "grid"}, {"QQuickText", "label"},
    };
    for (const auto &[type, kind] : all) {
        if (o->inherits(type)) {
            return QString::fromLatin1(kind);
        }
    }
    return {};
}

QVariantList Controls::kids(QQuickItem *o) const
{
    QVariantList out;
    if (o) {
        const auto items = o->childItems();
        for (QQuickItem *i : items) {
            out << QVariant::fromValue(i);
        }
    }
    return out;
}

static QString opens(const QObject *o)
{
    for (const QMetaObject *m = o->metaObject(); m; m = m->superClass()) {
        const QByteArray name(m->className());
        if (name == "QQuickFontDialog" || name == "QQuickLabsPlatformFontDialog") {
            return QStringLiteral("font");
        }
        if (name == "QQuickColorDialog" || name == "QQuickLabsPlatformColorDialog") {
            return QStringLiteral("colour");
        }
        if (name == "QQuickFileDialog" || name == "QQuickFolderDialog" || name == "QQuickLabsPlatformFileDialog" || name == "QQuickLabsPlatformFolderDialog") {
            return QStringLiteral("file");
        }
        if (name.contains("IconDialog")) {
            return QStringLiteral("icon");
        }
        if (name == "QQuickToolTip") {
            return {};
        }
        if (name == "QQuickMenu") {
            return QStringLiteral("menu");
        }
        if (name == "QQuickPopup") {
            return QStringLiteral("popup");
        }
        if (name == "QQuickAbstractDialog" || name == "QQuickLabsPlatformDialog" || name == "QWindow") {
            return QStringLiteral("window");
        }
    }
    return {};
}

static void gather(QObject *o, QVariantList &out, QSet<QObject *> &seen)
{
    if (!o || seen.contains(o)) {
        return;
    }
    seen.insert(o);
    if (const QString is = opens(o); !is.isEmpty()) {
        out << QVariantMap{{QStringLiteral("object"), QVariant::fromValue(o)}, {QStringLiteral("is"), is}};
    }
    for (QObject *kid : o->children()) {
        gather(kid, out, seen);
    }
    if (auto *item = qobject_cast<QQuickItem *>(o)) {
        const auto items = item->childItems();
        for (QQuickItem *kid : items) {
            gather(kid, out, seen);
        }
    }
}

QVariantList Controls::popups(QObject *page) const
{
    QVariantList out;
    QSet<QObject *> seen;
    gather(page, out, seen);
    return out;
}

void Controls::set(QObject *o, const QString &name, const QVariant &value) const
{
    if (o) {
        o->setProperty(name.toUtf8().constData(), value);
    }
}

void Controls::press(QObject *button) const
{
    const QPointer<QObject> o(button);
    const auto says = [&o](const char *signal) {
        if (o && o->metaObject()->indexOfMethod(QByteArray(signal) + "()") >= 0) {
            QMetaObject::invokeMethod(o, signal);
        }
    };
    says("pressed");
    if (o && o->property("checkable").toBool()) {
        o->setProperty("checked", !o->property("checked").toBool());
        says("toggled");
    }
    says("released");
    if (auto *action = o ? o->property("action").value<QObject *>() : nullptr) {
        QMetaObject::invokeMethod(action, "trigger");
    }
    says("clicked");
}

void Controls::note()
{
    m_known.clear();
    const auto windows = QGuiApplication::topLevelWindows();
    for (QWindow *w : windows) {
        m_known << w;
    }
}

int Controls::hush()
{
    int n = 0;
    const auto widgets = QApplication::topLevelWidgets();
    for (QWidget *w : widgets) {
        if (w->isVisible() && w->inherits("KIconDialog") && !m_known.contains(w->windowHandle())) {
            m_icons = w;
        }
    }
    const auto windows = QGuiApplication::topLevelWindows();
    for (QWindow *w : windows) {
        if (w->isVisible() && !m_known.contains(w)) {
            w->close();
            ++n;
        }
    }
    return n;
}

bool Controls::giveIcon(const QString &name) const
{
    return m_icons && QMetaObject::invokeMethod(m_icons, "newIconName", Q_ARG(QString, name)) && QMetaObject::invokeMethod(m_icons, "accept");
}

void Controls::answerFor(QObject *applet)
{
    auto *a = qobject_cast<Plasma::Applet *>(applet);
    QAction *action = a ? a->internalAction(QStringLiteral("configure")) : nullptr;
    if (action && disconnect(action, SIGNAL(triggered(bool)), a, nullptr)) {        // (Plasma's own answer: its settings window)
        connect(action, &QAction::triggered, this, [this, a = QPointer<QObject>(a)] { Q_EMIT asked(a); });
    }
}

void Controls::ownWindow(QObject *applet) const
{
    auto *a = qobject_cast<Plasma::Applet *>(applet);
    if (a && a->containment()) {
        Q_EMIT a->containment()->configureRequested(a);
    }
}
