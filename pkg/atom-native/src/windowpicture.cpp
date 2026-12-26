#include "windowpicture.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QQuickWindow>
#include <QSGImageNode>
#include <QSocketNotifier>
#include <drm/drm_fourcc.h>
#include <spa/param/buffers.h>
#include <spa/param/format-utils.h>
#include <spa/param/video/format-utils.h>
#include <spa/pod/builder.h>
#include <spa/pod/dynamic.h>

#include <array>
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>

namespace
{

constexpr uint32_t Fourcc = DRM_FORMAT_ARGB8888;        // (PipeWire calls the same BGRA)
constexpr qsizetype MostPlanes = 4;

// one connection to PipeWire for every picture, turned by Qt's own event loop
class Core
{
public:
    static Core *instance()
    {
        static Core *core = new Core;
        return core;
    }
    pw_core *connection() const { return m_core; }

private:
    Core()
    {
        pw_init(nullptr, nullptr);
        m_loop = pw_loop_new(nullptr);
        pw_loop_enter(m_loop);
        pw_context *context = pw_context_new(m_loop, nullptr, 0);
        m_core = context ? pw_context_connect(context, nullptr, 0) : nullptr;
        m_turn = new QSocketNotifier(pw_loop_get_fd(m_loop), QSocketNotifier::Read);
        QObject::connect(m_turn, &QSocketNotifier::activated, m_turn, [this] {
            pw_loop_iterate(m_loop, 0);
        });
    }
    pw_loop *m_loop = nullptr;
    pw_core *m_core = nullptr;
    QSocketNotifier *m_turn = nullptr;
};

template<typename Function>
Function egl(const char *name)
{
    return reinterpret_cast<Function>(eglGetProcAddress(name));
}

// the pictures `modifiers` says how to lay out (none: any plain one), up to `fps` of them a second
const spa_pod *offer(spa_pod_builder *b, const QList<uint64_t> &modifiers, int fps)
{
    const spa_rectangle usual{1280, 720}, least{1, 1}, most{16384, 16384};
    const spa_fraction any{0, 1}, top{uint32_t(fps), 1};
    spa_pod_frame object, choice;
    spa_pod_builder_push_object(b, &object, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat);
    spa_pod_builder_add(b,
                        SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
                        SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
                        SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_BGRA),     // (the one with transparency, and no other)
                        0);
    if (!modifiers.isEmpty()) {
        spa_pod_builder_prop(b, SPA_FORMAT_VIDEO_modifier, SPA_POD_PROP_FLAG_MANDATORY | SPA_POD_PROP_FLAG_DONT_FIXATE);
        spa_pod_builder_push_choice(b, &choice, SPA_CHOICE_Enum, 0);
        spa_pod_builder_long(b, int64_t(modifiers.first()));            // (the preferred one, then all of them)
        for (const uint64_t m : modifiers) {
            spa_pod_builder_long(b, int64_t(m));
        }
        spa_pod_builder_pop(b, &choice);
    }
    spa_pod_builder_add(b,
                        SPA_FORMAT_VIDEO_size, SPA_POD_CHOICE_RANGE_Rectangle(&usual, &least, &most),
                        SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&any),
                        SPA_FORMAT_VIDEO_maxFramerate, SPA_POD_CHOICE_RANGE_Fraction(&top, &any, &top),
                        0);
    return static_cast<const spa_pod *>(spa_pod_builder_pop(b, &object));
}

// what the card this thread draws with can take, nothing when it isn't drawn with OpenGL on EGL
QList<uint64_t> modifiersOfTheCard()
{
    QList<uint64_t> out;
    const EGLDisplay display = eglGetCurrentDisplay();
    static const auto query = egl<PFNEGLQUERYDMABUFMODIFIERSEXTPROC>("eglQueryDmaBufModifiersEXT");
    EGLint n = 0;
    if (display == EGL_NO_DISPLAY || !query || !query(display, Fourcc, 0, nullptr, nullptr, &n)) {
        return out;
    }
    QList<EGLuint64KHR> all(n);
    QList<EGLBoolean> external(n);
    if (n > 0) {
        query(display, Fourcc, n, all.data(), external.data(), &n);
    }
    for (EGLint i = 0; i < n; i++) {
        if (!external.at(i)) {          // (one that can only be sampled in its own way isn't a plain texture)
            out << all.at(i);
        }
    }
    return out << DRM_FORMAT_MOD_INVALID;
}

