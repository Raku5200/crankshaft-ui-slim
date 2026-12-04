/*
 * Project: Crankshaft
 * This file is part of Crankshaft project.
 * Copyright (C) 2025 OpenCarDev Team
 *
 *  Crankshaft is free software: you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 3 of the License, or
 *  (at your option) any later version.
 *
 *  Crankshaft is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with Crankshaft. If not, see <http://www.gnu.org/licenses/>.
 */

#pragma once

#include <QObject>
#include <QString>
#include <QVariant>

// Forward declaration
class ServiceProvider;

/**
 * @brief QML bridge to core PreferencesService for settings management.
 *
 * Provides unified access to display, audio, and connection settings with:
 * - Range validation (brightness/volume 0-100)
 * - Corruption detection and recovery
 * - Signal emission on changes
 * - Persistent storage via core PreferencesService
 *
 * All settings use slim_ui.* key prefix for isolation from core settings.
 * Factory defaults: brightness 50%, fullscreen delay 0s (disabled), volume 50%,
 * USB connection, dark theme.
 */
class PreferencesFacade : public QObject {
    Q_OBJECT

    // Display settings
    Q_PROPERTY(int displayBrightness READ displayBrightness WRITE setDisplayBrightness NOTIFY
                   displayBrightnessChanged)
    Q_PROPERTY(int displayRotation READ displayRotation WRITE setDisplayRotation NOTIFY
                   displayRotationChanged)
    Q_PROPERTY(int aaProjectionFullscreenDelaySeconds READ aaProjectionFullscreenDelaySeconds
                   WRITE setAaProjectionFullscreenDelaySeconds NOTIFY
                       aaProjectionFullscreenDelaySecondsChanged)
    Q_PROPERTY(QString themeMode READ themeMode WRITE setThemeMode NOTIFY themeModeChanged)

    // Audio settings
    Q_PROPERTY(int audioVolume READ audioVolume WRITE setAudioVolume NOTIFY audioVolumeChanged)
    /// Where Android Auto audio plays: "HEAD_UNIT" (this unit) or "PHONE" (the phone keeps it).
    Q_PROPERTY(QString audioOutputTarget READ audioOutputTarget WRITE setAudioOutputTarget NOTIFY
                   audioOutputTargetChanged)
    // Car IBus
    /// Ask the cluster for OBC values every 10 s (off: only listen; the factory nav/monitor already asks).
    Q_PROPERTY(bool ibusPollObc READ ibusPollObc WRITE setIbusPollObc NOTIFY ibusPollObcChanged)
    /// On-board monitor (BMBT) dial and buttons control Crankshaft and Android Auto.
    Q_PROPERTY(bool ibusBmbtInput READ ibusBmbtInput WRITE setIbusBmbtInput NOTIFY ibusBmbtInputChanged)
    /// Steering wheel (MFL) buttons control Android Auto.
    Q_PROPERTY(bool ibusMflInput READ ibusMflInput WRITE setIbusMflInput NOTIFY ibusMflInputChanged)
    Q_PROPERTY(bool ibusClusterText READ ibusClusterText WRITE setIbusClusterText NOTIFY ibusClusterTextChanged)
    Q_PROPERTY(bool ibusParkingSensors READ ibusParkingSensors WRITE setIbusParkingSensors NOTIFY ibusParkingSensorsChanged)
    /// Show the USB reversing camera in reverse (falls back to the PDC screen without one).
    Q_PROPERTY(bool reverseCamera READ reverseCamera WRITE setReverseCamera NOTIFY reverseCameraChanged)
    /// Mirror the camera picture (off for cameras that already mirror it).
    Q_PROPERTY(bool reverseCameraMirrored READ reverseCameraMirrored WRITE setReverseCameraMirrored NOTIFY reverseCameraMirroredChanged)
    /// Sound output chosen by the user (PipeWire sink name); empty = system default.
    Q_PROPERTY(QString audioOutputDevice READ audioOutputDevice WRITE setAudioOutputDevice NOTIFY
                   audioOutputDeviceChanged)

    // Connection settings
    Q_PROPERTY(QString connectionPreference READ connectionPreference WRITE setConnectionPreference
                   NOTIFY connectionPreferenceChanged)
    Q_PROPERTY(QString lastConnectedDeviceId READ lastConnectedDeviceId WRITE
                   setLastConnectedDeviceId NOTIFY lastConnectedDeviceIdChanged)

public:
    /**
     * @brief Connection preference mode.
     * @note Enum values must match core AndroidAutoService enums.
     */
    enum ConnectionMode {
        USB = 0,      ///< USB connection (default)
        Wireless = 1  ///< Wireless connection
    };
    Q_ENUM(ConnectionMode)

    /**
     * @brief Theme mode enumeration.
     */
    enum ThemeMode {
        Light = 0,  ///< Light theme
        Dark = 1    ///< Dark theme (default)
    };
    Q_ENUM(ThemeMode)

    explicit PreferencesFacade(ServiceProvider* serviceProvider, QObject* parent = nullptr);
    ~PreferencesFacade() = default;

