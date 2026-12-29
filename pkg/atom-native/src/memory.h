#pragma once
// Releases unused JS heap, QML component caches, and glibc malloc arenas back to the OS once transient shell
// surfaces have closed. Safe to call repeatedly or outside a QML engine.
//
//   Memory.trim()
#include <QObject>
#include <QQmlEngine>
#include <QtQml/qqmlregistration.h>

#ifdef __GLIBC__
#include <malloc.h>
#endif

class Memory : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Memory(QObject *parent = nullptr)
        : QObject(parent)
    {
    }

    Q_INVOKABLE void trim() const
    {
        if (QQmlEngine *eng = qmlEngine(this)) {
            eng->collectGarbage();
            eng->trimComponentCache();
        }
#ifdef __GLIBC__
        malloc_trim(0);
#endif
    }
};
