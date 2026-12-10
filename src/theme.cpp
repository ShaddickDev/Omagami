// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <cmath>

namespace {

// Without Omarchy: a dark surface and Omarchy's fallback yellow.
const QHash<QString, QColor> &fallbackColors() {
    static const QHash<QString, QColor> colors{
        {"accent", QColor("#FFD60A")},  {"background", QColor("#0e0e10")}, {"foreground", QColor("#e6e6e9")},
        {"selection", QColor("#3a3a40")}, {"muted", QColor("#5c5c66")},    {"red", QColor("#f7768e")},
        {"green", QColor("#9ece6a")},   {"yellow", QColor("#e0af68")},     {"orange", QColor("#ff9e64")},
        {"blue", QColor("#7aa2f7")},    {"magenta", QColor("#bb9af7")},    {"cyan", QColor("#7dcfff")},
    };
    return colors;
}

// Older and hand-made themes name some colors differently. Each key takes the
// first of its other names the theme has, in the order omarchy-theme-color
// (Omarchy's full resolver) tries them.
const QList<QStringList> &aliases() {
    static const QList<QStringList> aliases{
        {"background", "bg", "color0"}, {"foreground", "fg", "color7"}, {"red", "color1"},
        {"green", "color2"}, {"yellow", "color3"}, {"blue", "color4"}, {"magenta", "color5", "purple"},
        {"cyan", "color6"}, {"muted", "color8", "dark_foreground"},
        {"selection", "selection_background", "color8", "background"}, {"orange", "yellow"},
    };
    return aliases;
}

double luminance(const QColor &c) {
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    return .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
}

double contrastRatio(const QColor &a, const QColor &b) {
    const double l1 = luminance(a);
    const double l2 = luminance(b);
    return (std::max(l1, l2) + 0.05) / (std::min(l1, l2) + 0.05);
}

QColor blendColors(const QColor &a, const QColor &b, double t) {
    return QColor::fromRgbF(
        a.redF() + (b.redF() - a.redF()) * t,
        a.greenF() + (b.greenF() - a.greenF()) * t,
        a.blueF() + (b.blueF() - a.blueF()) * t,
        1.0);
}

} // namespace

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl, const QString &hyprlandEvents,
             const QString &stationConfig)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory),
      m_stationConfig(!stationConfig.isEmpty() ? stationConfig
                      : directory.isEmpty()
                          ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)
                                + "/omarchy/station/config.json"
                          : QString()),
      m_omagamiSettings(directory.isEmpty()
                            ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)
                                  + "/omagami/settings.json"
                            : QString()),
      // Beside omarchy/current: ~/.local/state/omagami/mark-light
      m_markLightFile(QDir::cleanPath(QFileInfo(m_directory).absolutePath() + "/../omagami/mark-light")) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Station updates decoration:rounding live via hyprctl eval without emitting
    // configreloaded, so follow its config file to refresh corners immediately.
    m_stationDebounce.setSingleShot(true);
    m_stationDebounce.setInterval(120);
    connect(&m_stationWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_stationDebounce.start(); });
    connect(&m_stationWatcher, &QFileSystemWatcher::fileChanged, this, [this] { m_stationDebounce.start(); });
    connect(&m_stationDebounce, &QTimer::timeout, this, [this] {
        watchStationConfig();
        bool changedAny = false;
        if (!m_stationConfig.isEmpty()) {
            const QFileInfo info(m_stationConfig);
            const qint64 mtime = info.exists() ? info.lastModified().toMSecsSinceEpoch() : -1;
            const qint64 size = info.exists() ? info.size() : -1;
            if (mtime != m_stationMtime || size != m_stationSize) {
                m_stationMtime = mtime;
                m_stationSize = size;
                changedAny = true;
            }
        }
        if (!m_omagamiSettings.isEmpty()) {
            const QFileInfo info(m_omagamiSettings);
            const qint64 mtime = info.exists() ? info.lastModified().toMSecsSinceEpoch() : -1;
            const qint64 size = info.exists() ? info.size() : -1;
            if (mtime != m_omagamiMtime || size != m_omagamiSize) {
                m_omagamiMtime = mtime;
                m_omagamiSize = size;
                changedAny = true;
            }
        }
        if (changedAny)
            refreshRounding();
    });

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    // Without Hyprland the corners stay sharp, like Omarchy's default.
    const bool hyprland = directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE");
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl : hyprland ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        if (code == 0 && status == QProcess::NormalExit) {
            const QByteArray raw = m_roundingProcess.readAllStandardOutput().trimmed();
            int nextRadius = m_radius;
            int nextBorder = m_borderSize;
            auto applyObj = [&](const QJsonObject &obj, int index) {
                const auto val = obj.value(QStringLiteral("int"));
                if (!val.isDouble() || val.toInt(-1) < 0)
                    return;
                const QString opt = obj.value(QStringLiteral("option")).toString();
                if (opt == QLatin1String("general:border_size")) {
                    nextBorder = val.toInt();
                } else if (opt == QLatin1String("decoration:rounding") || (opt.isEmpty() && index == 0)) {
                    nextRadius = val.toInt();
                } else if (opt.isEmpty() && index == 1) {
                    nextBorder = val.toInt();
                }
            };
            const auto single = QJsonDocument::fromJson(raw);
            if (single.isObject()) {
                applyObj(single.object(), 0);
            } else {
                // Batched `hyprctl -j --batch` emits consecutive JSON objects separated by blank lines.
                int idx = 0;
                int depth = 0;
                int start = -1;
                for (int i = 0; i < raw.size(); ++i) {
                    const char ch = raw.at(i);
                    if (ch == '{') {
                        if (depth == 0)
                            start = i;
                        ++depth;
                    } else if (ch == '}') {
                        --depth;
                        if (depth == 0 && start >= 0) {
                            const auto doc = QJsonDocument::fromJson(raw.mid(start, i - start + 1));
                            if (doc.isObject())
                                applyObj(doc.object(), idx++);
                            start = -1;
                        }
                    }
                }
            }
            if (nextRadius != m_radius || nextBorder != m_borderSize) {
                m_radius = nextRadius;
                m_borderSize = nextBorder;
                emit changed();
            }
        }
        if (m_roundingAgain) {
            m_roundingAgain = false;
            refreshRounding();
        }
    });

    // Hyprland announces a reload on its event socket once the new values are
    // in effect (a theme switch, the user's own config), so ask again then
    // rather than polling.
    const QString events = !hyprlandEvents.isEmpty() ? hyprlandEvents
                         : hyprland ? qEnvironmentVariable("XDG_RUNTIME_DIR") + "/hypr/"
                                          + qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE") + "/.socket2.sock"
                                    : QString();
    connect(&m_events, &QLocalSocket::readyRead, this, [this] {
        while (m_events.canReadLine())
            if (m_events.readLine().startsWith("configreloaded>>"))
                refreshRounding();
    });
    // Asked again on reconnect, since a reload may have occurred while disconnected.
    connect(&m_events, &QLocalSocket::connected, this, [this] {
        m_reconnect.setInterval(1000);
        if (m_hadEventDisconnect) {
            m_hadEventDisconnect = false;
            refreshRounding();
        }
    });
    // A socket that can't be reached or drops is tried again, less often each time.
    m_reconnect.setSingleShot(true);
    m_reconnect.setInterval(1000);
    connect(&m_events, &QLocalSocket::disconnected, this, [this] {
        m_hadEventDisconnect = true;
        m_reconnect.start();
    });
    connect(&m_events, &QLocalSocket::errorOccurred, this, [this] {
        m_hadEventDisconnect = true;
        m_reconnect.start();
    });
    connect(&m_reconnect, &QTimer::timeout, this, [this, events] {
        m_reconnect.setInterval(std::min(m_reconnect.interval() * 2, 60000));
        m_events.abort();
        m_events.connectToServer(events, QIODevice::ReadOnly);
    });
    if (!events.isEmpty())
        m_events.connectToServer(events, QIODevice::ReadOnly);
    if (!m_stationConfig.isEmpty()) {
        const QFileInfo info(m_stationConfig);
        m_stationMtime = info.exists() ? info.lastModified().toMSecsSinceEpoch() : -1;
        m_stationSize = info.exists() ? info.size() : -1;
    }
    if (!m_omagamiSettings.isEmpty()) {
        const QFileInfo info(m_omagamiSettings);
        m_omagamiMtime = info.exists() ? info.lastModified().toMSecsSinceEpoch() : -1;
        m_omagamiSize = info.exists() ? info.size() : -1;
    }
    rebuildColorCache();
    watchStationConfig();
    refreshRounding();
    reload();
}

