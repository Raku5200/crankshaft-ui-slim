/*
 * Project: Crankshaft
 * This file is part of Crankshaft project.
 * Copyright (C) 2026 OpenCarDev Team
 *
 * Licensed under the GNU General Public License, version 3 or later.
 */

#include "ReverseCamera.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonObject>
#include <QMetaObject>
#include <QTimer>
#include <QVideoFrameFormat>

#include <gst/app/gstappsink.h>
#include <gst/video/video.h>

#include <algorithm>
#include <cstring>

#include "CoreClient.h"
#include "Logger.h"

namespace {
constexpr int kDevicePollMs = 3000;
constexpr int kBusPollMs = 300;
// Time from start to the first frame before giving up for this reverse.
constexpr int kStartTimeoutMs = 6000;
constexpr quint64 kFrameLogEvery = 1800;
const QString kComponent = QStringLiteral("ReverseCamera");

auto readTrimmed(const QString& path) -> QString {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QString::fromUtf8(f.readAll()).trimmed();
}
}  // namespace

ReverseCamera::ReverseCamera(CoreClient* coreClient, QObject* parent)
    : QObject(parent), m_coreClient(coreClient) {
    if (!gst_is_initialized()) {
        gst_init(nullptr, nullptr);
    }

    m_deviceTimer = new QTimer(this);
    m_deviceTimer->setInterval(kDevicePollMs);
    connect(m_deviceTimer, &QTimer::timeout, this, &ReverseCamera::refreshDevice);
    m_deviceTimer->start();

    m_busTimer = new QTimer(this);
    m_busTimer->setInterval(kBusPollMs);
    connect(m_busTimer, &QTimer::timeout, this, &ReverseCamera::pollBus);

    m_startTimeout = new QTimer(this);
    m_startTimeout->setSingleShot(true);
    m_startTimeout->setInterval(kStartTimeoutMs);
    connect(m_startTimeout, &QTimer::timeout, this, [this]() {
        if (m_active && !m_streaming) {
            fail(QStringLiteral("no picture within %1 s").arg(kStartTimeoutMs / 1000));
        }
    });

    if (m_coreClient) {
        // A UI that restarted while reversing must not leave Android Auto's
        // video paused.
        connect(m_coreClient, &CoreClient::coreConnected, this,
                [this]() { publishVideoPaused(m_active); });
    }

    refreshDevice();
}

ReverseCamera::~ReverseCamera() {
    stop();
}

void ReverseCamera::setVideoSink(QObject* sink) {
    auto* videoSink = qobject_cast<QVideoSink*>(sink);
    if (videoSink == m_videoSink) {
        return;
    }
    m_videoSink = videoSink;
    emit videoSinkChanged();
}

void ReverseCamera::setActive(bool active) {
    if (active == m_active) {
        return;
    }
    m_active = active;
    emit activeChanged();
    publishVideoPaused(active);
    if (active) {
        m_failed = false;
        emit stateChanged();
        refreshDevice();
        start();
    } else {
        stop();
        if (m_failed) {
            m_failed = false;
            emit stateChanged();
        }
    }
}

auto ReverseCamera::findDevice() -> QString {
    const QString overridePath = qEnvironmentVariable("SLIM_UI_REVERSE_CAMERA").trimmed();
    if (!overridePath.isEmpty()) {
        return QFileInfo::exists(overridePath) ? overridePath : QString();
    }
    // UVC cameras register a capture node (index 0) and a metadata node
    // (index 1). The Pi's own decoder/ISP nodes (video10+) use other drivers.
    QDir dir(QStringLiteral("/sys/class/video4linux"));
    QStringList nodes = dir.entryList({QStringLiteral("video*")}, QDir::Dirs | QDir::System);
    std::sort(nodes.begin(), nodes.end(), [](const QString& a, const QString& b) {
        return a.mid(5).toInt() < b.mid(5).toInt();
    });
    for (const QString& node : std::as_const(nodes)) {
        const QString base = dir.absoluteFilePath(node);
        const QString driver = QFileInfo(base + QStringLiteral("/device/driver")).symLinkTarget();
        if (QFileInfo(driver).fileName() != QStringLiteral("uvcvideo")) {
            continue;
        }
        const QString index = readTrimmed(base + QStringLiteral("/index"));
        if (!index.isEmpty() && index != QStringLiteral("0")) {
            continue;
        }
        const QString path = QStringLiteral("/dev/") + node;
        if (QFileInfo::exists(path)) {
            return path;
        }
    }
    return {};
}

