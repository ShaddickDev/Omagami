// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QImageReader>
#include <QSaveFile>
#include <algorithm>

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
      m_markFile(directory.isEmpty()
                     ? qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state")
                           + "/omagami/mark-colors.toml"
                     : QString()) {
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

namespace {

struct MarkPixel {
    QColor color;
    double luma;
};

double markLuma(const QColor &c) { return 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF(); }

QColor averageOf(const QList<MarkPixel> &pixels, qsizetype from, qsizetype to) {
    double r = 0, g = 0, b = 0;
    const qsizetype n = std::max<qsizetype>(1, to - from);
    for (qsizetype i = from; i < to && i < pixels.size(); ++i) {
        r += pixels[i].color.redF();
        g += pixels[i].color.greenF();
        b += pixels[i].color.blueF();
    }
    return QColor::fromRgbF(float(r / n), float(g / n), float(b / n));
}

// The same color, its HSL lightness held between lo and hi.
QColor withLightness(const QColor &c, double lo, double hi) {
    float h, s, l, a;
    c.getHslF(&h, &s, &l, &a);
    return QColor::fromHslF(h < 0 ? 0 : h, s, float(std::clamp<double>(l, lo, hi)));
}

} // namespace

QHash<QString, QColor> Theme::markColors(const QString &imagePath) {
    QImageReader reader(imagePath);
    reader.setAutoTransform(true);
    const QSize size = reader.size();
    if (size.isValid() && size.width() > 0)
        reader.setScaledSize(size.scaled(72, 72, Qt::KeepAspectRatio));
    const QImage image = reader.read().convertToFormat(QImage::Format_RGB32);
    if (image.isNull())
        return {};

    QList<MarkPixel> pixels;
    pixels.reserve(image.width() * image.height());
    for (int y = 0; y < image.height(); ++y)
        for (int x = 0; x < image.width(); ++x) {
            const QColor c = QColor::fromRgb(image.pixel(x, y));
            pixels.append({c, markLuma(c)});
        }
    if (pixels.isEmpty())
        return {};
    std::sort(pixels.begin(), pixels.end(), [](const MarkPixel &a, const MarkPixel &b) { return a.luma < b.luma; });
    const qsizetype n = pixels.size();

    QHash<QString, QColor> out;
    // The glass is the wallpaper's darkest tone, kept dark enough to be glass;
    // the beam is its brightest light, kept bright enough to be light.
    out.insert("omagami_glass", withLightness(averageOf(pixels, 0, std::max<qsizetype>(1, n / 5)), 0.02, 0.11));
    out.insert("omagami_beam", withLightness(averageOf(pixels, n - std::max<qsizetype>(1, n / 25), n), 0.80, 0.96));

    // The bands are the wallpaper's strongest hues, in 15 degree buckets,
    // weighted by how vivid and how common each one is.
    constexpr int buckets = 24;
    double weight[buckets] = {}, r[buckets] = {}, g[buckets] = {}, b[buckets] = {};
    for (const MarkPixel &p : pixels) {
        float h, s, v, a;
        p.color.getHsvF(&h, &s, &v, &a);
        if (h < 0 || s < 0.18f || v < 0.22f)
            continue;
        const int k = std::min(buckets - 1, int(h * buckets));
        const double w = double(s) * double(v);
        weight[k] += w;
        r[k] += p.color.redF() * w;
        g[k] += p.color.greenF() * w;
        b[k] += p.color.blueF() * w;
    }
    QList<int> order;
    for (int k = 0; k < buckets; ++k)
        if (weight[k] > 0)
            order.append(k);
    std::sort(order.begin(), order.end(), [&](int x, int y) { return weight[x] > weight[y]; });
    QList<int> picked;
    const double floor = order.isEmpty() ? 0 : weight[order.first()] * 0.03;
    for (int k : order) {
        if (picked.size() == 6 || weight[k] < floor || weight[k] < n * 0.0015)
            break;
        bool near = false;
        for (int q : picked) {
            const int d = std::abs(k - q);
            near = near || std::min(d, buckets - d) < 2;
        }
        if (!near)
            picked.append(k);
    }

    QList<QColor> bands;
    if (picked.size() >= 2) {
        // Warm to cool, as light splits: from magenta-red round to violet.
        std::sort(picked.begin(), picked.end(), [](int x, int y) { return (x + 2) % buckets < (y + 2) % buckets; });
        for (int k : picked)
            bands.append(withLightness(QColor::fromRgbF(float(r[k] / weight[k]), float(g[k] / weight[k]),
                                                        float(b[k] / weight[k])),
                                       0.48, 0.74));
    } else {
        // A wallpaper without color of its own splits into its own greys,
        // from the part of it that's lit (a moon on black is its moon).
        qsizetype lit = 0;
        while (lit < n && pixels[lit].luma < 0.10)
            ++lit;
        if (n - lit < n / 20)
            lit = 0;
        const qsizetype span = n - lit;
        for (const double q : {0.97, 0.86, 0.72, 0.56, 0.38, 0.18}) {
            const qsizetype at = lit + std::clamp<qsizetype>(qsizetype(q * span), 0, span - 1);
            bands.append(averageOf(pixels, std::max<qsizetype>(lit, at - span / 40), at + 1));
        }
    }
    // Bands too close to the one before say nothing new.
    for (int i = bands.size() - 1; i > 0; --i) {
        const QColor &a = bands[i], &b = bands[i - 1];
        if (std::abs(a.red() - b.red()) + std::abs(a.green() - b.green()) + std::abs(a.blue() - b.blue()) < 24)
            bands.removeAt(i);
    }
    for (int i = 0; i < bands.size(); ++i)
        out.insert(QString("omagami_spectrum_%1").arg(i + 1), bands[i]);
    return out;
}

void Theme::writeMarkFile() {
    if (m_markFile.isEmpty())
        return;
    QString text = "# The Omagami mark's colors, taken from the current wallpaper (src/theme.cpp).\n";
    QStringList keys = m_markColors.keys();
    std::sort(keys.begin(), keys.end());
    for (const QString &key : keys)
        text += key + " = \"" + m_markColors.value(key).name() + "\"\n";
    QFile existing(m_markFile);
    if (existing.open(QIODevice::ReadOnly) && QString::fromUtf8(existing.readAll()) == text)
        return;
    existing.close();
    QDir().mkpath(QFileInfo(m_markFile).absolutePath());
    QSaveFile file(m_markFile);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(text.toUtf8());
        file.commit();
    }
}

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
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml"};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    // The mark reflects the wallpaper and nothing else, so its colors come
    // from the current background, never from the theme.
    const QFileInfo background(m_directory + "/background");
    const QString target = background.canonicalFilePath();
    const QString signature = target.isEmpty()
        ? QString()
        : target + '|' + QString::number(QFileInfo(target).lastModified().toMSecsSinceEpoch());
    if (signature != m_backgroundSignature) {
        m_backgroundSignature = signature;
        m_markColors = target.isEmpty() ? QHash<QString, QColor>() : markColors(target);
        writeMarkFile();
    }

    Palette palette = readThemeColors(m_directory + "/theme/colors.toml");
    for (auto it = palette.colors.begin(); it != palette.colors.end();)
        it = it.key().startsWith("omagami_") ? palette.colors.erase(it) : std::next(it);
    for (auto it = m_markColors.cbegin(); it != m_markColors.cend(); ++it)
        palette.colors.insert(it.key(), it.value());
    const bool light = palette.colors.isEmpty() ? false : palette.light;
    if (palette.colors != m_colors || light != m_light) {
        m_colors = palette.colors;
        m_light = light;
        rebuildColorCache();
        emit paletteChanged();
        emit changed();
    }
}
