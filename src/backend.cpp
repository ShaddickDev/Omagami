#include "backend.h"
#include "theme.h"

#include <QColor>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <Qt>
#include <algorithm>
#include <cmath>
#include <csignal>
#include <sys/types.h>
#include <unistd.h>

namespace {
constexpr auto defaultShortcut = "Super+Tab";
constexpr auto omagamiBarId = "omagami.bar";
const QStringList modifiers{"Super", "Ctrl", "Alt", "Shift"};
const QList<int> modifierMasks{64, 4, 8, 1};

bool isValidConnector(const QString &name) {
    static const QRegularExpression pattern(R"(\A[A-Za-z0-9_.:-]{1,64}\z)");
    return pattern.match(name).hasMatch();
}

bool isValidThemeSlug(const QString &slug) {
    static const QRegularExpression pattern(R"(\A[A-Za-z0-9][A-Za-z0-9._-]{0,63}\z)");
    return pattern.match(slug).hasMatch();
}

bool isValidGitUrl(const QString &url) {
    static const QRegularExpression httpsRx(R"(\Ahttps://[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]{4,256}\z)");
    static const QRegularExpression sshRx(R"(\Agit@[A-Za-z0-9.-]+:[A-Za-z0-9._/-]{2,200}\z)");
    return httpsRx.match(url).hasMatch() || sshRx.match(url).hasMatch();
}

QString extractOmarchyThemePageSlug(const QString &input) {
    static const QRegularExpression pageRx(
        R"(\Ahttps://(?:www\.)?omarchytheme\.com/themes/([A-Za-z0-9][A-Za-z0-9._-]{0,63})/?(?:\?.*)?\z)",
        QRegularExpression::CaseInsensitiveOption);
    const auto m = pageRx.match(input.trimmed());
    return m.hasMatch() ? m.captured(1) : QString{};
}

QString extractCatalogGitUrl(const QJsonObject &obj) {
    QString candidate;
    const QString installCmd = obj.value(QStringLiteral("install_command")).toString().trimmed();
    static const QString prefix = QStringLiteral("omarchy-theme-install ");
    if (installCmd.startsWith(prefix)) {
        const QString tail = installCmd.mid(prefix.size()).trimmed();
        if (!tail.contains(' ') && !tail.contains('\t') && !tail.contains('\n'))
            candidate = tail;
    }
    if (candidate.isEmpty()) {
        QString repo = obj.value(QStringLiteral("repository")).toString().trimmed();
        if (repo.startsWith(QLatin1String("https://")) && !repo.endsWith(QLatin1String(".git")))
            repo += QStringLiteral(".git");
        candidate = repo;
    }
    if (candidate.contains(QLatin1String("/tree/")) || candidate.contains(QLatin1String("/blob/")))
        return {};
    if (!candidate.startsWith(QLatin1String("https://")) || !isValidGitUrl(candidate))
        return {};
    return candidate;
}

QString cleanColorHex(const QString &raw, const QString &fallback) {
    QString s = raw.trimmed();
    if (!s.isEmpty() && !s.startsWith('#'))
        s.prepend('#');
    const QColor c(s);
    return c.isValid() ? c.name(QColor::HexRgb) : fallback;
}

bool isVideoFileName(const QString &name) {
    const QString lower = name.toLower();
    return lower.endsWith(".mp4") || lower.endsWith(".m4v") || lower.endsWith(".mov")
           || lower.endsWith(".webm") || lower.endsWith(".mkv") || lower.endsWith(".avi");
}

bool isImageFileName(const QString &name) {
    const QString lower = name.toLower();
    return lower.endsWith(".jpg") || lower.endsWith(".jpeg") || lower.endsWith(".png")
           || lower.endsWith(".webp") || lower.endsWith(".bmp") || lower.endsWith(".gif");
}

bool isWallpaperFileName(const QString &name) {
    return isImageFileName(name) || isVideoFileName(name);
}

QString prettyThemeName(const QString &slug) {
    static const QRegularExpression sepRx(R"([-_]+)");
    const QStringList parts = slug.split(sepRx, Qt::SkipEmptyParts);
    QStringList out;
    for (const QString &part : parts) {
        if (part.isEmpty())
            continue;
        QString word = part;
        word[0] = word[0].toUpper();
        out << word;
    }
    return out.isEmpty() ? slug : out.join(' ');
}

QString prettyWallpaperName(const QString &fileName) {
    static const QRegularExpression prefixRx(R"(^\d+[-_\s]+)");
    QString stem = QFileInfo(fileName).completeBaseName();
    stem.remove(prefixRx);
    return prettyThemeName(stem.isEmpty() ? fileName : stem);
}

QSet<QString> collectVideoStems(const QString &dirPath) {
    QSet<QString> stems;
    if (dirPath.isEmpty())
        return stems;
    QDir dir(dirPath);
    if (!dir.exists())
        return stems;
    for (const QFileInfo &fi : dir.entryInfoList(QDir::Files | QDir::Readable)) {
        if (isVideoFileName(fi.fileName()))
            stems.insert(fi.completeBaseName());
    }
    return stems;
}

const QString &cachedOweExecutable() {
    static const QString path = QStandardPaths::findExecutable(QStringLiteral("owe"));
    return path;
}

QString findThemePreviewIn(const QString &themeDir) {
    if (themeDir.isEmpty() || !QFileInfo::exists(themeDir))
        return {};
    QDir dir(themeDir);
    const auto topEntries = dir.entryList(QDir::Files | QDir::Readable, QDir::Name);
    for (const QString &entry : topEntries) {
        if (QFileInfo(entry).completeBaseName().compare(QStringLiteral("preview"), Qt::CaseInsensitive) == 0
            && isImageFileName(entry))
            return dir.filePath(entry);
    }
    QDir bgDir(dir.filePath(QStringLiteral("backgrounds")));
    if (bgDir.exists()) {
        const auto bgEntries = bgDir.entryList(QDir::Files | QDir::Readable, QDir::Name);
        for (const QString &entry : bgEntries) {
            if (isImageFileName(entry) && entry.compare(QStringLiteral("omarchy.webp"), Qt::CaseInsensitive) != 0)
                return bgDir.filePath(entry);
        }
        for (const QString &entry : bgEntries) {
            if (isImageFileName(entry))
                return bgDir.filePath(entry);
        }
    }
    return {};
}

bool isValidModeString(const QString &mode) {
    static const QRegularExpression pattern(R"(\A\d{3,5}x\d{3,5}(?:@\d+(?:\.\d+)?(?:Hz)?)?\z)");
    return pattern.match(mode).hasMatch();
}

QString luaQuote(const QString &value) {
    QString out = value;
    out.replace('\\', QStringLiteral("\\\\"));
    out.replace('"', QStringLiteral("\\\""));
    out.replace('\n', QStringLiteral("\\n"));
    out.replace('\r', QStringLiteral("\\r"));
    return '"' + out + '"';
}

QString formatScaleNumber(double scale) {
    const double clamped = std::clamp(scale, 0.25, 4.0);
    return QString::number(clamped, 'g', 4);
}

QString stripHzSuffix(const QString &mode) {
    return mode.endsWith(QStringLiteral("Hz"), Qt::CaseInsensitive) ? mode.chopped(2) : mode;
}

QVariantMap defaultBarRow(const QJsonObject &shellBar) {
    QString fallbackPos = shellBar.value("position").toString(QStringLiteral("top"));
    if (fallbackPos != "top" && fallbackPos != "bottom" && fallbackPos != "left" && fallbackPos != "right")
        fallbackPos = QStringLiteral("top");
    const QString hostBg = shellBar.value("background").toString();
    QString fallbackBg = QStringLiteral("solid");
    if (hostBg == "clear" || hostBg == "none" || hostBg == "transparent")
        fallbackBg = QStringLiteral("transparent");
    else if (hostBg == "glassy" || hostBg == "blur")
        fallbackBg = QStringLiteral("blur");
    return QVariantMap{
        {"enabled", true},
        {"position", fallbackPos},
        {"width", 100},
        {"height", 0},
        {"background", fallbackBg},
        {"style", QStringLiteral("default")},
        {"contentSize", 0},
    };
}

QString hostBackgroundFor(const QString &bg) {
    if (bg == "transparent")
        return QStringLiteral("none");
    if (bg == "blur")
        return QStringLiteral("glassy");
    return QStringLiteral("opaque");
}

bool barRowsEqual(const QVariantMap &a, const QVariantMap &b) {
    return a.value("enabled", true).toBool() == b.value("enabled", true).toBool()
           && a.value("position").toString() == b.value("position").toString()
           && a.value("width").toInt() == b.value("width").toInt()
           && a.value("height").toInt() == b.value("height").toInt()
           && a.value("background").toString() == b.value("background").toString()
           && a.value("style").toString() == b.value("style").toString();
}

struct LayoutRect {
    int index = -1;
    QString name;
    int x = 0;
    int y = 0;
    int w = 1920;
    int h = 1080;
};

LayoutRect rectForMonitor(const QVariantMap &mon, int index) {
    static const QRegularExpression sizeRx(R"(\A(\d+)x(\d+))");
    int physW = std::max(1, mon.value("width", 1920).toInt());
    int physH = std::max(1, mon.value("height", 1080).toInt());
    const auto match = sizeRx.match(mon.value("currentMode").toString());
    if (match.hasMatch()) {
        physW = std::max(1, match.captured(1).toInt());
        physH = std::max(1, match.captured(2).toInt());
    }
    const double scale = std::clamp(mon.value("scale", 1.0).toDouble(), 0.25, 4.0);
    const int transform = std::clamp(mon.value("transform", 0).toInt(), 0, 7);
    int lw = std::max(1, qRound(physW / scale));
    int lh = std::max(1, qRound(physH / scale));
    if (transform % 2 == 1)
        std::swap(lw, lh);
    return {index, mon.value("name").toString(), mon.value("x", 0).toInt(), mon.value("y", 0).toInt(), lw, lh};
}

bool rectsOverlap(const LayoutRect &a, const LayoutRect &b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

bool rectsTouch(const LayoutRect &a, const LayoutRect &b) {
    if (rectsOverlap(a, b))
        return false;
    const bool touchX = (a.x + a.w == b.x || b.x + b.w == a.x)
                        && (std::min(a.y + a.h, b.y + b.h) > std::max(a.y, b.y));
    const bool touchY = (a.y + a.h == b.y || b.y + b.h == a.y)
                        && (std::min(a.x + a.w, b.x + b.w) > std::max(a.x, b.x));
    return touchX || touchY;
}

bool layoutIsContiguousAndClear(const QList<LayoutRect> &rects) {
    if (rects.size() <= 1)
        return true;
    for (int i = 0; i < rects.size(); ++i)
        for (int j = i + 1; j < rects.size(); ++j)
            if (rectsOverlap(rects[i], rects[j]))
                return false;

    QList<bool> visited(rects.size(), false);
    QList<int> queue{0};
    visited[0] = true;
    int seen = 1;
    while (!queue.isEmpty()) {
        const int cur = queue.takeFirst();
        for (int next = 0; next < rects.size(); ++next) {
            if (!visited[next] && rectsTouch(rects[cur], rects[next])) {
                visited[next] = true;
                ++seen;
                queue.append(next);
            }
        }
    }
    return seen == rects.size();
}

int alignAlongEdge(int pos, int size, int start, int length, int snap) {
    const int minOverlap = std::min({size, length, 32});
    const int lo = start - size + std::max(1, minOverlap);
    const int hi = start + length - std::max(1, minOverlap);
    const int clamped = lo <= hi ? std::clamp(pos, lo, hi) : start;
    const int targets[3] = {
        start,
        qRound(start + (length - size) / 2.0),
        start + length - size,
    };
    int best = clamped;
    int bestDist = snap;
    for (int target : targets) {
        if (target < lo || target > hi)
            continue;
        const int dist = std::abs(clamped - target);
        if (dist <= bestDist) {
            best = target;
            bestDist = dist;
        }
    }
    return best;
}

double rectGapDistance(const LayoutRect &a, const LayoutRect &b) {
    const double dx = std::max({0, b.x - (a.x + a.w), a.x - (b.x + b.w)});
    const double dy = std::max({0, b.y - (a.y + a.h), a.y - (b.y + b.h)});
    return std::hypot(dx, dy);
}

QVariantMap normalizeBarRow(const QJsonObject &rowObj, const QJsonObject &shellBar) {
    QVariantMap row = defaultBarRow(shellBar);
    if (rowObj.isEmpty())
        return row;
    if (rowObj.contains("enabled") && rowObj.value("enabled").isBool())
        row["enabled"] = rowObj.value("enabled").toBool(true);
    const QString pos = rowObj.value("position").toString();
    if (pos == "top" || pos == "bottom" || pos == "left" || pos == "right")
        row["position"] = pos;
    if (rowObj.contains("width") && rowObj.value("width").isDouble())
        row["width"] = std::clamp(qRound(rowObj.value("width").toDouble(100.0)), 15, 100);
    if (rowObj.contains("height") && rowObj.value("height").isDouble())
        row["height"] = std::clamp(qRound(rowObj.value("height").toDouble(0.0)), 0, 120);
    const QString bg = rowObj.value("background").toString();
    if (bg == "solid" || bg == "blur" || bg == "transparent")
        row["background"] = bg;
    const QString style = rowObj.value("style").toString();
    if (style == "default" || style == "pill" || style == "island")
        row["style"] = style;
    if (rowObj.contains("contentSize") && rowObj.value("contentSize").isDouble())
        row["contentSize"] = std::clamp(qRound(rowObj.value("contentSize").toDouble(0.0)), 0, 64);
    // Island-only keys the bar writes itself: keep them through every edit.
    if (rowObj.contains("islandWidth") && rowObj.value("islandWidth").isDouble())
        row["islandWidth"] = std::clamp(qRound(rowObj.value("islandWidth").toDouble(0.0)), 0, 100);
    if (rowObj.contains("islandOffset") && rowObj.value("islandOffset").isDouble())
        row["islandOffset"] = std::clamp(rowObj.value("islandOffset").toDouble(0.5), 0.0, 1.0);
    return row;
}

QString normalizeModifierToken(const QString &raw) {
    const auto lower = raw.trimmed().toLower();
    if (lower == "super" || lower == "meta" || lower == "win" || lower == "mod4")
        return QStringLiteral("Super");
    if (lower == "ctrl" || lower == "control")
        return QStringLiteral("Ctrl");
    if (lower == "alt" || lower == "mod1")
        return QStringLiteral("Alt");
    if (lower == "shift")
        return QStringLiteral("Shift");
    return {};
}

QString normalizeKeyToken(const QString &raw) {
    const auto trimmed = raw.trimmed();
    if (trimmed.isEmpty())
        return {};
    static const QHash<QString, QString> aliases{
        {"TAB", "Tab"},             {"SPACE", "Space"},         {"GRAVE", "Grave"},
        {"BACKTICK", "Grave"},      {"`", "Grave"},             {"~", "Grave"},
        {"RETURN", "Return"},       {"ENTER", "Return"},        {"MINUS", "Minus"},
        {"-", "Minus"},             {"EQUAL", "Equal"},         {"=", "Equal"},
        {"COMMA", "Comma"},         {",", "Comma"},             {"PERIOD", "Period"},
        {".", "Period"},            {"SLASH", "Slash"},         {"/", "Slash"},
        {"BACKSLASH", "Backslash"}, {"\\", "Backslash"},        {"LEFT", "Left"},
        {"RIGHT", "Right"},         {"UP", "Up"},               {"DOWN", "Down"},
        {"HOME", "Home"},           {"END", "End"},             {"PAGEUP", "PageUp"},
        {"PAGE_UP", "PageUp"},      {"PRIOR", "PageUp"},        {"PAGEDOWN", "PageDown"},
        {"PAGE_DOWN", "PageDown"},  {"NEXT", "PageDown"},       {"BACKSPACE", "Backspace"},
        {"DELETE", "Delete"},       {"DEL", "Delete"},
    };
    const auto upper = trimmed.toUpper();
    if (const auto it = aliases.constFind(upper); it != aliases.constEnd())
        return *it;
    static const QRegularExpression keyPattern("^(?:[A-Z0-9]|F(?:[1-9]|1[0-9]|2[0-4]))$");
    if (keyPattern.match(upper).hasMatch())
        return upper;
    return {};
}

QString keyNameFromQtKey(int key) {
    if (key >= Qt::Key_A && key <= Qt::Key_Z)
        return QString(QChar('A' + (key - Qt::Key_A)));
    if (key >= Qt::Key_0 && key <= Qt::Key_9)
        return QString(QChar('0' + (key - Qt::Key_0)));
    if (key >= Qt::Key_F1 && key <= Qt::Key_F24)
        return QStringLiteral("F") + QString::number(key - Qt::Key_F1 + 1);
    switch (key) {
    case Qt::Key_Tab:
    case Qt::Key_Backtab:
        return QStringLiteral("Tab");
    case Qt::Key_Space:
        return QStringLiteral("Space");
    case Qt::Key_QuoteLeft:
    case Qt::Key_AsciiTilde:
        return QStringLiteral("Grave");
    case Qt::Key_Return:
    case Qt::Key_Enter:
        return QStringLiteral("Return");
    case Qt::Key_Minus:
    case Qt::Key_Underscore:
        return QStringLiteral("Minus");
    case Qt::Key_Equal:
    case Qt::Key_Plus:
        return QStringLiteral("Equal");
    case Qt::Key_Comma:
    case Qt::Key_Less:
        return QStringLiteral("Comma");
    case Qt::Key_Period:
    case Qt::Key_Greater:
        return QStringLiteral("Period");
    case Qt::Key_Slash:
    case Qt::Key_Question:
        return QStringLiteral("Slash");
    case Qt::Key_Backslash:
    case Qt::Key_Bar:
        return QStringLiteral("Backslash");
    case Qt::Key_Left:
        return QStringLiteral("Left");
    case Qt::Key_Right:
        return QStringLiteral("Right");
    case Qt::Key_Up:
        return QStringLiteral("Up");
    case Qt::Key_Down:
        return QStringLiteral("Down");
    case Qt::Key_Home:
        return QStringLiteral("Home");
    case Qt::Key_End:
        return QStringLiteral("End");
    case Qt::Key_PageUp:
        return QStringLiteral("PageUp");
    case Qt::Key_PageDown:
        return QStringLiteral("PageDown");
    case Qt::Key_Backspace:
        return QStringLiteral("Backspace");
    case Qt::Key_Delete:
        return QStringLiteral("Delete");
    // Shifted US-layout number keys map back to their physical digit key.
    case Qt::Key_Exclam:
        return QStringLiteral("1");
    case Qt::Key_At:
        return QStringLiteral("2");
    case Qt::Key_NumberSign:
        return QStringLiteral("3");
    case Qt::Key_Dollar:
        return QStringLiteral("4");
    case Qt::Key_Percent:
        return QStringLiteral("5");
    case Qt::Key_AsciiCircum:
        return QStringLiteral("6");
    case Qt::Key_Ampersand:
        return QStringLiteral("7");
    case Qt::Key_Asterisk:
        return QStringLiteral("8");
    case Qt::Key_ParenLeft:
        return QStringLiteral("9");
    case Qt::Key_ParenRight:
        return QStringLiteral("0");
    default:
        return {};
    }
}

QByteArray readPreference(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.read(128).trimmed() : QByteArray{};
}

QByteArray readRawFile(const QString &path, qint64 maxBytes = 65536) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.read(maxBytes) : QByteArray{};
}
}

Backend::Backend(const QString &configDirectory, QObject *parent, Mode mode)
    : QObject(parent),
      m_directory(configDirectory.isEmpty()
                      ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/omagami"
                      : configDirectory),
      m_isolatedTest(!configDirectory.isEmpty()),
      m_mode(mode),
      m_shortcut(normalizeShortcut(QString::fromLatin1(readPreference(m_directory + "/shortcut")))),
      m_searchShortcut(normalizeShortcut(QString::fromLatin1(readPreference(m_directory + "/search-shortcut")))),
      m_spotlightShortcut(QFileInfo::exists(m_directory + "/spotlight-shortcut")
                              ? normalizeShortcut(QString::fromLatin1(readPreference(m_directory + "/spotlight-shortcut")))
                              : QStringLiteral("Super+Period")),
      m_glass(readPreference(m_directory + "/glass") != "off"),
      m_edgeTileOnDrag(readPreference(m_directory + "/edge-tile") != "off") {
    const QString savedAnimMode = QString::fromLatin1(readPreference(m_directory + "/theme-animation-mode"));
    if (!savedAnimMode.isEmpty())
        m_themeAnimationMode = normalizeThemeAnimationMode(savedAnimMode);
    loadSettings();
    if (m_shortcut.isEmpty())
        m_shortcut = defaultShortcut;
    if (m_searchShortcut == m_shortcut)
        m_searchShortcut.clear();
    if (m_spotlightShortcut == m_shortcut || m_spotlightShortcut == m_searchShortcut)
        m_spotlightShortcut.clear();
    loadSpotlightPrefixes();
    const auto state = qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state") + "/omarchy";
    const auto omarchyConfig = QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/omarchy";
    const auto omarchyPath = qEnvironmentVariable("OMARCHY_PATH", QStringLiteral("/usr/share/omarchy"));
    m_modesDirectory = configDirectory.isEmpty() ? state + "/workspace-layouts" : configDirectory + "/layouts";
    m_stationJournal = configDirectory.isEmpty() ? state + "/station/workspace-map.json"
                                                 : configDirectory + "/station/workspace-map.json";
    m_stationConfig = configDirectory.isEmpty() ? omarchyConfig + "/station/config.json"
                                                : configDirectory + "/station/config.json";
    m_shellConfig = configDirectory.isEmpty() ? omarchyConfig + "/shell.json"
                                              : configDirectory + "/shell.json";
    m_shellToml = configDirectory.isEmpty() ? omarchyConfig + "/shell.toml"
                                            : configDirectory + "/shell.toml";
    m_pluginsDir = configDirectory.isEmpty() ? omarchyConfig + "/plugins" : configDirectory + "/plugins";
    m_themeColorsFile = configDirectory.isEmpty() ? state + "/current/theme/colors.toml"
                                                  : configDirectory + "/colors.toml";
    m_themeDir = configDirectory.isEmpty() ? state + "/current/theme"
                                           : configDirectory + "/theme";
    m_gtk4CssFile = configDirectory.isEmpty()
                        ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/gtk-4.0/gtk.css"
                        : configDirectory + "/gtk-4.0/gtk.css";
    m_omarchyGlassCss = omarchyPath + "/default/gtk/glass.css";
    rebuildGlassAppEntries();
    m_userThemesDir = configDirectory.isEmpty() ? omarchyConfig + "/themes" : configDirectory + "/themes";
    m_stockThemesDir = configDirectory.isEmpty() ? omarchyPath + "/themes" : configDirectory + "/stock-themes";
    m_packagedThemesDir = configDirectory.isEmpty()
                              ? qEnvironmentVariable("OMARCHY_PACKAGED_THEMES_PATH",
                                                     QStringLiteral("/usr/share/omarchy/themes"))
                              : QString{};
    m_userBackgroundsDir = configDirectory.isEmpty() ? omarchyConfig + "/backgrounds" : configDirectory + "/backgrounds";
    m_currentThemeNameFile = configDirectory.isEmpty() ? state + "/current/theme.name" : configDirectory + "/theme.name";
    m_currentBackgroundLink = configDirectory.isEmpty() ? state + "/current/background" : configDirectory + "/background";
    m_introsOffFile = configDirectory.isEmpty() ? state + "/toggles/background-intros-off"
                                                : configDirectory + "/toggles/background-intros-off";
    {
        const QString omagamiState = configDirectory.isEmpty()
            ? qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state") + "/omagami"
            : configDirectory + "/omagami-state";
        m_wallColorsModeFile = omagamiState + "/wallpaper-colors.mode";
        m_wallColorsOursFile = omagamiState + "/wallpaper-colors/installed-matugen";
        m_wallColorsScript = configDirectory.isEmpty()
            ? QDir::homePath() + "/.local/share/omagami/omagami-wallpaper-colors"
            : configDirectory + "/omagami-wallpaper-colors";
        m_desktopStyleScript = configDirectory.isEmpty()
            ? QDir::homePath() + "/.local/share/omagami/omagami-desktop-style"
            : configDirectory + "/omagami-desktop-style";
        readWallpaperColors();
    }
    if (configDirectory.isEmpty() && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        migrateLegacyPluginIds();
    const auto cacheRoot = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    m_catalogCacheFile = configDirectory.isEmpty()
                             ? (cacheRoot.isEmpty() ? (QDir::homePath() + "/.cache/omagami") : cacheRoot)
                                   + QStringLiteral("/omarchytheme-catalog.json")
                             : configDirectory + QStringLiteral("/omarchytheme-catalog.json");
    if (savedAnimMode.isEmpty() && m_themeAnimationMode == QLatin1String("all") && QFileInfo::exists(m_introsOffFile))
        m_themeAnimationMode = QStringLiteral("off");
    m_omarchyMonitorSettings = configDirectory.isEmpty() ? state + "/monitors/settings"
                                                         : configDirectory + "/omarchy-monitors-settings";
    m_omarchyMonitorWorkspaces = configDirectory.isEmpty() ? state + "/monitors/workspaces"
                                                           : configDirectory + "/omarchy-monitors-workspaces";
    m_glassApplyTimer.setSingleShot(true);
    m_glassApplyTimer.setInterval(45);
    connect(&m_glassApplyTimer, &QTimer::timeout, this, [this] {
        flushPendingSettings();
        hyprctl({"eval", "if o.omagami_apply_glass then o.omagami_apply_glass() end"},
                [this](bool, const QByteArray &) { emit appearanceApplied(); });
    });
    m_previewTimer.setInterval(1000);
    connect(&m_previewTimer, &QTimer::timeout, this, [this] {
        if (m_previewSeconds <= 1) {
            revertMonitorLayout();
            return;
        }
        --m_previewSeconds;
        emit previewChanged();
    });
    m_settingsFlushTimer.setSingleShot(true);
    m_settingsFlushTimer.setInterval(120);
    connect(&m_settingsFlushTimer, &QTimer::timeout, this, &Backend::flushPendingSettings);

    if (configDirectory.isEmpty() && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT") && m_mode != Mode::Cli) {
        const auto signature = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
        const auto runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (!signature.isEmpty() && !runtime.isEmpty()) {
            m_hyprSocket = runtime + "/hypr/" + signature + "/.socket.sock";
            const auto socket = runtime + "/hypr/" + signature + "/.socket2.sock";
            m_refreshTimer.setSingleShot(true);
            m_refreshTimer.setInterval(100);
            m_eventReconnect.setSingleShot(true);
            m_eventReconnect.setInterval(1000);
            connect(&m_refreshTimer, &QTimer::timeout, this, &Backend::refresh);
            connect(&m_eventReconnect, &QTimer::timeout, this, [this, socket] {
                m_eventReconnect.setInterval(std::min(m_eventReconnect.interval() * 2, 60000));
                m_events.abort();
                m_events.connectToServer(socket, QIODevice::ReadOnly);
            });
            connect(&m_events, &QLocalSocket::connected, this, [this] {
                m_eventReconnect.setInterval(1000);
                if (m_hadEventDisconnect) {
                    m_hadEventDisconnect = false;
                    m_refreshTimer.start();
                }
            });
            connect(&m_events, &QLocalSocket::disconnected, this, [this] {
                m_hadEventDisconnect = true;
                m_eventReconnect.start();
            });
            connect(&m_events, &QLocalSocket::errorOccurred, this, [this] {
                m_hadEventDisconnect = true;
                m_eventReconnect.start();
            });
            connect(&m_events, &QLocalSocket::readyRead, this, [this] {
                while (m_events.canReadLine()) {
                    const auto line = m_events.readLine();
                    const auto sep = line.indexOf(">>");
                    const auto kind = sep >= 0 ? line.left(sep) : line.trimmed();
                    const auto payload = sep >= 0 ? line.mid(sep + 2).trimmed() : QByteArray{};
                    if (kind == "openlayer"
                        && (payload == "omarchy-wheel" || payload == "omarchy-files"
                            || payload == "omarchy-panel-scrim" || payload == "omarchy-keyboard-panel"
                            || payload == "walker" || payload == "omarchy-menu")) {
                        emit overlayOpened();
                    }
                    if (kind == "workspacev2" || kind == "focusedmon" || kind == "focusedmonv2")
                        emit workspaceSwitched();
                    if (kind == "openwindow" || kind == "closewindow" || kind == "movewindowv2"
                        || kind == "activewindowv2" || kind == "windowtitlev2" || kind == "workspacev2"
                        || kind == "focusedmon" || kind == "focusedmonv2" || kind == "changefloatingmode"
                        || kind == "fullscreen" || kind == "pin" || kind == "configreloaded"
                        || kind == "monitoraddedv2" || kind == "monitorremoved")
                        m_refreshTimer.start();
                }
            });
            m_events.connectToServer(socket, QIODevice::ReadOnly);
        }
    }
    if (m_mode == Mode::Cli) {
        updateMonitorBarSettings();
        return;
    }
    m_stationDebounce.setSingleShot(true);
    m_stationDebounce.setInterval(80);
    connect(&m_stationWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_stationDebounce.start(); });
    connect(&m_stationWatcher, &QFileSystemWatcher::fileChanged, this, [this] { m_stationDebounce.start(); });
    connect(&m_stationDebounce, &QTimer::timeout, this, [this] {
        updateWorkspaceSettings(true);
        if (m_mode == Mode::Full)
            updateMonitorBarSettings();
        if (m_events.state() == QLocalSocket::ConnectedState)
            m_refreshTimer.start();
    });
    m_modeDebounce.setSingleShot(true);
    m_modeDebounce.setInterval(80);
    connect(&m_modeWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_modeDebounce.start(); });
    connect(&m_modeWatcher, &QFileSystemWatcher::fileChanged, this, [this] { m_modeDebounce.start(); });
    connect(&m_modeDebounce, &QTimer::timeout, this, [this] { updateWorkspaceSettings(false); });
    watchStationFiles();
    if (m_mode == Mode::Full) {
        m_themeDebounce.setSingleShot(true);
        m_themeDebounce.setInterval(120);
        connect(&m_themeWatcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_themeDebounce.start(); });
        connect(&m_themeWatcher, &QFileSystemWatcher::fileChanged, this, [this] { m_themeDebounce.start(); });
        connect(&m_themeDebounce, &QTimer::timeout, this, [this] {
            watchThemeFiles();
            readWallpaperColors();
            refreshThemes();
        });
        watchThemeFiles();
        updateMonitorBarSettings();
        refreshThemes();
    }
}

