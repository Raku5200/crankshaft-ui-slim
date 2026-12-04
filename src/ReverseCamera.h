/*
 * Project: Crankshaft
 * This file is part of Crankshaft project.
 * Copyright (C) 2026 OpenCarDev Team
 *
 * Licensed under the GNU General Public License, version 3 or later.
 */

#pragma once

#include <QObject>
#include <QPointer>
#include <QString>
#include <QVideoFrame>
#include <QVideoSink>

#include <atomic>

#include <gst/gst.h>

class CoreClient;
class QTimer;

/**
 * USB reversing camera (any UVC camera: MJPEG or raw YUYV), exposed to QML as
 * _reverseCamera. QML sets videoSink (a VideoOutput's sink) and active (true
 * while reverse is engaged). The camera only runs while active, so it costs
 * nothing while driving. While active, Android Auto's video is paused (core
 * sends "native" focus to the phone) so the Pi's CPU goes to the camera.
 *
 * Device: SLIM_UI_REVERSE_CAMERA=/dev/videoN, otherwise the first UVC capture
 * node found in /sys/class/video4linux (the Pi's own codec/ISP nodes are
 * skipped).
 */
class ReverseCamera final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QObject* videoSink READ videoSink WRITE setVideoSink NOTIFY videoSinkChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    /// A UVC camera is plugged in (checked every few seconds).
    Q_PROPERTY(bool present READ present NOTIFY presentChanged)
    /// Frames are arriving.
    Q_PROPERTY(bool streaming READ streaming NOTIFY stateChanged)
    /// The camera could not be started this time (QML shows the PDC screen).
    Q_PROPERTY(bool failed READ failed NOTIFY stateChanged)
    Q_PROPERTY(QString device READ device NOTIFY presentChanged)

public:
    explicit ReverseCamera(CoreClient* coreClient, QObject* parent = nullptr);
    ~ReverseCamera() override;

    [[nodiscard]] auto videoSink() const -> QObject* { return m_videoSink; }
    void setVideoSink(QObject* sink);
    [[nodiscard]] auto active() const -> bool { return m_active; }
    void setActive(bool active);
    [[nodiscard]] auto present() const -> bool { return !m_device.isEmpty(); }
    [[nodiscard]] auto streaming() const -> bool { return m_streaming; }
    [[nodiscard]] auto failed() const -> bool { return m_failed; }
    [[nodiscard]] auto device() const -> QString { return m_device; }

    /// First UVC capture node, or the SLIM_UI_REVERSE_CAMERA override.
    static auto findDevice() -> QString;

signals:
    void videoSinkChanged();
    void activeChanged();
    void presentChanged();
    void stateChanged();

private:
    static auto onNewSample(GstElement* sink, gpointer userData) -> GstFlowReturn;
    auto handleSample(GstSample* sample) -> GstFlowReturn;
    void presentFrame(const QVideoFrame& frame);
    void start();
    void stop();
    void pollBus();
    void refreshDevice();
    void fail(const QString& why);
    void setStreaming(bool streaming);
    void publishVideoPaused(bool paused);

    QPointer<CoreClient> m_coreClient;
    QPointer<QVideoSink> m_videoSink;
    QTimer* m_deviceTimer{nullptr};
    QTimer* m_busTimer{nullptr};
    QTimer* m_startTimeout{nullptr};
    GstElement* m_pipeline{nullptr};
    QString m_device;
    bool m_active{false};
    bool m_streaming{false};
    bool m_failed{false};
    std::atomic<quint64> m_frames{0};
    std::atomic<bool> m_framePending{false};
};
