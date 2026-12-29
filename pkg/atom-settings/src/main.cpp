#include "atombackend.h"
#include "atomkeys.h"
#include "displaybackend.h"
#include "holidays.h"
#include "kconfigbatch.h"
#include "settingshost.h"
#include "singleinstance.h"
#include "skintheme.h"
#include "urlinterceptor.h"

#include <KConfigGroup>
#include <KLocalizedString>
#include <KSharedConfig>

#include <QApplication>
#include <QCommandLineOption>
#include <QCommandLineParser>
#include <QDir>
#include <QFileInfo>
#include <QFontDatabase>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>

#include <cmath>
#include <cstdio>
#include <memory>
#include <unistd.h>

namespace {

bool hasArg(int argc, char **argv, const char *flag)
{
    for (int i = 1; i < argc; ++i) {
        if (qstrcmp(argv[i], flag) == 0) {
            return true;
        }
    }
    return false;
}

void setEnvDefault(const char *name, const char *value)
{
    if (qEnvironmentVariableIsEmpty(name)) {
        qputenv(name, value);
    }
}

// How much larger than usual the system's text is set (Settings > Fonts; the rule is atom/displays.py text_scale():
// 10 points = 1, 16 = 1.5, the most). This window is drawn in pixels, so it's all drawn that much larger, and KDE's
// pages, which follow the font by themselves, get the font that much smaller to end up the same.
double textScale()
{
    const auto font = KSharedConfig::openConfig(QStringLiteral("kdeglobals"), KConfig::SimpleConfig)
                          ->group(QStringLiteral("General"))
                          .readEntry("font", QString())
                          .split(QLatin1Char(','));
    const double points = font.value(1).toDouble();
    const double pixels = font.value(2).toDouble();
    return qBound(1.0, std::round((points > 0 ? points : pixels * 0.75) * 10.0) / 100.0, 1.5);
}

QString resolveRepoRoot()
{
    const QString envRoot = qEnvironmentVariable("ATOM_RICE_ROOT");
    if (!envRoot.isEmpty()) {
        return QDir(envRoot).absolutePath();
    }
    return QDir::home().filePath(QStringLiteral(".config/plasma-rice"));
}

QString loadHubotFont(const QString &repoRoot)
{
    const QString fontPath = QDir(repoRoot).filePath(
        QStringLiteral("plasmoids/com.viviatech.launcher/contents/fonts/HubotSans.ttf"));
    if (QFileInfo::exists(fontPath)) {
        const int id = QFontDatabase::addApplicationFont(fontPath);
        if (id >= 0) {
            const QStringList families = QFontDatabase::applicationFontFamilies(id);
            if (!families.isEmpty()) {
                return families.first();
            }
        }
    }
    return QStringLiteral("Inter Display");
}

} // namespace