EGLImageKHR imported(EGLDisplay display, const WindowPicture::Frame &frame)
{
    static const auto create = egl<PFNEGLCREATEIMAGEKHRPROC>("eglCreateImageKHR");
    static constexpr std::array<std::array<EGLint, 5>, MostPlanes> names{{
        {EGL_DMA_BUF_PLANE0_FD_EXT, EGL_DMA_BUF_PLANE0_OFFSET_EXT, EGL_DMA_BUF_PLANE0_PITCH_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE0_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE1_FD_EXT, EGL_DMA_BUF_PLANE1_OFFSET_EXT, EGL_DMA_BUF_PLANE1_PITCH_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE1_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE2_FD_EXT, EGL_DMA_BUF_PLANE2_OFFSET_EXT, EGL_DMA_BUF_PLANE2_PITCH_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE2_MODIFIER_HI_EXT},
        {EGL_DMA_BUF_PLANE3_FD_EXT, EGL_DMA_BUF_PLANE3_OFFSET_EXT, EGL_DMA_BUF_PLANE3_PITCH_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_LO_EXT, EGL_DMA_BUF_PLANE3_MODIFIER_HI_EXT},
    }};
    QList<EGLint> says{EGL_WIDTH, frame.size.width(), EGL_HEIGHT, frame.size.height(), EGL_LINUX_DRM_FOURCC_EXT, EGLint(Fourcc)};
    for (qsizetype i = 0; i < frame.planes.size(); i++) {
        const auto &plane = frame.planes.at(i);
        const auto &name = names.at(size_t(i));
        says << name[0] << plane.fd << name[1] << EGLint(plane.offset) << name[2] << EGLint(plane.stride);
        if (frame.modifier != DRM_FORMAT_MOD_INVALID) {
            says << name[3] << EGLint(frame.modifier & 0xffffffff) << name[4] << EGLint(frame.modifier >> 32);
        }
    }
    says << EGL_NONE;
    return create ? create(display, EGL_NO_CONTEXT, EGL_LINUX_DMA_BUF_EXT, nullptr, says.constData()) : EGL_NO_IMAGE_KHR;
}

// keeps the card's side of the picture for as long as the scene draws it
class PictureNode : public QSGNode
{
public:
    ~PictureNode() override { drop(); }

    bool show(QQuickWindow *window, const WindowPicture::Frame &frame)
    {
        QSGTexture *texture = nullptr;
        EGLImageKHR image = EGL_NO_IMAGE_KHR;
        GLuint name = 0;
        const EGLDisplay display = eglGetCurrentDisplay();
        if (!frame.planes.isEmpty()) {
            image = imported(display, frame);
            if (image == EGL_NO_IMAGE_KHR) {
                return false;
            }
            using Target = void (*)(GLenum, void *);
            static const auto target = egl<Target>("glEGLImageTargetTexture2DOES");
            auto *gl = QOpenGLContext::currentContext()->functions();
            gl->glGenTextures(1, &name);
            gl->glBindTexture(GL_TEXTURE_2D, name);
            target(GL_TEXTURE_2D, image);
            gl->glBindTexture(GL_TEXTURE_2D, 0);
            texture = QNativeInterface::QSGOpenGLTexture::fromNative(name, window, frame.size, QQuickWindow::TextureHasAlphaChannel);
        } else if (!frame.image.isNull()) {
            texture = window->createTextureFromImage(frame.image);
        }
        if (!texture) {
            return false;
        }
        texture->setFiltering(QSGTexture::Linear);
        if (!m_node) {
            m_node = window->createImageNode();
            m_node->setOwnsTexture(true);
            appendChildNode(m_node);
        }
        m_node->setTexture(texture);            // (the one before goes with this; what it was made of, after it)
        drop();
        m_display = display;
        m_image = image;
        m_name = name;
        return true;
    }
    void fill(const QRectF &rect)
    {
        if (m_node) {
            m_node->setRect(rect);
        }
    }

private:
    void drop()
    {
        if (m_image != EGL_NO_IMAGE_KHR) {
            static const auto destroy = egl<PFNEGLDESTROYIMAGEKHRPROC>("eglDestroyImageKHR");
            destroy(m_display, m_image);
            m_image = EGL_NO_IMAGE_KHR;
        }
        if (m_name) {
            if (auto *context = QOpenGLContext::currentContext()) {
                context->functions()->glDeleteTextures(1, &m_name);
            }
            m_name = 0;
        }
    }
    QSGImageNode *m_node = nullptr;
    EGLDisplay m_display = EGL_NO_DISPLAY;
    EGLImageKHR m_image = EGL_NO_IMAGE_KHR;
    GLuint m_name = 0;
};

} // namespace

