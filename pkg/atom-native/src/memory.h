#pragma once
// Releases unused JS heap, QML component caches, and glibc malloc arenas back to the OS once transient shell
// surfaces have closed. Safe to call repeatedly or outside a QML engine.
//
//   Memory.trim()
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QtQml/qqmlregistration.h>

#ifdef __GLIBC__
#include <malloc.h>
#endif

class QJSEngine;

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

    static Memory *create(QQmlEngine *engine, QJSEngine *)
    {
        auto *mem = new Memory;
        mem->m_engine = engine;
        return mem;
    }

    Q_INVOKABLE void trim() const
    {
        if (QQmlEngine *eng = m_engine ? m_engine.data() : qmlEngine(this)) {
            eng->collectGarbage();
            eng->trimComponentCache();
        }
#ifdef __GLIBC__
        malloc_trim(0);
#endif
    }

private:
    QPointer<QQmlEngine> m_engine;
};