int main(int argc, char **argv)
{
    if (argc > 1 && qstrcmp(argv[1], "--holidays") == 0) {
        const QCoreApplication app(argc, argv);
        return Holidays::print(QCoreApplication::arguments().mid(2));
    }
    if (argc > 1 && qstrcmp(argv[1], "--kconfig-batch") == 0) {
        const QCoreApplication app(argc, argv);
        return KConfigBatch::run();
    }

    const bool preNoSkin = hasArg(argc, argv, "--no-skin");

    // Must be set before creating QApplication / first QQuickWindow
    QQuickWindow::setDefaultAlphaBuffer(true);
    setEnvDefault("QML_XHR_ALLOW_FILE_READ", "1");
    if (!preNoSkin) {
        setEnvDefault("QT_QUICK_CONTROLS_STYLE", "org.kde.union");
        setEnvDefault("UNION_STYLE_NAME", "atom");
        setEnvDefault("KDE_KIRIGAMI_FORMS_STYLE", "atom");
    }

    const double text = textScale();
    const QByteArray scaleWas = qgetenv("QT_SCALE_FACTOR");
    if (text > 1.0) {
        qputenv("QT_SCALE_FACTOR", QByteArray::number(text * (scaleWas.isEmpty() ? 1.0 : scaleWas.toDouble()), 'g', 4));
    }

    QApplication app(argc, argv);
    if (text > 1.0) {
        QFont font = QApplication::font();
        if (font.pointSizeF() > 0) {
            font.setPointSizeF(font.pointSizeF() / text);
            QApplication::setFont(font);
        }
        if (scaleWas.isEmpty()) {
            qunsetenv("QT_SCALE_FACTOR");       // (what's started from here has its own size)
        } else {
            qputenv("QT_SCALE_FACTOR", scaleWas);
        }
    }
    QCoreApplication::setOrganizationName(QStringLiteral("atom-settings"));
    QCoreApplication::setApplicationName(QStringLiteral("atom-settings"));
    QGuiApplication::setDesktopFileName(QStringLiteral("systemsettings"));
    KLocalizedString::setApplicationDomain("systemsettings");

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Atom Settings — Atom Desktop's settings host"));
    parser.addHelpOption();
    parser.addPositionalArgument(QStringLiteral("kcm_id"),
                                 QStringLiteral("Optional KCM or Atom page ID to open directly."),
                                 QStringLiteral("[kcm_id]"));

    const QCommandLineOption groupOpt(QStringLiteral("group"),
                                      QStringLiteral("Initial category group ID to select."),
                                      QStringLiteral("id"));
    const QCommandLineOption searchOpt(QStringLiteral("search"),
                                       QStringLiteral("Initial search query."),
                                       QStringLiteral("query"));
    const QCommandLineOption noSkinOpt(QStringLiteral("no-skin"),
                                       QStringLiteral("Disable Atom URL swaps and Union style overrides."));
    const QCommandLineOption grabOpt(QStringLiteral("grab"),
                                     QStringLiteral("Grab window PNG to path after settle delay and exit."),
                                     QStringLiteral("pngPath"));
    const QCommandLineOption grabMsOpt(QStringLiteral("grab-ms"),
                                       QStringLiteral("Delay in ms before grabbing (default 2500)."),
                                       QStringLiteral("ms"),
                                       QStringLiteral("2500"));
    const QCommandLineOption widthOpt(QStringLiteral("width"),
                                      QStringLiteral("Override initial window width."),
                                      QStringLiteral("w"));
    const QCommandLineOption heightOpt(QStringLiteral("height"),
                                       QStringLiteral("Override initial window height."),
                                       QStringLiteral("h"));
    const QCommandLineOption conformanceOpt(QStringLiteral("conformance"),
                                            QStringLiteral("Load a single KCM in isolation and report LOAD_OK/LOAD_FAIL."),
                                            QStringLiteral("kcm_id"));
    const QCommandLineOption argsOpt(QStringLiteral("args"),
                                     QStringLiteral("Space separated arguments for the page (as KDE's System Settings)."),
                                     QStringLiteral("arguments"));

    parser.addOptions({groupOpt, searchOpt, noSkinOpt, grabOpt, grabMsOpt, widthOpt, heightOpt, conformanceOpt, argsOpt});
    parser.process(app);
    const auto moduleArgs = [&argsOpt](const QCommandLineParser &p) {
        return p.value(argsOpt).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    };

    const QString repoRoot = resolveRepoRoot();
    const QString wideFont = loadHubotFont(repoRoot);
    const bool noSkin = parser.isSet(noSkinOpt);
    const QString grabPath = parser.value(grabOpt);
    const int grabMs = qMax(100, parser.value(grabMsOpt).toInt());
    const int reqW = parser.isSet(widthOpt) ? parser.value(widthOpt).toInt() : 0;
    const int reqH = parser.isSet(heightOpt) ? parser.value(heightOpt).toInt() : 0;
    const QString conformanceId = parser.value(conformanceOpt);
    const QStringList posArgs = parser.positionalArguments();

    // One Atom Settings at a time (not for grabs, conformance runs or ATOM_SETTINGS_MULTI=1): a later launch
    // hands its page to the open window and quits before building anything
    SingleInstance single;
    const bool shared = conformanceId.isEmpty() && grabPath.isEmpty()
        && qEnvironmentVariable("ATOM_SETTINGS_MULTI") != QLatin1String("1");
    if (shared && !single.claim() && single.forward(app.arguments().mid(1))) {
        return 0;
    }

    // Single shared QQmlEngine for the host and every KCM
    auto engine = std::make_shared<QQmlEngine>();
    QObject::connect(engine.get(), &QQmlEngine::quit, &app, &QCoreApplication::quit);

    // addImportPath prepends to the front, so add in reverse priority order:
    // final search order: [skin, qml, ~/.local/lib/qt6/qml, system...]
    engine->addImportPath(QDir::home().filePath(QStringLiteral(".local/lib/qt6/qml")));
    engine->addImportPath(QDir(repoRoot).filePath(QStringLiteral("qml")));
    engine->addImportPath(QDir(repoRoot).filePath(QStringLiteral("qml/AtomSettings/skin")));

    UrlInterceptor interceptor(repoRoot);
    interceptor.enabled = !noSkin;
    engine->addUrlInterceptor(&interceptor);

    SkinTheme skinTheme(repoRoot, wideFont, noSkin);
    PickerBridge pickerBridge;

    SettingsHost::Options hostOpts;
    hostOpts.repoRoot = repoRoot;
    hostOpts.initialPage = !conformanceId.isEmpty() ? conformanceId : (posArgs.isEmpty() ? QString() : posArgs.first());
    hostOpts.initialGroup = parser.value(groupOpt);
    hostOpts.initialSearch = parser.value(searchOpt);
    hostOpts.initialArgs = moduleArgs(parser);
    hostOpts.grabMode = !grabPath.isEmpty();
    hostOpts.noSkin = noSkin;

    SettingsHost host(engine, &interceptor, &skinTheme, hostOpts);
    DisplayBackend displayBackend(&skinTheme);
    AtomBackend atomBackend(repoRoot);
    AtomKeys atomKeys(repoRoot);

    QObject::connect(&displayBackend, &DisplayBackend::applied, &host, [&host]() {
        host.refreshValues(QStringLiteral("kcm_kscreen"));
    });
    QObject::connect(&atomBackend, &AtomBackend::applied, &host, [&host]() {
        host.refreshValues(QStringLiteral("atom_features"));
        host.refreshValues(QStringLiteral("atom_battery"));
        host.refreshValues(QStringLiteral("atom_pad"));
        host.refreshValues(QStringLiteral("atom_place"));
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &host, &SettingsHost::prepareQuit);

    // Ensure C++ owns all singletons
    QQmlEngine::setObjectOwnership(skinTheme.skinMap(), QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&pickerBridge, QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&host, QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&displayBackend, QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&atomBackend, QQmlEngine::CppOwnership);
    QQmlEngine::setObjectOwnership(&atomKeys, QQmlEngine::CppOwnership);

    qmlRegisterSingletonInstance("AtomSkin", 1, 0, "Skin", skinTheme.skinMap());
    qmlRegisterSingletonInstance("AtomSkin", 1, 0, "PickerBridge", &pickerBridge);
    qmlRegisterSingletonInstance("AtomSettingsBackend", 1, 0, "Host", &host);
    qmlRegisterSingletonInstance("AtomSettingsBackend", 1, 0, "DisplayBackend", &displayBackend);
    qmlRegisterSingletonInstance("AtomSettingsBackend", 1, 0, "AtomBackend", &atomBackend);
    qmlRegisterSingletonInstance("AtomSettingsBackend", 1, 0, "AtomKeys", &atomKeys);

    // Conformance test mode: load a single KCM into a bare host window, report clearly, optional grab
    if (!conformanceId.isEmpty()) {
        host.loadPage(conformanceId);
        const bool ok = (host.activeMainUi() != nullptr) && host.loadError().isEmpty();
        if (!ok) {
            std::fprintf(stdout, "LOAD_FAIL %s: %s\n",
                         qPrintable(conformanceId), qPrintable(host.loadError()));
            std::fflush(nullptr);
            _exit(1);
        }

        QByteArray bareQml =
            "import QtQuick\n"
            "import AtomSettingsBackend 1.0\n"
            "import \"AUDITDIR\"\n"
            "Window {\n"
            "    id: win\n"
            "    visible: true\n"
            "    width: 1112\n"
            "    height: 760\n"
            "    color: \"transparent\"\n"
            "    title: Host.activePageId\n"
            "    Item { id: slot; anchors.fill: parent }\n"
            "    Audit { id: audit }\n"
            "    function look(list) { return audit.run(Host.activeMainUi, slot, list) }\n"
            "    function nextTab() { return audit.nextTab(Host.activeMainUi) }\n"
            "    Component.onCompleted: {\n"
            "        const ui = Host.activeMainUi\n"
            "        if (ui) { ui.parent = slot; ui.anchors.fill = slot }\n"
            "    }\n"
            "}\n";

        bareQml.replace("AUDITDIR", QUrl::fromLocalFile(QDir(repoRoot).filePath(QStringLiteral("qml/AtomSettings"))).toEncoded());

        QQmlComponent comp(engine.get());
        comp.setData(bareQml, QUrl(QStringLiteral("qrc:/atom-settings/ConformanceHost.qml")));
        QObject *obj = comp.create();
        QQuickWindow *win = qobject_cast<QQuickWindow *>(obj);
        if (!win) {
            for (const auto errors = comp.errors(); const QQmlError &e : errors) {
                std::fprintf(stderr, "QML error: %s\n", qPrintable(e.toString()));
            }
            std::fprintf(stdout, "LOAD_FAIL %s: host window failed\n", qPrintable(conformanceId));
            std::fflush(nullptr);
            _exit(1);
        }
        if (reqW > 0 && reqH > 0) {
            win->resize(reqW, reqH);
        }

        const int waitMs = !grabPath.isEmpty() ? grabMs : 800;
        QTimer::singleShot(waitMs, &app, [win, grabPath, conformanceId, noSkin, &host]() {
            if (!grabPath.isEmpty()) {
                const QImage img = win->grabWindow();
                QDir().mkpath(QFileInfo(grabPath).absolutePath());
                img.save(grabPath);
                std::fprintf(stdout, "GRAB %s %dx%d dpr %.2f\n",
                             qPrintable(grabPath), img.width(), img.height(), img.devicePixelRatio());
            }
            const auto finish = [conformanceId, &host]() {
                std::fprintf(stdout, "LOAD_OK %s%s\n", qPrintable(conformanceId), host.usedFallback() ? " FALLBACK" : "");
                std::fflush(nullptr);
                _exit(0);
            };
            if (noSkin) {
                finish();
            }
            // What qml/AtomSettings/Audit.qml finds wrong on the page, tab by tab (ATOM_SETTINGS_AUDIT=list: and what the
            // keys reach)
            auto *tabs = new QTimer(win);
            tabs->setInterval(400);
            const auto look = [win, tabs, finish]() {
                QVariant found;
                QMetaObject::invokeMethod(win, "look", Q_RETURN_ARG(QVariant, found),
                                          Q_ARG(QVariant, qEnvironmentVariable("ATOM_SETTINGS_AUDIT") == QLatin1String("list")));
                for (const auto lines = found.toString().split(QLatin1Char('\n'), Qt::SkipEmptyParts); const QString &l : lines) {
                    std::fprintf(stdout, "AUDIT %s\n", qPrintable(l));
                }
                QVariant more;
                QMetaObject::invokeMethod(win, "nextTab", Q_RETURN_ARG(QVariant, more));
                if (!more.toBool()) {
                    finish();
                }
            };
            QObject::connect(tabs, &QTimer::timeout, win, look);
            tabs->start();
            look();
        });

        return app.exec();
    }

    // Normal full Atom Settings UI
    const QString mainQmlPath = QDir(repoRoot).filePath(QStringLiteral("qml/AtomSettings/Main.qml"));
    QQmlComponent component(engine.get(), QUrl::fromLocalFile(mainQmlPath));
    if (component.isError()) {
        for (const auto errors = component.errors(); const QQmlError &err : errors) {
            std::fprintf(stderr, "%s\n", qPrintable(err.toString()));
        }
        return 1;
    }

    QObject *rootObj = component.create();
    if (!rootObj) {
        for (const auto errors = component.errors(); const QQmlError &err : errors) {
            std::fprintf(stderr, "%s\n", qPrintable(err.toString()));
        }
        return 1;
    }

    QQuickWindow *win = qobject_cast<QQuickWindow *>(rootObj);
    if (win) {
        if (reqW > 0) {
            win->setWidth(reqW);
        }
        if (reqH > 0) {
            win->setHeight(reqH);
        }
        if (win->screen()) {
            host.setActiveScreenName(win->screen()->name());
        }
        QObject::connect(win, &QWindow::screenChanged, &host, [&host](QScreen *scr) {
            if (scr) {
                host.setActiveScreenName(scr->name());
            }
        });
    }

    // A later launch (SingleInstance::Open): its page (+ --args) or search, through the QML's Apply guard
    single.setWindow(win);
    QObject::connect(&single, &SingleInstance::openRequested, &host, [&](const QStringList &args) {
        QCommandLineParser later;
        later.addPositionalArgument(QStringLiteral("kcm_id"), QString());
        later.addOptions({groupOpt, searchOpt, noSkinOpt, grabOpt, grabMsOpt, widthOpt, heightOpt, conformanceOpt, argsOpt});
        if (!later.parse(QStringList{QCoreApplication::applicationFilePath()} + args)) {
            return;
        }
        const QStringList pos = later.positionalArguments();
        host.requestPage(pos.isEmpty() ? QString() : pos.first(), moduleArgs(later), later.value(searchOpt));
    });

    if (!grabPath.isEmpty() && win) {
        QTimer::singleShot(grabMs, &app, [win, grabPath]() {
            const QImage img = win->grabWindow();
            QDir().mkpath(QFileInfo(grabPath).absolutePath());
            img.save(grabPath);
            std::fprintf(stdout, "GRAB %s %dx%d dpr %.2f\n",
                         qPrintable(grabPath), img.width(), img.height(), img.devicePixelRatio());
            std::fflush(nullptr);
            _exit(0);
        });
    }

    return app.exec();
}