Backend::~Backend() {
    m_refreshTimer.stop();
    m_stationDebounce.stop();
    m_modeDebounce.stop();
    m_themeDebounce.stop();
    m_eventReconnect.stop();
    m_previewTimer.stop();
    m_glassApplyTimer.stop();
    m_settingsFlushTimer.stop();
    flushPendingSettings();

    m_events.disconnect();
    m_events.abort();
    m_modeWatcher.disconnect();
    m_stationWatcher.disconnect();
    m_themeWatcher.disconnect();

    if (m_catalogReply) {
        auto *reply = m_catalogReply.data();
        m_catalogReply.clear();
        reply->disconnect();
        reply->abort();
    }
    for (auto *reply : m_network.findChildren<QNetworkReply *>()) {
        reply->disconnect();
        reply->abort();
    }
    for (auto *sock : findChildren<QLocalSocket *>()) {
        if (sock == &m_events)
            continue;
        sock->disconnect();
        sock->abort();
    }
    for (auto *proc : findChildren<QProcess *>()) {
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(1000);
        }
    }
}

QString Backend::normalizeShortcut(const QString &text) {
    const auto parts = text.trimmed().split('+');
    if (parts.size() < 2 || parts.size() > 5)
        return {};
    const auto key = normalizeKeyToken(parts.last());
    if (key.isEmpty())
        return {};
    QSet<QString> selected;
    for (qsizetype i = 0; i < parts.size() - 1; ++i) {
        const auto modifier = normalizeModifierToken(parts[i]);
        if (modifier.isEmpty() || selected.contains(modifier))
            return {};
        selected.insert(modifier);
    }
    QStringList normalized;
    for (const auto &modifier : modifiers)
        if (selected.contains(modifier))
            normalized << modifier;
    return (normalized << key).join('+');
}

QStringList Backend::modifiersFromMask(int mask) {
    QStringList list;
    if (mask & Qt::MetaModifier)
        list << QStringLiteral("Super");
    if (mask & Qt::ControlModifier)
        list << QStringLiteral("Ctrl");
    if (mask & Qt::AltModifier)
        list << QStringLiteral("Alt");
    if (mask & Qt::ShiftModifier)
        list << QStringLiteral("Shift");
    return list;
}

QString Backend::shortcutFromKeyEvent(int key, int mask) {
    const QString keyName = keyNameFromQtKey(key);
    if (keyName.isEmpty())
        return {};
    QStringList parts = modifiersFromMask(mask);
    if (key == Qt::Key_Backtab && !parts.contains(QStringLiteral("Shift")))
        parts << QStringLiteral("Shift");
    if (parts.isEmpty())
        return {};
    parts << keyName;
    return normalizeShortcut(parts.join('+'));
}

QStringList Backend::shortcutParts(const QString &text) {
    const QString normalized = normalizeShortcut(text);
    const QString source = normalized.isEmpty() ? text.trimmed() : normalized;
    if (source.isEmpty())
        return {};
    QStringList parts;
    for (const auto &token : source.split('+', Qt::SkipEmptyParts)) {
        const auto cleaned = token.trimmed();
        if (!cleaned.isEmpty())
            parts << cleaned;
    }
    return parts;
}

void Backend::hyprctl(const QStringList &args, std::function<void(bool, QByteArray)> callback) {
    runCommand("hyprctl", args, std::move(callback));
}

QProcess *Backend::runCommand(const QString &program, const QStringList &args,
                              std::function<void(bool, QByteArray)> callback, int timeoutMs, bool ownGroup) {
    auto *process = new QProcess(this);
    if (ownGroup)
        process->setChildProcessModifier([] { ::setpgid(0, 0); });
    auto *timeout = new QTimer(process);
    timeout->setSingleShot(true);
    connect(timeout, &QTimer::timeout, process, &QProcess::kill);
    auto finish = [process, timeout, callback](bool success) {
        timeout->stop();
        const auto output = process->readAllStandardOutput();
        process->deleteLater();
        callback(success, output);
    };
    connect(process, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
        finish(code == 0 && status == QProcess::NormalExit);
    });
    connect(process, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            finish(false);
    });
    timeout->start(std::max(1000, timeoutMs));
    process->start(program, args);
    return process;
}

void Backend::setError(const QString &error) {
    if (m_error == error)
        return;
    m_error = error;
    emit errorChanged();
}

void Backend::setBusy(bool busy) {
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void Backend::hyprIpc(const QByteArray &command, const QStringList &fallbackArgs,
                      std::function<void(bool, QByteArray)> callback) {
    if (m_hyprSocket.isEmpty()) {
        hyprctl(fallbackArgs, std::move(callback));
        return;
    }
    auto *sock = new QLocalSocket(this);
    auto *deadline = new QTimer(sock);
    deadline->setSingleShot(true);
    auto done = std::make_shared<bool>(false);
    auto finish = [sock, deadline, done, callback = std::move(callback)](bool ok, QByteArray data) mutable {
        if (*done)
            return;
        *done = true;
        deadline->stop();
        sock->disconnect();
        sock->abort();
        sock->deleteLater();
        callback(ok, std::move(data));
    };
    connect(deadline, &QTimer::timeout, sock, [finish]() mutable { finish(false, {}); });
    connect(sock, &QLocalSocket::connected, sock, [sock, command] { sock->write(command); });
    connect(sock, &QLocalSocket::disconnected, sock, [sock, finish]() mutable {
        finish(true, sock->readAll());
    });
    connect(sock, &QLocalSocket::errorOccurred, sock, [sock, finish](QLocalSocket::LocalSocketError err) mutable {
        if (err == QLocalSocket::PeerClosedError)
            finish(true, sock->readAll());
        else
            finish(false, {});
    });
    deadline->start(1500);
    sock->connectToServer(m_hyprSocket);
}

void Backend::refresh() {
    if (m_refreshing) {
        m_refreshAgain = true;
        return;
    }
    m_refreshing = true;
    m_refreshAgain = false;
    auto finishRefresh = [this] {
        m_refreshing = false;
        if (m_refreshAgain) {
            m_refreshAgain = false;
            refresh();
        }
    };
    hyprIpc("j/clients", {"-j", "clients"}, [this, finishRefresh](bool ok, const QByteArray &output) {
        const auto clients = QJsonDocument::fromJson(output);
        if (!ok || !clients.isArray()) {
            setError(tr("Couldn't read your open frames from Hyprland. Make sure Hyprland is running, then reopen Omagami."));
            finishRefresh();
            return;
        }
        hyprIpc("j/workspaces", {"-j", "workspaces"}, [this, clients, finishRefresh](bool ok, const QByteArray &output) {
            const auto workspaces = QJsonDocument::fromJson(output);
            if (!ok || !workspaces.isArray()) {
                setError(tr("Couldn't read your spaces from Hyprland. Make sure Hyprland is running, then reopen Omagami."));
                finishRefresh();
                return;
            }
            if (m_error == tr("Couldn't read your open frames from Hyprland. Make sure Hyprland is running, then reopen Omagami.")
                || m_error == tr("Couldn't read your spaces from Hyprland. Make sure Hyprland is running, then reopen Omagami."))
                setError({});
            loadEntries(clients.array(), workspaces.array());
            if (m_mode == Mode::Hud) {
                finishRefresh();
                return;
            }
            hyprIpc("j/monitors all", {"-j", "monitors", "all"}, [this, finishRefresh](bool okMon, const QByteArray &monOut) {
                const auto monitors = QJsonDocument::fromJson(monOut);
                if (okMon && monitors.isArray())
                    loadMonitors(monitors.array());
                hyprIpc("j/activeworkspace", {"-j", "activeworkspace"}, [this, finishRefresh](bool okWs, const QByteArray &wsOut) {
                    if (okWs) {
                        const int activeId = QJsonDocument::fromJson(wsOut).object().value("id").toInt();
                        if (activeId != m_activeWorkspace) {
                            m_activeWorkspace = activeId;
                            emit workspacesChanged();
                        }
                    }
                    finishRefresh();
                });
            });
        });
    });
}

void Backend::loadEntries(const QJsonArray &clients, const QJsonArray &workspaces) {
    static const QRegularExpression addressPattern("^0x[0-9a-fA-F]+$");
    m_entries.clear();
    int openFrames = 0;
    for (const auto &value : clients) {
        const auto client = value.toObject();
        const auto address = client.value("address").toString();
        const auto app = client.value("class").toString();
        if (app == "omagami" || app == "omagami-snap-popup" || !client.value("mapped").toBool(true) || !addressPattern.match(address).hasMatch())
            continue;
        ++openFrames;
        const auto wsObj = client.value("workspace").toObject();
        bool isTerminal = false;
        for (const auto &tagVal : client.value("tags").toArray()) {
            const QString t = tagVal.toString();
            if (t == QLatin1String("terminal") || t == QLatin1String("terminal*")) {
                isTerminal = true;
                break;
            }
        }
        if (!isTerminal) {
            const QString lower = app.toLower();
            isTerminal = lower == QLatin1String("alacritty")
                || lower == QLatin1String("kitty")
                || lower == QLatin1String("com.mitchellh.ghostty")
                || lower == QLatin1String("ghostty")
                || lower == QLatin1String("foot")
                || lower == QLatin1String("org.codeberg.dnkl.foot")
                || lower == QLatin1String("wezterm")
                || lower.startsWith(QLatin1String("org.omarchy."))
                || lower.startsWith(QLatin1String("tui."));
        }
        m_entries.append(QVariantMap{
            {"address", address},
            {"floating", client.value("floating").toBool()},
            {"hidden", client.value("hidden").toBool()},
            {"pinned", client.value("pinned").toBool()},
            {"fullscreen", client.value("fullscreen").toInt()},
            {"terminal", isTerminal},
            {"title", client.value("title").toString().left(512)},
            {"app", app.left(128)},
            {"workspace", wsObj.value("id").toInt()},
            {"workspaceName", wsObj.value("name").toString().left(128)},
            {"recent", client.value("focusHistoryID").toInt(9999)}});
    }
    m_totalFrameCount = openFrames;
    std::stable_sort(m_entries.begin(), m_entries.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value("recent").toInt() < right.toMap().value("recent").toInt();
    });
    QVariantList workspaceEntries;
    for (const auto &value : workspaces) {
        const auto workspace = value.toObject();
        const int id = workspace.value("id").toInt();
        if (id <= 0)
            continue;
        const auto name = workspace.value("name").toString().left(128);
        workspaceEntries.append(QVariantMap{
            {"address", QString{}},
            {"title", name},
            {"app", QString{}},
            {"workspace", id},
            {"workspaceName", name}});
    }
    std::sort(workspaceEntries.begin(), workspaceEntries.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value("workspace").toInt() < right.toMap().value("workspace").toInt();
    });
    m_entries += workspaceEntries;
    m_workspaceData = workspaces;
    rebuildGlassAppEntries();
    updateWorkspaceSettings(false);
}

void Backend::search(const QString &query) {
    m_query = query;
    static const QRegularExpression wsSplit(QStringLiteral("\\s+"));
    const auto terms = query.toLower().split(wsSplit, Qt::SkipEmptyParts);
    const QString stationWord = tr("Station").toLower();
    const QString spaceWord = tr("Space").toLower();
    QList<QPair<int, QVariant>> ranked;
    ranked.reserve(m_entries.size());
    for (const auto &value : m_entries) {
        const auto entry = value.toMap();
        const bool isWorkspace = entry.value("address").toString().isEmpty();
        if (isWorkspace && !m_showWorkspacesInSearch)
            continue;
        const auto title = entry.value("title").toString().toLower();
        const auto app = entry.value("app").toString().toLower();
        const int wsId = entry.value("workspace").toInt();
        const QString workspace = wsId > 0 ? ("#" + QString::number(wsId)) : QString{};
        const QString wsName = entry.value("workspaceName").toString().toLower();
        const QString specialTag = wsName.startsWith(QStringLiteral("special:")) ? wsName.mid(8) : QString{};
        const int station = entry.value("station").toInt();
        const QString stationShort = station > 0 ? "s" + QString::number(station) : QString{};
        const QString stationLabel = station > 0 ? stationWord + ' ' + QString::number(station) : QString{};
        const auto monitor = entry.value("monitor").toString().toLower();
        const int displayNumber = entry.value("displayNumber").toInt();
        const QString displayToken = displayNumber > 0 ? "#" + QString::number(displayNumber) : QString{};
        if (!terms.isEmpty()) {
            const QString haystack = title + ' ' + app + ' ' + workspace + ' ' + wsName + ' ' + specialTag + ' '
                                     + spaceWord + QStringLiteral(" workspace ") + stationShort + ' ' + stationLabel + ' '
                                     + monitor + ' ' + displayToken;
            if (!std::all_of(terms.begin(), terms.end(), [&](const QString &term) { return haystack.contains(term); }))
                continue;
        }
        int score = 0;
        for (const auto &term : terms) {
            if (isWorkspace && (term == workspace || (!stationShort.isEmpty() && term == stationShort)))
                score += 40;
            else if (!stationShort.isEmpty() && term == stationShort)
                score += 25;
            else if (term == title || term == app)
                score += 20;
            else if (title.startsWith(term) || app.startsWith(term))
                score += 10;
        }
        ranked.append({score, value});
    }
    std::stable_sort(ranked.begin(), ranked.end(), [this](const auto &left, const auto &right) {
        if (left.first != right.first)
            return left.first > right.first;
        const auto lmap = left.second.toMap();
        const auto rmap = right.second.toMap();
        const bool lWs = lmap.value("address").toString().isEmpty();
        const bool rWs = rmap.value("address").toString().isEmpty();
        if (lWs != rWs)
            return !lWs;
        if (lWs)
            return lmap.value("workspace").toInt() < rmap.value("workspace").toInt();
        if (m_sortOrder == "workspace") {
            const int lw = lmap.value("workspace").toInt();
            const int rw = rmap.value("workspace").toInt();
            if (lw != rw)
                return lw < rw;
        } else if (m_sortOrder == "title") {
            const QString lt = lmap.value("title").toString().isEmpty() ? lmap.value("app").toString() : lmap.value("title").toString();
            const QString rt = rmap.value("title").toString().isEmpty() ? rmap.value("app").toString() : rmap.value("title").toString();
            const int cmp = lt.compare(rt, Qt::CaseInsensitive);
            if (cmp != 0)
                return cmp < 0;
        }
        return lmap.value("recent").toInt() < rmap.value("recent").toInt();
    });
    m_results.clear();
    for (const auto &row : ranked)
        m_results.append(row.second);
    emit resultsChanged();
}

int Backend::stationForWorkspace(int id) const {
    for (const auto &value : m_workspaces) {
        const auto ws = value.toMap();
        if (ws.value("id").toInt() == id)
            return ws.value("station").toInt();
    }
    return 0;
}

void Backend::switchStation(int station, std::function<void(bool)> callback) {
    if (station <= 0) {
        callback(false);
        return;
    }
    runCommand("omarchy-shell", {"yakumy.station", "switchStation", QString::number(station)},
               [this, station, callback](bool ok, const QByteArray &out) {
                   if (ok && !out.contains("Target not found")) {
                       callback(true);
                       return;
                   }
                   // Fallback when Station's service isn't active (e.g. Omagami bar active):
                   // switch every output in the station atomically via Hyprland batch dispatch.
                   QStringList outputs;
                   QFile journal(m_stationJournal);
                   if (!m_stationJournal.isEmpty() && journal.open(QIODevice::ReadOnly)) {
                       const auto doc = QJsonDocument::fromJson(journal.read(65536)).object();
                       const auto arr = doc.value("mapping").toObject().value("outputs").toArray();
                       for (const auto &v : arr) {
                           const QString outName = v.toString();
                           if (isValidConnector(outName))
                               outputs << outName;
                       }
                   }
                   if (outputs.isEmpty()) {
                       callback(false);
                       return;
                   }
                   QString focusedOut;
                   for (const auto &v : m_monitors) {
                       const auto m = v.toMap();
                       if (m.value("focused", false).toBool()) {
                           focusedOut = m.value("name").toString();
                           break;
                       }
                   }
                   QStringList cmds;
                   for (int lane = 0; lane < outputs.size(); ++lane) {
                       const int wsId = (station - 1) * outputs.size() + lane + 1;
                       cmds << QStringLiteral("dispatch focusmonitor %1").arg(outputs[lane]);
                       cmds << QStringLiteral("dispatch workspace %1").arg(wsId);
                   }
                   if (!focusedOut.isEmpty() && isValidConnector(focusedOut))
                       cmds << QStringLiteral("dispatch focusmonitor %1").arg(focusedOut);
                   hyprctl({"--batch", cmds.join(QStringLiteral(" ; "))},
                           [callback](bool batchOk, const QByteArray &) { callback(batchOk); });
               });
}

void Backend::activate(int index) {
    if (m_busy || index < 0 || index >= m_results.size())
        return;
    const auto row = m_results[index].toMap();
    const auto address = row.value("address").toString();
    const int workspaceId = row.value("workspace").toInt();
    const int station = row.value("station").toInt();
    const auto focusTarget = [this, address, workspaceId] {
        const auto target = address.isEmpty() ? "workspace = \"" + QString::number(workspaceId) + "\""
                                             : "window = \"address:" + address + "\"";
        hyprctl({"dispatch", "hl.dsp.focus({ " + target + " })"}, [this](bool ok, const QByteArray &output) {
            setBusy(false);
            if (ok && output.trimmed() == "ok")
                emit switched();
            else
                setError(tr("Couldn't switch to that space or frame; it may have just closed. Pick it again from the list."));
        });
    };

    setBusy(true);
    setError({});
    // In Station mode, switch every managed monitor together (via Station IPC or native batch fallback).
    if (m_stationMode == "station" && station > 0) {
        if (address.isEmpty()) {
            switchStation(station, [this, focusTarget](bool ok) {
                if (ok) {
                    setBusy(false);
                    emit switched();
                } else {
                    focusTarget();
                }
            });
            return;
        }
        const int activeStation = stationForWorkspace(m_activeWorkspace);
        if (activeStation > 0 && station != activeStation) {
            switchStation(station, [focusTarget](bool) { focusTarget(); });
            return;
        }
    }
    focusTarget();
}

void Backend::focusWorkspace(int id) {
    if (m_busy || id <= 0)
        return;
    const int station = stationForWorkspace(id);
    const auto focusTarget = [this, id] {
        QString dispatchExpr;
        if (!m_stationActive && !m_omarchyBlocks.isEmpty()) {
            const int block = (id - 1) / 10;
            const int slot = (id - 1) % 10 + 1;
            for (auto it = m_omarchyBlocks.cbegin(); it != m_omarchyBlocks.cend(); ++it) {
                if (it.value() == block && isValidConnector(it.key())) {
                    dispatchExpr = QStringLiteral("o.workspaces.focus(%1, %2)").arg(slot).arg(luaQuote(it.key()));
                    break;
                }
            }
        }
        if (dispatchExpr.isEmpty())
            dispatchExpr = QStringLiteral("hl.dsp.focus({ workspace = \"%1\" })").arg(id);
        hyprctl({"dispatch", dispatchExpr}, [this](bool ok, const QByteArray &output) {
            setBusy(false);
            if (ok && output.trimmed() == "ok")
                emit switched();
            else
                setError(tr("Couldn't switch to that space or frame; it may have just closed. Pick it again from the list."));
        });
    };

    setBusy(true);
    setError({});
    if (m_stationMode == "station" && station > 0) {
        switchStation(station, [this, focusTarget](bool ok) {
            if (ok) {
                setBusy(false);
                emit switched();
            } else {
                focusTarget();
            }
        });
        return;
    }
    focusTarget();
}

bool Backend::writePreference(const QString &name, const QByteArray &data) {
    if (!QDir().mkpath(m_directory))
        return false;
    QSaveFile file(m_directory + '/' + name);
    file.setDirectWriteFallback(false);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}