void ReverseCamera::refreshDevice() {
    if (m_pipeline) {
        return;  // in use; it reports its own errors
    }
    const QString found = findDevice();
    if (found != m_device) {
        Logger::instance().infoContext(
            kComponent, found.isEmpty() ? QStringLiteral("No camera found")
                                        : QStringLiteral("Camera found"),
            {{"device", found}, {"previous", m_device}});
        m_device = found;
        emit presentChanged();
    }
}

void ReverseCamera::start() {
    if (m_pipeline) {
        return;
    }
    if (m_device.isEmpty()) {
        fail(QStringLiteral("no camera plugged in"));
        return;
    }

    // MJPEG at 640x480 if the camera offers it (decoded by the first JPEG
    // decoder decodebin finds), otherwise raw. One-frame leaky queue before
    // the CPU colour conversion: an old frame is dropped, never delayed.
    const QString description = QStringLiteral(
        "v4l2src device=%1 ! "
        "capsfilter caps=\"image/jpeg,width=640,height=480;video/x-raw,width=640,height=480;"
        "image/jpeg;video/x-raw\" ! "
        "decodebin ! "
        "queue leaky=downstream max-size-buffers=1 max-size-bytes=0 max-size-time=0 ! "
        "videoscale ! video/x-raw,width=[16,640],height=[16,480],pixel-aspect-ratio=1/1 ! "
        "videoconvert n-threads=4 dither=none ! video/x-raw,format=BGRA ! "
        "appsink name=sink emit-signals=true sync=false max-buffers=1 drop=true")
                                    .arg(m_device);

    GError* error = nullptr;
    m_pipeline = gst_parse_launch(description.toUtf8().constData(), &error);
    if (error) {
        const QString message = QString::fromUtf8(error->message);
        g_error_free(error);
        if (m_pipeline) {
            gst_object_unref(m_pipeline);
            m_pipeline = nullptr;
        }
        fail(QStringLiteral("pipeline: ") + message);
        return;
    }

    GstElement* sink = gst_bin_get_by_name(GST_BIN(m_pipeline), "sink");
    if (sink) {
        g_signal_connect(sink, "new-sample", G_CALLBACK(&ReverseCamera::onNewSample), this);
        gst_object_unref(sink);
    }

    m_frames = 0;
    m_framePending = false;
    Logger::instance().infoContext(kComponent, QStringLiteral("Starting camera"),
                                   {{"device", m_device}});
    if (gst_element_set_state(m_pipeline, GST_STATE_PLAYING) == GST_STATE_CHANGE_FAILURE) {
        fail(QStringLiteral("could not start %1").arg(m_device));
        return;
    }
    m_busTimer->start();
    m_startTimeout->start();
}

void ReverseCamera::stop() {
    m_busTimer->stop();
    m_startTimeout->stop();
    if (m_pipeline) {
        gst_element_set_state(m_pipeline, GST_STATE_NULL);
        gst_object_unref(m_pipeline);
        m_pipeline = nullptr;
        Logger::instance().infoContext(kComponent, QStringLiteral("Camera stopped"),
                                       {{"frames", static_cast<qulonglong>(m_frames.load())}});
    }
    setStreaming(false);
    if (m_videoSink) {
        m_videoSink->setVideoFrame(QVideoFrame());
    }
}

void ReverseCamera::fail(const QString& why) {
    Logger::instance().warningContext(kComponent, QStringLiteral("Camera not available"),
                                      {{"device", m_device}, {"reason", why}});
    stop();
    m_failed = true;
    emit stateChanged();
}

void ReverseCamera::setStreaming(bool streaming) {
    if (streaming != m_streaming) {
        m_streaming = streaming;
        emit stateChanged();
    }
}

