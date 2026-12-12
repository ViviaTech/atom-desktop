/*
    The atom_glass_v1 protocol, compositor side: each surface's glass shapes, applied with its commits.

    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#pragma once

#include "core/rect.h"
#include "qwayland-server-atom-glass-v1.h"

#include <QObject>
#include <QPointer>

#include <optional>
#include <unordered_map>
#include <vector>

namespace KWin
{
class Display;
class SurfaceInterface;
}

namespace AtomGlass
{

// One glass shape of a surface, as its client sent it (atom-glass-v1.xml has the record).
struct Shape
{
    KWin::RectF rect;              // drawn, surface-local logical px
    KWin::RectF sample;            // read from behind
    float opacity = 1;
    std::vector<float> uniforms;   // kFields, in order
};

class Glass;

// The global. Lives as long as the effect: when it goes, clients see the global leave and draw their
// glass themselves again.
class Manager : public QObject, public QtWaylandServer::atom_glass_manager_v1
{
    Q_OBJECT

public:
    explicit Manager(KWin::Display *display);
    ~Manager() override;

    // The shapes a surface shows now (nullptr: none).
    const std::vector<Shape> *shapes(KWin::SurfaceInterface *surface) const;

Q_SIGNALS:
    // A surface's shapes changed (with a commit, or its glass went away).
    void changed(KWin::SurfaceInterface *surface);

protected:
    void atom_glass_manager_v1_destroy(Resource *resource) override;
    void atom_glass_manager_v1_get_glass(Resource *resource, uint32_t id, struct ::wl_resource *surface) override;

private:
    friend class Glass;
    std::unordered_map<KWin::SurfaceInterface *, Glass *> m_glasses;
};

// One surface's glass. Owned by its resource (deleted when the client destroys it or leaves).
class Glass : public QObject, public QtWaylandServer::atom_glass_v1
{
    Q_OBJECT

public:
    Glass(Manager *manager, KWin::SurfaceInterface *surface, struct ::wl_client *client, uint32_t id, int version);
    ~Glass() override;

    const std::vector<Shape> &shapes() const
    {
        return m_current;
    }

protected:
    void atom_glass_v1_destroy(Resource *resource) override;
    void atom_glass_v1_destroy_resource(Resource *resource) override;
    void atom_glass_v1_set_shapes(Resource *resource, wl_array *shapes) override;

private:
    void forget();

    Manager *m_manager;
    QPointer<KWin::SurfaceInterface> m_surface;
    std::optional<std::vector<Shape>> m_pending;
    std::vector<Shape> m_current;
};

// set_shapes' array -> shapes. Anything off (layout, stride, size, a value that isn't finite) gives
// none. Exposed for the tests' sake.
std::vector<Shape> parseShapes(const void *data, size_t bytes);

} // namespace AtomGlass