void Backend::loadSettings() {
    m_enabled = !QFileInfo::exists(m_directory + "/disabled");
    m_desktopStyle = QFileInfo::exists(m_directory + "/stock-tiling") ? QStringLiteral("stock") : QStringLiteral("omagami");
    QFile file(m_directory + "/settings.json");
    if (!file.open(QIODevice::ReadOnly)) {
        const auto rawBlur = readPreference(m_directory + "/blur-strength").trimmed();
        bool ok = false;
        const int parsedBlur = rawBlur.toInt(&ok);
        if (ok)
            m_blurStrength = std::clamp(parsedBlur, 0, 100);
        return;
    }
    const auto obj = QJsonDocument::fromJson(file.read(65536)).object();
    if (obj.isEmpty())
        return;
    if (obj.contains("enabled") && obj.value("enabled").isBool())
        m_enabled = obj.value("enabled").toBool(true) && !QFileInfo::exists(m_directory + "/disabled");
    if (obj.contains("restoreOmagamiBar") && obj.value("restoreOmagamiBar").isBool())
        m_restoreOmagamiBar = obj.value("restoreOmagamiBar").toBool(false);
    if (obj.contains("glass") && obj.value("glass").isBool())
        m_glass = obj.value("glass").toBool(true);
    if (obj.contains("systemBlur") && obj.value("systemBlur").isBool())
        m_systemBlur = obj.value("systemBlur").toBool(false);
    if (obj.contains("glassTerminals") && obj.value("glassTerminals").isBool())
        m_glassTerminals = obj.value("glassTerminals").toBool(true);
    if (obj.contains("glassWindowToggle") && obj.value("glassWindowToggle").isBool())
        m_glassWindowToggle = obj.value("glassWindowToggle").toBool(true);
    m_glassApps.clear();
    if (obj.contains("glassApps") && obj.value("glassApps").isArray()) {
        for (const auto &v : obj.value("glassApps").toArray()) {
            const QString appId = v.toString().trimmed();
            if (appId.isEmpty() || appId == QLatin1String("@terminals")
                || appId == QLatin1String("omagami") || appId == QLatin1String("omagami-snap-popup"))
                continue;
            if (!m_glassApps.contains(appId))
                m_glassApps.append(appId);
        }
    }
    if (obj.contains("glassOpacity") && obj.value("glassOpacity").isDouble())
        m_glassOpacity = std::clamp(obj.value("glassOpacity").toInt(78), 15, 100);
    if (obj.contains("blurStrength") && obj.value("blurStrength").isDouble())
        m_blurStrength = std::clamp(obj.value("blurStrength").toInt(50), 0, 100);
    else {
        const auto rawBlur = readPreference(m_directory + "/blur-strength").trimmed();
        bool ok = false;
        const int parsedBlur = rawBlur.toInt(&ok);
        if (ok)
            m_blurStrength = std::clamp(parsedBlur, 0, 100);
    }
    if (obj.contains("accentTint") && obj.value("accentTint").isDouble())
        m_accentTint = std::clamp(obj.value("accentTint").toInt(15), 0, 50);
    if (obj.contains("blurVibrancy") && obj.value("blurVibrancy").isDouble())
        m_blurVibrancy = std::clamp(obj.value("blurVibrancy").toInt(35), 0, 100);
    if (obj.contains("blurBrightness") && obj.value("blurBrightness").isDouble())
        m_blurBrightness = std::clamp(obj.value("blurBrightness").toInt(85), 40, 140);
    if (obj.contains("blurNoise") && obj.value("blurNoise").isDouble())
        m_blurNoise = std::clamp(obj.value("blurNoise").toInt(1), 0, 10);
    if (obj.contains("cornerStrength") && obj.value("cornerStrength").isDouble()) {
        const int v = obj.value("cornerStrength").toInt(-1);
        m_cornerStrength = v < 0 ? -1 : std::clamp(v, 0, 24);
    }
    if (obj.contains("borderStrength") && obj.value("borderStrength").isDouble()) {
        const int v = obj.value("borderStrength").toInt(-1);
        m_borderStrength = v < 0 ? -1 : std::clamp(v, 0, 8);
    }
    const auto size = obj.value("windowSize").toString();
    if (size == "compact" || size == "standard" || size == "spacious")
        m_windowSize = size;
    m_hiddenThemes.clear();
    for (const auto &v : obj.value("hiddenThemes").toArray()) {
        const QString slug = v.toString();
        if (isValidThemeSlug(slug) && !m_hiddenThemes.contains(slug))
            m_hiddenThemes.append(slug);
    }
    const auto gallery = obj.value("galleryView").toString();
    if (gallery == "large" || gallery == "medium" || gallery == "small")
        m_galleryView = gallery;
    const auto motion = obj.value("motion").toString();
    if (motion == "full" || motion == "reduced" || motion == "off")
        m_motion = motion;
    else if (obj.contains("animations") && obj.value("animations").isBool())
        m_motion = obj.value("animations").toBool(true) ? QStringLiteral("full") : QStringLiteral("off");
    if (obj.contains("showWorkspacesInSearch") && obj.value("showWorkspacesInSearch").isBool())
        m_showWorkspacesInSearch = obj.value("showWorkspacesInSearch").toBool(true);
    if (obj.contains("showAppSubtitle") && obj.value("showAppSubtitle").isBool())
        m_showAppSubtitle = obj.value("showAppSubtitle").toBool(true);
    if (obj.contains("showFooterHints") && obj.value("showFooterHints").isBool())
        m_showFooterHints = obj.value("showFooterHints").toBool(true);
    const auto sort = obj.value("sortOrder").toString();
    if (sort == "recent" || sort == "workspace" || sort == "title")
        m_sortOrder = sort;
    if (obj.contains("autoArrangeCompanions") && obj.value("autoArrangeCompanions").isBool())
        m_autoArrangeCompanions = obj.value("autoArrangeCompanions").toBool(true);
    if (obj.contains("edgeTileOnDrag") && obj.value("edgeTileOnDrag").isBool())
        m_edgeTileOnDrag = obj.value("edgeTileOnDrag").toBool(true);
    if (obj.contains("themeAnimationMode") && obj.value("themeAnimationMode").isString())
        m_themeAnimationMode = normalizeThemeAnimationMode(obj.value("themeAnimationMode").toString());
}

bool Backend::saveSettings() {
    QJsonArray glassAppsJson;
    for (const auto &appId : m_glassApps)
        glassAppsJson.append(appId);
    QJsonObject obj{
        {"enabled", m_enabled},
        {"restoreOmagamiBar", m_restoreOmagamiBar},
        {"glass", m_glass},
        {"systemBlur", m_systemBlur},
        {"glassTerminals", m_glassTerminals},
        {"glassWindowToggle", m_glassWindowToggle},
        {"glassApps", glassAppsJson},
        {"glassOpacity", m_glassOpacity},
        {"blurStrength", m_blurStrength},
        {"accentTint", m_accentTint},
        {"blurVibrancy", m_blurVibrancy},
        {"blurBrightness", m_blurBrightness},
        {"blurNoise", m_blurNoise},
        {"cornerStrength", m_cornerStrength},
        {"borderStrength", m_borderStrength},
        {"windowSize", m_windowSize},
        {"galleryView", m_galleryView},
        {"hiddenThemes", QJsonArray::fromStringList(m_hiddenThemes)},
        {"motion", m_motion},
        {"animations", animations()},
        {"showWorkspacesInSearch", m_showWorkspacesInSearch},
        {"showAppSubtitle", m_showAppSubtitle},
        {"showFooterHints", m_showFooterHints},
        {"sortOrder", m_sortOrder},
        {"autoArrangeCompanions", m_autoArrangeCompanions},
        {"edgeTileOnDrag", m_edgeTileOnDrag},
        {"themeAnimationMode", m_themeAnimationMode},
    };
    const QByteArray payload = QJsonDocument(obj).toJson(QJsonDocument::Indented);
    if (!QDir().mkpath(m_directory)) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        return false;
    }
    // Write in-place so Quickshell's WatchedFile / FileView keeps watching the same inode.
    QFile file(m_directory + "/settings.json");
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate) || file.write(payload) != payload.size()) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        return false;
    }
    file.flush();
    file.close();
    return true;
}

void Backend::clearError() {
    setError({});
}

void Backend::saveShortcut(const QString &text) {
    if (m_busy)
        return;
    const auto shortcut = normalizeShortcut(text);
    setError({});
    if (shortcut.isEmpty()) {
        setError(tr("Press or type a modifier plus a key, for example Super+Tab or Ctrl+Alt+J."));
        return;
    }
    if (shortcut == m_shortcut)
        return;
    if (!m_searchShortcut.isEmpty() && shortcut == m_searchShortcut) {
        setError(tr("Quick Search already uses this shortcut. Pick a different one, or change Quick Search's first."));
        return;
    }
    if (!m_spotlightShortcut.isEmpty() && shortcut == m_spotlightShortcut) {
        setError(tr("Spotlight already uses this shortcut. Pick a different one, or change Spotlight's first."));
        return;
    }

    setBusy(true);
    hyprctl({"-j", "binds"}, [this, shortcut](bool ok, const QByteArray &output) {
        const auto binds = QJsonDocument::fromJson(output);
        if (!ok || !binds.isArray()) {
            setBusy(false);
            setError(tr("Couldn't read your Hyprland shortcuts, so this one wasn't saved. Make sure Hyprland is running and try again."));
            return;
        }
        const auto parts = shortcut.split('+');
        int mask = 0;
        for (qsizetype i = 0; i < modifiers.size(); ++i)
            if (parts.contains(modifiers[i]))
                mask |= modifierMasks[i];

        for (const auto &value : binds.array()) {
            const auto bind = value.toObject();
            const auto description = bind.value("description").toString();
            const auto bindKey = normalizeKeyToken(bind.value("key").toString());
            if (bind.value("modmask").toInt() != mask || !bind.value("submap").toString().isEmpty()
                || bindKey != parts.last())
                continue;
            if (description == "Omagami" || (shortcut == defaultShortcut && description == "Next workspace"))
                continue;
            setBusy(false);
            setError(tr("Another Hyprland binding already uses that shortcut. Pick a different one, or remove the other binding first."));
            return;
        }

        if (!writePreference("shortcut", shortcut.toLatin1() + '\n')) {
            setBusy(false);
            setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
            return;
        }

        hyprctl({"reload"}, [this, shortcut](bool ok, const QByteArray &output) {
            if (ok && output.trimmed() == "ok") {
                m_shortcut = shortcut;
                emit shortcutChanged();
                setBusy(false);
                return;
            }
            writePreference("shortcut", m_shortcut.toLatin1() + '\n');
            hyprctl({"reload"}, [this](bool, const QByteArray &) {
                setBusy(false);
                setError(tr("Hyprland didn't take the new shortcut. Run `hyprctl reload`, or pick the shortcut again."));
            });
        });
    });
}

void Backend::saveSearchShortcut(const QString &text) {
    saveExtraShortcut(text, &Backend::m_searchShortcut, QStringLiteral("search-shortcut"),
                      QStringLiteral("Omagami Search"), &Backend::searchShortcutChanged,
                      m_spotlightShortcut, tr("Spotlight"));
}

void Backend::saveSpotlightShortcut(const QString &text) {
    saveExtraShortcut(text, &Backend::m_spotlightShortcut, QStringLiteral("spotlight-shortcut"),
                      QStringLiteral("Omagami Spotlight"), &Backend::spotlightShortcutChanged,
                      m_searchShortcut, tr("Quick Search"));
}

// The optional shortcuts beside the frame switcher's (Quick Search and
// Spotlight): saved to their own preference file and bound by hyprland.lua.
// An empty file means "none".
void Backend::saveExtraShortcut(const QString &text, QString Backend::*member, const QString &file,
                                const QString &bindDescription, void (Backend::*changed)(),
                                const QString &otherExtra, const QString &otherName) {
    if (m_busy)
        return;
    const auto trimmed = text.trimmed();
    setError({});
    if (trimmed.isEmpty()) {
        if ((this->*member).isEmpty())
            return;
        const auto previous = (this->*member);
        if (!writePreference(file, QByteArray{})) {
            setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
            return;
        }
        setBusy(true);
        hyprctl({"reload"}, [this, previous, member, file, changed](bool ok, const QByteArray &output) {
            if (ok && output.trimmed() == "ok") {
                (this->*member).clear();
                emit (this->*changed)();
                setBusy(false);
                return;
            }
            writePreference(file, previous.toLatin1() + '\n');
            hyprctl({"reload"}, [this](bool, const QByteArray &) {
                setBusy(false);
                setError(tr("Hyprland didn't take the new shortcut. Run `hyprctl reload`, or pick the shortcut again."));
            });
        });
        return;
    }

    const auto shortcut = normalizeShortcut(trimmed);
    if (shortcut.isEmpty()) {
        setError(tr("Press or type a modifier plus a key, for example Super+Tab or Ctrl+Alt+J."));
        return;
    }
    if (shortcut == (this->*member))
        return;
    if (!otherExtra.isEmpty() && shortcut == otherExtra) {
        setError(tr("%1 already uses this shortcut. Pick a different one, or change %1's first.").arg(otherName));
        return;
    }
    if (shortcut == m_shortcut) {
        setError(tr("The Frame Switcher already uses this shortcut. Pick a different one, or change the Frame Switcher's first."));
        return;
    }

    setBusy(true);
    hyprctl({"-j", "binds"}, [this, shortcut, member, file, bindDescription, changed](bool ok, const QByteArray &output) {
        const auto binds = QJsonDocument::fromJson(output);
        if (!ok || !binds.isArray()) {
            setBusy(false);
            setError(tr("Couldn't read your Hyprland shortcuts, so this one wasn't saved. Make sure Hyprland is running and try again."));
            return;
        }
        const auto parts = shortcut.split('+');
        int mask = 0;
        for (qsizetype i = 0; i < modifiers.size(); ++i)
            if (parts.contains(modifiers[i]))
                mask |= modifierMasks[i];

        for (const auto &value : binds.array()) {
            const auto bind = value.toObject();
            const auto description = bind.value("description").toString();
            const auto bindKey = normalizeKeyToken(bind.value("key").toString());
            if (bind.value("modmask").toInt() != mask || !bind.value("submap").toString().isEmpty()
                || bindKey != parts.last())
                continue;
            if (description == bindDescription)
                continue;
            setBusy(false);
            setError(tr("Another Hyprland binding already uses that shortcut. Pick a different one, or remove the other binding first."));
            return;
        }

        const auto previous = (this->*member);
        if (!writePreference(file, shortcut.toLatin1() + '\n')) {
            setBusy(false);
            setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
            return;
        }

        hyprctl({"reload"}, [this, shortcut, previous, member, file, changed](bool ok, const QByteArray &output) {
            if (ok && output.trimmed() == "ok") {
                (this->*member) = shortcut;
                emit (this->*changed)();
                setBusy(false);
                return;
            }
            writePreference(file, previous.isEmpty() ? QByteArray{} : previous.toLatin1() + '\n');
            hyprctl({"reload"}, [this](bool, const QByteArray &) {
                setBusy(false);
                setError(tr("Hyprland didn't take the new shortcut. Run `hyprctl reload`, or pick the shortcut again."));
            });
        });
    });
}

// Spotlight's prefixes, in spotlight.json beside the other preferences. The
// shell plugin watches the file, so a change shows the next time you type.
namespace {
const QStringList &spotlightSources() {
    static const QStringList sources = {QStringLiteral("commands"), QStringLiteral("files"),
                                        QStringLiteral("calc"), QStringLiteral("emoji")};
    return sources;
}
QVariantMap defaultSpotlightPrefixes() {
    return {{QStringLiteral("commands"), QStringLiteral(">")}, {QStringLiteral("files"), QStringLiteral("@")},
            {QStringLiteral("calc"), QStringLiteral("=")}, {QStringLiteral("emoji"), QStringLiteral(":")}};
}
}

void Backend::loadSpotlightPrefixes() {
    QVariantMap prefixes = defaultSpotlightPrefixes();
    QFile file(m_directory + "/spotlight.json");
    if (file.open(QIODevice::ReadOnly)) {
        const auto saved = QJsonDocument::fromJson(file.read(65536)).object().value("prefixes").toObject();
        for (const auto &source : spotlightSources())
            if (saved.contains(source) && saved.value(source).isString())
                prefixes[source] = saved.value(source).toString();
    }
    if (prefixes != m_spotlightPrefixes) {
        m_spotlightPrefixes = prefixes;
        emit spotlightPrefixesChanged();
    }
}

bool Backend::setSpotlightPrefix(const QString &source, const QString &prefix) {
    if (!spotlightSources().contains(source))
        return false;
    const auto value = prefix.trimmed();
    setError({});
    if (value.size() > 3) {
        setError(tr("A Spotlight prefix is one to three characters, like @ or >."));
        return false;
    }
    for (const auto &other : spotlightSources()) {
        if (other != source && !value.isEmpty() && m_spotlightPrefixes.value(other).toString() == value) {
            setError(tr("Another Spotlight search already starts with %1. Pick a different prefix.").arg(value));
            return false;
        }
    }
    if (m_spotlightPrefixes.value(source).toString() == value)
        return true;
    QVariantMap next = m_spotlightPrefixes;
    next[source] = value;
    QJsonObject prefixes;
    for (auto it = next.cbegin(); it != next.cend(); ++it)
        prefixes.insert(it.key(), it.value().toString());
    QJsonObject root;
    QFile current(m_directory + "/spotlight.json");
    if (current.open(QIODevice::ReadOnly))
        root = QJsonDocument::fromJson(current.read(65536)).object();
    root.insert(QStringLiteral("prefixes"), prefixes);
    if (!writePreference(QStringLiteral("spotlight.json"), QJsonDocument(root).toJson(QJsonDocument::Indented))) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        return false;
    }
    m_spotlightPrefixes = next;
    emit spotlightPrefixesChanged();
    return true;
}

void Backend::resetSpotlightPrefixes() {
    QFile::remove(m_directory + "/spotlight.json");
    loadSpotlightPrefixes();
}

void Backend::openSpotlight() {
    QProcess::startDetached(QStringLiteral("omarchy-shell"),
                            {QStringLiteral("shell"), QStringLiteral("summon"), QStringLiteral("omagami.spotlight"), QStringLiteral("{}")});
}

void Backend::scheduleGlassApply() {
    if (!m_enabled)
        return;
    m_glassApplyTimer.start();
}

namespace {
const QList<QPair<QString, QString>> &legacyPluginIds() {
    static const QList<QPair<QString, QString>> ids = {
        {QStringLiteral("luke.omagami-widget"), QStringLiteral("omagami.widget")},
        {QStringLiteral("luke.omagami"), QStringLiteral("omagami.bar")},
    };
    return ids;
}

QString manifestIdIn(const QString &dir) {
    QFile file(dir + QStringLiteral("/manifest.json"));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(file.read(1 << 16)).object().value(QStringLiteral("id")).toString();
}

QJsonValue renameIds(const QJsonValue &value, const QHash<QString, QString> &map, bool *changed) {
    if (value.isString()) {
        const auto it = map.constFind(value.toString());
        if (it == map.constEnd())
            return value;
        *changed = true;
        return *it;
    }
    if (value.isArray()) {
        QJsonArray out;
        for (const QJsonValue &item : value.toArray())
            out.append(renameIds(item, map, changed));
        return out;
    }
    if (value.isObject()) {
        const QJsonObject in = value.toObject();
        QJsonObject out;
        for (auto it = in.constBegin(); it != in.constEnd(); ++it) {
            QString key = it.key();
            const auto renamed = map.constFind(key);
            if (renamed != map.constEnd() && !in.contains(*renamed)) {
                key = *renamed;
                *changed = true;
            }
            out.insert(key, renameIds(it.value(), map, changed));
        }
        return out;
    }
    return value;
}
} // namespace

bool Backend::migrateLegacyPluginIds() {
    if (m_pluginsDir.isEmpty())
        return false;
    // Which new ids are installed, and whether the old folders now hold them.
    QHash<QString, QString> map;
    QDir plugins(m_pluginsDir);
    const QStringList folders = plugins.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const auto &[oldId, newId] : legacyPluginIds()) {
        bool installed = false;
        for (const QString &folder : folders) {
            if (manifestIdIn(m_pluginsDir + QLatin1Char('/') + folder) == newId) {
                installed = true;
                break;
            }
        }
        if (!installed)
            continue;
        map.insert(oldId, newId);
        // `omarchy plugin update` keeps the old folder name; give it the new one.
        const QString oldDir = m_pluginsDir + QLatin1Char('/') + oldId;
        const QString newDir = m_pluginsDir + QLatin1Char('/') + newId;
        if (manifestIdIn(oldDir) == newId && !QFileInfo::exists(newDir))
            plugins.rename(oldId, newId);
    }
    if (map.isEmpty())
        return false;
    bool parseError = false;
    const QJsonObject config = readShellConfig(&parseError);
    if (parseError || config.isEmpty())
        return false;
    bool changed = false;
    const QJsonObject migrated = renameIds(config, map, &changed).toObject();
    return changed && writeShellConfig(migrated);
}

namespace {
// The Island keeps a widget layout of its own. Going in, the bar's layout is
// put aside and the island's brought in (or a starting one); coming out, the
// other way round. Everything that arranges bar.layout then works on
// whichever is showing.
// A first Island starts with the essentials, plus the system tray, and
// carries every other widget from the bar into the tray's drawer, so no
// plugin is lost (or switched off by the shell) on the way in.
QJsonObject defaultIslandLayout(const QJsonObject &barLayout) {
    auto list = [](std::initializer_list<const char *> ids) {
        QJsonArray a;
        for (const char *id : ids)
            a.append(QJsonObject{{"id", QString::fromLatin1(id)}});
        return a;
    };
    // Shown on the Island already, or stood in for: the Prism mark opens the
    // menu, the clock opens the weather.
    static const QSet<QString> covered = {
        QStringLiteral("omagami.bar"), QStringLiteral("omagami.widget"),
        QStringLiteral("omarchy.workspaces"), QStringLiteral("omarchy.clock"),
        QStringLiteral("omarchy.weather"), QStringLiteral("omarchy.menu"),
        QStringLiteral("omarchy.tray"), QStringLiteral("omarchy.audio"),
        QStringLiteral("omarchy.network"), QStringLiteral("omarchy.power"),
    };
    QJsonArray drawer;
    QSet<QString> carried;
    for (const char *section : {"left", "centerBegin", "center", "centerEnd", "right", "tray"}) {
        for (const auto &entry : barLayout.value(QString::fromLatin1(section)).toArray()) {
            QString id = entry.isString() ? entry.toString() : entry.toObject().value(QStringLiteral("id")).toString();
            if (!id.contains(QLatin1Char('.')))
                id.prepend(QStringLiteral("omarchy."));
            if (id.isEmpty() || covered.contains(id) || id.endsWith(QStringLiteral(".menu")) || carried.contains(id))
                continue;
            carried.insert(id);
            drawer.append(entry);
        }
    }
    return QJsonObject{
        {"left", list({"omagami.bar", "omarchy.workspaces"})},
        {"centerBegin", QJsonArray()},
        {"center", list({"omarchy.clock"})},
        {"centerEnd", QJsonArray()},
        {"right", list({"omarchy.tray", "omarchy.audio", "omarchy.network", "omarchy.power"})},
        {"tray", drawer},
    };
}

void enterIslandLayout(QJsonObject &bar) {
    if (bar.value("variant").toString() == QStringLiteral("island"))
        return;
    bar.insert("barLayout", bar.value("layout"));
    const QJsonObject island = bar.value("islandLayout").toObject();
    bar.insert("layout", island.isEmpty() ? defaultIslandLayout(bar.value("barLayout").toObject()) : island);
    bar.remove("islandLayout");
    bar.insert("variant", QStringLiteral("island"));
}

void leaveIslandLayout(QJsonObject &bar) {
    if (bar.value("variant").toString() != QStringLiteral("island"))
        return;
    bar.insert("islandLayout", bar.value("layout"));
    if (bar.contains("barLayout"))
        bar.insert("layout", bar.value("barLayout"));
    bar.remove("barLayout");
    bar.remove("variant");
}
}

void Backend::stripOmagamiFromBar() {
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError || config.isEmpty())
        return;
    QJsonObject bar = config.value(QStringLiteral("bar")).toObject();
    if (bar.isEmpty())
        return;
    leaveIslandLayout(bar);
    keepIslandPluginsEnabled(config, bar, false);
    const QString omagamiId = QString::fromLatin1(omagamiBarId);
    const QString omagamiTrayId = QStringLiteral("omagami.widget");
    if (bar.value(QStringLiteral("id")).toString() == omagamiId)
        bar.insert(QStringLiteral("id"), QStringLiteral("omarchy.bar"));
    QJsonObject layout = bar.value(QStringLiteral("layout")).toObject();
    if (!layout.isEmpty()) {
        const QStringList sections = {
            QStringLiteral("left"),
            QStringLiteral("centerBegin"),
            QStringLiteral("center"),
            QStringLiteral("centerEnd"),
            QStringLiteral("right"),
            QStringLiteral("tray")
        };
        for (const QString &section : sections) {
            if (!layout.contains(section))
                continue;
            const QJsonArray src = layout.value(section).toArray();
            QJsonArray dst;
            for (const auto &item : src) {
                const QString id = item.isString()
                    ? item.toString()
                    : item.toObject().value(QStringLiteral("id")).toString();
                if (id == omagamiId || id == omagamiTrayId)
                    continue;
                dst.append(item);
            }
            layout.insert(section, dst);
        }
        bar.insert(QStringLiteral("layout"), layout);
    }
    config.insert(QStringLiteral("bar"), bar);
    writeShellConfig(config);
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

void Backend::setEnabled(bool enabled) {
    applyEnabledState(enabled, false);
}

void Backend::setEnabledNow(bool enabled) {
    applyEnabledState(enabled, true);
}

void Backend::applyEnabledState(bool enabled, bool synchronous) {
    if (m_enabled == enabled && QFileInfo::exists(m_directory + "/disabled") == !enabled)
        return;
    setError({});
    const QString marker = m_directory + "/disabled";
    if (!enabled) {
        if (!writePreference(QStringLiteral("disabled"), "1\n")) {
            setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
            emit enabledChanged();
            return;
        }
        m_restoreOmagamiBar = (m_activeBarId == QLatin1String(omagamiBarId));
        m_enabled = false;
        saveSettings();
        syncLauncherGlass();
        stripOmagamiFromBar();
        syncBrowserTheme(false);
        if (m_themeAnimationMode != QLatin1String("all"))
            applyIntroToggleFile(false);
        emit enabledChanged();
        emit settingsChanged();
        if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
            return;
        const QString selfBin = QCoreApplication::applicationFilePath();
        const QString omagamiCmd = QFileInfo::exists(selfBin) ? selfBin : QStringLiteral("omagami");
        const QString pluginPath = QDir::homePath() + QStringLiteral("/.local/share/omagami/omagami-hyprland.so");
        if (m_themeAnimationMode != QLatin1String("all"))
            QProcess::startDetached(QStringLiteral("owe"), {QStringLiteral("resume")});
        QProcess::startDetached(QStringLiteral("pkill"), {QStringLiteral("-f"), QStringLiteral("omagami --snap-")});
        if (synchronous) {
            QProcess::execute(omagamiCmd, {QStringLiteral("--hud-quit")});
            if (QFileInfo::exists(pluginPath))
                QProcess::execute(QStringLiteral("hyprctl"), {QStringLiteral("plugin"), QStringLiteral("unload"), pluginPath});
            QProcess::execute(QStringLiteral("hyprctl"), {QStringLiteral("reload")});
        } else {
            QProcess::startDetached(omagamiCmd, {QStringLiteral("--hud-quit")});
            auto reloadAfter = [this] {
                hyprctl({QStringLiteral("reload")}, [](bool, const QByteArray &) {});
            };
            if (QFileInfo::exists(pluginPath)) {
                hyprctl({QStringLiteral("plugin"), QStringLiteral("unload"), pluginPath},
                        [reloadAfter](bool, const QByteArray &) { reloadAfter(); });
            } else {
                reloadAfter();
            }
        }
        return;
    }

    QFile::remove(marker);
    m_enabled = true;
    const bool restoreBar = m_restoreOmagamiBar;
    m_restoreOmagamiBar = false;
    saveSettings();
    syncLauncherGlass();
    syncBrowserTheme(true);
    if (m_themeAnimationMode != QLatin1String("all"))
        applyThemeAnimationPolicy(false);
    if (restoreBar)
        activateOmagamiBar();
    else if (QFileInfo::exists(m_shellConfig))
        activateDefaultBar();
    emit enabledChanged();
    emit settingsChanged();
    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;
    if (synchronous) {
        QProcess::execute(QStringLiteral("hyprctl"), {QStringLiteral("reload")});
    } else {
        hyprctl({QStringLiteral("reload")}, [](bool, const QByteArray &) {});
    }
}