WindowPicture::WindowPicture(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
}

WindowPicture::~WindowPicture()
{
    end();
    dropFrame();
}

void WindowPicture::setNodeId(uint node)
{
    if (node == m_node) {
        return;
    }
    end();
    m_node = node;
    Q_EMIT nodeIdChanged();
    begin();
    update();           // (the first time, drawing is what asks the card: updatePaintNode)
}

void WindowPicture::setMaxFps(int fps)
{
    if (fps < 1 || fps == m_maxFps) {
        return;
    }
    m_maxFps = fps;
    Q_EMIT maxFpsChanged();
    again();
}

void WindowPicture::itemChange(ItemChange change, const ItemChangeData &value)
{
    if (change == ItemVisibleHasChanged && m_stream) {
        pw_stream_set_active(m_stream, value.boolValue);
    }
    QQuickItem::itemChange(change, value);
}

// ---- the stream ----
const pw_stream_events *WindowPicture::events()
{
    static const pw_stream_events all = [] {
        pw_stream_events e{};
        e.version = PW_VERSION_STREAM_EVENTS;
        e.param_changed = [](void *self, uint32_t id, const spa_pod *param) {
            if (id == SPA_PARAM_Format && param) {
                static_cast<WindowPicture *>(self)->negotiated(param);
            }
        };
        e.state_changed = [](void *, pw_stream_state, pw_stream_state now, const char *error) {
            if (now == PW_STREAM_STATE_ERROR) {
                qWarning("Atom: a window's picture: %s", error ? error : "the stream failed");
            }
        };
        e.process = [](void *self) {
            static_cast<WindowPicture *>(self)->take();
        };
        return e;
    }();
    return &all;
}

void WindowPicture::begin()
{
    if (!m_node || m_stream || !m_asked) {
        return;
    }
    pw_core *core = Core::instance()->connection();
    if (!core) {
        qWarning("Atom: a window's picture: PipeWire isn't there");
        return;
    }
    m_stream = pw_stream_new(core, "atom-window-picture",
                             pw_properties_new(PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_MEDIA_ROLE, "Screen", nullptr));
    pw_stream_add_listener(m_stream, &m_hook, events(), this);

    std::array<uint8_t, 8192> room;
    spa_pod_builder builder = SPA_POD_BUILDER_INIT(room.data(), uint32_t(room.size()));
    std::array<const spa_pod *, 2> offers;
    uint32_t n = 0;
    if (!m_modifiers.isEmpty()) {
        offers[n++] = offer(&builder, m_modifiers, m_maxFps);
    }
    offers[n++] = offer(&builder, {}, m_maxFps);
    pw_stream_connect(m_stream, PW_DIRECTION_INPUT, m_node, pw_stream_flags(PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_DONT_RECONNECT), offers.data(), n);
    if (!isVisible()) {
        pw_stream_set_active(m_stream, false);
    }
}

void WindowPicture::end()
{
    if (m_stream) {
        spa_hook_remove(&m_hook);
        pw_stream_destroy(m_stream);
        m_stream = nullptr;
    }
}

void WindowPicture::again()
{
    if (m_stream) {
        end();
        begin();
    }
}

