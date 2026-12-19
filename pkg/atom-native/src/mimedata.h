#pragma once
// Mime data QML can make itself (QMimeData isn't creatable from QML). The Atom bar hands one to its container's
// processMimeData() to take a widget from another panel the way Plasma's own panel-to-panel drop does
// ("text/x-plasmoidinstanceid" = "<containment id>:<applet id>": the applet object moves, with its id, its config
// and its global shortcut; docs/taskbar/PLASMA.md).
//
//   MimeData { id: mime }
//   mime.set("text/x-plasmoidinstanceid", "23:24"); Plasmoid.processMimeData(mime, -1, -1)
#include <QMimeData>
#include <QtQml/qqmlregistration.h>

class MimeData : public QMimeData
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit MimeData(QObject *parent = nullptr)
        : QMimeData()
    {
        setParent(parent);
    }
    // replaces everything with one format's data (text, as UTF-8)
    Q_INVOKABLE void set(const QString &format, const QString &text)
    {
        clear();
        setData(format, text.toUtf8());
    }
    Q_INVOKABLE QString get(const QString &format) const { return QString::fromUtf8(data(format)); }
};