void Backend::syncBrowserTheme(bool on) {
    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;
    const QString script = QDir::homePath()
        + QStringLiteral("/.local/share/omagami/browser-theme/omagami-browser-theme-sync");
    if (!QFileInfo(script).isExecutable())
        return;
    QProcess::startDetached(script, on ? QStringList{} : QStringList{QStringLiteral("--off")});
}

bool Backend::removeOmagami() {
    if (m_enabled) {
        setError(tr("Turn on Kill Omagami first, then you can remove it."));
        return false;
    }
    setError({});

    const QString home = m_isolatedTest ? m_directory : QDir::homePath();
    const QString configRoot = m_isolatedTest
        ? (m_directory + QStringLiteral("/.config"))
        : QStandardPaths::writableLocation(QStandardPaths::ConfigLocation);
    const QString localShare = home + QStringLiteral("/.local/share");
    const QString localBin = home + QStringLiteral("/.local/bin");
    const QString cacheDir = home + QStringLiteral("/.cache/omagami");
    const QString omagamiConfigDir = m_isolatedTest
        ? (configRoot + QStringLiteral("/omagami"))
        : m_directory;

    const bool liveDesktop = !m_isolatedTest && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT");
    if (liveDesktop) {
        const QString selfBin = QCoreApplication::applicationFilePath();
        const QString omagamiCmd = QFileInfo::exists(selfBin) ? selfBin : QStringLiteral("omagami");
        const QString pluginPath = localShare + QStringLiteral("/omagami/omagami-hyprland.so");
        QProcess::execute(omagamiCmd, {QStringLiteral("--hud-quit")});
        QProcess::startDetached(QStringLiteral("pkill"), {QStringLiteral("-f"), QStringLiteral("omagami --snap-")});
        if (QFileInfo::exists(pluginPath))
            QProcess::execute(QStringLiteral("hyprctl"), {QStringLiteral("plugin"), QStringLiteral("unload"), pluginPath});
    }

    // Ensure shell glass, bar, and theme animation overrides are cleanly stripped.
    syncLauncherGlass();
    stripOmagamiFromBar();
    applyIntroToggleFile(false);

    // The dock and Spotlight are switched off through Omarchy before their files
    // go: that brings Omarchy's own dock back, which the Omagami dock replaced.
    if (liveDesktop) {
        for (const auto &id : {QStringLiteral("omagami.dock"), QStringLiteral("omagami.spotlight")})
            QProcess::execute(QStringLiteral("omarchy"), {QStringLiteral("plugin"), QStringLiteral("disable"), id});
    }
    QFile::remove(home + QStringLiteral("/.local/state/omagami/dock-offered"));
    // Wallpaper colours off, and the theme before them back; Matugen itself
    // stays, as removing it would ask for a password here.
    if (liveDesktop && QFileInfo(m_wallColorsScript).isExecutable())
        QProcess::execute(m_wallColorsScript, {QStringLiteral("set"), QStringLiteral("off"), QStringLiteral("--keep-matugen")});
    QFile::remove(home + QStringLiteral("/.local/state/omagami/wallpaper-colors.toml"));
    QFile::remove(home + QStringLiteral("/.local/state/omagami/wallpaper-colors.mode"));
    QDir(home + QStringLiteral("/.local/state/omagami/wallpaper-colors")).removeRecursively();
    // Stock tiling's marker and the Omagami layouts it kept aside: without
    // Omagami, the workspaces stay as they are now.
    QFile::remove(m_directory + QStringLiteral("/stock-tiling"));
    QDir(home + QStringLiteral("/.local/state/omagami/desktop-layouts")).removeRecursively();

    // Remove the Omagami dofile line from ~/.config/hypr/bindings.lua without disturbing user bindings.
    const QString bindingsPath = configRoot + QStringLiteral("/hypr/bindings.lua");
    QFile bindingsFile(bindingsPath);
    if (bindingsFile.open(QIODevice::ReadOnly)) {
        const QString original = QString::fromUtf8(bindingsFile.readAll());
        bindingsFile.close();
        const QStringList lines = original.split('\n');
        QStringList kept;
        kept.reserve(lines.size());
        bool changed = false;
        for (const QString &line : lines) {
            if (line.contains(QStringLiteral("omagami/hyprland.lua"))) {
                changed = true;
                continue;
            }
            kept.append(line);
        }
        if (changed && bindingsFile.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            bindingsFile.write(kept.join('\n').toUtf8());
            bindingsFile.flush();
            bindingsFile.close();
        }
    }

    // Put back the user's screensaver text if the Prism theme's OMAGAMI art is still in place.
    {
        const QString saverState = home + QStringLiteral("/.local/state/omagami/screensaver");
        const QString branding = configRoot + QStringLiteral("/omarchy/branding/screensaver.txt");
        const QString backup = saverState + QStringLiteral("/backup.txt");
        const bool hadNone = QFileInfo::exists(saverState + QStringLiteral("/backup.none"));
        if (QFileInfo::exists(backup) || hadNone) {
            QFile applied(saverState + QStringLiteral("/applied.txt"));
            QFile current(branding);
            const bool untouched = !current.exists()
                || (applied.open(QIODevice::ReadOnly) && current.open(QIODevice::ReadOnly)
                    && applied.readAll() == current.readAll());
            applied.close();
            current.close();
            if (untouched) {
                QFile::remove(branding);
                if (!hadNone)
                    QFile::copy(backup, branding);
            }
        }
        QDir(saverState).removeRecursively();
    }

    const QStringList filesToRemove = {
        configRoot + QStringLiteral("/omarchy/hooks/theme-set.d/20-omagami-sync"),
        configRoot + QStringLiteral("/omarchy/hooks/post-boot.d/20-omagami-sync"),
        configRoot + QStringLiteral("/omarchy/icons/arcade/omagami.svg.tpl"),
        configRoot + QStringLiteral("/omarchy/icons/papercraft/omagami.svg.tpl"),
        localShare + QStringLiteral("/icons/hicolor/scalable/apps/omagami.svg"),
        localShare + QStringLiteral("/applications/omagami.desktop"),
        localBin + QStringLiteral("/omagami"),
    };
    for (const QString &path : filesToRemove)
        QFile::remove(path);

    const QStringList dirsToRemove = {
        configRoot + QStringLiteral("/omarchy/plugins/omagami.bar"),
        configRoot + QStringLiteral("/omarchy/plugins/omagami.widget"),
        configRoot + QStringLiteral("/omarchy/plugins/omagami.spotlight"),
        configRoot + QStringLiteral("/omarchy/plugins/omagami.dock"),
        configRoot + QStringLiteral("/omarchy/plugins/luke.omagami"),
        configRoot + QStringLiteral("/omarchy/plugins/luke.omagami-widget"),
        localShare + QStringLiteral("/omagami"),
        localShare + QStringLiteral("/licenses/omagami"),
        cacheDir,
        omagamiConfigDir,
    };
    for (const QString &dirPath : dirsToRemove) {
        QDir dir(dirPath);
        if (dir.exists())
            dir.removeRecursively();
    }

    if (liveDesktop) {
        QProcess::execute(QStringLiteral("hyprctl"), {QStringLiteral("reload")});
        QProcess::startDetached(QStringLiteral("update-desktop-database"), {localShare + QStringLiteral("/applications")});
        QCoreApplication::quit();
    }
    return true;
}

void Backend::syncLauncherGlass() {
    if (m_shellToml.isEmpty())
        return;

    QString existing;
    QFile current(m_shellToml);
    if (current.open(QIODevice::ReadOnly))
        existing = QString::fromUtf8(current.read(65536));

    static const QRegularExpression blockRx(
        QStringLiteral(R"(\n?# >>> omagami-blur >>>[\s\S]*?# <<< omagami-blur <<<\n?)"));
    QString preserved = existing;
    preserved.remove(blockRx);
    preserved = preserved.trimmed();

    QString combined;
    if (!m_enabled || !m_glass) {
        // Turning frosted glass (or Omagami globally) off restores Omarchy's native scrim, opacity, and theme surfaces.
        combined = preserved.isEmpty() ? QString() : (preserved + '\n');
    } else {
        QColor bg(QStringLiteral("#1e1e2e"));
        QColor accent(QStringLiteral("#7aa2f7"));
        QFile colorsFile(m_themeColorsFile);
        if (colorsFile.open(QIODevice::ReadOnly)) {
            static const QRegularExpression kvRx(
                R"(^\s*(background|bg|color0|accent)\s*=\s*["']?(#?[0-9a-fA-F]{6})["']?)");
            const auto lines = QString::fromUtf8(colorsFile.read(32768)).split('\n');
            bool hasExplicitBg = false;
            for (const auto &line : lines) {
                const auto match = kvRx.match(line);
                if (!match.hasMatch())
                    continue;
                QString hex = match.captured(2);
                if (!hex.startsWith('#'))
                    hex.prepend('#');
                const QColor parsed(hex);
                if (!parsed.isValid())
                    continue;
                const QString key = match.captured(1);
                if (key == QLatin1String("background")) {
                    bg = parsed;
                    hasExplicitBg = true;
                } else if (!hasExplicitBg && (key == QLatin1String("bg") || key == QLatin1String("color0"))) {
                    bg = parsed;
                } else if (key == QLatin1String("accent")) {
                    accent = parsed;
                }
            }
        }

        const double tint = std::clamp(m_accentTint / 100.0, 0.0, 0.5);
        const int r = qRound(bg.red() * (1.0 - tint) + accent.red() * tint);
        const int g = qRound(bg.green() * (1.0 - tint) + accent.green() * tint);
        const int b = qRound(bg.blue() * (1.0 - tint) + accent.blue() * tint);
        const QColor blended(std::clamp(r, 0, 255), std::clamp(g, 0, 255), std::clamp(b, 0, 255));
        const double alpha = std::clamp(m_glassOpacity / 100.0, 0.15, 1.0);

        const QString bgHex = blended.name(QColor::HexRgb);
        const QString alphaStr = QString::number(alpha, 'f', 2);
        const QString block = QStringLiteral(
            "# >>> omagami-blur >>>\n"
            "[launcher]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "scrim-alpha = 0.0\n"
            "\n"
            "[menu]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "scrim-alpha = 0.0\n"
            "\n"
            "[popups]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "\n"
            "[tooltip]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "\n"
            "[notifications]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "\n"
            "[polkit]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "scrim-alpha = 0.0\n"
            "\n"
            "[lock]\n"
            "background = \"%1\"\n"
            "background-alpha = %2\n"
            "# <<< omagami-blur <<<\n")
            .arg(bgHex, alphaStr);

        combined = preserved.isEmpty() ? block : (preserved + "\n\n" + block);
    }

    if (combined != existing) {
        const QString parentDir = QFileInfo(m_shellToml).absolutePath();
        if (QDir().mkpath(parentDir)) {
            // Write in-place so Quickshell's FileView inotify watch stays attached to the same inode.
            QFile out(m_shellToml);
            const QByteArray payload = combined.toUtf8();
            if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                out.write(payload);
                out.flush();
                out.close();
            }
        }
    }
    syncAppGlassFiles();
}

void Backend::syncAppGlassFiles() {
    const bool wantAppBlur = m_enabled && m_glass && m_blurStrength > 0
        && (m_systemBlur || m_glassTerminals || m_glassWindowToggle || !m_glassApps.isEmpty());
    const bool hasGlassCss = m_isolatedTest || QFileInfo::exists(m_omarchyGlassCss);

    // 1. Ghostty: GTK4 only requests compositor blur under CSS backdrop-filter.
    if (!m_themeDir.isEmpty()) {
        const QString ghosttyPath = m_themeDir + "/ghostty.conf";
        if (QFileInfo::exists(ghosttyPath)) {
            QString existing;
            QFile in(ghosttyPath);
            if (in.open(QIODevice::ReadOnly))
                existing = QString::fromUtf8(in.read(65536));
            static const QRegularExpression hashBlockRx(
                QStringLiteral(R"(\n?# >>> omagami-glass >>>[\s\S]*?# <<< omagami-glass <<<\n?)"));
            QString preserved = existing;
            preserved.remove(hashBlockRx);
            preserved = preserved.trimmed();
            QString combined = preserved.isEmpty() ? QString() : (preserved + '\n');
            if (wantAppBlur && hasGlassCss) {
                const QString block = QStringLiteral(
                    "# >>> omagami-glass >>>\n"
                    "gtk-custom-css = %1\n"
                    "# <<< omagami-glass <<<\n").arg(m_omarchyGlassCss);
                combined = preserved.isEmpty() ? block : (preserved + "\n\n" + block);
            }
            if (combined != existing) {
                QFile out(ghosttyPath);
                if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                    out.write(combined.toUtf8());
                    out.flush();
                    out.close();
                    if (!m_isolatedTest)
                        QProcess::startDetached(QStringLiteral("pkill"), {QStringLiteral("-SIGUSR2"), QStringLiteral("-x"), QStringLiteral("ghostty")});
                }
            }
        }

        // 2. Foot: ensure blur=yes under [colors-dark] if theme didn't already declare blur=.
        const QString footPath = m_themeDir + "/foot.ini";
        if (QFileInfo::exists(footPath)) {
            QString existing;
            QFile in(footPath);
            if (in.open(QIODevice::ReadOnly))
                existing = QString::fromUtf8(in.read(65536));
            static const QRegularExpression hashBlockRx(
                QStringLiteral(R"(\n?# >>> omagami-glass >>>[\s\S]*?# <<< omagami-glass <<<\n?)"));
            QString preserved = existing;
            preserved.remove(hashBlockRx);
            static const QRegularExpression blurSettingRx(
                QStringLiteral(R"(^\s*blur\s*=)"), QRegularExpression::MultilineOption);
            QString combined = preserved;
            if (wantAppBlur && !blurSettingRx.match(preserved).hasMatch()) {
                const QString block = QStringLiteral(
                    "# >>> omagami-glass >>>\n"
                    "blur=yes\n"
                    "# <<< omagami-glass <<<\n");
                static const QRegularExpression colorsDarkRx(
                    QStringLiteral(R"(^\[colors-dark\][ \t]*(?:#.*)?$)"), QRegularExpression::MultilineOption);
                const auto m = colorsDarkRx.match(preserved);
                if (m.hasMatch()) {
                    const qsizetype insertAt = m.capturedEnd();
                    combined = preserved.left(insertAt) + '\n' + block.trimmed() + preserved.mid(insertAt);
                } else {
                    const QString trimmed = preserved.trimmed();
                    combined = trimmed.isEmpty()
                        ? (QStringLiteral("[colors-dark]\n") + block)
                        : (trimmed + QStringLiteral("\n\n[colors-dark]\n") + block);
                }
            }
            if (combined != existing) {
                QFile out(footPath);
                if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                    out.write(combined.toUtf8());
                    out.flush();
                    out.close();
                }
            }
        }
    }

    // 3. GTK4 apps (Nautilus, etc.): import Omarchy's backdrop-filter glass.css while app blur is active.
    if (!m_gtk4CssFile.isEmpty()) {
        QString existing;
        QFile in(m_gtk4CssFile);
        const bool existed = in.exists();
        if (existed && in.open(QIODevice::ReadOnly))
            existing = QString::fromUtf8(in.read(65536));
        static const QRegularExpression cssBlockRx(
            QStringLiteral(R"(\n?/\* >>> omagami-glass >>> \*/[\s\S]*?/\* <<< omagami-glass <<< \*/\n?)"));
        QString preserved = existing;
        preserved.remove(cssBlockRx);
        preserved = preserved.trimmed();
        QString combined = preserved.isEmpty() ? QString() : (preserved + '\n');
        if (wantAppBlur && hasGlassCss) {
            const QString block = QStringLiteral(
                "/* >>> omagami-glass >>> */\n"
                "@import url(\"file://%1\");\n"
                "/* <<< omagami-glass <<< */\n").arg(m_omarchyGlassCss);
            combined = preserved.isEmpty() ? block : (preserved + "\n\n" + block);
        }
        if (combined != existing && (existed || !combined.isEmpty())) {
            const QString parentDir = QFileInfo(m_gtk4CssFile).absolutePath();
            if (QDir().mkpath(parentDir)) {
                QFile out(m_gtk4CssFile);
                if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                    out.write(combined.toUtf8());
                    out.flush();
                    out.close();
                }
            }
        }
    }
}

void Backend::rebuildGlassAppEntries() {
    auto prettifyClass = [](const QString &cls) -> QString {
        QString name = cls;
        const qsizetype lastDot = name.lastIndexOf('.');
        if (lastDot >= 0 && lastDot + 1 < name.size())
            name = name.mid(lastDot + 1);
        name.replace('-', ' ');
        name.replace('_', ' ');
        QStringList words = name.split(' ', Qt::SkipEmptyParts);
        for (QString &w : words) {
            if (!w.isEmpty() && w.at(0).isLower())
                w[0] = w.at(0).toUpper();
        }
        return words.isEmpty() ? cls : words.join(' ');
    };

    QStringList openClasses;
    QSet<QString> seenOpen;
    for (const auto &v : m_entries) {
        const auto entry = v.toMap();
        if (entry.value("address").toString().isEmpty())
            continue;
        if (entry.value("terminal").toBool())
            continue;
        const QString cls = entry.value("app").toString().trimmed();
        if (cls.isEmpty() || cls == QLatin1String("omagami") || cls == QLatin1String("omagami-snap-popup"))
            continue;
        if (!seenOpen.contains(cls)) {
            seenOpen.insert(cls);
            openClasses.append(cls);
        }
    }
    std::sort(openClasses.begin(), openClasses.end(), [](const QString &a, const QString &b) {
        return a.compare(b, Qt::CaseInsensitive) < 0;
    });

    QVariantList next;
    for (const auto &cls : openClasses) {
        next.append(QVariantMap{
            {"id", cls},
            {"label", prettifyClass(cls)},
            {"subtitle", cls},
            {"enabled", m_glassApps.contains(cls)},
            {"running", true},
            {"removable", false},
        });
    }

    for (const auto &saved : m_glassApps) {
        if (saved == QLatin1String("@terminals") || seenOpen.contains(saved))
            continue;
        next.append(QVariantMap{
            {"id", saved},
            {"label", prettifyClass(saved)},
            {"subtitle", saved},
            {"enabled", true},
            {"running", false},
            {"removable", true},
        });
    }

    if (m_glassAppEntries != next) {
        m_glassAppEntries = next;
        emit glassAppEntriesChanged();
    }
}

void Backend::clearAppOpaqueInHyprland(const QString &appId) {
    if (m_isolatedTest || appId.isEmpty())
        return;
    QString escaped = appId;
    escaped.replace('\\', QStringLiteral("\\\\"));
    escaped.replace('"', QStringLiteral("\\\""));
    hyprctl({"eval",
             QStringLiteral("if o.omagami_clear_app_opaque then o.omagami_clear_app_opaque(\"%1\") end").arg(escaped)},
            [](bool, const QByteArray &) {});
}

void Backend::scheduleSettingsFlush(bool syncBlurStrength, bool syncLauncher) {
    m_pendingSettingsSave = true;
    m_pendingBlurStrengthSave = m_pendingBlurStrengthSave || syncBlurStrength;
    m_pendingLauncherSync = m_pendingLauncherSync || syncLauncher;
    if (m_isolatedTest) {
        flushPendingSettings();
        return;
    }
    m_settingsFlushTimer.start();
}

void Backend::flushPendingSettings() {
    if (!m_pendingSettingsSave && !m_pendingBlurStrengthSave && !m_pendingLauncherSync)
        return;
    const bool doSettings = m_pendingSettingsSave;
    const bool doBlur = m_pendingBlurStrengthSave;
    const bool doLauncher = m_pendingLauncherSync;
    m_pendingSettingsSave = false;
    m_pendingBlurStrengthSave = false;
    m_pendingLauncherSync = false;
    if (doBlur)
        writePreference("blur-strength", QByteArray::number(m_blurStrength) + '\n');
    if (doSettings)
        saveSettings();
    if (doLauncher)
        syncLauncherGlass();
}

void Backend::applyGlassNow(bool synchronous) {
    if (!m_enabled) {
        syncLauncherGlass();
        return;
    }
    // Seed settings.json & glass on first install so Hyprland and the shell bar
    // immediately pick up frosted glass without needing a manual off/on toggle.
    if (!QFileInfo::exists(m_directory + "/settings.json"))
        saveSettings();
    if (!QFileInfo::exists(m_directory + "/glass"))
        writePreference(QStringLiteral("glass"), m_glass ? "on\n" : "off\n");
    syncLauncherGlass();
    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;
    if (synchronous) {
        QProcess proc;
        proc.start(QStringLiteral("hyprctl"),
                   {QStringLiteral("eval"),
                    QStringLiteral("if o.omagami_apply_glass then o.omagami_apply_glass() end")});
        if (!proc.waitForFinished(2500) && proc.state() != QProcess::NotRunning) {
            proc.kill();
            proc.waitForFinished(1000);
        }
    } else {
        scheduleGlassApply();
    }
}

void Backend::setGlass(bool glass) {
    if (m_glass == glass)
        return;
    if (!writePreference("glass", glass ? "on\n" : "off\n")) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        emit glassChanged();
        return;
    }
    m_glass = glass;
    saveSettings();
    syncLauncherGlass();
    emit glassChanged();
    scheduleGlassApply();
}

void Backend::setSystemBlur(bool enabled) {
    if (m_systemBlur == enabled)
        return;
    m_systemBlur = enabled;
    saveSettings();
    syncLauncherGlass();
    emit settingsChanged();
    if (enabled)
        clearAppOpaqueInHyprland(QStringLiteral("*"));
    scheduleGlassApply();
}

void Backend::setGlassTerminals(bool enabled) {
    if (m_glassTerminals == enabled)
        return;
    m_glassTerminals = enabled;
    saveSettings();
    syncLauncherGlass();
    emit settingsChanged();
    if (enabled)
        clearAppOpaqueInHyprland(QStringLiteral("@terminals"));
    scheduleGlassApply();
}

void Backend::setGlassWindowToggle(bool enabled) {
    if (m_glassWindowToggle == enabled)
        return;
    m_glassWindowToggle = enabled;
    saveSettings();
    syncLauncherGlass();
    emit settingsChanged();
    scheduleGlassApply();
}

void Backend::setAppGlassEnabled(const QString &appId, bool enabled) {
    const QString clean = appId.trimmed();
    if (clean == QLatin1String("@terminals")) {
        setGlassTerminals(enabled);
        return;
    }
    if (clean.isEmpty() || clean == QLatin1String("omagami") || clean == QLatin1String("omagami-snap-popup"))
        return;
    const bool currentlyEnabled = m_glassApps.contains(clean);
    if (currentlyEnabled == enabled)
        return;
    if (enabled)
        m_glassApps.append(clean);
    else
        m_glassApps.removeAll(clean);
    saveSettings();
    syncLauncherGlass();
    rebuildGlassAppEntries();
    emit settingsChanged();
    if (enabled)
        clearAppOpaqueInHyprland(clean);
    scheduleGlassApply();
}

void Backend::addGlassApp(const QString &appClass) {
    QString clean = appClass.trimmed();
    clean.remove('\n');
    clean.remove('\r');
    clean.remove('"');
    if (clean.isEmpty() || clean == QLatin1String("omagami") || clean == QLatin1String("omagami-snap-popup"))
        return;
    setAppGlassEnabled(clean, true);
}

void Backend::removeGlassApp(const QString &appClass) {
    setAppGlassEnabled(appClass, false);
}

void Backend::setGlassOpacity(int opacity) {
    const int clamped = std::clamp(opacity, 15, 100);
    if (m_glassOpacity == clamped)
        return;
    m_glassOpacity = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(false, true);
    scheduleGlassApply();
}

void Backend::setBlurStrength(int strength) {
    const int clamped = std::clamp(strength, 0, 100);
    if (m_blurStrength == clamped)
        return;
    const bool crossedZero = (m_blurStrength == 0) != (clamped == 0);
    m_blurStrength = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(true, crossedZero);
    scheduleGlassApply();
}

void Backend::setAccentTint(int tint) {
    const int clamped = std::clamp(tint, 0, 50);
    if (m_accentTint == clamped)
        return;
    m_accentTint = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(false, true);
    scheduleGlassApply();
}

void Backend::setBlurVibrancy(int vibrancy) {
    const int clamped = std::clamp(vibrancy, 0, 100);
    if (m_blurVibrancy == clamped)
        return;
    m_blurVibrancy = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(false, false);
    scheduleGlassApply();
}

void Backend::setBlurBrightness(int brightness) {
    const int clamped = std::clamp(brightness, 40, 140);
    if (m_blurBrightness == clamped)
        return;
    m_blurBrightness = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(false, false);
    scheduleGlassApply();
}

void Backend::setBlurNoise(int noise) {
    const int clamped = std::clamp(noise, 0, 10);
    if (m_blurNoise == clamped)
        return;
    m_blurNoise = clamped;
    emit settingsChanged();
    scheduleSettingsFlush(false, false);
    scheduleGlassApply();
}

void Backend::setCornerStrength(int strength) {
    const int normalized = strength < 0 ? -1 : std::clamp(strength, 0, 24);
    if (m_cornerStrength == normalized)
        return;
    m_cornerStrength = normalized;
    emit settingsChanged();
    scheduleSettingsFlush(false, false);
    scheduleGlassApply();
}

void Backend::setBorderStrength(int strength) {
    const int normalized = strength < 0 ? -1 : std::clamp(strength, 0, 8);
    if (m_borderStrength == normalized)
        return;
    m_borderStrength = normalized;
    emit settingsChanged();
    scheduleSettingsFlush(false, false);
    scheduleGlassApply();
}

