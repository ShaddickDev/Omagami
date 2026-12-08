#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QLocalSocket>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantMap>

// Follows the Omarchy theme live: its whole palette, whether it is light or
// dark, and Hyprland's window rounding as radius.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QColor accent READ accent NOTIFY changed)
    Q_PROPERTY(QColor accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QColor accentText READ accentText NOTIFY changed)
    // The theme's red, adjusted until a label in it reads at 4.5:1 on the
    // background and on its own danger tint.
    Q_PROPERTY(QColor dangerText READ dangerText NOTIFY changed)
    // Secondary text: the foreground softened toward the background, but never
    // below 4.5:1 on a hovered card.
    Q_PROPERTY(QColor subtleText READ subtleText NOTIFY changed)
    Q_PROPERTY(QColor background READ background NOTIFY changed)
    Q_PROPERTY(QColor foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QVariantMap colors READ colors NOTIFY changed)
    Q_PROPERTY(bool light READ light NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    Q_PROPERTY(int borderSize READ borderSize NOTIFY changed)

public:
    // Tests pass a temp directory, a fake hyprctl, and their own event socket.
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {},
                   const QString &hyprlandEvents = {}, const QString &stationConfig = {});
    ~Theme() override;

    QColor accent() const { return color("accent"); }
    QColor accentForeground() const { return m_accentForeground; }
    QColor accentText() const { return m_accentText; }
    QColor dangerText() const { return m_dangerText; }
    QColor subtleText() const { return m_subtleText; }
    QColor background() const { return color("background"); }
    QColor foreground() const { return color("foreground"); }
    QVariantMap colors() const { return m_colorsMap; }
    bool light() const { return m_light; }
    int radius() const { return m_radius; }
    int borderSize() const { return m_borderSize; }
    void refreshRounding();

    struct Palette {
        QHash<QString, QColor> colors;
        bool light = false;
    };
    static Palette readThemeColors(const QString &path);
    // The Omagami mark's colors, taken from a wallpaper (see src/Prism.js):
    // omagami_glass, omagami_beam and omagami_spectrum_1..n. Empty when the
    // file isn't a still image.
    static QHash<QString, QColor> markColors(const QString &imagePath);

signals:
    void changed();
    void paletteChanged();

private:
    static QColor readable(const QColor &start, const QList<QPair<QColor, double>> &needs,
                           const QColor &fg, const QColor &bg, double selfTint = 0, double selfTintRatio = 0);
    QColor color(const QString &key) const;
    void rebuildColorCache();
    void reload();
    void writeMarkFile();
    void watchStationConfig();

    QString m_directory;
    QString m_stationConfig;
    QString m_omagamiSettings;
    // Where the mark's wallpaper colors are written for the bar plugin.
    QString m_markFile;
    QString m_backgroundSignature;
    QHash<QString, QColor> m_markColors;
    QHash<QString, QColor> m_colors;
    QVariantMap m_colorsMap;
    QColor m_accentForeground;
    QColor m_accentText;
    QColor m_dangerText;
    QColor m_subtleText;
    bool m_light = false;
    qint64 m_stationMtime = -1;
    qint64 m_stationSize = -1;
    qint64 m_omagamiMtime = -1;
    qint64 m_omagamiSize = -1;
    bool m_hadEventDisconnect = false;
    QFileSystemWatcher m_watcher;
    QFileSystemWatcher m_stationWatcher;
    QTimer m_debounce;
    QTimer m_stationDebounce;
    QString m_hyprctl;
    int m_radius = 0;
    int m_borderSize = 0;
    bool m_roundingAgain = false;
    QProcess m_roundingProcess;
    QTimer m_roundingTimeout;
    QLocalSocket m_events;
    QTimer m_reconnect;
};