void ReverseCamera::pollBus() {
    if (!m_pipeline) {
        return;
    }
    GstBus* bus = gst_element_get_bus(m_pipeline);
    if (!bus) {
        return;
    }
    while (GstMessage* message =
               gst_bus_pop_filtered(bus, static_cast<GstMessageType>(GST_MESSAGE_ERROR |
                                                                     GST_MESSAGE_EOS))) {
        QString why = QStringLiteral("stream ended");
        if (GST_MESSAGE_TYPE(message) == GST_MESSAGE_ERROR) {
            GError* error = nullptr;
            gchar* debug = nullptr;
            gst_message_parse_error(message, &error, &debug);
            why = error ? QString::fromUtf8(error->message) : QStringLiteral("error");
            if (error) g_error_free(error);
            g_free(debug);
        }
        gst_message_unref(message);
        gst_object_unref(bus);
        // Unplugged or failed mid-reverse: QML falls back to the PDC screen.
        fail(why);
        refreshDevice();
        return;
    }
    gst_object_unref(bus);
}

auto ReverseCamera::onNewSample(GstElement* sink, gpointer userData) -> GstFlowReturn {
    auto* self = static_cast<ReverseCamera*>(userData);
    GstSample* sample = gst_app_sink_pull_sample(GST_APP_SINK(sink));
    if (!sample) {
        return GST_FLOW_OK;
    }
    const GstFlowReturn result = self->handleSample(sample);
    gst_sample_unref(sample);
    return result;
}

// GStreamer streaming thread.
auto ReverseCamera::handleSample(GstSample* sample) -> GstFlowReturn {
    // The UI hasn't shown the last frame yet: drop this one rather than queue.
    if (m_framePending.load()) {
        return GST_FLOW_OK;
    }
    GstCaps* caps = gst_sample_get_caps(sample);
    GstBuffer* buffer = gst_sample_get_buffer(sample);
    GstVideoInfo info;
    if (!caps || !buffer || !gst_video_info_from_caps(&info, caps)) {
        return GST_FLOW_OK;
    }
    const int width = GST_VIDEO_INFO_WIDTH(&info);
    const int height = GST_VIDEO_INFO_HEIGHT(&info);
    const int srcStride = GST_VIDEO_INFO_PLANE_STRIDE(&info, 0);
    const int rowBytes = width * 4;

    GstMapInfo map{};
    if (!gst_buffer_map(buffer, &map, GST_MAP_READ)) {
        return GST_FLOW_OK;
    }
    if (srcStride < rowBytes || static_cast<gsize>(srcStride) * height > map.size) {
        gst_buffer_unmap(buffer, &map);
        return GST_FLOW_OK;
    }
    QVideoFrame frame(QVideoFrameFormat(QSize(width, height), QVideoFrameFormat::Format_BGRA8888));
    if (!frame.isValid() || !frame.map(QVideoFrame::WriteOnly)) {
        gst_buffer_unmap(buffer, &map);
        return GST_FLOW_OK;
    }
    const int dstStride = frame.bytesPerLine(0);
    for (int y = 0; y < height; ++y) {
        std::memcpy(frame.bits(0) + y * dstStride, map.data + y * srcStride,
                    static_cast<size_t>(std::min(rowBytes, dstStride)));
    }
    frame.unmap();
    gst_buffer_unmap(buffer, &map);

    const quint64 count = ++m_frames;
    if (count == 1 || count % kFrameLogEvery == 0) {
        Logger::instance().infoContext(kComponent, QStringLiteral("Camera frame"),
                                       {{"count", static_cast<qulonglong>(count)},
                                        {"width", width},
                                        {"height", height}});
    }
    m_framePending = true;
    QMetaObject::invokeMethod(this, [this, frame]() { presentFrame(frame); },
                              Qt::QueuedConnection);
    return GST_FLOW_OK;
}

void ReverseCamera::presentFrame(const QVideoFrame& frame) {
    m_framePending = false;
    if (!m_pipeline) {
        return;  // stopped meanwhile
    }
    m_startTimeout->stop();
    setStreaming(true);
    if (m_videoSink) {
        m_videoSink->setVideoFrame(frame);
    }
}

void ReverseCamera::publishVideoPaused(bool paused) {
    if (!m_coreClient) {
        return;
    }
    m_coreClient->publish(QStringLiteral("android-auto/video/pause"),
                          QJsonObject{{QStringLiteral("paused"), paused},
                                      {QStringLiteral("reason"), QStringLiteral("reversing camera")}});
}