void Backend::setWindowSize(const QString &size) {
    if ((size != "compact" && size != "standard" && size != "spacious") || m_windowSize == size)
        return;
    m_windowSize = size;
    saveSettings();
    emit settingsChanged();
}

void Backend::setGalleryView(const QString &view) {
    if ((view != "large" && view != "medium" && view != "small") || m_galleryView == view)
        return;
    m_galleryView = view;
    saveSettings();
    emit settingsChanged();
}

void Backend::setAnimations(bool animations) {
    setMotion(animations ? QStringLiteral("full") : QStringLiteral("off"));
}

void Backend::setMotion(const QString &motion) {
    if (m_motion == motion || (motion != "full" && motion != "reduced" && motion != "off"))
        return;
    m_motion = motion;
    saveSettings();
    emit settingsChanged();
}

void Backend::setShowWorkspacesInSearch(bool show) {
    if (m_showWorkspacesInSearch == show)
        return;
    m_showWorkspacesInSearch = show;
    saveSettings();
    emit settingsChanged();
    search(m_query);
}

void Backend::setShowAppSubtitle(bool show) {
    if (m_showAppSubtitle == show)
        return;
    m_showAppSubtitle = show;
    saveSettings();
    emit settingsChanged();
}

void Backend::setShowFooterHints(bool show) {
    if (m_showFooterHints == show)
        return;
    m_showFooterHints = show;
    saveSettings();
    emit settingsChanged();
}

void Backend::setSortOrder(const QString &order) {
    if ((order != "recent" && order != "workspace" && order != "title") || m_sortOrder == order)
        return;
    m_sortOrder = order;
    saveSettings();
    emit settingsChanged();
    search(m_query);
}

void Backend::setAutoArrangeCompanions(bool enabled) {
    if (m_autoArrangeCompanions == enabled)
        return;
    m_autoArrangeCompanions = enabled;
    saveSettings();
    emit settingsChanged();
}

void Backend::setEdgeTileOnDrag(bool enabled) {
    if (m_edgeTileOnDrag == enabled)
        return;
    if (!writePreference("edge-tile", enabled ? "on\n" : "off\n")) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        emit settingsChanged();
        return;
    }
    m_edgeTileOnDrag = enabled;
    saveSettings();
    emit settingsChanged();
    hyprctl({"eval", "if o.omagami_refresh_edge_tile then o.omagami_refresh_edge_tile() end"},
            [](bool, const QByteArray &) {});
}

namespace {
// The files resetSettings() rewrites, so undoResetSettings() can restore them.
const QStringList resetFiles{"settings.json", "glass", "blur-strength", "edge-tile", "theme-animation-mode"};
}

void Backend::resetSettings() {
    setError({});
    m_resetSnapshot.clear();
    for (const QString &name : resetFiles)
        if (QFileInfo::exists(m_directory + '/' + name))
            m_resetSnapshot.insert(name, readRawFile(m_directory + '/' + name));
    m_glass = true;
    m_systemBlur = false;
    m_glassTerminals = true;
    m_glassWindowToggle = true;
    m_glassApps.clear();
    writePreference("glass", "on\n");
    m_glassOpacity = 78;
    m_blurStrength = 50;
    writePreference("blur-strength", "50\n");
    m_accentTint = 15;
    m_blurVibrancy = 35;
    m_blurBrightness = 85;
    m_blurNoise = 1;
    m_cornerStrength = -1;
    m_borderStrength = -1;
    m_windowSize = QStringLiteral("standard");
    m_galleryView = QStringLiteral("medium");
    m_hiddenThemes.clear();
    m_motion = QStringLiteral("full");
    m_showWorkspacesInSearch = true;
    m_showAppSubtitle = true;
    m_showFooterHints = true;
    m_sortOrder = QStringLiteral("recent");
    m_autoArrangeCompanions = true;
    m_edgeTileOnDrag = true;
    writePreference("edge-tile", "on\n");
    m_themeAnimationMode = QStringLiteral("all");
    writePreference("theme-animation-mode", "all\n");
    saveSettings();
    syncLauncherGlass();
    rebuildGlassAppEntries();
    applyThemeAnimationPolicy(false);
    emit glassChanged();
    emit settingsChanged();
    emit themeAnimationChanged();
    scheduleGlassApply();
    hyprctl({"eval", "if o.omagami_refresh_edge_tile then o.omagami_refresh_edge_tile() end"},
            [](bool, const QByteArray &) {});
    search(m_query);
}

void Backend::undoResetSettings() {
    if (m_resetSnapshot.isEmpty())
        return;
    setError({});
    for (const QString &name : resetFiles) {
        if (m_resetSnapshot.contains(name))
            writePreference(name, m_resetSnapshot.value(name));
        else
            QFile::remove(m_directory + '/' + name);
    }
    m_resetSnapshot.clear();
    m_glass = readPreference(m_directory + "/glass") != "off";
    m_edgeTileOnDrag = readPreference(m_directory + "/edge-tile") != "off";
    const QString animMode = QString::fromLatin1(readPreference(m_directory + "/theme-animation-mode"));
    m_themeAnimationMode = animMode.isEmpty() ? QStringLiteral("all") : normalizeThemeAnimationMode(animMode);
    loadSettings();
    syncLauncherGlass();
    rebuildGlassAppEntries();
    applyThemeAnimationPolicy(false);
    emit glassChanged();
    emit settingsChanged();
    emit themeAnimationChanged();
    scheduleGlassApply();
    hyprctl({"eval", "if o.omagami_refresh_edge_tile then o.omagami_refresh_edge_tile() end"},
            [](bool, const QByteArray &) {});
    search(m_query);
}