void WindowPicture::negotiated(const spa_pod *format)
{
    if (spa_format_video_raw_parse(format, &m_format) < 0) {
        return;
    }
    const bool onTheCard = spa_pod_find_prop(format, nullptr, SPA_FORMAT_VIDEO_modifier);
    const int kinds = onTheCard ? 1 << SPA_DATA_DmaBuf : (1 << SPA_DATA_MemFd) | (1 << SPA_DATA_MemPtr);
    std::array<uint8_t, 512> room;
    spa_pod_builder builder = SPA_POD_BUILDER_INIT(room.data(), uint32_t(room.size()));
    const auto *buffers = static_cast<const spa_pod *>(spa_pod_builder_add_object(&builder,
                                                                                  SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
                                                                                  SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(3, 2, 8),
                                                                                  SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int(kinds)));
    pw_stream_update_params(m_stream, &buffers, 1);
}

void WindowPicture::dropFrame()
{
    for (const auto &plane : std::as_const(m_frame.planes)) {
        ::close(plane.fd);
    }
    m_frame = {};
    m_fresh = false;
}

// the newest picture there is; the ones it overtook go back unseen
void WindowPicture::take()
{
    pw_buffer *newest = nullptr;
    while (pw_buffer *b = pw_stream_dequeue_buffer(m_stream)) {
        if (newest) {
            pw_stream_queue_buffer(m_stream, newest);
        }
        newest = b;
    }
    if (!newest) {
        return;
    }
    const spa_buffer *buffer = newest->buffer;
    const spa_data &first = buffer->datas[0];
    if (!(first.chunk->flags & SPA_CHUNK_FLAG_CORRUPTED)) {
        dropFrame();
        const QSize size(int(m_format.size.width), int(m_format.size.height));
        m_frame.size = size;
        if (first.type == SPA_DATA_DmaBuf) {
            m_frame.modifier = m_format.modifier;
            for (uint32_t i = 0; i < qMin(buffer->n_datas, uint32_t(MostPlanes)); i++) {
                const spa_data &part = buffer->datas[i];
                m_frame.planes.append({fcntl(int(part.fd), F_DUPFD_CLOEXEC, 0), part.chunk->offset, uint32_t(part.chunk->stride)});
            }
            m_fresh = true;
        } else {
            const size_t length = size_t(first.maxsize) + first.mapoffset;
            void *mapped = first.data ? nullptr : mmap(nullptr, length, PROT_READ, MAP_PRIVATE, int(first.fd), 0);
            const uchar *pixels = first.data ? static_cast<const uchar *>(first.data)
                : mapped != MAP_FAILED       ? static_cast<const uchar *>(mapped) + first.mapoffset
                                             : nullptr;
            if (pixels) {
                m_frame.image = QImage(pixels, size.width(), size.height(), first.chunk->stride, QImage::Format_ARGB32_Premultiplied).copy();
                m_fresh = true;
            }
            if (mapped && mapped != MAP_FAILED) {
                munmap(mapped, length);
            }
        }
        if (m_fresh && (!m_ready || m_size != size)) {
            m_ready = true;
            m_size = size;
            Q_EMIT readyChanged();
        }
        update();
    }
    pw_stream_queue_buffer(m_stream, newest);
}

// ---- drawing it (the render thread, while this one waits) ----
QSGNode *WindowPicture::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    if (!m_asked) {
        m_asked = true;
        m_modifiers = modifiersOfTheCard();
        QMetaObject::invokeMethod(this, &WindowPicture::begin, Qt::QueuedConnection);
    }
    auto *node = static_cast<PictureNode *>(old);
    if (m_fresh) {
        m_fresh = false;
        if (!node) {
            node = new PictureNode;
        }
        if (!node->show(window(), m_frame) && !m_frame.planes.isEmpty() && !m_modifiers.isEmpty()) {
            // (KWin draws on another card than this one: through memory, then)
            qInfo("Atom: a window's picture comes through memory (0x%x)", uint(eglGetError()));
            m_modifiers.clear();
            QMetaObject::invokeMethod(this, &WindowPicture::again, Qt::QueuedConnection);
        }
        dropFrame();
    }
    if (node) {
        node->fill(boundingRect());
    }
    return node;
}