Theme::~Theme() {
    // Nothing reconnects or asks again while the members go.
    m_events.disconnect();
    m_roundingProcess.disconnect();
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty())
        return;
    // A query still running may have read the value from before the reload.
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingAgain = true;
        return;
    }
    m_roundingProcess.start(
        m_hyprctl, {"-j", "--batch", "getoption decoration:rounding ; getoption general:border_size"});
    m_roundingTimeout.start();
}

// Every `key = "#rrggbb"` in a colors.toml, quoted or bare, with or without a
// trailing comment, and whether the theme is light: its `mode`, a light.mode
// file beside it, or failing both a light background, as Omarchy decides it.
Theme::Palette Theme::readThemeColors(const QString &path) {
    Palette palette;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return palette;
    static const QRegularExpression entry(R"re(^\s*([a-z0-9_]+)\s*=\s*(["']?)(#[0-9a-fA-F]{6}|light|dark)\2\s*(#.*)?$)re");
    QHash<QString, QString> modes;
    while (!file.atEnd()) {
        const auto match = entry.match(QString::fromUtf8(file.readLine()).trimmed());
        if (!match.hasMatch())
            continue;
        const QString key = match.captured(1), value = match.captured(3);
        if (value.startsWith('#'))
            palette.colors.insert(key, QColor(value));
        else
            modes.insert(key, value);
    }
    for (const QStringList &names : aliases())
        for (const QString &name : names.mid(1))
            if (!palette.colors.contains(names.first()) && palette.colors.contains(name))
                palette.colors.insert(names.first(), palette.colors.value(name));

    QString mode = modes.value("mode", modes.value("theme_type"));
    if (mode.isEmpty() && QFileInfo::exists(QFileInfo(path).absolutePath() + "/light.mode"))
        mode = "light";
    if (mode.isEmpty() && palette.colors.contains("background")) {
        const QColor background = palette.colors.value("background");
        mode = background.red() + background.green() + background.blue() > 382 ? "light" : "dark";
    }
    palette.light = mode == "light";
    return palette;
}

QColor Theme::color(const QString &key) const {
    if (const auto it = m_colors.constFind(key); it != m_colors.constEnd())
        return *it;
    return fallbackColors().value(key, fallbackColors().value("foreground"));
}

void Theme::rebuildColorCache() {
    m_colorsMap.clear();
    for (auto it = fallbackColors().begin(); it != fallbackColors().end(); ++it)
        m_colorsMap.insert(it.key(), it.value());
    for (auto it = m_colors.begin(); it != m_colors.end(); ++it)
        m_colorsMap.insert(it.key(), it.value());

    const QColor acc = accent();
    const QColor bg = background();
    m_accentForeground = luminance(acc) > .179 ? QColor("black") : QColor("white");

    const QColor fg = foreground();
    const bool lightBg = luminance(bg) > .179;
    // The surfaces these colours sit on, as the UI lays them (alpha over the
    // background; see src/Interaction.js): the selected tint, the danger
    // button tint when pressed, and a hovered card.
    const QColor red = color("red");
    const QColor selectedTint = blendColors(bg, acc, 0.23);
    const QColor hoverCard = blendColors(bg, fg, lightBg ? 0.08 : 0.09);

    m_accentText = readable(acc, {{bg, 6.5}, {selectedTint, 4.5}}, fg, bg);
    // A danger button tints itself with this same colour, so it must read on that too.
    m_dangerText = readable(red, {{bg, 4.5}}, fg, bg, 0.19, 4.5);
    m_subtleText = readable(blendColors(bg, fg, 0.74), {{hoverCard, 4.6}, {bg, 4.6}}, fg, bg);
}

// The colour nearest `start` that meets every (surface, ratio) pair, and, with
// selfTint, reads on itself laid at that alpha over the background. It moves
// toward the foreground, or black/white when the foreground itself falls short.
QColor Theme::readable(const QColor &start, const QList<QPair<QColor, double>> &needs,
                       const QColor &fg, const QColor &bg, double selfTint, double selfTintRatio) {
    auto meets = [&](const QColor &c) {
        for (const auto &need : needs)
            if (contrastRatio(c, need.first) < need.second)
                return false;
        return selfTint <= 0 || contrastRatio(c, blendColors(bg, c, selfTint)) >= selfTintRatio;
    };
    if (meets(start))
        return start;
    const QColor extreme = luminance(bg) > .179 ? QColor("black") : QColor("white");
    const QColor target = meets(fg) ? fg : extreme;
    double lo = 0.0;
    double hi = 1.0;
    for (int i = 0; i < 16; ++i) {
        const double mid = 0.5 * (lo + hi);
        if (meets(blendColors(start, target, mid)))
            hi = mid;
        else
            lo = mid;
    }
    return blendColors(start, target, hi);
}

void Theme::watchStationConfig() {
    const auto paths = m_stationWatcher.files() + m_stationWatcher.directories();
    if (!paths.isEmpty())
        m_stationWatcher.removePaths(paths);

    QStringList candidates;
    for (const QString &target : {m_stationConfig, m_omagamiSettings}) {
        if (target.isEmpty())
            continue;
        QString ancestor = target;
        while (!QFileInfo::exists(ancestor) && ancestor != "/")
            ancestor = QFileInfo(ancestor).absolutePath();
        candidates << ancestor << QFileInfo(target).absolutePath() << target;
    }
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_stationWatcher.addPath(path);
}

QString Theme::markSheets() const { return QFileInfo(m_markLightFile).absolutePath() + "/mark"; }

void Theme::reload() {
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change. Watching the nearest existing ancestor means
    // installing Omarchy later works without restarting the app.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    const QString markDir = QFileInfo(m_markLightFile).absolutePath();
    // With wallpaper colours on for Omagami only, its palette stands in for the theme's.
    const QString wallColors = markDir + "/wallpaper-colors.toml";
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml",
                           QFileInfo(markDir).absolutePath(), markDir, m_markLightFile, wallColors};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    QString markLight;
    QFile markFile(m_markLightFile);
    if (markFile.open(QIODevice::ReadOnly))
        markLight = QString::fromUtf8(markFile.readAll()).trimmed().toLower();
    if (markLight != m_markLight) {
        m_markLight = markLight;
        emit markLightChanged();
    }

    Palette palette = readThemeColors(m_directory + "/theme/colors.toml");
    if (QFileInfo::exists(wallColors)) {
        Palette wall = readThemeColors(wallColors);
        if (!wall.colors.isEmpty()) {
            wall.light = QFileInfo::exists(m_directory + "/theme/light.mode") || wall.light;
            palette = wall;
        }
    }
    const bool light = palette.colors.isEmpty() ? false : palette.light;
    if (palette.colors != m_colors || light != m_light) {
        m_colors = palette.colors;
        m_light = light;
        rebuildColorCache();
        emit paletteChanged();
        emit changed();
    }
}