    // Property getters
    [[nodiscard]] auto displayBrightness() const -> int;
    [[nodiscard]] auto displayRotation() const -> int;
    [[nodiscard]] auto aaProjectionFullscreenDelaySeconds() const -> int;
    [[nodiscard]] auto audioVolume() const -> int;
    [[nodiscard]] auto audioOutputTarget() const -> QString;
    [[nodiscard]] auto audioOutputDevice() const -> QString;
    [[nodiscard]] auto ibusPollObc() const -> bool { return m_ibusPollObc; }
    [[nodiscard]] auto ibusBmbtInput() const -> bool { return m_ibusBmbtInput; }
    [[nodiscard]] auto ibusMflInput() const -> bool { return m_ibusMflInput; }
    [[nodiscard]] auto ibusClusterText() const -> bool { return m_ibusClusterText; }
    [[nodiscard]] auto ibusParkingSensors() const -> bool { return m_ibusParkingSensors; }
    [[nodiscard]] auto reverseCamera() const -> bool { return m_reverseCamera; }
    [[nodiscard]] auto reverseCameraMirrored() const -> bool { return m_reverseCameraMirrored; }
    [[nodiscard]] auto connectionPreference() const -> QString;
    [[nodiscard]] auto themeMode() const -> QString;
    [[nodiscard]] auto lastConnectedDeviceId() const -> QString;

    // Property setters
    void setDisplayBrightness(int value);
    void setDisplayRotation(int value);
    void setAaProjectionFullscreenDelaySeconds(int value);
    void setAudioVolume(int value);
    void setAudioOutputTarget(const QString& target);
    void setAudioOutputDevice(const QString& device);
    void setIbusPollObc(bool value);
    void setIbusBmbtInput(bool value);
    void setIbusMflInput(bool value);
    void setIbusClusterText(bool value);
    void setIbusParkingSensors(bool value);
    void setReverseCamera(bool value);
    void setReverseCameraMirrored(bool value);
    void setConnectionPreference(const QString& mode);
    auto setThemeMode(const QString& mode) -> void;
    auto setLastConnectedDeviceId(const QString& deviceId) -> void;

    // Settings management
    // NOTE: Qt's MOC (Meta-Object Compiler) cannot handle 'auto' keyword in method
    // signatures. Explicit return types are required for Q_INVOKABLE methods.
    // NOLINTBEGIN(modernize-use-trailing-return-type)
    Q_INVOKABLE void loadSettings();
    Q_INVOKABLE void saveSettings();
    Q_INVOKABLE void resetToDefaults();
    // NOLINTEND(modernize-use-trailing-return-type)

signals:
    void displayBrightnessChanged(int value);
    void displayRotationChanged(int value);
    void aaProjectionFullscreenDelaySecondsChanged(int value);
    void audioVolumeChanged(int value);
    void audioOutputTargetChanged(const QString& target);
    void audioOutputDeviceChanged(const QString& device);
    void ibusPollObcChanged(bool value);
    void ibusBmbtInputChanged(bool value);
    void ibusMflInputChanged(bool value);
    void ibusClusterTextChanged(bool value);
    void ibusParkingSensorsChanged(bool value);
    void reverseCameraChanged(bool value);
    void reverseCameraMirroredChanged(bool value);
    void connectionPreferenceChanged(const QString& mode);
    void themeModeChanged(const QString& mode);
    void lastConnectedDeviceIdChanged(const QString& deviceId);
    void settingsLoaded();
    void settingsSaved();
    void settingsRecovered(
        const QString& recoveredFields);  ///< Emitted when corrupted settings are reset.

private:
    /**
     * @brief Load setting with validation and default fallback.
     * @param key Setting key (without slim_ui prefix).
     * @param defaultValue Default value if key not found.
     * @return Setting value or default if not found.
     */
    auto loadSetting(const QString& key, const QVariant& defaultValue) -> QVariant;

    /**
     * @brief Save setting with validation.
     * @param key Setting key (without slim_ui prefix).
     * @param value Value to save (will be validated).
     * @return True if saved successfully, false if validation failed.
     */
    auto saveSetting(const QString& key, const QVariant& value) -> bool;

    /**
     * @brief Validate integer value is within range [0, 100].
     * @param value Value to validate.
     * @return Clamped value in [0, 100].
     */
    auto validatePercentage(int value) const -> int;

    /**
     * @brief Validate display rotation value.
     * @param value Rotation in degrees.
     * @return Supported rotation value or default if invalid.
     */
    auto validateRotation(int value) const -> int;

    /**
     * @brief Validate fullscreen delay value in seconds.
     * @param value Delay value from settings.
     * @return Clamped value in [0, 30]. 0 disables delayed fullscreen.
     */
    auto validateFullscreenDelaySeconds(int value) const -> int;

    /**
     * @brief Detect and recover from corrupted settings.
     * @return Comma-separated list of corrupted fields recovered.
     */
    auto detectAndRecoverCorruption() -> QString;

    // Member variables
    ServiceProvider* m_serviceProvider = nullptr;
    int m_displayBrightness = 50;                            ///< Default 50%
    int m_displayRotation = 0;                               ///< Default 0 degrees
    int m_aaProjectionFullscreenDelaySeconds = 0;            ///< 0 disables delayed fullscreen
    int m_audioVolume = 50;                                  ///< Default 50%
    QString m_audioOutputTarget = QStringLiteral("HEAD_UNIT");
    QString m_audioOutputDevice;  ///< Empty = system default output
    bool m_ibusPollObc = false;
    bool m_ibusBmbtInput = true;
    bool m_ibusMflInput = true;
    bool m_ibusClusterText = true;
    bool m_ibusParkingSensors = true;
    bool m_reverseCamera = true;
    bool m_reverseCameraMirrored = true;
    QString m_connectionPreference = QStringLiteral("USB");  ///< Default USB
    QString m_themeMode = QStringLiteral("DARK");            ///< Default dark
    QString m_lastConnectedDeviceId;
    bool m_isInitialized = false;
};