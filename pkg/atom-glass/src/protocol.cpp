/*
    SPDX-FileCopyrightText: 2026 ViVia Technologies (Atom Desktop)
    SPDX-License-Identifier: GPL-2.0-or-later
*/
#include "protocol.h"
#include "atom-glass-shader.h"

#include "wayland/display.h"
#include "wayland/surface.h"

#include <cmath>
#include <cstring>

namespace AtomGlass
{

static constexpr uint32_t s_version = 1;
static constexpr size_t s_maxShapes = 64;

std::vector<Shape> parseShapes(const void *data, size_t bytes)
{
    if (bytes % sizeof(float) != 0 || bytes < kHeaderFloats * sizeof(float)) {
        return {};
    }
    const size_t n = bytes / sizeof(float);
    std::vector<float> f(n);
    std::memcpy(f.data(), data, bytes);   // (wl_array data needn't be aligned for floats)
    for (float v : f) {
        if (!std::isfinite(v)) {
            return {};
        }
    }
    if (f[0] != kLayout || f[1] != kStride || f[2] < 0 || f[2] > s_maxShapes) {
        return {};
    }
    const size_t count = size_t(f[2]);
    if (n != kHeaderFloats + count * kStride) {
        return {};
    }
    std::vector<Shape> shapes;
    shapes.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        const float *r = f.data() + kHeaderFloats + i * kStride;
        Shape s;
        s.rect = KWin::RectF(r[0], r[1], std::max(r[2], 0.0f), std::max(r[3], 0.0f));
        s.sample = KWin::RectF(r[4], r[5], std::max(r[6], 0.0f), std::max(r[7], 0.0f));
        s.opacity = std::clamp(r[8], 0.0f, 1.0f);
        s.uniforms.assign(r + kRecordLead, r + kStride);
        if (!s.rect.isEmpty() && s.opacity > 0.0f) {
            shapes.push_back(std::move(s));
        }
    }
    return shapes;
}

Manager::Manager(KWin::Display *display)
    : QtWaylandServer::atom_glass_manager_v1(*display, s_version)
{
}

Manager::~Manager()
{
    // the clients' glass objects stay (their requests are ignored from now on)
    const auto glasses = m_glasses;
    // NOLINTNEXTLINE(bugprone-nondeterministic-pointer-iteration-order): they go in any order
    for (const auto &[surface, glass] : glasses) {
        delete glass;
    }
}

const std::vector<Shape> *Manager::shapes(KWin::SurfaceInterface *surface) const
{
    if (!surface) {
        return nullptr;
    }
    const auto it = m_glasses.find(surface);
    return it == m_glasses.end() ? nullptr : &it->second->shapes();
}

void Manager::atom_glass_manager_v1_destroy(Resource *resource)
{
    wl_resource_destroy(resource->handle);
}

void Manager::atom_glass_manager_v1_get_glass(Resource *resource, uint32_t id, struct ::wl_resource *surfaceResource)
{
    KWin::SurfaceInterface *surface = KWin::SurfaceInterface::get(surfaceResource);
    if (!surface) {
        return;
    }
    if (m_glasses.contains(surface)) {
        wl_resource_post_error(resource->handle, error_already_constructed, "the surface already has a glass object");
        return;
    }
    new Glass(this, surface, resource->client(), id, wl_resource_get_version(resource->handle));
}

Glass::Glass(Manager *manager, KWin::SurfaceInterface *surface, struct ::wl_client *client, uint32_t id, int version)
    : QtWaylandServer::atom_glass_v1(client, id, version)
    , m_manager(manager)
    , m_surface(surface)
{
    m_manager->m_glasses[surface] = this;
    // double-buffered: what set_shapes sent shows with the surface's next commit (and its buffer)
    connect(surface, &KWin::SurfaceInterface::committed, this, [this]() {
        if (!m_pending) {
            return;
        }
        m_current = std::move(*m_pending);
        m_pending.reset();
        Q_EMIT m_manager->changed(m_surface);
    });
    connect(surface, &KWin::SurfaceInterface::aboutToBeDestroyed, this, &Glass::forget);
}

Glass::~Glass()
{
    forget();
}

void Glass::forget()
{
    if (!m_surface) {
        return;
    }
    KWin::SurfaceInterface *surface = m_surface;
    m_surface.clear();
    disconnect(surface, nullptr, this, nullptr);
    m_manager->m_glasses.erase(surface);
    m_current.clear();
    m_pending.reset();
    Q_EMIT m_manager->changed(surface);
}

void Glass::atom_glass_v1_destroy(Resource *resource)
{
    wl_resource_destroy(resource->handle);
}

void Glass::atom_glass_v1_destroy_resource(Resource *)
{
    delete this;
}

void Glass::atom_glass_v1_set_shapes(Resource *, wl_array *shapes)
{
    m_pending = parseShapes(shapes->data, shapes->size);
}

} // namespace AtomGlass

#include "moc_protocol.cpp"