void Backend::watchStationFiles() {
    const auto existing = m_stationWatcher.files() + m_stationWatcher.directories();
    if (!existing.isEmpty())
        m_stationWatcher.removePaths(existing);

    QStringList candidates;
    for (const auto &target : {m_stationJournal, m_stationConfig, m_shellConfig, m_omarchyMonitorWorkspaces}) {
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

void Backend::updateWorkspaceSettings(bool rearmWatchers) {
    QString folder = m_modesDirectory;
    while (!QFileInfo(folder).isDir() && folder != "/")
        folder = QFileInfo(folder).absolutePath();

    QSet<QString> desiredDirs;
    QSet<QString> desiredFiles;
    if (!folder.isEmpty() && QFileInfo::exists(folder))
        desiredDirs.insert(folder);

    static const QRegularExpression defaultPattern("default = \"(dwindle|scrolling|floating)\"");
    static const QRegularExpression modePattern("mode = \"(dwindle|scrolling|floating)\"");
    const QString defaultPath = m_modesDirectory + "/default.lua";
    const auto defaultMode = defaultPattern.match(QString::fromUtf8(readRawFile(defaultPath))).captured(1);
    if (QFile::exists(defaultPath))
        desiredFiles.insert(defaultPath);

    if (rearmWatchers)
        watchStationFiles();
    const QJsonObject shellCfg = readShellConfig();
    const QString activeBar = shellCfg.value("bar").toObject().value("id").toString();
    const bool stationBarOwner = activeBar == QStringLiteral("yakumy.station")
        || (activeBar.isEmpty() && !QFileInfo::exists(m_shellConfig));

    QJsonObject stationMapping;
    QFile journal(m_stationJournal);
    if (stationBarOwner && !m_stationJournal.isEmpty() && journal.open(QIODevice::ReadOnly)) {
        const auto document = QJsonDocument::fromJson(journal.read(65536)).object();
        if (document.value("pending").isNull() && document.value("preview").isNull())
            stationMapping = document.value("mapping").toObject();
    }
    const auto outputs = stationMapping.value("outputs").toArray();
    const auto blocks = stationMapping.value("blocks").toArray();
    const bool hasStationMap = !outputs.isEmpty();
    QString stationMode;
    if (hasStationMap) {
        stationMode = stationMapping.value("mode").toString();
        if (stationMode != "repetitive" && stationMode != "nonrepetitive")
            stationMode = "station";
    }
    m_stationActive = hasStationMap;
    m_stationMode = stationMode;

    m_omarchyBlocks.clear();
    QFile wsBlocksFile(m_omarchyMonitorWorkspaces);
    if (!m_omarchyMonitorWorkspaces.isEmpty() && wsBlocksFile.open(QIODevice::ReadOnly)) {
        const auto lines = QString::fromUtf8(wsBlocksFile.readAll()).split('\n', Qt::SkipEmptyParts);
        for (const auto &line : lines) {
            const auto fields = line.split('\t');
            if (fields.size() >= 2) {
                bool okBlock = false;
                const int blk = fields[0].trimmed().toInt(&okBlock);
                const QString conn = fields[1].trimmed();
                if (okBlock && blk >= 0 && isValidConnector(conn))
                    m_omarchyBlocks.insert(conn, blk);
            }
        }
    }

    int defaultGap = 8;
    QFile stationCfg(m_stationConfig);
    if (hasStationMap && !m_stationConfig.isEmpty() && stationCfg.open(QIODevice::ReadOnly)) {
        const auto windows = QJsonDocument::fromJson(stationCfg.read(65536)).object().value("windows").toObject();
        if (windows.contains("innerGap") && windows.value("innerGap").isDouble())
            defaultGap = std::clamp(qRound(windows.value("innerGap").toDouble() / 2.0), 0, 32);
    }

    QHash<int, int> windowCounts;
    for (const auto &value : m_entries) {
        const auto entry = value.toMap();
        if (!entry.value("address").toString().isEmpty() && !entry.value("hidden").toBool())
            windowCounts[entry.value("workspace").toInt()] += 1;
    }

    struct WorkspaceMeta {
        int station = 0;
        int displayNumber = 0;
        int frameCount = 0;
        QString monitor;
        QString mode;
    };
    QHash<int, WorkspaceMeta> metaById;

    QVariantList rows;
    for (const auto &value : m_workspaceData) {
        const auto object = value.toObject();
        const int id = object.value("id").toInt();
        if (id <= 0)
            continue;
        const auto idText = QString::number(id);
        const QString path = m_modesDirectory + '/' + idText + ".lua";
        const auto savedMode = modePattern.match(QString::fromUtf8(readRawFile(path))).captured(1);
        if (QFile::exists(path))
            desiredFiles.insert(path);
        QString mode = savedMode;
        if (mode.isEmpty())
            mode = defaultMode == "floating" ? defaultMode : object.value("tiledLayout").toString(defaultMode);
        if (mode != "floating" && mode != "scrolling")
            mode = "dwindle";
        bool validGap = false;
        const int gap = readPreference(m_directory + "/snap-gap-" + idText).toInt(&validGap);
        const auto monitor = object.value("monitor").toString();
        int station = 0;
        int displayNumber = 0;
        if (hasStationMap) {
            if (stationMode == "station") {
                for (int lane = 0; lane < outputs.size(); ++lane) {
                    if (outputs.at(lane).toString() != monitor)
                        continue;
                    if (lane == (id - 1) % outputs.size() && id <= 10 * outputs.size())
                        station = (id - 1) / outputs.size() + 1;
                    break;
                }
            } else if (stationMode == "repetitive") {
                const bool blocked = !blocks.isEmpty();
                for (int lane = 0; lane < outputs.size(); ++lane) {
                    if (outputs.at(lane).toString() != monitor)
                        continue;
                    if (blocked && blocks.at(lane).toInt(-1) == (id - 1) / 10)
                        displayNumber = (id - 1) % 10 + 1;
                    else if (!blocked && lane == (id - 1) % outputs.size() && id <= 10 * outputs.size())
                        displayNumber = (id - 1) / outputs.size() + 1;
                    break;
                }
            }
        } else if (!monitor.isEmpty() && m_omarchyBlocks.contains(monitor)) {
            if ((id - 1) / 10 == m_omarchyBlocks.value(monitor))
                displayNumber = (id - 1) % 10 + 1;
        }
        metaById.insert(id, {station, displayNumber, windowCounts.value(id, 0), monitor, mode});
        rows.append(QVariantMap{{"id", id}, {"name", object.value("name").toString()},
                                {"monitor", monitor}, {"mode", mode}, {"station", station},
                                {"displayNumber", displayNumber},
                                {"windowCount", windowCounts.value(id, 0)},
                                {"edgeSnap", readPreference(m_directory + "/edge-snap-" + idText) != "0"},
                                {"gap", validGap ? std::clamp(gap, 0, 32) : defaultGap}});
    }
    std::sort(rows.begin(), rows.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value("id").toInt() < right.toMap().value("id").toInt();
    });
    m_workspaces = rows;

    // Reconcile m_modeWatcher to exact desired paths (no leaked ancestors or stale files).
    for (const QString &d : m_modeWatcher.directories())
        if (!desiredDirs.contains(d))
            m_modeWatcher.removePath(d);
    for (const QString &f : m_modeWatcher.files())
        if (!desiredFiles.contains(f))
            m_modeWatcher.removePath(f);
    for (const QString &d : desiredDirs)
        if (!m_modeWatcher.directories().contains(d))
            m_modeWatcher.addPath(d);
    for (const QString &f : desiredFiles)
        if (!m_modeWatcher.files().contains(f))
            m_modeWatcher.addPath(f);

    for (auto &value : m_entries) {
        auto entry = value.toMap();
        const auto meta = metaById.value(entry.value("workspace").toInt());
        entry.insert("station", meta.station);
        entry.insert("displayNumber", meta.displayNumber);
        entry.insert("monitor", meta.monitor);
        entry.insert("workspaceMode", meta.mode);
        entry.insert("frameCount", meta.frameCount);
        value = entry;
    }
    emit workspacesChanged();
    search(m_query);
}

void Backend::setWorkspaceMode(int id, const QString &mode) {
    if (m_busy || id <= 0 || (mode != "dwindle" && mode != "scrolling" && mode != "floating"))
        return;
    const auto idText = QString::number(id);
    const QString path = m_modesDirectory + '/' + idText + ".lua";
    const QString expression = "o.workspace_mode({ workspace = \"" + idText + "\", mode = \"" + mode
                               + "\" }); if o.omagami_edge_snap then o.omagami_edge_snap() end";
    const QString record = "o.workspace_mode({ workspace = \"" + idText + "\", mode = \"" + mode + "\" })\n";
    const bool existed = QFile::exists(path);
    const auto previous = readRawFile(path);
    QSaveFile file(path);
    const auto contents = record.toLatin1();
    if (!QDir().mkpath(m_modesDirectory) || !file.open(QIODevice::WriteOnly)
        || file.write(contents) != contents.size() || !file.commit()) {
        setError(tr("Couldn't save the space layout. Check that ~/.config/omagami is writable."));
        return;
    }

    setBusy(true);
    setError({});
    hyprctl({"eval", expression}, [this, path, existed, previous](bool ok, const QByteArray &) {
        if (!ok) {
            if (!existed) {
                QFile::remove(path);
            } else {
                QSaveFile old(path);
                if (old.open(QIODevice::WriteOnly) && old.write(previous) == previous.size())
                    old.commit();
            }
            setError(tr("Hyprland didn't apply the space layout. Run `hyprctl reload` and try again."));
        } else {
            for (const auto &target : {"omarchy.workspaces", "omarchy.dock"})
                QProcess::startDetached("omarchy-shell", {"-q", target, "refresh"}, {});
        }
        updateWorkspaceSettings();
        setBusy(false);
    });
}

bool Backend::saveSnapPreference(int id, const QString &key, int value) {
    if (id <= 0 || !writePreference(key + '-' + QString::number(id), QByteArray::number(value) + '\n')) {
        setError(tr("Couldn't save the snap settings for this space. Check that ~/.config/omagami is writable."));
        return false;
    }
    setError({});
    updateWorkspaceSettings();
    return true;
}

void Backend::setSnapGap(int id, int gap) {
    if (saveSnapPreference(id, "snap-gap", std::clamp(gap, 0, 32))) {
        const QString expr = QStringLiteral(
            "if o.omagami_sync_workspace_gap then o.omagami_sync_workspace_gap(%1, true) end; "
            "if o.omagami_edge_snap then o.omagami_edge_snap() end").arg(id);
        hyprctl({"eval", expr}, [this](bool ok, const QByteArray &) {
            if (!ok)
                setError(tr("Couldn't update edge snapping in Hyprland. Run `hyprctl reload` and try again."));
        });
    }
}

void Backend::setEdgeSnap(int id, bool enabled) {
    if (!saveSnapPreference(id, "edge-snap", enabled ? 1 : 0))
        return;
    hyprctl({"eval", "if o.omagami_edge_snap then o.omagami_edge_snap() end"}, [this](bool ok, const QByteArray &) {
        if (!ok)
            setError(tr("Couldn't update edge snapping in Hyprland. Run `hyprctl reload` and try again."));
    });
}

void Backend::fitAppWindow(int width, int height) {
    if (m_isolatedTest || width < 200 || height < 150 || width > 8192 || height > 8192)
        return;
    // One animated step that grows or shrinks the window evenly about its
    // centre. Omagami's window rule turns animations off (it opens without a
    // pop-in), so they're on for the resize only.
    const QString expr = QStringLiteral(
        "local w = hl.get_window('class:^omagami$') "
        "if w and w.at and w.size then "
        "local cx, cy = w.at.x + w.size.x * 0.5, w.at.y + w.size.y * 0.5 "
        "hl.dispatch(hl.dsp.window.set_prop({ window = w, prop = 'no_anim', value = 'false' })) "
        "hl.dispatch(hl.dsp.window.resize({ x = %1, y = %2, window = w })) "
        "hl.dispatch(hl.dsp.window.move({ x = math.floor(cx - %1 / 2), y = math.floor(cy - %2 / 2), relative = false, window = w })) "
        "end").arg(width).arg(height);
    hyprctl({"eval", expr}, [this](bool, const QByteArray &) {
        QTimer::singleShot(600, this, [this] {
            hyprctl({"eval", QStringLiteral("local w = hl.get_window('class:^omagami$') "
                                            "if w then hl.dispatch(hl.dsp.window.set_prop({ window = w, prop = 'no_anim', value = 'true' })) end")},
                    [](bool, const QByteArray &) {});
        });
    });
}

void Backend::tileWindow(const QString &address) {
    static const QRegularExpression addressPattern(R"(\A0x[0-9a-fA-F]{1,16}\z)");
    if (m_busy || !addressPattern.match(address).hasMatch())
        return;

    setBusy(true);
    setError({});
    const QString expr = QStringLiteral("assert(o.omagami_tile_frame(\"%1\", %2))")
                             .arg(address, m_autoArrangeCompanions ? QStringLiteral("true") : QStringLiteral("false"));
    hyprctl({"eval", expr}, [this](bool ok, const QByteArray &) {
        setBusy(false);
        if (ok)
            emit switched();
        else
            setError(tr("Couldn't tile that frame; it may have just closed. Pick it again and retry."));
    });
}

QString Backend::snapExpression(const QString &address, int columns, int rows,
                                const QVariantList &zones, int chosenIndex) {
    static const QRegularExpression addressPattern(R"(\A0x[0-9a-fA-F]{1,16}\z)");
    if (!addressPattern.match(address).hasMatch()
        || columns < 1 || columns > 3 || rows < 1 || rows > 2
        || zones.isEmpty() || zones.size() > 6 || chosenIndex < 0 || chosenIndex >= zones.size())
        return {};

    struct Zone {
        int column;
        int row;
        int span;
    };
    QList<Zone> parsed;
    parsed.reserve(zones.size());
    for (const auto &item : zones) {
        const auto tuple = item.toList();
        if (tuple.size() != 3)
            return {};
        bool okCol = false;
        bool okRow = false;
        bool okSpan = false;
        const int col = tuple[0].toInt(&okCol);
        const int row = tuple[1].toInt(&okRow);
        const int span = tuple[2].toInt(&okSpan);
        if (!okCol || !okRow || !okSpan
            || col < 0 || row < 0 || row >= rows || span < 1 || col + span > columns)
            return {};
        parsed.append({col, row, span});
    }

    const Zone &chosen = parsed[chosenIndex];
    const auto args = QStringList{QString::number(chosen.column), QString::number(chosen.row),
                                  QString::number(columns), QString::number(rows),
                                  QString::number(chosen.span)};
    QStringList remaining;
    for (qsizetype i = 0; i < parsed.size(); ++i) {
        if (i == chosenIndex)
            continue;
        const Zone &other = parsed[i];
        remaining << QStringLiteral("{%1, %2, %3}").arg(other.column).arg(other.row).arg(other.span);
    }
    return "assert(o.omagami_snap(\"" + address + "\", " + args.join(", ")
           + ", {" + remaining.join(", ") + "}))";
}

void Backend::snapWindow(const QString &address, int columns, int rows,
                         const QVariantList &zones, int chosenIndex) {
    if (m_busy)
        return;
    const bool validIndex = chosenIndex >= 0 && chosenIndex < zones.size();
    const QVariantList effectiveZones = (!m_autoArrangeCompanions && validIndex)
                                            ? QVariantList{zones[chosenIndex]}
                                            : zones;
    const int effectiveIndex = (!m_autoArrangeCompanions && validIndex) ? 0 : chosenIndex;
    const QString expression = snapExpression(address, columns, rows, effectiveZones, effectiveIndex);
    if (expression.isEmpty())
        return;
    const auto entry = std::find_if(m_entries.cbegin(), m_entries.cend(), [&address](const QVariant &row) {
        return row.toMap().value("address").toString() == address;
    });
    if (entry == m_entries.cend()) {
        setError(tr("That frame has closed. Pick another one from the list."));
        return;
    }
    setBusy(true);
    setError({});
    hyprctl({"eval", expression}, [this](bool ok, const QByteArray &output) {
        setBusy(false);
        if (ok && output.trimmed() == "ok")
            emit switched();
        else
            setError(tr("Only floating frames can be snapped. Make the frame float (Super+T), then try again."));
    });
}

QJsonObject Backend::readShellConfig(bool *parseError) const {
    if (parseError)
        *parseError = false;
    if (m_shellConfig.isEmpty())
        return {};
    if (!QFileInfo::exists(m_shellConfig))
        return {};
    QFile file(m_shellConfig);
    if (!file.open(QIODevice::ReadOnly)) {
        if (parseError)
            *parseError = true;
        return {};
    }
    const QByteArray raw = file.readAll();
    if (raw.trimmed().isEmpty())
        return {};
    QJsonParseError err{};
    const auto doc = QJsonDocument::fromJson(raw, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        if (parseError)
            *parseError = true;
        return {};
    }
    return doc.object();
}

bool Backend::writeShellConfig(const QJsonObject &config) {
    if (m_shellConfig.isEmpty())
        return false;
    const QString parentDir = QFileInfo(m_shellConfig).absolutePath();
    if (!QDir().mkpath(parentDir))
        return false;
    QSaveFile file(m_shellConfig);
    file.setDirectWriteFallback(false);
    const QByteArray payload = QJsonDocument(config).toJson(QJsonDocument::Indented);
    return file.open(QIODevice::WriteOnly) && file.write(payload) == payload.size() && file.commit();
}

void Backend::loadMonitors(const QJsonArray &monitors) {
    m_monitorData = monitors;
    updateMonitorBarSettings();
}

void Backend::updateMonitorBarSettings() {
    const QJsonObject shellCfg = readShellConfig();
    const QJsonObject shellBar = shellCfg.value("bar").toObject();
    const QJsonObject barMonitors = shellBar.value("monitors").toObject();
    m_activeBarId = shellBar.value("id").toString();
    m_barVariant = shellBar.value("variant").toString() == QStringLiteral("island") ? QStringLiteral("island") : QString();
    {
        // The dock's own settings, as omarchy-dock writes them (its defaults
        // when unset), and each display's, where it keeps any of its own.
        const QJsonObject d = shellCfg.value("dock").toObject();
        const QVariantMap shared{
            {"position", d.value("position").toString(QStringLiteral("bottom"))},
            {"visibility", d.value("visibility").toString(QStringLiteral("first-app"))},
            {"background", d.value("background").toString(QStringLiteral("auto"))},
        };
        QVariantMap displays;
        const QJsonObject own = d.value("monitors").toObject();
        for (auto it = own.begin(); it != own.end(); ++it) {
            QVariantMap effective = shared;
            const QJsonObject o = it.value().toObject();
            for (const auto &key : {"position", "visibility", "background"})
                if (o.value(QLatin1String(key)).isString())
                    effective.insert(QLatin1String(key), o.value(QLatin1String(key)).toString());
            displays.insert(it.key(), effective);
        }
        m_dock = shared;
        m_dock.insert("monitors", displays);
        m_dock.insert("synced", displays.isEmpty());
    }
    {
        const QJsonObject o = shellBar.value("islandOptions").toObject();
        QVariantMap opts;
        opts["unfold"] = o.value("unfold").toString() == QStringLiteral("click") ? QStringLiteral("click")
            : (o.value("unfold").toString() == QStringLiteral("off") ? QStringLiteral("off") : QStringLiteral("hover"));
        opts["card"] = o.value("card").toBool(true);
        opts["activity"] = o.value("activity").toBool(true);
        m_islandOptions = opts;
    }

    struct ModeItem {
        int width;
        int height;
        double hz;
        QString label;
    };
    static const QRegularExpression modeRx(R"(\A(\d+)x(\d+)@([\d.]+)Hz\z)", QRegularExpression::CaseInsensitiveOption);

    QVariantList rows;
    int enabledCount = 0;
    bool hasMirror = false;

    for (const auto &value : m_monitorData) {
        const auto mon = value.toObject();
        const QString name = mon.value("name").toString();
        if (!isValidConnector(name))
            continue;

        const int width = std::max(1, mon.value("width").toInt(1920));
        const int height = std::max(1, mon.value("height").toInt(1080));
        const int physicalWidth = std::max(0, mon.value("physicalWidth").toInt(0));
        const int physicalHeight = std::max(0, mon.value("physicalHeight").toInt(0));
        const double hz = mon.value("refreshRate").toDouble(60.0);
        const double scale = std::clamp(mon.value("scale").toDouble(1.0), 0.25, 4.0);
        const int transform = std::clamp(mon.value("transform").toInt(0), 0, 7);
        const bool disabled = mon.value("disabled").toBool(false);
        const bool focused = mon.value("focused").toBool(false);
        QString mirrorOf = mon.value("mirrorOf").toString();
        if (mirrorOf == "none")
            mirrorOf.clear();
        const int bitdepth = mon.value("currentFormat").toString().contains(QStringLiteral("10")) ? 10 : 8;

        QStringList idParts;
        for (const auto &field : {mon.value("make").toString().trimmed(),
                                  mon.value("model").toString().trimmed(),
                                  mon.value("serial").toString().trimmed()}) {
            if (!field.isEmpty())
                idParts << field;
        }
        const QString identity = idParts.join(' ');

        QList<ModeItem> parsedModes;
        QSet<QString> seenKeys;
        for (const auto &mVal : mon.value("availableModes").toArray()) {
            const QString modeStr = mVal.toString().trimmed();
            const auto match = modeRx.match(modeStr);
            if (!match.hasMatch())
                continue;
            const int mw = match.captured(1).toInt();
            const int mh = match.captured(2).toInt();
            const double mhz = match.captured(3).toDouble();
            const QString key = QStringLiteral("%1x%2@%3").arg(mw).arg(mh).arg(qRound(mhz * 100.0));
            if (seenKeys.contains(key))
                continue;
            seenKeys.insert(key);
            parsedModes.append({mw, mh, mhz, modeStr});
        }
        std::sort(parsedModes.begin(), parsedModes.end(), [](const ModeItem &a, const ModeItem &b) {
            const qint64 areaA = static_cast<qint64>(a.width) * a.height;
            const qint64 areaB = static_cast<qint64>(b.width) * b.height;
            if (areaA != areaB)
                return areaA > areaB;
            if (a.width != b.width)
                return a.width > b.width;
            return a.hz > b.hz;
        });

        QStringList availableModes;
        QString currentMode;
        double bestDiff = 1e9;
        for (const auto &item : parsedModes) {
            availableModes << item.label;
            if (item.width == width && item.height == height) {
                const double diff = std::abs(item.hz - hz);
                if (diff < bestDiff) {
                    bestDiff = diff;
                    currentMode = item.label;
                }
            }
        }
        if (currentMode.isEmpty() || bestDiff > 1.5) {
            currentMode = QStringLiteral("%1x%2@%3Hz").arg(width).arg(height).arg(QString::number(hz, 'f', 2));
            if (!availableModes.contains(currentMode))
                availableModes.prepend(currentMode);
        }

        int logicalW = std::max(1, qRound(width / scale));
        int logicalH = std::max(1, qRound(height / scale));
        if (transform % 2 == 1)
            std::swap(logicalW, logicalH);

        if (!disabled) {
            ++enabledCount;
            if (!mirrorOf.isEmpty())
                hasMirror = true;
        }

        const QVariantMap barRow = normalizeBarRow(barMonitors.value(name).toObject(), shellBar);
        rows.append(QVariantMap{
            {"id", mon.value("id").toInt()},
            {"name", name},
            {"description", mon.value("description").toString()},
            {"make", mon.value("make").toString()},
            {"model", mon.value("model").toString()},
            {"serial", mon.value("serial").toString()},
            {"identity", identity},
            {"width", width},
            {"height", height},
            {"physicalWidth", physicalWidth},
            {"physicalHeight", physicalHeight},
            {"logicalWidth", logicalW},
            {"logicalHeight", logicalH},
            {"refreshRate", hz},
            {"currentMode", currentMode},
            {"availableModes", availableModes},
            {"x", mon.value("x").toInt(0)},
            {"y", mon.value("y").toInt(0)},
            {"scale", scale},
            {"transform", transform},
            {"disabled", disabled},
            {"focused", focused},
            {"mirrorOf", mirrorOf},
            {"bitdepth", bitdepth},
            {"bar", barRow},
        });
    }

    std::sort(rows.begin(), rows.end(), [](const QVariant &left, const QVariant &right) {
        const auto l = left.toMap();
        const auto r = right.toMap();
        if (l.value("x").toInt() != r.value("x").toInt())
            return l.value("x").toInt() < r.value("x").toInt();
        return l.value("name").toString() < r.value("name").toString();
    });

    const QString savedPrimary = QString::fromUtf8(readPreference(m_directory + "/primary-monitor")).trimmed();
    QString effectivePrimary;
    QString firstEnabled;
    for (const auto &v : rows) {
        const auto m = v.toMap();
        if (m.value("disabled", false).toBool())
            continue;
        const QString n = m.value("name").toString();
        if (firstEnabled.isEmpty())
            firstEnabled = n;
        if (!savedPrimary.isEmpty() && n == savedPrimary)
            effectivePrimary = n;
    }
    if (effectivePrimary.isEmpty())
        effectivePrimary = firstEnabled;
    m_primaryMonitor = effectivePrimary;
    for (auto &v : rows) {
        auto m = v.toMap();
        m.insert("primary", !effectivePrimary.isEmpty() && m.value("name").toString() == effectivePrimary);
        v = m;
    }

    m_monitors = rows;
    m_barsSynced = true;
    if (rows.size() > 1) {
        const QVariantMap firstBar = rows.first().toMap().value("bar").toMap();
        for (int i = 1; i < rows.size(); ++i) {
            if (!barRowsEqual(firstBar, rows[i].toMap().value("bar").toMap())) {
                m_barsSynced = false;
                break;
            }
        }
    }
    if (rows.size() > 1 && enabledCount == 1)
        m_displayMode = QStringLiteral("single");
    else if (hasMirror)
        m_displayMode = QStringLiteral("mirror");
    else
        m_displayMode = QStringLiteral("extend");
    emit monitorsChanged();
}

QVariantList Backend::normalizeMonitorLayout(const QVariantList &monitors, const QString &anchorName, int alignSnap) {
    if (monitors.isEmpty())
        return {};

    QVariantList result = monitors;
    QList<LayoutRect> active;
    for (int i = 0; i < result.size(); ++i) {
        auto mon = result[i].toMap();
        const LayoutRect r = rectForMonitor(mon, i);
        mon["logicalWidth"] = r.w;
        mon["logicalHeight"] = r.h;
        result[i] = mon;
        if (!mon.value("disabled", false).toBool() && mon.value("mirrorOf").toString().isEmpty())
            active.append(r);
    }

    if (active.isEmpty())
        return result;

    QList<LayoutRect> placed;
    if (layoutIsContiguousAndClear(active)) {
        placed = active;
    } else {
        int seedIdx = 0;
        if (!anchorName.isEmpty()) {
            for (int i = 0; i < active.size(); ++i) {
                if (active[i].name == anchorName) {
                    seedIdx = i;
                    break;
                }
            }
        } else {
            for (int i = 1; i < active.size(); ++i) {
                if (active[i].x < active[seedIdx].x
                    || (active[i].x == active[seedIdx].x && active[i].y < active[seedIdx].y))
                    seedIdx = i;
            }
        }

        QList<LayoutRect> remaining = active;
        placed.append(remaining.takeAt(seedIdx));

        while (!remaining.isEmpty()) {
            int nextPick = 0;
            double minGap = 1e18;
            for (int i = 0; i < remaining.size(); ++i) {
                double bestToPlaced = 1e18;
                for (const auto &p : placed)
                    bestToPlaced = std::min(bestToPlaced, rectGapDistance(remaining[i], p));
                if (bestToPlaced < minGap) {
                    minGap = bestToPlaced;
                    nextPick = i;
                }
            }

            const LayoutRect moving = remaining.takeAt(nextPick);
            LayoutRect best = moving;
            double bestDist = 1e18;
            bool found = false;

            for (const auto &other : placed) {
                const int alongY = alignAlongEdge(moving.y, moving.h, other.y, other.h, alignSnap);
                const int alongX = alignAlongEdge(moving.x, moving.w, other.x, other.w, alignSnap);
                const QPair<int, int> candidates[4] = {
                    {other.x - moving.w, alongY},
                    {other.x + other.w, alongY},
                    {alongX, other.y - moving.h},
                    {alongX, other.y + other.h},
                };
                for (const auto &cand : candidates) {
                    LayoutRect trial = moving;
                    trial.x = cand.first;
                    trial.y = cand.second;
                    bool clash = false;
                    for (const auto &p : placed) {
                        if (rectsOverlap(trial, p)) {
                            clash = true;
                            break;
                        }
                    }
                    if (clash)
                        continue;
                    const double dist = std::hypot(trial.x - moving.x, trial.y - moving.y);
                    if (!found || dist < bestDist) {
                        best = trial;
                        bestDist = dist;
                        found = true;
                    }
                }
            }

            if (!found) {
                int maxRight = placed.first().x + placed.first().w;
                int baseY = placed.first().y;
                for (const auto &p : placed) {
                    if (p.x + p.w > maxRight) {
                        maxRight = p.x + p.w;
                        baseY = p.y;
                    }
                }
                best.x = maxRight;
                best.y = baseY;
            }
            placed.append(best);
        }
    }

    int minX = placed.first().x;
    int minY = placed.first().y;
    for (const auto &p : placed) {
        minX = std::min(minX, p.x);
        minY = std::min(minY, p.y);
    }

    QHash<QString, QPair<int, int>> finalPos;
    for (auto &p : placed) {
        p.x -= minX;
        p.y -= minY;
        auto mon = result[p.index].toMap();
        mon["x"] = p.x;
        mon["y"] = p.y;
        result[p.index] = mon;
        finalPos.insert(p.name, {p.x, p.y});
    }

    for (int i = 0; i < result.size(); ++i) {
        auto mon = result[i].toMap();
        const QString mirror = mon.value("mirrorOf").toString();
        if (!mon.value("disabled", false).toBool() && !mirror.isEmpty() && finalPos.contains(mirror)) {
            mon["x"] = finalPos[mirror].first;
            mon["y"] = finalPos[mirror].second;
            result[i] = mon;
        }
    }

    return result;
}

QVariantList Backend::snapMonitorDrop(const QVariantList &monitors, const QString &name,
                                      int targetX, int targetY, int alignSnap) {
    if (monitors.isEmpty() || name.isEmpty())
        return normalizeMonitorLayout(monitors);

    QVariantList result = monitors;
    LayoutRect moving;
    bool hasMoving = false;
    QList<LayoutRect> others;
    for (int i = 0; i < result.size(); ++i) {
        auto mon = result[i].toMap();
        const LayoutRect r = rectForMonitor(mon, i);
        mon["logicalWidth"] = r.w;
        mon["logicalHeight"] = r.h;
        result[i] = mon;
        if (mon.value("disabled", false).toBool() || !mon.value("mirrorOf").toString().isEmpty())
            continue;
        if (r.name == name) {
            moving = r;
            hasMoving = true;
        } else {
            others.append(r);
        }
    }
    if (!hasMoving || others.isEmpty())
        return normalizeMonitorLayout(result, name);

    LayoutRect best = moving;
    double bestDist = 1e18;
    bool found = false;
    for (const auto &other : others) {
        const int alongY = alignAlongEdge(targetY, moving.h, other.y, other.h, alignSnap);
        const int alongX = alignAlongEdge(targetX, moving.w, other.x, other.w, alignSnap);
        const QPair<int, int> candidates[4] = {
            {other.x - moving.w, alongY},
            {other.x + other.w, alongY},
            {alongX, other.y - moving.h},
            {alongX, other.y + other.h},
        };
        for (const auto &cand : candidates) {
            LayoutRect trial = moving;
            trial.x = cand.first;
            trial.y = cand.second;
            bool clash = false;
            for (const auto &o : others) {
                if (rectsOverlap(trial, o)) {
                    clash = true;
                    break;
                }
            }
            if (clash)
                continue;
            const double dist = std::hypot(trial.x - targetX, trial.y - targetY);
            if (!found || dist < bestDist) {
                best = trial;
                bestDist = dist;
                found = true;
            }
        }
    }

    if (found) {
        auto mon = result[moving.index].toMap();
        mon["x"] = best.x;
        mon["y"] = best.y;
        result[moving.index] = mon;
    }

    return normalizeMonitorLayout(result, name, alignSnap);
}

QString Backend::monitorLuaRule(const QVariantMap &monitor) {
    const QString name = monitor.value("name").toString();
    const QString mode = monitor.value("currentMode").toString();
    if (!isValidConnector(name) || !isValidModeString(mode))
        return {};
    const int x = std::clamp(monitor.value("x", 0).toInt(), -100000, 100000);
    const int y = std::clamp(monitor.value("y", 0).toInt(), -100000, 100000);
    const double scale = std::clamp(monitor.value("scale", 1.0).toDouble(), 0.25, 4.0);
    const int transform = std::clamp(monitor.value("transform", 0).toInt(), 0, 7);
    const bool disabled = monitor.value("disabled", false).toBool();
    QString mirror = monitor.value("mirrorOf").toString();
    if (!mirror.isEmpty() && (!isValidConnector(mirror) || mirror == name))
        mirror.clear();
    const int bitdepth = monitor.value("bitdepth", 8).toInt();

    QStringList fields{
        QStringLiteral("output = %1").arg(luaQuote(name)),
        QStringLiteral("mode = %1").arg(luaQuote(mode)),
        QStringLiteral("position = %1").arg(luaQuote(QStringLiteral("%1x%2").arg(x).arg(y))),
        QStringLiteral("scale = %1").arg(formatScaleNumber(scale)),
        QStringLiteral("transform = %1").arg(transform),
    };
    if (bitdepth == 10)
        fields << QStringLiteral("bitdepth = 10");
    fields << QStringLiteral("disabled = %1").arg(disabled ? QStringLiteral("true") : QStringLiteral("false"));
    fields << QStringLiteral("mirror = %1").arg(luaQuote(disabled ? QString{} : mirror));
    return QStringLiteral("hl.monitor({ %1 })").arg(fields.join(QStringLiteral(", ")));
}

QString Backend::generateMonitorsLua(const QVariantList &monitors) {
    QVariantList valid;
    QStringList allNames;
    QStringList enabledNames;
    for (const auto &v : monitors) {
        const auto mon = v.toMap();
        if (monitorLuaRule(mon).isEmpty())
            continue;
        valid.append(mon);
        const QString name = mon.value("name").toString();
        allNames << luaQuote(name);
        if (!mon.value("disabled", false).toBool())
            enabledNames << name;
    }
    if (valid.isEmpty() || enabledNames.isEmpty())
        return {};

    QStringList lines;
    lines << QStringLiteral("-- Managed by Omagami Displays. Overrides conflicting monitor rules.");
    lines << QStringLiteral("local up = {}");
    lines << QStringLiteral("if type(io) == \"table\" and type(io.open) == \"function\" then");
    lines << QStringLiteral("  for _, name in ipairs({%1}) do").arg(allNames.join(QStringLiteral(", ")));
    lines << QStringLiteral("    for card = 0, 15 do");
    lines << QStringLiteral("      local f = io.open(\"/sys/class/drm/card\" .. card .. \"-\" .. name .. \"/status\", \"r\")");
    lines << QStringLiteral("      if f then");
    lines << QStringLiteral("        local st = f:read(32); f:close()");
    lines << QStringLiteral("        if st and st:match(\"^connected%s*$\") then up[name] = true; break end");
    lines << QStringLiteral("      end");
    lines << QStringLiteral("    end");
    lines << QStringLiteral("  end");
    lines << QStringLiteral("end");
    lines << QStringLiteral("if type(hl.get_monitors) == \"function\" then");
    lines << QStringLiteral("  local ok, list = pcall(hl.get_monitors)");
    lines << QStringLiteral("  if ok and type(list) == \"table\" then");
    lines << QStringLiteral("    for _, m in ipairs(list) do");
    lines << QStringLiteral("      local ok2, n = pcall(function() return m.name end)");
    lines << QStringLiteral("      if ok2 and type(n) == \"string\" then up[n] = true end");
    lines << QStringLiteral("    end");
    lines << QStringLiteral("  end");
    lines << QStringLiteral("end");

    QStringList survivorGuards;
    for (const auto &name : enabledNames)
        survivorGuards << QStringLiteral("up[%1]").arg(luaQuote(name));
    lines << QStringLiteral("if %1 then").arg(survivorGuards.join(QStringLiteral(" or ")));

    // Enable primary non-mirrored output first, then other non-mirrored, then mirrored, then disabled.
    for (const auto &v : valid) {
        const auto mon = v.toMap();
        if (!mon.value("disabled", false).toBool() && mon.value("mirrorOf").toString().isEmpty()
            && mon.value("primary", false).toBool())
            lines << QStringLiteral("  ") + monitorLuaRule(mon);
    }
    for (const auto &v : valid) {
        const auto mon = v.toMap();
        if (!mon.value("disabled", false).toBool() && mon.value("mirrorOf").toString().isEmpty()
            && !mon.value("primary", false).toBool())
            lines << QStringLiteral("  ") + monitorLuaRule(mon);
    }
    for (const auto &v : valid) {
        const auto mon = v.toMap();
        if (!mon.value("disabled", false).toBool() && !mon.value("mirrorOf").toString().isEmpty())
            lines << QStringLiteral("  ") + monitorLuaRule(mon);
    }
    for (const auto &v : valid) {
        const auto mon = v.toMap();
        if (mon.value("disabled", false).toBool())
            lines << QStringLiteral("  ") + monitorLuaRule(mon);
    }
    lines << QStringLiteral("else");
    for (const auto &v : valid) {
        auto safe = v.toMap();
        safe["disabled"] = false;
        safe["mirrorOf"] = QString{};
        lines << QStringLiteral("  ") + monitorLuaRule(safe);
    }
    lines << QStringLiteral("end");
    return lines.join('\n') + '\n';
}

void Backend::applyMonitorsLive(const QVariantList &monitors, std::function<void(bool)> callback) {
    QStringList commands;
    for (const auto &v : monitors) {
        const auto mon = v.toMap();
        if (!mon.value("disabled", false).toBool() && mon.value("mirrorOf").toString().isEmpty()) {
            const auto rule = monitorLuaRule(mon);
            if (!rule.isEmpty())
                commands << rule;
        }
    }
    for (const auto &v : monitors) {
        const auto mon = v.toMap();
        if (!mon.value("disabled", false).toBool() && !mon.value("mirrorOf").toString().isEmpty()) {
            const auto rule = monitorLuaRule(mon);
            if (!rule.isEmpty())
                commands << rule;
        }
    }
    for (const auto &v : monitors) {
        const auto mon = v.toMap();
        if (mon.value("disabled", false).toBool()) {
            const auto rule = monitorLuaRule(mon);
            if (!rule.isEmpty())
                commands << rule;
        }
    }
    if (commands.isEmpty()) {
        callback(false);
        return;
    }
    commands << QStringLiteral("if o.omagami_sync_monitor_zones then o.omagami_sync_monitor_zones() end");
    hyprctl({"eval", commands.join(QStringLiteral("; "))}, [callback](bool ok, const QByteArray &) {
        callback(ok);
    });
}

bool Backend::persistOmarchyMonitorSettings(const QVariantList &monitors) {
    if (m_omarchyMonitorSettings.isEmpty())
        return false;

    QHash<QString, QString> linesByIdentity;
    QStringList order;
    QFile existing(m_omarchyMonitorSettings);
    if (existing.open(QIODevice::ReadOnly)) {
        const auto rawLines = QString::fromUtf8(existing.readAll()).split('\n', Qt::SkipEmptyParts);
        for (const auto &line : rawLines) {
            const auto cols = line.split('\t');
            if (cols.size() >= 4) {
                const QString identity = cols.last().trimmed();
                if (!identity.isEmpty()) {
                    if (!linesByIdentity.contains(identity))
                        order << identity;
                    linesByIdentity.insert(identity, line);
                }
            }
        }
    }

    for (const auto &v : monitors) {
        const auto mon = v.toMap();
        const QString identity = mon.value("identity").toString().trimmed();
        if (identity.isEmpty() || mon.value("disabled", false).toBool())
            continue;
        const QString mode = stripHzSuffix(mon.value("currentMode").toString());
        const QString pos = QStringLiteral("%1x%2").arg(mon.value("x", 0).toInt()).arg(mon.value("y", 0).toInt());
        const QString scale = formatScaleNumber(mon.value("scale", 1.0).toDouble());
        const QString transform = QString::number(std::clamp(mon.value("transform", 0).toInt(), 0, 7));
        const QString row = QStringList{mode, pos, scale, transform, identity}.join('\t');
        if (!linesByIdentity.contains(identity))
            order << identity;
        linesByIdentity.insert(identity, row);
    }

    QStringList output;
    for (const auto &identity : order)
        output << linesByIdentity.value(identity);

    const QString parentDir = QFileInfo(m_omarchyMonitorSettings).absolutePath();
    if (!QDir().mkpath(parentDir))
        return false;
    QSaveFile file(m_omarchyMonitorSettings);
    file.setDirectWriteFallback(false);
    const QByteArray data = output.isEmpty() ? QByteArray{} : (output.join('\n').toUtf8() + '\n');
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}

void Backend::applyMonitorLayout(const QVariantList &draftMonitors) {
    if (m_busy || draftMonitors.isEmpty())
        return;

    const QVariantList packedMonitors = normalizeMonitorLayout(draftMonitors);

    int enabledCount = 0;
    for (const auto &v : packedMonitors) {
        const auto mon = v.toMap();
        if (monitorLuaRule(mon).isEmpty()) {
            setError(tr("One display has a mode or position Hyprland won't accept. Check its resolution and placement, then apply again."));
            return;
        }
        if (!mon.value("disabled", false).toBool())
            ++enabledCount;
    }
    if (enabledCount == 0) {
        setError(tr("At least one display has to stay on. Turn another one on first."));
        return;
    }

    setError({});
    setBusy(true);
    if (m_previewSeconds == 0)
        m_previousMonitors = m_monitors;
    m_pendingMonitors = packedMonitors;

    applyMonitorsLive(packedMonitors, [this](bool ok) {
        setBusy(false);
        if (!ok) {
            m_pendingMonitors.clear();
            if (m_previewSeconds == 0)
                m_previousMonitors.clear();
            setError(tr("Hyprland didn't apply the display changes, so nothing was changed. Check the settings and apply again."));
            return;
        }
        m_previewSeconds = 12;
        emit previewChanged();
        m_previewTimer.start();
        refresh();
    });
}

void Backend::keepMonitorLayout() {
    if (m_pendingMonitors.isEmpty()) {
        m_previewTimer.stop();
        if (m_previewSeconds != 0) {
            m_previewSeconds = 0;
            emit previewChanged();
        }
        return;
    }
    m_previewTimer.stop();
    m_previewSeconds = 0;
    emit previewChanged();

    const QString lua = generateMonitorsLua(m_pendingMonitors);
    if (lua.isEmpty() || !writePreference(QStringLiteral("monitors.lua"), lua.toUtf8())) {
        setError(tr("Couldn't save the display layout, so it will be lost on restart. Check that ~/.config/hypr is writable."));
        return;
    }
    persistOmarchyMonitorSettings(m_pendingMonitors);
    m_previousMonitors.clear();
    m_pendingMonitors.clear();
    setError({});
    hyprctl({"eval", "if o.omagami_sync_monitor_zones then o.omagami_sync_monitor_zones() end"},
            [](bool, const QByteArray &) {});
    refresh();
}

void Backend::revertMonitorLayout() {
    if (m_busy) {
        QTimer::singleShot(150, this, &Backend::revertMonitorLayout);
        return;
    }
    m_previewTimer.stop();
    if (m_previewSeconds != 0) {
        m_previewSeconds = 0;
        emit previewChanged();
    }
    const QVariantList restore = m_previousMonitors;
    m_previousMonitors.clear();
    m_pendingMonitors.clear();
    if (restore.isEmpty())
        return;
    setBusy(true);
    applyMonitorsLive(restore, [this](bool) {
        setBusy(false);
        refresh();
    });
}

static QString layoutEntryId(const QJsonValue &entry) {
    if (entry.isString())
        return entry.toString();
    if (entry.isObject())
        return entry.toObject().value(QStringLiteral("id")).toString();
    return {};
}

static void removeFromTray(QJsonObject &bar, const QString &targetId) {
    QJsonObject layout = bar.value(QStringLiteral("layout")).toObject();
    const QJsonArray tray = layout.value(QStringLiteral("tray")).toArray();
    if (tray.isEmpty())
        return;
    QJsonArray filtered;
    bool changed = false;
    for (const auto &item : tray) {
        if (layoutEntryId(item) == targetId) {
            changed = true;
            continue;
        }
        filtered.append(item);
    }
    if (changed) {
        layout.insert(QStringLiteral("tray"), filtered);
        bar.insert(QStringLiteral("layout"), layout);
    }
}

void Backend::setMonitorBarSetting(const QString &monitorName, const QString &key, const QVariant &value,
                                   bool applyToAll) {
    if (!isValidConnector(monitorName))
        return;

    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    if (config.isEmpty())
        config.insert("version", 1);
    QJsonObject bar = config.value("bar").toObject();
    QJsonObject monitors = bar.value("monitors").toObject();

    // Ensure every connected monitor has a materialized entry before mutating.
    QStringList targetNames;
    for (const auto &v : m_monitors) {
        const auto mon = v.toMap();
        const QString name = mon.value("name").toString();
        if (!monitors.contains(name))
            monitors.insert(name, QJsonObject::fromVariantMap(normalizeBarRow({}, bar)));
        if (applyToAll)
            targetNames << name;
    }
    if (!applyToAll || targetNames.isEmpty())
        targetNames = QStringList{monitorName};

    auto applyKey = [&](QVariantMap &row) -> bool {
        if (key == "enabled") {
            const bool nextEnabled = value.toBool();
            if (!nextEnabled) {
                if (applyToAll) {
                    setError(tr("One active display has to keep its bar, so it stays switched on here. Turn a bar on elsewhere first."));
                    return false;
                }
                int otherEnabled = 0;
                for (const auto &v : m_monitors) {
                    const auto mon = v.toMap();
                    const QString name = mon.value("name").toString();
                    if (name == monitorName || mon.value("disabled", false).toBool())
                        continue;
                    if (normalizeBarRow(monitors.value(name).toObject(), bar).value("enabled", true).toBool())
                        ++otherEnabled;
                }
                if (otherEnabled == 0) {
                    setError(tr("One active display has to keep its bar, so it stays switched on here. Turn a bar on elsewhere first."));
                    return false;
                }
            }
            row["enabled"] = nextEnabled;
            return true;
        }
        if (key == "position") {
            const QString pos = value.toString();
            if (pos != "top" && pos != "bottom" && pos != "left" && pos != "right")
                return false;
            row["position"] = pos;
            return true;
        }
        if (key == "width") {
            row["width"] = std::clamp(value.toInt(), 15, 100);
            return true;
        }
        if (key == "height") {
            row["height"] = std::clamp(value.toInt(), 0, 120);
            return true;
        }
        if (key == "islandWidth") {
            row["islandWidth"] = std::clamp(value.toInt(), 0, 100);
            return true;
        }
        if (key == "background") {
            const QString bg = value.toString();
            if (bg != "solid" && bg != "blur" && bg != "transparent")
                return false;
            row["background"] = bg;
            return true;
        }
        if (key == "style") {
            const QString style = value.toString();
            if (style != "default" && style != "pill" && style != "island")
                return false;
            row["style"] = style;
            return true;
        }
        return false;
    };

    for (const QString &name : targetNames) {
        QVariantMap row = normalizeBarRow(monitors.value(name).toObject(), bar);
        if (!applyKey(row))
            return;
        monitors.insert(name, QJsonObject::fromVariantMap(row));
    }

    if (applyToAll) {
        if (key == "position")
            bar.insert("position", value.toString());
        else if (key == "background")
            bar.insert("background", hostBackgroundFor(value.toString()));
    }

    bar.insert("id", QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QString::fromLatin1(omagamiBarId));
    bar.insert("monitors", monitors);
    config.insert("bar", bar);

    if (!writeShellConfig(config)) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

// A size being dragged out on the Width slider. The bar reads this file
// live, the way it follows a drag on its own edge, so nothing is written
// to shell.json (and nothing re-tiles) until the slider is let go.
void Backend::previewBarWidth(const QString &monitorName, bool applyToAll, int percent) {
    QJsonObject preview;
    preview.insert("percent", percent < 0 ? -1 : std::clamp(percent, 0, 100));
    QJsonArray names;
    if (percent >= 0) {
        if (applyToAll) {
            for (const auto &v : m_monitors)
                names.append(v.toMap().value("name").toString());
        }
        if (names.isEmpty() && isValidConnector(monitorName))
            names.append(monitorName);
    }
    preview.insert("monitors", names);
    const QString dir = qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state") + "/omagami";
    QDir().mkpath(dir);
    // Written in place: the bar watches this one file.
    QFile file(dir + "/bar-preview.json");
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        file.write(QJsonDocument(preview).toJson(QJsonDocument::Compact));
}

void Backend::syncBarSettingsToAll(const QString &sourceMonitorName) {
    if (!isValidConnector(sourceMonitorName))
        return;

    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    if (config.isEmpty())
        config.insert("version", 1);
    QJsonObject bar = config.value("bar").toObject();
    QJsonObject monitors = bar.value("monitors").toObject();

    QVariantMap sourceRow = normalizeBarRow(monitors.value(sourceMonitorName).toObject(), bar);
    sourceRow["enabled"] = true;

    for (const auto &v : m_monitors) {
        const QString name = v.toMap().value("name").toString();
        if (isValidConnector(name))
            monitors.insert(name, QJsonObject::fromVariantMap(sourceRow));
    }
    monitors.insert(sourceMonitorName, QJsonObject::fromVariantMap(sourceRow));

    bar.insert("id", QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QString::fromLatin1(omagamiBarId));
    bar.insert("position", sourceRow.value("position", QStringLiteral("top")).toString());
    bar.insert("background", hostBackgroundFor(sourceRow.value("background", QStringLiteral("solid")).toString()));
    bar.insert("monitors", monitors);
    config.insert("bar", bar);

    if (!writeShellConfig(config)) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

void Backend::keepIslandPluginsEnabled(QJsonObject &config, const QJsonObject &bar, bool entering) const {
    QJsonArray plugins;
    QSet<QString> listed;
    for (const auto &v : config.value(QStringLiteral("plugins")).toArray()) {
        if (v.toObject().value(QStringLiteral("omagamiIsland")).toBool())
            continue;
        plugins.append(v);
        listed.insert(v.toObject().value(QStringLiteral("id")).toString());
    }
    if (entering && !m_shellConfig.isEmpty()) {
        const QString pluginsDir = QFileInfo(m_shellConfig).absolutePath() + QStringLiteral("/plugins/");
        const QJsonObject barLayout = bar.value(QStringLiteral("barLayout")).toObject();
        QSet<QString> onIsland;
        for (const auto &section : bar.value(QStringLiteral("layout")).toObject())
            for (const auto &item : section.toArray())
                onIsland.insert(layoutEntryId(item));
        for (const auto &section : barLayout) {
            for (const auto &item : section.toArray()) {
                const QString id = layoutEntryId(item);
                if (id.isEmpty() || listed.contains(id) || onIsland.contains(id) || id.contains(QLatin1Char('/')))
                    continue;
                QFile file(pluginsDir + id + QStringLiteral("/manifest.json"));
                if (!file.open(QIODevice::ReadOnly))
                    continue;
                const QJsonArray kinds = QJsonDocument::fromJson(file.readAll()).object().value(QStringLiteral("kinds")).toArray();
                bool needed = false;
                for (const auto &k : kinds) {
                    const QString kind = k.toString();
                    if (kind == QStringLiteral("menu") || kind == QStringLiteral("panel")
                        || kind == QStringLiteral("overlay") || kind == QStringLiteral("service"))
                        needed = true;
                }
                if (!needed)
                    continue;
                plugins.append(QJsonObject{{"id", id}, {"omagamiIsland", true}});
                listed.insert(id);
            }
        }
    }
    config.insert(QStringLiteral("plugins"), plugins);
}

void Backend::activateIslandBar() {
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    if (config.isEmpty())
        config.insert("version", 1);
    QJsonObject bar = config.value("bar").toObject();
    enterIslandLayout(bar);
    keepIslandPluginsEnabled(config, bar, true);
    bar.insert("id", QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QStringLiteral("omagami.widget"));
    config.insert("bar", bar);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't switch to the Omagami bar. Check that the Omarchy shell is running and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

void Backend::setIslandOption(const QString &key, const QVariant &value) {
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    QJsonObject bar = config.value("bar").toObject();
    QJsonObject opts = bar.value("islandOptions").toObject();
    if (key == "unfold") {
        const QString v = value.toString();
        if (v != "hover" && v != "click" && v != "off")
            return;
        opts.insert("unfold", v);
    } else if (key == "card" || key == "activity") {
        opts.insert(key, value.toBool());
    } else {
        return;
    }
    bar.insert("islandOptions", opts);
    config.insert("bar", bar);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
}

void Backend::activateOmagamiBar() {
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    if (config.isEmpty())
        config.insert("version", 1);
    QJsonObject bar = config.value("bar").toObject();
    leaveIslandLayout(bar);
    keepIslandPluginsEnabled(config, bar, false);
    bar.insert("id", QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QString::fromLatin1(omagamiBarId));
    removeFromTray(bar, QStringLiteral("omagami.widget"));
    config.insert("bar", bar);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't switch to the Omagami bar. Check that the Omarchy shell is running and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

void Backend::activateDefaultBar() {
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the bar settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    if (config.isEmpty())
        config.insert("version", 1);
    QJsonObject bar = config.value("bar").toObject();
    leaveIslandLayout(bar);
    keepIslandPluginsEnabled(config, bar, false);
    bar.insert("id", QStringLiteral("omarchy.bar"));

    QJsonObject layout = bar.value(QStringLiteral("layout")).toObject();
    const bool hadLayout = !layout.isEmpty();
    const QString omagamiId = QString::fromLatin1(omagamiBarId);
    const QString omagamiTrayId = QStringLiteral("omagami.widget");
    const QStringList mainSections = {
        QStringLiteral("left"),
        QStringLiteral("centerBegin"),
        QStringLiteral("center"),
        QStringLiteral("centerEnd"),
        QStringLiteral("right")
    };
    bool hasWorkspaces = false;
    bool hasTrayWidget = false;
    for (const QString &section : mainSections) {
        const QJsonArray src = layout.value(section).toArray();
        QJsonArray dst;
        for (const auto &item : src) {
            const QString id = layoutEntryId(item);
            if (id == QStringLiteral("omarchy.workspaces") || id == QStringLiteral("workspaces")
                || id.endsWith(QStringLiteral(".workspaces")))
                hasWorkspaces = true;
            if (id == QStringLiteral("omarchy.tray") || id == QStringLiteral("tray")
                || id.endsWith(QStringLiteral(".tray")))
                hasTrayWidget = true;
            if (id == omagamiId || id == omagamiTrayId)
                continue;
            dst.append(item);
        }
        layout.insert(section, dst);
    }

    if (!hadLayout || hasTrayWidget) {
        const QJsonArray srcTray = layout.value(QStringLiteral("tray")).toArray();
        QJsonArray tray;
        bool hasOmagamiInTray = false;
        for (const auto &item : srcTray) {
            const QString id = layoutEntryId(item);
            if (id == omagamiId)
                continue;
            if (id == omagamiTrayId)
                hasOmagamiInTray = true;
            tray.append(item);
        }
        if (!hasOmagamiInTray) {
            QJsonObject entry;
            entry.insert(QStringLiteral("id"), omagamiTrayId);
            tray.append(entry);
        }
        layout.insert(QStringLiteral("tray"), tray);
    } else {
        QJsonArray right = layout.value(QStringLiteral("right")).toArray();
        QJsonObject entry;
        entry.insert(QStringLiteral("id"), omagamiTrayId);
        right.prepend(entry);
        layout.insert(QStringLiteral("right"), right);
    }

    if (!hasWorkspaces) {
        QJsonArray left = layout.value(QStringLiteral("left")).toArray();
        int insertAt = 0;
        if (!left.isEmpty()) {
            const QString firstId = layoutEntryId(left.at(0));
            if (firstId == QStringLiteral("omarchy.menu") || firstId.endsWith(QStringLiteral(".menu")))
                insertAt = 1;
        }
        QJsonObject wsEntry;
        wsEntry.insert(QStringLiteral("id"), QStringLiteral("omarchy.workspaces"));
        left.insert(insertAt, wsEntry);
        layout.insert(QStringLiteral("left"), left);
    }

    bar.insert(QStringLiteral("layout"), layout);
    config.insert("bar", bar);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't switch to the default bar. Check that the Omarchy shell is running and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
    updateWorkspaceSettings();
}

void Backend::focusMonitor(const QString &monitorName) {
    if (!isValidConnector(monitorName))
        return;
    hyprctl({"dispatch", "focusmonitor", monitorName}, [](bool, const QByteArray &) {});
}

void Backend::setPrimaryMonitor(const QString &monitorName) {
    if (!isValidConnector(monitorName))
        return;
    for (const auto &v : m_monitors) {
        const auto mon = v.toMap();
        if (mon.value("name").toString() == monitorName && mon.value("disabled", false).toBool()) {
            setError(tr("This display is off. Turn it on before making it the default."));
            return;
        }
    }
    if (!writePreference(QStringLiteral("primary-monitor"), monitorName.toUtf8() + '\n')) {
        setError(tr("Couldn't save the default display. Check that ~/.config/omagami is writable."));
        return;
    }
    setError({});
    m_primaryMonitor = monitorName;
    updateMonitorBarSettings();

    // Set XWayland primary output (when xrandr is installed) and focus the default display.
    if (!QStandardPaths::findExecutable(QStringLiteral("xrandr")).isEmpty())
        QProcess::startDetached(QStringLiteral("xrandr"), {QStringLiteral("--output"), monitorName, QStringLiteral("--primary")});
    hyprctl({"dispatch", "focusmonitor", monitorName}, [](bool, const QByteArray &) {});
}

QString Backend::normalizeThemeAnimationMode(const QString &mode) {
    const QString clean = mode.trimmed().toLower();
    if (clean == QLatin1String("boot-only") || clean == QLatin1String("off"))
        return clean;
    return QStringLiteral("all");
}

void Backend::readWallpaperColors() {
    QString mode = QString::fromUtf8(readPreference(m_wallColorsModeFile)).trimmed();
    if (mode != QLatin1String("omagami") && mode != QLatin1String("system"))
        mode = QStringLiteral("off");
    const bool installed = !QStandardPaths::findExecutable(QStringLiteral("matugen")).isEmpty();
    // A choice waiting on a terminal (installing or removing Matugen) is done
    // once the mode it asked for is in place, or Matugen's state says it gave up.
    QString pending = m_wallpaperColorsPending;
    if (pending == mode)
        pending.clear();
    if (mode == m_wallpaperColors && installed == m_matugenInstalled && pending == m_wallpaperColorsPending)
        return;
    m_wallpaperColors = mode;
    m_matugenInstalled = installed;
    m_wallpaperColorsPending = pending;
    emit wallpaperColorsChanged();
}

void Backend::setWallpaperColors(const QString &mode) {
    if (mode != QLatin1String("off") && mode != QLatin1String("omagami") && mode != QLatin1String("system"))
        return;
    readWallpaperColors();
    if (mode == m_wallpaperColors && m_wallpaperColorsPending.isEmpty())
        return;
    if (!QFileInfo(m_wallColorsScript).isExecutable())
        return;
    // Installing Matugen, or removing the copy Omagami installed, asks for a
    // password, so that runs in a terminal; anything else runs quietly.
    const bool needsTerminal = (mode != QLatin1String("off") && !m_matugenInstalled)
        || (mode == QLatin1String("off") && QFileInfo::exists(m_wallColorsOursFile));
    if (needsTerminal) {
        const QString quoted = QStringLiteral("'") + QString(m_wallColorsScript).replace("'", "'\\''") + QStringLiteral("'");
        QProcess::startDetached(QStringLiteral("omarchy-launch-floating-terminal-with-presentation"),
                                {quoted + QStringLiteral(" set ") + mode});
        m_wallpaperColorsPending = mode;
        emit wallpaperColorsChanged();
        // Closing the terminal without finishing leaves things as they were.
        QTimer::singleShot(180000, this, [this, mode] {
            if (m_wallpaperColorsPending != mode)
                return;
            m_wallpaperColorsPending.clear();
            m_wallpaperColors = QStringLiteral("__");
            readWallpaperColors();
        });
        return;
    }
    m_wallpaperColorsPending = mode;
    emit wallpaperColorsChanged();
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process] {
        process->deleteLater();
        m_wallpaperColorsPending.clear();
        m_wallpaperColors = QStringLiteral("__");
        readWallpaperColors();
    });
    process->start(m_wallColorsScript, {QStringLiteral("set"), mode});
}

void Backend::setDesktopStyle(const QString &style) {
    if (style != QLatin1String("omagami") && style != QLatin1String("stock"))
        return;
    if (m_desktopStylePending || style == m_desktopStyle)
        return;
    const QString marker = m_directory + "/stock-tiling";
    if (m_isolatedTest || !QFileInfo(m_desktopStyleScript).isExecutable()) {
        // Tests, and a build run before install: only the choice is kept.
        if (style == QLatin1String("stock"))
            writePreference(QStringLiteral("stock-tiling"), "1\n");
        else
            QFile::remove(marker);
        m_desktopStyle = style;
        emit desktopStyleChanged();
        return;
    }
    m_desktopStylePending = true;
    emit desktopStyleChanged();
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, marker] {
        process->deleteLater();
        m_desktopStylePending = false;
        m_desktopStyle = QFileInfo::exists(marker) ? QStringLiteral("stock") : QStringLiteral("omagami");
        emit desktopStyleChanged();
        refresh();
    });
    process->start(m_desktopStyleScript, {QStringLiteral("set"), style});
}

void Backend::watchThemeFiles() {
    const auto existing = m_themeWatcher.files() + m_themeWatcher.directories();
    if (!existing.isEmpty())
        m_themeWatcher.removePaths(existing);

    QStringList candidates;
    for (const auto &target : {m_currentThemeNameFile, m_currentBackgroundLink, m_userThemesDir, m_introsOffFile,
                               m_wallColorsModeFile}) {
        if (target.isEmpty())
            continue;
        if (QFileInfo::exists(target)) {
            candidates << target;
            if (!QFileInfo(target).isDir())
                candidates << QFileInfo(target).absolutePath();
            continue;
        }
        QString ancestor = target;
        while (!QFileInfo::exists(ancestor) && ancestor != QLatin1String("/"))
            ancestor = QFileInfo(ancestor).absolutePath();
        candidates << ancestor;
    }
    candidates.removeDuplicates();
    for (const auto &path : candidates) {
        if (!path.isEmpty() && QFileInfo::exists(path))
            m_themeWatcher.addPath(path);
    }
}

bool Backend::applyIntroToggleFile(bool disableIntros) {
    if (m_introsOffFile.isEmpty())
        return false;
    if (disableIntros) {
        const QString parentDir = QFileInfo(m_introsOffFile).absolutePath();
        if (!QDir().mkpath(parentDir))
            return false;
        QFile file(m_introsOffFile);
        if (!file.exists()) {
            if (!file.open(QIODevice::WriteOnly))
                return false;
            file.close();
        }
        return true;
    }
    if (QFileInfo::exists(m_introsOffFile))
        return QFile::remove(m_introsOffFile);
    return true;
}

void Backend::refreshThemes() {
    QFile nameFile(m_currentThemeNameFile);
    const QString currentSlug = nameFile.open(QIODevice::ReadOnly)
                                    ? QString::fromUtf8(nameFile.read(256)).trimmed()
                                    : QString{};
    const QFileInfo bgInfo(m_currentBackgroundLink);
    const QString currentBg = bgInfo.exists() ? bgInfo.canonicalFilePath() : QString{};

    QSet<QString> stockSlugs;
    QHash<QString, QString> stockDirs;
    QStringList stockBases;
    if (!m_stockThemesDir.isEmpty())
        stockBases << m_stockThemesDir;
    if (!m_packagedThemesDir.isEmpty() && m_packagedThemesDir != m_stockThemesDir)
        stockBases << m_packagedThemesDir;
    for (const QString &base : stockBases) {
        QDir dir(base);
        if (!dir.exists())
            continue;
        for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
            const QString slug = entry.fileName();
            if (!isValidThemeSlug(slug))
                continue;
            stockSlugs.insert(slug);
            if (!stockDirs.contains(slug))
                stockDirs.insert(slug, entry.absoluteFilePath());
        }
    }

    QSet<QString> userSlugs;
    QHash<QString, QString> userDirs;
    if (!m_userThemesDir.isEmpty()) {
        QDir dir(m_userThemesDir);
        if (dir.exists()) {
            for (const QFileInfo &entry : dir.entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name)) {
                const QString slug = entry.fileName();
                if (!isValidThemeSlug(slug))
                    continue;
                userSlugs.insert(slug);
                userDirs.insert(slug, entry.absoluteFilePath());
            }
        }
    }

    QSet<QString> allSlugs = stockSlugs;
    allSlugs.unite(userSlugs);

    QVariantList list;
    list.reserve(allSlugs.size());

    auto collectBackgrounds = [&](const QString &slug, const QString &userDir, const QString &stockDir,
                                  const QSet<QString> &introStems, const QSet<QString> &loopStems,
                                  bool detailed) {
        QVariantList bgs;
        QSet<QString> seenNames;
        const QString currentBgFileName = currentBg.isEmpty() ? QString{} : QFileInfo(currentBg).fileName();
        const QStringList bgDirs = {
            m_userBackgroundsDir.isEmpty() ? QString{} : (m_userBackgroundsDir + '/' + slug),
            userDir.isEmpty() ? QString{} : (userDir + QStringLiteral("/backgrounds")),
            stockDir.isEmpty() ? QString{} : (stockDir + QStringLiteral("/backgrounds")),
        };
        for (const QString &bgDirPath : bgDirs) {
            if (bgDirPath.isEmpty())
                continue;
            QDir bgDir(bgDirPath);
            if (!bgDir.exists())
                continue;
            const auto entries = bgDir.entryInfoList(QDir::Files | QDir::Readable, QDir::Name);
            for (const QFileInfo &fi : entries) {
                const QString fname = fi.fileName();
                if (!isWallpaperFileName(fname))
                    continue;
                if (fname.compare(QStringLiteral("omarchy.webp"), Qt::CaseInsensitive) == 0 && entries.size() > 1)
                    continue;
                if (seenNames.contains(fname))
                    continue;
                seenNames.insert(fname);

                const QString absPath = fi.absoluteFilePath();
                const bool isVideo = isVideoFileName(fname);
                if (!detailed) {
                    bgs.append(QVariantMap{
                        {"path", absPath},
                        {"isVideo", isVideo},
                    });
                    continue;
                }
                const QString stem = fi.completeBaseName();
                const QString canonical = fi.canonicalFilePath().isEmpty() ? absPath : fi.canonicalFilePath();
                const bool active = !currentBg.isEmpty()
                                    && (canonical == currentBg || currentBgFileName == fname);
                bgs.append(QVariantMap{
                    {"path", absPath},
                    {"fileUrl", QUrl::fromLocalFile(absPath).toString()},
                    {"name", prettyWallpaperName(fname)},
                    {"fileName", fname},
                    {"isVideo", isVideo},
                    {"hasIntro", introStems.contains(stem)},
                    {"hasLoop", loopStems.contains(stem)},
                    {"active", active},
                    // Built-in themes are read-only; your own folders aren't.
                    {"removable", bgDirPath != stockDir + QStringLiteral("/backgrounds")
                                      && QFileInfo(bgDirPath).isWritable()},
                });
            }
        }
        return bgs;
    };

    QVariantList currentBgs;
    for (const QString &slug : allSlugs) {
        const bool inStock = stockSlugs.contains(slug);
        const bool inUser = userSlugs.contains(slug);
        const QString userDir = userDirs.value(slug);
        const QString stockDir = stockDirs.value(slug);
        const QString source = (inStock && inUser) ? QStringLiteral("overlay")
                             : inUser ? QStringLiteral("custom")
                                      : QStringLiteral("stock");

        QString colorsPath;
        if (inUser && QFileInfo::exists(userDir + QStringLiteral("/colors.toml")))
            colorsPath = userDir + QStringLiteral("/colors.toml");
        else if (inStock && QFileInfo::exists(stockDir + QStringLiteral("/colors.toml")))
            colorsPath = stockDir + QStringLiteral("/colors.toml");

        const Theme::Palette palette = colorsPath.isEmpty() ? Theme::Palette{} : Theme::readThemeColors(colorsPath);
        const QColor bg = palette.colors.value(QStringLiteral("background"), QColor(QStringLiteral("#1e1e2e")));
        const QColor fg = palette.colors.value(QStringLiteral("foreground"), QColor(QStringLiteral("#cdd6f4")));
        const QColor acc = palette.colors.value(QStringLiteral("accent"), QColor(QStringLiteral("#7aa2f7")));

        QStringList swatches;
        for (const auto &key : {"accent", "red", "green", "yellow", "blue", "magenta", "cyan"}) {
            const QColor c = palette.colors.value(QLatin1String(key));
            if (c.isValid()) {
                const QString hex = c.name(QColor::HexRgb);
                if (!swatches.contains(hex))
                    swatches << hex;
            }
            if (swatches.size() >= 6)
                break;
        }
        if (swatches.isEmpty())
            swatches << acc.name(QColor::HexRgb);

        QString preview = findThemePreviewIn(userDir);
        if (preview.isEmpty())
            preview = findThemePreviewIn(stockDir);

        QSet<QString> introStems = collectVideoStems(userDir.isEmpty() ? QString{} : (userDir + QStringLiteral("/backgrounds/intros")));
        introStems.unite(collectVideoStems(stockDir.isEmpty() ? QString{} : (stockDir + QStringLiteral("/backgrounds/intros"))));
        QSet<QString> loopStems = collectVideoStems(userDir.isEmpty() ? QString{} : (userDir + QStringLiteral("/backgrounds/loops")));
        loopStems.unite(collectVideoStems(stockDir.isEmpty() ? QString{} : (stockDir + QStringLiteral("/backgrounds/loops"))));
        const bool hasIntro = !introStems.isEmpty();
        const bool hasLoop = !loopStems.isEmpty();

        const bool isCurrent = (slug == currentSlug);
        const QVariantList bgs = collectBackgrounds(slug, userDir, stockDir, introStems, loopStems, isCurrent);
        if (isCurrent)
            currentBgs = bgs;
        if (preview.isEmpty() && !bgs.isEmpty()) {
            for (const auto &bv : bgs) {
                const auto bm = bv.toMap();
                if (!bm.value("isVideo").toBool()) {
                    preview = bm.value("path").toString();
                    break;
                }
            }
        }

        list.append(QVariantMap{
            {"slug", slug},
            {"name", prettyThemeName(slug)},
            {"source", source},
            // Built-in themes can be set aside too, and put back later.
            {"removable", source == QLatin1String("custom") || source == QLatin1String("stock")},
            {"hidden", source == QLatin1String("stock") && m_hiddenThemes.contains(slug)},
            {"light", palette.light},
            {"background", bg.name(QColor::HexRgb)},
            {"foreground", fg.name(QColor::HexRgb)},
            {"accent", acc.name(QColor::HexRgb)},
            {"swatches", swatches},
            {"previewPath", preview},
            {"previewUrl", preview.isEmpty() ? QString{} : QUrl::fromLocalFile(preview).toString()},
            {"hasIntro", hasIntro},
            {"hasLoop", hasLoop},
            {"backgroundCount", bgs.size()},
            {"active", isCurrent},
        });
    }

    std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("name").toString().compare(b.toMap().value("name").toString(), Qt::CaseInsensitive) < 0;
    });

    m_currentTheme = currentSlug;
    m_currentBackground = currentBg;
    m_themes = list;
    m_currentThemeBackgrounds = currentBgs;
    emit themesChanged();
    // Downloads live in the current theme's folder, and one may be the wallpaper.
    refreshWallhavenLibrary();
    if (!m_catalogThemes.isEmpty())
        patchCatalogFlags();
    else if (!m_catalogRawJson.isEmpty())
        rebuildCatalogFromRaw();
    probeOweStatus();
}

void Backend::patchCatalogFlags() {
    QSet<QString> installed;
    for (const auto &v : m_themes)
        installed.insert(v.toMap().value("slug").toString());
    bool anyChanged = false;
    for (auto &v : m_catalogThemes) {
        auto m = v.toMap();
        const QString slug = m.value("slug").toString();
        const QString derivedSlug = m.value("installedSlug").toString();
        const QString matchSlug = installed.contains(slug) ? slug
            : (!derivedSlug.isEmpty() && installed.contains(derivedSlug) ? derivedSlug : QString{});
        const bool isInstalled = !matchSlug.isEmpty();
        const bool isActive = isInstalled && matchSlug == m_currentTheme;
        if (m.value("installed").toBool() != isInstalled || m.value("active").toBool() != isActive) {
            m.insert("installed", isInstalled);
            m.insert("active", isActive);
            v = m;
            anyChanged = true;
        }
    }
    if (anyChanged)
        emit catalogChanged();
}

void Backend::probeOweStatus() {
    if (m_mode != Mode::Full || m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;
    const QString &owe = cachedOweExecutable();
    if (owe.isEmpty())
        return;
    runCommand(owe, {QStringLiteral("status")}, [this](bool ok, const QByteArray &out) {
        bool playing = false;
        if (ok) {
            const auto obj = QJsonDocument::fromJson(out).object();
            const bool paused = obj.value("paused").toBool(false) || obj.value("manual_pause").toBool(false);
            const bool isVideo = obj.value("source_kind").toString() == QLatin1String("video")
                                 || obj.value("loaded_kind").toString() == QLatin1String("video");
            playing = isVideo && !paused;
        }
        if (m_themeLoopActive != playing) {
            m_themeLoopActive = playing;
            emit themeAnimationChanged();
        }
    });
}

void Backend::applyTheme(const QString &slug) {
    if (!isValidThemeSlug(slug)) {
        setError(tr("That theme name isn't valid. Pick the theme from the list instead."));
        return;
    }
    if (!m_themeBusySlug.isEmpty())
        return;
    setError({});
    m_themeBusySlug = slug;
    emit themesChanged();

    if (m_isolatedTest) {
        m_currentTheme = slug;
        m_themeBusySlug.clear();
        refreshThemes();
        return;
    }

    runCommand(QStringLiteral("omarchy-theme-set"), {slug}, [this](bool ok, const QByteArray &) {
        m_themeBusySlug.clear();
        if (!ok) {
            setError(tr("Couldn't apply that theme. Try again, or run omarchy-theme-set in a terminal to see why."));
            emit themesChanged();
            return;
        }
        syncLauncherGlass();
        applyThemeAnimationPolicy(true);
        refreshThemes();
    }, 15000);
}

void Backend::setBackground(const QString &path) {
    if (path.isEmpty() || !QFileInfo::exists(path)) {
        setError(tr("That wallpaper file is gone; it may have been moved or deleted. Pick another one."));
        return;
    }
    setError({});
    if (m_isolatedTest) {
        m_currentBackground = path;
        emit themesChanged();
        return;
    }
    runCommand(QStringLiteral("omarchy-theme-bg-set"), {path}, [this](bool ok, const QByteArray &) {
        if (!ok) {
            setError(tr("Couldn't change the wallpaper. Try again, or pick a different one."));
            return;
        }
        applyThemeAnimationPolicy(true);
        QTimer::singleShot(350, this, &Backend::refreshThemes);
    });
}

void Backend::nextBackground() {
    setError({});
    if (m_isolatedTest)
        return;
    runCommand(QStringLiteral("omarchy-theme-bg-next"), {}, [this](bool ok, const QByteArray &) {
        if (!ok) {
            setError(tr("Couldn't switch to the next wallpaper. Check the theme has a backgrounds folder."));
            return;
        }
        applyThemeAnimationPolicy(true);
        QTimer::singleShot(350, this, &Backend::refreshThemes);
    });
}

void Backend::removeBackground(const QString &path) {
    // Only files in the current theme's own folders: yours, or a theme you installed.
    const QFileInfo info(path);
    QStringList allowed;
    if (!m_currentTheme.isEmpty() && !m_currentTheme.contains('/') && !m_currentTheme.startsWith('.')) {
        if (!m_userBackgroundsDir.isEmpty())
            allowed << QFileInfo(m_userBackgroundsDir + '/' + m_currentTheme).canonicalFilePath();
        if (!m_userThemesDir.isEmpty())
            allowed << QFileInfo(m_userThemesDir + '/' + m_currentTheme + QStringLiteral("/backgrounds")).canonicalFilePath();
    }
    allowed.removeAll(QString());
    if (info.isSymLink() || !info.isFile() || !isWallpaperFileName(info.fileName())
        || !allowed.contains(QFileInfo(info.absolutePath()).canonicalFilePath())) {
        setError(tr("This wallpaper comes with a built-in theme and can't be removed."));
        return;
    }
    if (m_currentThemeBackgrounds.size() <= 1) {
        setError(tr("A theme needs at least one wallpaper. Add another before removing this one."));
        return;
    }
    const bool wasActive = !m_currentBackground.isEmpty() && info.canonicalFilePath() == m_currentBackground;
    if (!QFile::remove(info.absoluteFilePath())) {
        setError(tr("Couldn't remove that wallpaper. Check you have permission to change the theme folder."));
        return;
    }
    setError({});
    refreshWallhavenLibrary();
    // The background link would point at nothing: move on to the next one.
    if (wasActive)
        nextBackground();
    else
        refreshThemes();
}

void Backend::setDockSetting(const QString &key, const QString &value, const QString &monitorName) {
    static const QHash<QString, QStringList> choices{
        {QStringLiteral("position"), {"top", "bottom", "left", "right"}},
        {QStringLiteral("visibility"), {"always", "first-app", "hidden", "off"}},
        {QStringLiteral("background"), {"auto", "glassy", "none"}},
    };
    if (!choices.value(key).contains(value))
        return;
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the dock settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    QJsonObject dock = config.value("dock").toObject();
    QJsonObject monitors = dock.value("monitors").toObject();
    if (monitorName.isEmpty()) {
        // Every display: the dock's own setting, and no display keeps another.
        dock.insert(key, value);
        for (auto it = monitors.begin(); it != monitors.end(); ++it) {
            QJsonObject own = it.value().toObject();
            own.remove(key);
            it.value() = own;
        }
    } else {
        QJsonObject own = monitors.value(monitorName).toObject();
        own.insert(key, value);
        monitors.insert(monitorName, own);
    }
    for (auto it = monitors.begin(); it != monitors.end();)
        it = it.value().toObject().isEmpty() ? monitors.erase(it) : std::next(it);
    if (monitors.isEmpty())
        dock.remove("monitors");
    else
        dock.insert("monitors", monitors);
    config.insert("dock", dock);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't save the dock settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
}

void Backend::syncDockToAll(const QString &monitorName) {
    // Every display takes the settings this one has now.
    bool parseError = false;
    QJsonObject config = readShellConfig(&parseError);
    if (parseError) {
        setError(tr("Couldn't save the dock settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    QJsonObject dock = config.value("dock").toObject();
    const QJsonObject own = dock.value("monitors").toObject().value(monitorName).toObject();
    for (auto it = own.begin(); it != own.end(); ++it)
        dock.insert(it.key(), it.value());
    dock.remove("monitors");
    config.insert("dock", dock);
    if (!writeShellConfig(config)) {
        setError(tr("Couldn't save the dock settings. Check that the Omarchy shell config is writable and try again."));
        return;
    }
    setError({});
    updateMonitorBarSettings();
}

void Backend::refreshCurrentTheme() {
    setError({});
    if (m_isolatedTest)
        return;
    runCommand(QStringLiteral("omarchy-theme-refresh"), {}, [this](bool ok, const QByteArray &) {
        if (!ok) {
            setError(tr("Couldn't refresh the current theme. Try switching to it again from Installed."));
            return;
        }
        syncLauncherGlass();
        applyThemeAnimationPolicy(false);
        refreshThemes();
    }, 15000);
}

void Backend::runThemeInstall(const QString &busyKey, const QString &gitUrl) {
    if (!m_themeBusySlug.isEmpty())
        return;
    setError({});
    m_themeBusySlug = busyKey;
    emit themesChanged();

    if (m_isolatedTest) {
        m_themeBusySlug.clear();
        emit themesChanged();
        return;
    }

    m_themeCancelled = false;
    m_themeProcess = runCommand(QStringLiteral("omarchy-theme-install"), {gitUrl}, [this](bool ok, const QByteArray &) {
        m_themeBusySlug.clear();
        m_themeProcess.clear();
        if (m_themeCancelled) {
            m_themeCancelled = false;
            emit themesChanged();
            refreshThemes();
            return;
        }
        if (!ok) {
            setError(tr("Couldn't install the theme from that repository. Check the link points to an Omarchy theme and try again."));
            emit themesChanged();
            return;
        }
        syncLauncherGlass();
        applyThemeAnimationPolicy(true);
        refreshThemes();
    }, 120000, true);
    emit themesChanged();
}

bool Backend::themeInstalling() const {
    return m_themeLookup || (m_themeProcess && m_themeProcess->state() != QProcess::NotRunning);
}

void Backend::cancelThemeInstall() {
    if (m_themeLookup) {
        m_themeCancelled = true;
        m_themeLookup->abort();
        return;
    }
    if (!m_themeProcess || m_themeProcess->state() == QProcess::NotRunning)
        return;
    m_themeCancelled = true;
    const qint64 pid = m_themeProcess->processId();
    if (pid > 0)
        ::kill(-static_cast<pid_t>(pid), SIGTERM);
    // Anything that ignores SIGTERM is stopped for good shortly after.
    QPointer<QProcess> process = m_themeProcess;
    QTimer::singleShot(3000, this, [process, pid] {
        if (process && process->state() != QProcess::NotRunning && pid > 0)
            ::kill(-static_cast<pid_t>(pid), SIGKILL);
    });
}

void Backend::installTheme(const QString &gitUrl) {
    const QString trimmed = gitUrl.trimmed();
    const QString pageSlug = extractOmarchyThemePageSlug(trimmed);
    if (!pageSlug.isEmpty()) {
        for (const auto &v : m_catalogThemes) {
            const auto m = v.toMap();
            if (m.value("slug").toString().compare(pageSlug, Qt::CaseInsensitive) == 0) {
                const QString repoUrl = m.value("gitUrl").toString();
                if (!repoUrl.isEmpty()) {
                    runThemeInstall(m.value("slug").toString(), repoUrl);
                    return;
                }
            }
        }
        if (m_isolatedTest) {
            setError({});
            return;
        }
        if (!m_themeBusySlug.isEmpty())
            return;
        setError({});
        m_themeBusySlug = pageSlug;
        emit themesChanged();

        QNetworkRequest req(QUrl(QStringLiteral("https://omarchytheme.com/api/v1/themes/%1.json").arg(pageSlug)));
        req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Omagami/0.1"));
        req.setTransferTimeout(15000);
        auto *reply = m_network.get(req);
        m_themeCancelled = false;
        m_themeLookup = reply;
        emit themesChanged();
        connect(reply, &QNetworkReply::finished, this, [this, reply, pageSlug] {
            reply->deleteLater();
            m_themeLookup.clear();
            const QByteArray body = reply->read(524288);
            const auto err = reply->error();
            m_themeBusySlug.clear();
            emit themesChanged();
            if (m_themeCancelled) {
                m_themeCancelled = false;
                return;
            }
            if (err != QNetworkReply::NoError) {
                setError(tr("Couldn't reach omarchytheme.com to look up that theme. Check your connection and try again."));
                return;
            }
            const auto obj = QJsonDocument::fromJson(body).object();
            const QString repoUrl = extractCatalogGitUrl(obj);
            if (repoUrl.isEmpty()) {
                setError(tr("This theme can't be installed from here: omarchytheme.com doesn't list a Git repository for it. Open its page and install it by hand."));
                return;
            }
            runThemeInstall(pageSlug, repoUrl);
        });
        return;
    }

    if (!isValidGitUrl(trimmed)) {
        setError(tr("That isn't a link Omagami can install from. Paste a Git repository URL or an omarchytheme.com/themes/… page."));
        return;
    }
    runThemeInstall(QStringLiteral("__install__"), trimmed);
}

void Backend::installCatalogTheme(const QString &slug, const QString &gitUrl) {
    const QString trimmed = gitUrl.trimmed();
    if (!isValidGitUrl(trimmed) || trimmed.contains(QLatin1String("/tree/"))
        || trimmed.contains(QLatin1String("/blob/"))) {
        setError(tr("This theme can't be installed from here: omarchytheme.com doesn't list a Git repository for it. Open its page and install it by hand."));
        return;
    }
    const QString busyKey = isValidThemeSlug(slug) ? slug : QStringLiteral("__install__");
    runThemeInstall(busyKey, trimmed);
}

QString Backend::deriveInstalledSlug(const QString &gitUrl) {
    QString repoPath = gitUrl.trimmed();
    while (repoPath.endsWith('/'))
        repoPath.chop(1);
    if (!repoPath.contains(QLatin1String("://"))) {
        const qsizetype colon = repoPath.indexOf(':');
        if (colon > 0 && !repoPath.left(colon).contains('/'))
            repoPath = repoPath.mid(colon + 1);
    }
    const qsizetype slash = repoPath.lastIndexOf('/');
    QString base = slash >= 0 ? repoPath.mid(slash + 1) : repoPath;
    if (base.endsWith(QLatin1String(".git"), Qt::CaseInsensitive))
        base.chop(4);
    if (base.startsWith(QLatin1String("omarchy-"), Qt::CaseInsensitive))
        base = base.mid(8);
    if (base.endsWith(QLatin1String("-theme"), Qt::CaseInsensitive))
        base.chop(6);
    base = base.toLower();
    static const QRegularExpression validRx(R"(\A[a-z0-9_][a-z0-9._+-]{0,63}\z)");
    return validRx.match(base).hasMatch() ? base : QString{};
}

QVariantList Backend::parseThemeCatalogJson(const QByteArray &data,
                                            const QSet<QString> &installedSlugs,
                                            const QString &currentTheme) {
    const auto doc = QJsonDocument::fromJson(data);
    QJsonArray rawThemes;
    if (doc.isObject())
        rawThemes = doc.object().value(QStringLiteral("themes")).toArray();
    else if (doc.isArray())
        rawThemes = doc.array();
    if (rawThemes.isEmpty())
        return {};

    QVariantList out;
    out.reserve(std::min<qsizetype>(rawThemes.size(), 2000));

    for (qsizetype i = 0; i < rawThemes.size() && out.size() < 2000; ++i) {
        const auto obj = rawThemes.at(i).toObject();
        if (obj.value(QStringLiteral("builtin")).toBool(false))
            continue;
        const QString slug = obj.value(QStringLiteral("slug")).toString().trimmed();
        if (!isValidThemeSlug(slug))
            continue;
        const QString gitUrl = extractCatalogGitUrl(obj);
        if (gitUrl.isEmpty())
            continue;
        const QString installedSlug = deriveInstalledSlug(gitUrl);
        if (installedSlug.isEmpty())
            continue;

        const QString name = obj.value(QStringLiteral("name")).toString().trimmed().left(80);
        const QString author = obj.value(QStringLiteral("author")).toString().trimmed().left(60);
        const QString desc = obj.value(QStringLiteral("description")).toString().trimmed().left(180);
        const QString hue = obj.value(QStringLiteral("primary_hue")).toString().trimmed().toLower().left(24);
        const QString updatedAt = obj.value(QStringLiteral("updated_at")).toString().trimmed().left(32);
        const int stars = std::max(0, obj.value(QStringLiteral("stars")).toInt(0));

        const auto colors = obj.value(QStringLiteral("colors")).toObject();
        const QString bgHex = cleanColorHex(colors.value(QStringLiteral("background")).toString(), QStringLiteral("#1e1e2e"));
        const QString fgHex = cleanColorHex(colors.value(QStringLiteral("foreground")).toString(), QStringLiteral("#cdd6f4"));
        const QString accHex = cleanColorHex(colors.value(QStringLiteral("accent")).toString(), QStringLiteral("#7aa2f7"));

        const QColor bgColor(bgHex);
        const double luma = 0.2126 * bgColor.redF() + 0.7152 * bgColor.greenF() + 0.0722 * bgColor.blueF();
        const bool light = luma > 0.5;
        const bool oled = bgColor.red() <= 10 && bgColor.green() <= 10 && bgColor.blue() <= 10;

        QStringList swatches;
        swatches << accHex;
        for (const auto &key : {"color1", "color2", "color3", "color4", "color5", "color6"}) {
            const QString hex = cleanColorHex(colors.value(QLatin1String(key)).toString(), {});
            if (!hex.isEmpty() && !swatches.contains(hex))
                swatches << hex;
            if (swatches.size() >= 6)
                break;
        }

        QString previewUrl = obj.value(QStringLiteral("preview_url")).toString().trimmed();
        if (!previewUrl.startsWith(QLatin1String("https://")) || previewUrl.size() > 512)
            previewUrl.clear();

        QString pageUrl = obj.value(QStringLiteral("page_url")).toString().trimmed();
        if (!pageUrl.startsWith(QLatin1String("https://omarchytheme.com/")) || pageUrl.size() > 256)
            pageUrl = QStringLiteral("https://omarchytheme.com/themes/%1/").arg(slug);

        const bool installed = installedSlugs.contains(installedSlug) || installedSlugs.contains(slug);
        const bool active = !currentTheme.isEmpty() && (installedSlug == currentTheme || slug == currentTheme);

        out.append(QVariantMap{
            {"slug", slug},
            {"installedSlug", installedSlugs.contains(slug) ? slug : installedSlug},
            {"name", name.isEmpty() ? prettyThemeName(slug) : name},
            {"author", author},
            {"description", desc},
            {"stars", stars},
            {"hue", hue},
            {"updatedAt", updatedAt},
            {"gitUrl", gitUrl},
            {"previewUrl", previewUrl},
            {"pageUrl", pageUrl},
            {"background", bgHex},
            {"foreground", fgHex},
            {"accent", accHex},
            {"swatches", swatches},
            {"light", light},
            {"oled", oled},
            {"installed", installed},
            {"active", active},
        });
    }

    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const auto ma = a.toMap();
        const auto mb = b.toMap();
        const int sa = ma.value("stars").toInt();
        const int sb = mb.value("stars").toInt();
        if (sa != sb)
            return sa > sb;
        return ma.value("name").toString().compare(mb.value("name").toString(), Qt::CaseInsensitive) < 0;
    });

    return out;
}

void Backend::rebuildCatalogFromRaw() {
    QSet<QString> installedSlugs;
    for (const auto &v : m_themes)
        installedSlugs.insert(v.toMap().value("slug").toString());
    m_catalogThemes = parseThemeCatalogJson(m_catalogRawJson, installedSlugs, m_currentTheme);
    emit catalogChanged();
}

void Backend::fetchThemeCatalog(bool forceRefresh) {
    if (m_catalogLoading)
        return;

    if (!forceRefresh && !m_catalogRawJson.isEmpty())
        return;

    // Serve warm cache (< 6 hours old) immediately when not forcing refresh.
    if (!forceRefresh && !m_catalogCacheFile.isEmpty()) {
        const QFileInfo fi(m_catalogCacheFile);
        if (fi.exists() && fi.size() > 0 && fi.size() <= 5 * 1024 * 1024
            && fi.lastModified().secsTo(QDateTime::currentDateTime()) < 6 * 3600) {
            QFile cached(m_catalogCacheFile);
            if (cached.open(QIODevice::ReadOnly)) {
                const QByteArray raw = cached.read(5 * 1024 * 1024);
                if (!raw.isEmpty()) {
                    m_catalogRawJson = raw;
                    m_catalogError.clear();
                    rebuildCatalogFromRaw();
                    if (!m_catalogThemes.isEmpty())
                        return;
                }
            }
        }
    }

    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;

    if (m_catalogReply) {
        auto *old = m_catalogReply.data();
        m_catalogReply.clear();
        old->disconnect(this);
        old->abort();
        old->deleteLater();
    }

    m_catalogLoading = true;
    m_catalogError.clear();
    emit catalogChanged();

    QNetworkRequest req(QUrl(QStringLiteral("https://omarchytheme.com/api/v1/themes.json")));
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Omagami/0.1"));
    req.setTransferTimeout(15000);
    m_catalogReply = m_network.get(req);
    connect(m_catalogReply, &QNetworkReply::finished, this, [this] {
        auto *reply = m_catalogReply.data();
        m_catalogReply.clear();
        m_catalogLoading = false;
        if (!reply) {
            emit catalogChanged();
            return;
        }
        reply->deleteLater();
        if (reply->error() != QNetworkReply::NoError) {
            m_catalogError = tr("Couldn't reach omarchytheme.com. Check your connection, then press Refresh.");
            emit catalogChanged();
            return;
        }
        const QByteArray payload = reply->read(5 * 1024 * 1024 + 1);
        if (payload.isEmpty() || payload.size() > 5 * 1024 * 1024) {
            m_catalogError = tr("Couldn't reach omarchytheme.com. Check your connection, then press Refresh.");
            emit catalogChanged();
            return;
        }
        m_catalogRawJson = payload;
        m_catalogError.clear();
        rebuildCatalogFromRaw();
        if (m_catalogThemes.isEmpty()) {
            m_catalogError = tr("omarchytheme.com didn't list any themes that can be installed from here. Try Refresh later.");
            emit catalogChanged();
            return;
        }
        if (!m_catalogCacheFile.isEmpty()) {
            QDir().mkpath(QFileInfo(m_catalogCacheFile).absolutePath());
            QSaveFile cacheOut(m_catalogCacheFile);
            if (cacheOut.open(QIODevice::WriteOnly)) {
                cacheOut.write(payload);
                cacheOut.commit();
            }
        }
    });
}

void Backend::restoreTheme(const QString &slug) {
    if (!m_hiddenThemes.removeAll(slug))
        return;
    saveSettings();
    refreshThemes();
}

void Backend::removeTheme(const QString &slug) {
    if (!isValidThemeSlug(slug)) {
        setError(tr("That theme name isn't valid. Pick the theme from the list instead."));
        return;
    }
    bool removable = false;
    QString source;
    for (const auto &v : m_themes) {
        const auto m = v.toMap();
        if (m.value("slug").toString() == slug) {
            removable = m.value("removable").toBool();
            source = m.value("source").toString();
            break;
        }
    }
    if (!removable) {
        setError(tr("This theme can't be removed."));
        return;
    }
    // A built-in theme ships with Omarchy, so it's set aside rather than
    // deleted, ready to be put back.
    if (source == QLatin1String("stock")) {
        if (slug == m_currentTheme) {
            setError(tr("Switch to another theme before removing this one."));
            return;
        }
        if (!m_hiddenThemes.contains(slug)) {
            m_hiddenThemes.append(slug);
            saveSettings();
        }
        setError({});
        refreshThemes();
        return;
    }
    if (!m_themeBusySlug.isEmpty())
        return;
    setError({});
    m_themeBusySlug = slug;
    emit themesChanged();

    if (m_isolatedTest) {
        m_themeBusySlug.clear();
        refreshThemes();
        return;
    }

    runCommand(QStringLiteral("omarchy-theme-remove"), {slug}, [this](bool ok, const QByteArray &) {
        m_themeBusySlug.clear();
        if (!ok) {
            setError(tr("Couldn't remove that theme. It may be in use by another program; try again in a moment."));
            emit themesChanged();
            return;
        }
        refreshThemes();
    });
}

void Backend::setThemeAnimationMode(const QString &mode) {
    const QString normalized = normalizeThemeAnimationMode(mode);
    if (normalized != mode.trimmed().toLower() && mode.trimmed().toLower() != QLatin1String("all"))
        return;
    if (m_themeAnimationMode == normalized) {
        applyThemeAnimationPolicy(false);
        return;
    }
    if (!writePreference(QStringLiteral("theme-animation-mode"), normalized.toLatin1() + '\n')) {
        setError(tr("Couldn't save your settings. Check that ~/.config/omagami is writable and try again."));
        return;
    }
    m_themeAnimationMode = normalized;
    saveSettings();
    setError({});
    applyThemeAnimationPolicy(false);
    emit themeAnimationChanged();
    emit settingsChanged();
}

void Backend::applyThemeAnimationPolicy(bool waitForIntro) {
    applyIntroToggleFile(m_themeAnimationMode == QLatin1String("off"));
    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT"))
        return;
    if (cachedOweExecutable().isEmpty())
        return;

    const int gen = ++m_policyGeneration;
    if (m_policyProcess) {
        auto *old = m_policyProcess.data();
        m_policyProcess.clear();
        old->disconnect(this);
        if (old->state() != QProcess::NotRunning)
            old->kill();
        old->deleteLater();
    }

    const QString script = m_themeAnimationMode == QLatin1String("all")
        ? QStringLiteral("owe resume >/dev/null 2>&1 || true; owe refresh >/dev/null 2>&1 || true")
        : waitForIntro
            ? QStringLiteral(
                "i=0; while [ $i -lt 80 ]; do "
                "  st=$(timeout 1 owe status 2>/dev/null || true); "
                "  case \"$st\" in *'\"intro\":true'*|*'\"intro\": true'*) sleep 0.3; i=$((i+1)) ;; *) break ;; esac; "
                "done; "
                "owe pause >/dev/null 2>&1 || true; "
                "owe refresh >/dev/null 2>&1 || true")
            : QStringLiteral(
                "owe pause >/dev/null 2>&1 || true; "
                "owe refresh >/dev/null 2>&1 || true");

    auto *proc = new QProcess(this);
    m_policyProcess = proc;
    auto *timeout = new QTimer(proc);
    timeout->setSingleShot(true);
    connect(timeout, &QTimer::timeout, proc, &QProcess::kill);
    connect(proc, &QProcess::finished, this, [this, proc, timeout, gen](int, QProcess::ExitStatus) {
        timeout->stop();
        if (m_policyProcess == proc)
            m_policyProcess.clear();
        proc->deleteLater();
        if (gen == m_policyGeneration)
            QTimer::singleShot(300, this, &Backend::probeOweStatus);
    });
    connect(proc, &QProcess::errorOccurred, this, [this, proc, timeout](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart) {
            timeout->stop();
            if (m_policyProcess == proc)
                m_policyProcess.clear();
            proc->deleteLater();
        }
    });
    timeout->start(waitForIntro ? 35000 : 5000);
    proc->start(QStringLiteral("bash"), {QStringLiteral("-c"), script});
}
