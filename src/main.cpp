// Omagami switches between Hyprland windows and workspaces.

#include <QCache>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QIcon>
#include <QKeySequence>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <algorithm>
#include <cerrno>
#include <cmath>
#include <cstring>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>
#include <QLocalServer>
#include <QLocalSocket>
#include <QLockFile>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QScreen>
#include <LayerShellQt/Window>
#include <optional>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "prismwallpaper.h"
#include "translator.h"

namespace {
QString hudSocketPathFor(const QString &signature) {
    QString runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (runtime.isEmpty())
        runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
    return runtime + QStringLiteral("/omagami-hud-") + QString::number(qHash(signature, 0), 16);
}

// Sub-millisecond POSIX UNIX socket write before QGuiApplication initializes,
// so Super+Tab step/commit/cancel calls feel completely instantaneous.
bool sendHudCommandFast(const QString &socketPath, const QByteArray &line) {
    const QByteArray pathBytes = QFile::encodeName(socketPath);
    struct sockaddr_un addr {};
    if (pathBytes.size() <= 0 || static_cast<size_t>(pathBytes.size()) >= sizeof(addr.sun_path))
        return false;
    const int fd = ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return false;
    struct timeval tv {};
    tv.tv_usec = 200000;
    ::setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    addr.sun_family = AF_UNIX;
    std::memcpy(addr.sun_path, pathBytes.constData(), static_cast<size_t>(pathBytes.size()));
    int rc = -1;
    do {
        rc = ::connect(fd, reinterpret_cast<struct sockaddr *>(&addr), sizeof(addr));
    } while (rc < 0 && errno == EINTR);
    bool ok = false;
    if (rc == 0) {
        const char *ptr = line.constData();
        qsizetype remaining = line.size();
        ok = true;
        while (remaining > 0) {
            const ssize_t n = ::send(fd, ptr, static_cast<size_t>(remaining), MSG_NOSIGNAL);
            if (n < 0) {
                if (errno == EINTR)
                    continue;
                ok = false;
                break;
            }
            if (n == 0) {
                ok = false;
                break;
            }
            ptr += n;
            remaining -= n;
        }
    }
    ::close(fd);
    return ok;
}

class AppIconProvider : public QQuickImageProvider {
public:
    AppIconProvider() : QQuickImageProvider(QQuickImageProvider::Pixmap), m_pixmapCache(128) {
        const QString home = QDir::homePath();
        const QString stateHome = qEnvironmentVariable("XDG_STATE_HOME", home + QStringLiteral("/.local/state"));
        const QString dataHome = qEnvironmentVariable("XDG_DATA_HOME", home + QStringLiteral("/.local/share"));
        m_themedDir = stateHome + QStringLiteral("/omarchy/current/icons/");
        m_userHicolor = dataHome + QStringLiteral("/icons/hicolor/scalable/apps/");
        rebuildDesktopIndex();
    }

    void rebuildDesktopIndex() {
        m_classToIcon.clear();
        m_pixmapCache.clear();
        m_missingKeys.clear();
        const QString home = QDir::homePath();
        const QStringList dirs{
            QStringLiteral("/usr/share/applications"),
            QStringLiteral("/usr/local/share/applications"),
            home + QStringLiteral("/.local/share/applications"),
        };
        static const QRegularExpression appIdRx(QStringLiteral(R"(--app-id=([A-Za-z0-9._-]+))"));
        for (const QString &dirPath : dirs) {
            QDir dir(dirPath);
            if (!dir.exists())
                continue;
            const auto files = dir.entryInfoList({QStringLiteral("*.desktop")}, QDir::Files | QDir::Readable);
            for (const QFileInfo &fi : files) {
                QFile f(fi.absoluteFilePath());
                if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
                    continue;
                QString iconName;
                QString wmClass;
                QString execLine;
                bool inMain = false;
                while (!f.atEnd()) {
                    const QString line = QString::fromUtf8(f.readLine()).trimmed();
                    if (line.startsWith('[')) {
                        inMain = (line == QLatin1String("[Desktop Entry]"));
                        continue;
                    }
                    if (!inMain || line.isEmpty() || line.startsWith('#'))
                        continue;
                    if (line.startsWith(QLatin1String("Icon=")))
                        iconName = line.mid(5).trimmed();
                    else if (line.startsWith(QLatin1String("StartupWMClass=")))
                        wmClass = line.mid(15).trimmed();
                    else if (line.startsWith(QLatin1String("Exec=")))
                        execLine = line.mid(5).trimmed();
                }
                if (iconName.isEmpty())
                    continue;
                m_classToIcon.insert(fi.completeBaseName().toLower(), iconName);
                if (!wmClass.isEmpty())
                    m_classToIcon.insert(wmClass.toLower(), iconName);
                const auto m = appIdRx.match(execLine);
                if (m.hasMatch())
                    m_classToIcon.insert(m.captured(1).toLower(), iconName);
            }
        }
    }

    QPixmap requestPixmap(const QString &id, QSize *size, const QSize &requestedSize) override {
        QString clean = id;
        if (const int q = clean.indexOf('?'); q >= 0)
            clean = clean.left(q);
        const QString decoded = QUrl::fromPercentEncoding(clean.toUtf8()).trimmed();
        if (decoded.isEmpty())
            return {};

        QString app = decoded;
        QString title;
        if (const int sep = decoded.indexOf('|'); sep >= 0) {
            app = decoded.left(sep).trimmed();
            title = decoded.mid(sep + 1).trimmed();
        }
        const QString lower = app.toLower();
        QString titleWord;
        if (!title.isEmpty()) {
            static const QRegularExpression wordRx(QStringLiteral(R"([A-Za-z][A-Za-z0-9_-]{2,})"));
            const auto match = wordRx.match(title);
            if (match.hasMatch())
                titleWord = match.captured(0).toLower();
        }
        const int px = requestedSize.width() > 0 ? requestedSize.width() : 64;
        const QString cacheKey = lower + '|' + titleWord + '@' + QString::number(px);
        if (const QPixmap *cached = m_pixmapCache.object(cacheKey)) {
            if (size) *size = cached->size();
            return *cached;
        }
        if (m_missingKeys.contains(cacheKey))
            return {};

        QStringList candidates;
        auto pushCandidate = [&candidates](const QString &c) {
            const QString trimmed = c.trimmed();
            if (!trimmed.isEmpty() && !candidates.contains(trimmed))
                candidates << trimmed;
        };

        if (m_classToIcon.contains(lower))
            pushCandidate(m_classToIcon.value(lower));
        pushCandidate(app);
        pushCandidate(lower);
        if (const int dot = lower.lastIndexOf('.'); dot >= 0 && dot + 1 < lower.size()) {
            const QString tail = lower.mid(dot + 1);
            if (m_classToIcon.contains(tail))
                pushCandidate(m_classToIcon.value(tail));
            pushCandidate(tail);
        }
        if (lower.startsWith(QLatin1String("org.omarchy.")))
            pushCandidate(lower.mid(12));
        if (!titleWord.isEmpty()) {
            if (m_classToIcon.contains(titleWord))
                pushCandidate(m_classToIcon.value(titleWord));
            pushCandidate(titleWord);
        }

        auto storeAndReturn = [&](const QPixmap &pm) -> QPixmap {
            if (size) *size = pm.size();
            m_pixmapCache.insert(cacheKey, new QPixmap(pm));
            return pm;
        };

        for (const QString &name : candidates) {
            if (name.startsWith('/') && QFileInfo::exists(name)) {
                const QIcon fileIcon(name);
                const QPixmap pm = fileIcon.pixmap(px, px);
                if (!pm.isNull())
                    return storeAndReturn(pm);
            }
            for (const QString &dir : {m_themedDir, m_userHicolor}) {
                for (const QString &ext : {QStringLiteral(".svg"), QStringLiteral(".png")}) {
                    const QString path = dir + name + ext;
                    if (QFileInfo::exists(path)) {
                        const QIcon themedIcon(path);
                        const QPixmap pm = themedIcon.pixmap(px, px);
                        if (!pm.isNull())
                            return storeAndReturn(pm);
                    }
                }
            }
            const QIcon themeIcon = QIcon::fromTheme(name);
            if (!themeIcon.isNull()) {
                const QPixmap pm = themeIcon.pixmap(px, px);
                if (!pm.isNull())
                    return storeAndReturn(pm);
            }
        }
        if (m_missingKeys.size() < 256)
            m_missingKeys.insert(cacheKey);
        return {};
    }

private:
    QString m_themedDir;
    QString m_userHicolor;
    QHash<QString, QString> m_classToIcon;
    QCache<QString, QPixmap> m_pixmapCache;
    QSet<QString> m_missingKeys;
};

struct SnapRequest {
    static constexpr int MaxWidth = 386;
    QString address;
    QString output;
    QPoint margin;
    int width;
    int buttonOffset;
    int titlebarHeight;
    bool animate;

    static std::optional<SnapRequest> parse(const QStringList &fields) {
        static const QRegularExpression addressPattern(R"(\A0x[0-9a-fA-F]{1,16}\z)");
        static const QRegularExpression outputPattern(R"(\A[A-Za-z0-9_.:-]{1,64}\z)");
        if (fields.size() != 8 || !addressPattern.match(fields[0]).hasMatch()
            || !outputPattern.match(fields[1]).hasMatch())
            return std::nullopt;

        bool validX = false;
        bool validY = false;
        const int x = fields[2].toInt(&validX);
        const int y = fields[3].toInt(&validY);
        bool validOffset = false;
        bool validHeight = false;
        const int offset = fields[4].toInt(&validOffset);
        const int height = fields[5].toInt(&validHeight);
        bool validWidth = false;
        const int width = fields[7].toInt(&validWidth);
        if (!validX || !validY || x < 0 || y < 0 || x > 32768 || y > 32768
            || !validOffset || offset < -4096 || offset > 4096 || !validHeight || height < 1 || height > 512
            || (fields[6] != "0" && fields[6] != "1") || !validWidth || width < 1 || width > MaxWidth)
            return std::nullopt;
        return SnapRequest{fields[0], fields[1], QPoint(x, y), width, offset, height, fields[6] == "1"};
    }
};

class SnapAnchor : public QObject {
public:
    SnapAnchor(QQuickWindow *window, LayerShellQt::Window *layer, const QString &socketPath)
        : QObject(window), m_window(window), m_layer(layer), m_socketPath(socketPath) {
        m_tick.setTimerType(Qt::PreciseTimer);
        m_tick.setInterval(16);
        connect(&m_tick, &QTimer::timeout, this, [this] {
            if (m_socket.state() == QLocalSocket::UnconnectedState)
                m_socket.connectToServer(m_socketPath);
        });
        connect(&m_socket, &QLocalSocket::connected, this, [this] {
            m_socket.write("j/clients");
            m_deadline.start(250);
        });
        m_deadline.setSingleShot(true);
        connect(&m_deadline, &QTimer::timeout, &m_socket, &QLocalSocket::abort);
        connect(&m_socket, &QLocalSocket::disconnected, this, [this] {
            m_deadline.stop();
            updatePosition(QJsonDocument::fromJson(m_socket.readAll()));
        });
        connect(&m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError err) {
            if (err != QLocalSocket::PeerClosedError) {
                m_deadline.stop();
                m_socket.abort();
            }
        });
        m_outputDeadline.setSingleShot(true);
        connect(&m_outputDeadline, &QTimer::timeout, &m_outputSocket, &QLocalSocket::abort);
        connect(&m_outputSocket, &QLocalSocket::connected, this, [this] {
            m_outputSocket.write("j/monitors");
            m_outputDeadline.start(350);
        });
        connect(&m_outputSocket, &QLocalSocket::disconnected, this, [this] {
            m_outputDeadline.stop();
            const auto document = QJsonDocument::fromJson(m_outputSocket.readAll());
            if (document.isArray() && m_outputs != document.array()) {
                m_outputs = document.array();
                m_lastRect = {};
                m_idleFrames = 0;
            }
        });
        connect(&m_outputSocket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError err) {
            if (err != QLocalSocket::PeerClosedError) {
                m_outputDeadline.stop();
                m_outputSocket.abort();
            }
        });
        connect(&m_outputTick, &QTimer::timeout, this, &SnapAnchor::refreshOutputsNow);
        m_outputTick.setInterval(500);
        connect(window, &QWindow::visibleChanged, this, [this](bool visible) {
            if (visible && m_request) {
                refreshOutputsNow();
                m_outputTick.start();
                m_tick.start();
            } else {
                m_outputTick.stop();
                m_tick.stop();
            }
        });
    }

    void refreshOutputsNow() {
        if (m_window->isVisible() && m_outputSocket.state() == QLocalSocket::UnconnectedState)
            m_outputSocket.connectToServer(m_socketPath);
    }

    void attach(const SnapRequest &request, QScreen *output) {
        m_request = request;
        m_lastRect = {};
        m_idleFrames = 0;
        place(output, request.margin, request.width);
        m_tick.start();
    }

private:
    void place(QScreen *output, const QPoint &margin, int width) {
        const QSize size(width, m_window->height());
        const QMargins margins(margin.x(), margin.y(), 0, 0);
        const qreal refresh = std::max(60.0, output->refreshRate());
        m_activeInterval = std::clamp(qRound(1000.0 / refresh), 7, 16);
        if (m_tick.interval() != m_activeInterval)
            m_tick.setInterval(m_activeInterval);
        if (m_layer->screen() != output) {
            const bool visible = m_window->isVisible();
            if (visible) {
                m_window->hide();
                m_window->destroy();
            }
            m_layer->setScreen(output);
            m_layer->setMargins(margins);
            m_layer->setDesiredSize(size);
            m_window->resize(size);
            if (visible)
                m_window->show();
        } else {
            if (m_layer->margins() != margins)
                m_layer->setMargins(margins);
            if (m_layer->desiredSize() != size) {
                m_layer->setDesiredSize(size);
                m_window->resize(size);
            }
        }
    }

    void updatePosition(const QJsonDocument &document) {
        if (!document.isArray() || !m_request || !m_window->isVisible())
            return;

        for (const auto &entry : document.array()) {
            const auto client = entry.toObject();
            if (client.value("address").toString() != m_request->address)
                continue;
            if (!client.value("floating").toBool() || !client.value("mapped").toBool(true)
                || client.value("hidden").toBool()) {
                m_window->close();
                return;
            }
            if (m_outputs.isEmpty())
                return;
            const auto at = client.value("at").toArray();
            const auto size = client.value("size").toArray();
            if (at.size() != 2 || size.size() != 2)
                return;
            const QRect rect(at.at(0).toInt(), at.at(1).toInt(), size.at(0).toInt(), size.at(1).toInt());
            const int clientWorkspace = client.value("workspace").toObject().value("id").toInt();
            if (rect == m_lastRect) {
                if (++m_idleFrames >= 10 && m_tick.interval() < 64)
                    m_tick.setInterval(64);
                for (const auto &value : m_outputs) {
                    const auto candidate = value.toObject();
                    if (candidate.value("id") != client.value("monitor"))
                        continue;
                    const int activeWs = candidate.value("activeWorkspace").toObject().value("id").toInt();
                    if (clientWorkspace > 0 && activeWs > 0 && clientWorkspace != activeWs)
                        m_window->close();
                    break;
                }
                return;
            }
            m_lastRect = rect;
            m_idleFrames = 0;
            if (m_tick.interval() != m_activeInterval)
                m_tick.setInterval(m_activeInterval);

            const bool rightAligned = m_request->buttonOffset < 0;
            const int buttonRight = rect.x() + m_request->buttonOffset + (rightAligned ? rect.width() : 0);
            QJsonObject monitor;
            QRect monitorRect;
            for (const auto &value : m_outputs) {
                const auto candidate = value.toObject();
                const double scale = candidate.value("scale").toDouble(1);
                if (scale <= 0)
                    continue;
                QSize size(qRound(candidate.value("width").toInt() / scale),
                           qRound(candidate.value("height").toInt() / scale));
                if (candidate.value("transform").toInt() % 2)
                    size.transpose();
                const QRect bounds(QPoint(candidate.value("x").toInt(), candidate.value("y").toInt()), size);
                if (bounds.contains(buttonRight - 1, rect.y() - 1)) {
                    monitor = candidate;
                    monitorRect = bounds;
                    break;
                }
                if (candidate.value("id") == client.value("monitor")) {
                    monitor = candidate;
                    monitorRect = bounds;
                }
            }
            const int activeWs = monitor.value("activeWorkspace").toObject().value("id").toInt();
            if (clientWorkspace > 0 && activeWs > 0 && clientWorkspace != activeWs) {
                m_window->close();
                return;
            }
            const QString name = monitor.value("name").toString();
            QScreen *output = nullptr;
            for (auto *screen : QGuiApplication::screens()) {
                if (screen->name() == name) {
                    output = screen;
                    break;
                }
            }
            if (!output)
                return;
            const auto reserved = monitor.value("reserved").toArray();
            const QRect usable = monitorRect.adjusted(reserved.at(0).toInt() + 6, reserved.at(1).toInt() + 6,
                                                       -reserved.at(2).toInt() - 6, -reserved.at(3).toInt() - 6);
            const int height = m_window->height();
            const int outputRight = monitorRect.right() + 1;
            const int right = std::clamp(buttonRight, monitorRect.x() + 1, outputRight);
            const int width = std::min(SnapRequest::MaxWidth, right - monitorRect.x());
            int y = rect.y() + 2;
            if (y + height > usable.bottom() + 1)
                y = rect.y() - m_request->titlebarHeight - height - 2;
            y = std::clamp(y, usable.y(), std::max(usable.y(), usable.bottom() - height + 1));
            place(output, QPoint(right - width - monitorRect.x(), y - monitorRect.y()), width);
            return;
        }
        m_window->close();
    }

    QQuickWindow *m_window;
    LayerShellQt::Window *m_layer;
    QString m_socketPath;
    std::optional<SnapRequest> m_request;
    QRect m_lastRect;
    QLocalSocket m_socket;
    QLocalSocket m_outputSocket;
    QJsonArray m_outputs;
    QTimer m_outputTick;
    QTimer m_outputDeadline;
    QTimer m_tick;
    QTimer m_deadline;
    int m_activeInterval = 16;
    int m_idleFrames = 0;
};

}

int main(int argc, char *argv[]) {
    // Fast-path HUD IPC before QGuiApplication touches Wayland/Qt Quick (<1ms latency).
    {
        const QString signature = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
        const QString hudSock = hudSocketPathFor(signature);
        for (int i = 1; i < argc; ++i) {
            const QByteArray arg(argv[i]);
            if (arg == "--hud-quit") {
                sendHudCommandFast(hudSock, "quit\n");
                return 0;
            }
            if (arg == "--hud-daemon") {
                if (QFileInfo::exists(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                                      + QStringLiteral("/omagami/disabled")))
                    return 0;
                if (sendHudCommandFast(hudSock, "ping\n"))
                    return 0;
                break;
            }
            if (arg == "--hud-commit") {
                const QByteArray session = (i + 1 < argc) ? QByteArray(argv[i + 1]) : QByteArray("0");
                sendHudCommandFast(hudSock, "commit\t" + session + "\n");
                return 0;
            }
            if (arg == "--hud-cancel") {
                const QByteArray session = (i + 1 < argc) ? QByteArray(argv[i + 1]) : QByteArray("0");
                sendHudCommandFast(hudSock, "cancel\t" + session + "\n");
                return 0;
            }
            if (arg == "--hud-step") {
                if (QFileInfo::exists(QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                                      + QStringLiteral("/omagami/disabled")))
                    return 0;
                const QByteArray delta = (i + 1 < argc) ? QByteArray(argv[i + 1]) : QByteArray("1");
                const QByteArray addr = (i + 2 < argc) ? QByteArray(argv[i + 2]) : QByteArray("-");
                const QByteArray mon = (i + 3 < argc) ? QByteArray(argv[i + 3]) : QByteArray("-");
                const QByteArray session = (i + 4 < argc) ? QByteArray(argv[i + 4]) : QByteArray("0");
                if (sendHudCommandFast(hudSock, "step\t" + delta + "\t" + addr + "\t" + mon + "\t" + session + "\n"))
                    return 0;
                break; // Daemon not running yet; fall through and launch it directly.
            }
        }
    }

    // The Prism wallpaper and its stills have their own application.
    for (int i = 1; i < argc; ++i) {
        const QByteArray arg(argv[i]);
        if (arg == "--wallpaper" || arg == "--wallpaper-any")
            return runPrismWallpaper(argc, argv);
        if (arg == "--wallpaper-render")
            return renderPrismStill(argc, argv);
        if (arg == "--mark-render")
            return renderPrismMarks(argc, argv);
        if (arg == "--mark-icon")
            return renderPrismIcon(argc, argv);
    }

    // One-shot CLI modes run headlessly with QCoreApplication + Backend::Mode::Cli
    // (zero Wayland init, zero watchers, zero background QProcess leaks).
    for (int i = 1; i < argc; ++i) {
        const QByteArray arg(argv[i]);
        if (arg == "--sync-glass" || arg == "--disable" || arg == "--enable" || arg == "--bar-mode") {
            QCoreApplication cliApp(argc, argv);
            cliApp.setApplicationName("omagami");
            Backend backend({}, nullptr, Backend::Mode::Cli);
            if (arg == "--sync-glass") {
                backend.applyGlassNow(true);
                return 0;
            }
            if (arg == "--disable") {
                backend.setEnabledNow(false);
                return 0;
            }
            if (arg == "--enable") {
                backend.setEnabledNow(true);
                return 0;
            }
            const QString mode = (i + 1 < argc) ? QString::fromLocal8Bit(argv[i + 1]) : QString();
            if (mode == "default")
                backend.activateDefaultBar();
            else if (mode == "omagami")
                backend.activateOmagamiBar();
            else if (mode == "island")
                backend.activateIslandBar();
            else
                return 2;
            return 0;
        }
    }

    QGuiApplication app(argc, argv);
    app.setApplicationName("omagami");
    app.setApplicationVersion("0.1.0");

    // Matches the window to omagami.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("omagami");
    app.setWindowIcon(QIcon::fromTheme("omagami", QIcon(":/omagami.svg")));

    const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT");
    const QString signature = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    const auto arguments = app.arguments();
    const int snapArgument = arguments.indexOf("--snap-window");
    const bool hudDaemon = arguments.contains("--hud-daemon");
    const int hudStepArgument = arguments.indexOf("--hud-step");
    const bool hudMode = hudDaemon || hudStepArgument >= 0;
    const int cycleArgument = arguments.indexOf("--cycle");
    const bool searchArgument = arguments.contains("--search");
    const bool workspacesArgument = arguments.contains("--workspaces");
    const bool displaysArgument = arguments.contains("--displays");
    const bool themesArgument = arguments.contains("--themes");
    const bool settingsArgument = arguments.contains("--settings");
    // --toggle shows the window, or hides it if it is showing. --background
    // starts the app hidden and warm, so the first open is instant too.
    const bool toggleArgument = arguments.contains("--toggle");
    const bool backgroundArgument = arguments.contains("--background");
    const auto cycleFields = cycleArgument < 0 ? QStringList{} : arguments.mid(cycleArgument + 1, 2);
    // --snap-warm starts the snap layouts dropdown hidden, at login, so the
    // titlebar button opens it at once instead of starting Qt each time.
    const bool snapWarm = arguments.contains("--snap-warm");
    const bool titlebarPopup = snapArgument >= 0 || snapWarm;
    const auto snapFields = snapArgument >= 0 ? arguments.mid(snapArgument + 1) : QStringList{};
    const auto snapRequest = snapArgument >= 0 ? SnapRequest::parse(snapFields) : std::nullopt;
    if (snapArgument >= 0 && !snapRequest)
        return 2;
    if ((titlebarPopup || hudMode) && shot.isEmpty() && !QGuiApplication::platformName().startsWith("wayland"))
        return 1;

    // Dedicated warm layer-shell Cmd+Tab HUD daemon (never appears as a window or in the dock).
    if (hudMode) {
        app.setDesktopFileName("omagami-hud");
        const QString hudSocket = hudSocketPathFor(signature);
        QLockFile hudLock(hudSocket + ".lock");
        if (!hudLock.tryLock()) {
            if (hudStepArgument >= 0) {
                const QString delta = hudStepArgument + 1 < arguments.size() ? arguments.at(hudStepArgument + 1) : QStringLiteral("1");
                const QString addr = hudStepArgument + 2 < arguments.size() ? arguments.at(hudStepArgument + 2) : QStringLiteral("-");
                const QString mon = hudStepArgument + 3 < arguments.size() ? arguments.at(hudStepArgument + 3) : QStringLiteral("-");
                const QString session = hudStepArgument + 4 < arguments.size() ? arguments.at(hudStepArgument + 4) : QStringLiteral("0");
                sendHudCommandFast(hudSocket, ("step\t" + delta + "\t" + addr + "\t" + mon + "\t" + session + "\n").toLatin1());
            }
            return 0;
        }
        QLocalServer::removeServer(hudSocket);
        QLocalServer hudServer;
        hudServer.setSocketOptions(QLocalServer::UserAccessOption);
        if (!hudServer.listen(hudSocket)) {
            qWarning("Could not listen for Omagami HUD actions");
            return 1;
        }

        QQuickStyle::setStyle("Material");
        QQuickWindow::setDefaultAlphaBuffer(true);
        Translator translator;
        app.installTranslator(&translator);
        Theme theme;
        Backend backend({}, nullptr, Backend::Mode::Hud);

        auto *iconProvider = new AppIconProvider;
        QQmlApplicationEngine engine;
        engine.addImageProvider(QStringLiteral("appicon"), iconProvider);
        QObject::connect(&theme, &Theme::paletteChanged, &engine, [iconProvider] { iconProvider->rebuildDesktopIndex(); });
        QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.setInitialProperties({{"appIconsEnabled", true}});
        engine.load(QUrl("qrc:/Hud.qml"));
        if (engine.rootObjects().isEmpty())
            return 1;

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        auto *layer = LayerShellQt::Window::get(window);
        layer->setScope("omagami-hud");
        layer->setLayer(LayerShellQt::Window::LayerOverlay);
        layer->setAnchors(LayerShellQt::Window::AnchorNone);
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        layer->setCloseOnDismissed(false);

        const auto syncSize = [window, layer] {
            const QSize sz(window->width(), window->height());
            if (sz.isValid() && layer->desiredSize() != sz)
                layer->setDesiredSize(sz);
        };
        QObject::connect(window, &QWindow::widthChanged, window, syncSize);
        QObject::connect(window, &QWindow::heightChanged, window, syncSize);

        const auto handleHudCommand = [window, layer, syncSize](const QStringList &fields) {
            if (fields.isEmpty())
                return;
            const QString &cmd = fields[0];
            if (cmd == QLatin1String("ping"))
                return;
            if (cmd == QLatin1String("quit")) {
                window->hide();
                QCoreApplication::quit();
                return;
            }
            if (cmd == QLatin1String("commit")) {
                const int session = fields.size() > 1 ? fields[1].toInt() : 0;
                QMetaObject::invokeMethod(window, "commit", QVariant(session));
                return;
            }
            if (cmd == QLatin1String("cancel")) {
                const int session = fields.size() > 1 ? fields[1].toInt() : 0;
                QMetaObject::invokeMethod(window, "cancel", QVariant(session));
                return;
            }
            if (cmd == QLatin1String("step")) {
                const int delta = fields.size() > 1 ? fields[1].toInt() : 1;
                const QString addr = fields.size() > 2 ? fields[2] : QStringLiteral("-");
                const QString mon = fields.size() > 3 ? fields[3] : QString();
                const int session = fields.size() > 4 ? fields[4].toInt() : 0;
                if (!window->isVisible() && !mon.isEmpty() && mon != QLatin1String("-")) {
                    for (auto *screen : QGuiApplication::screens()) {
                        if (screen->name() == mon) {
                            if (layer->screen() != screen) {
                                window->destroy();
                                layer->setScreen(screen);
                            }
                            break;
                        }
                    }
                }
                QMetaObject::invokeMethod(window, "step",
                    QVariant(delta == 0 ? 1 : delta), QVariant(addr), QVariant(session));
                syncSize();
                if (window->property("hudActive").toBool() && !window->isVisible())
                    window->show();
            }
        };

        QObject::connect(&hudServer, &QLocalServer::newConnection, &app, [&hudServer, handleHudCommand] {
            while (auto *client = hudServer.nextPendingConnection()) {
                client->setReadBufferSize(256);
                const auto read = [client, handleHudCommand] {
                    while (client->canReadLine()) {
                        const auto line = client->readLine(256).trimmed();
                        handleHudCommand(QString::fromLatin1(line).split('\t'));
                    }
                };
                QObject::connect(client, &QLocalSocket::readyRead, client, read);
                QObject::connect(client, &QLocalSocket::disconnected, client, &QObject::deleteLater);
                QTimer::singleShot(750, client, &QObject::deleteLater);
                read();
            }
        });

        backend.refresh();
        if (hudStepArgument >= 0) {
            const QString delta = hudStepArgument + 1 < arguments.size() ? arguments.at(hudStepArgument + 1) : QStringLiteral("1");
            const QString addr = hudStepArgument + 2 < arguments.size() ? arguments.at(hudStepArgument + 2) : QStringLiteral("-");
            const QString mon = hudStepArgument + 3 < arguments.size() ? arguments.at(hudStepArgument + 3) : QStringLiteral("-");
            const QString session = hudStepArgument + 4 < arguments.size() ? arguments.at(hudStepArgument + 4) : QStringLiteral("0");
            handleHudCommand({QStringLiteral("step"), delta, addr, mon, session});
        }
        return app.exec();
    }
    if (titlebarPopup)
        app.setDesktopFileName("omagami-snap-popup");
    const QString instance = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                             + '/' + app.desktopFileName() + '-'
                             + QString::number(qHash(signature, 0), 16);

    QLockFile lock(instance + ".lock");
    QLocalServer server;
    if (shot.isEmpty()) {
        if (!lock.tryLock()) {
            // Already running and warm: nothing to start.
            if (backgroundArgument || (snapWarm && snapArgument < 0))
                return 0;
            QLocalSocket client;
            client.connectToServer(instance);
            if (!client.waitForConnected(450))
                return 1;
            const QStringList payload = titlebarPopup ? snapFields
                                      : cycleArgument >= 0 ? cycleFields
                                      : searchArgument ? QStringList{QStringLiteral("search")}
                                      : displaysArgument ? QStringList{QStringLiteral("displays")}
                                      : themesArgument ? QStringList{QStringLiteral("themes")}
                                      : workspacesArgument ? QStringList{QStringLiteral("workspaces")}
                                      : settingsArgument ? QStringList{QStringLiteral("settings")}
                                      : toggleArgument ? QStringList{QStringLiteral("toggle")}
                                      : QStringList{QStringLiteral("raise")};
            client.write(payload.join('\t').toLatin1() + '\n');
            return client.waitForBytesWritten(450) ? 0 : 1;
        }
        // Only the instance holding the lock can remove a stale socket.
        QLocalServer::removeServer(instance);
        server.setSocketOptions(QLocalServer::UserAccessOption);
        if (!server.listen(instance))
            qWarning("Could not listen for Omagami shortcut actions");
    }

    QQuickStyle::setStyle("Material");
    QQuickWindow::setDefaultAlphaBuffer(true);

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend({}, nullptr, titlebarPopup ? Backend::Mode::Popup : Backend::Mode::Full);
    QObject::connect(&backend, &Backend::appearanceApplied, &theme, &Theme::refreshRounding);
    QObject::connect(&theme, &Theme::paletteChanged, &app, [&app, &backend, shot] {
        app.setWindowIcon(QIcon::fromTheme("omagami", QIcon(":/omagami.svg")));
        if (shot.isEmpty())
            backend.syncLauncherGlass();
    });
    if (shot.isEmpty() && !titlebarPopup)
        backend.applyGlassNow(false);

    auto *iconProvider = new AppIconProvider;
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("appicon"), iconProvider);
    QObject::connect(&theme, &Theme::paletteChanged, &engine, [iconProvider] { iconProvider->rebuildDesktopIndex(); });
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.setInitialProperties({{"titlebarPopup", titlebarPopup},
                                 {"startHidden", backgroundArgument && !titlebarPopup && shot.isEmpty()},
                                 {"initialCycling", cycleArgument >= 0},
                                 {"appIconsEnabled", true}});
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (!shot.isEmpty()) {
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x10","class":"Browser","title":"Documentation","workspace":{"id":1},"focusHistoryID":0},
            {"address":"0x20","class":"Terminal","title":"Project shell","workspace":{"id":2},"focusHistoryID":1},
            {"address":"0x30","class":"Editor","title":"Project notes","workspace":{"id":2},"focusHistoryID":2}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1","monitor":"DP-1","tiledLayout":"floating"},{"id":2,"name":"2","monitor":"DP-2","tiledLayout":"scrolling"}])").array());
        backend.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":0,"name":"DP-1","description":"ASUS ROG OLED XG27","make":"ASUSTek","model":"XG27AQWMG","serial":"DEMO1","width":2560,"height":1440,"refreshRate":240.0,"x":1920,"y":0,"scale":1.25,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@240.00Hz","2560x1440@144.00Hz","1920x1080@120.00Hz"]},
            {"id":1,"name":"DP-2","description":"Samsung Odyssey G3","make":"Samsung","model":"F27G3xTF","serial":"DEMO2","width":1920,"height":1080,"refreshRate":120.0,"x":0,"y":72,"scale":1.0,"transform":0,"disabled":false,"focused":false,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["1920x1080@120.00Hz","1920x1080@60.00Hz"]}
        ])").array());
        if (displaysArgument)
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showDisplays");
        else if (themesArgument)
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showThemes");
        else if (workspacesArgument)
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showWorkspaces");
        else if (settingsArgument)
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showSettings");
        else if (arguments.contains("--home"))
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showHome");
        if (snapRequest)
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showSnapForAddress", QVariant(snapRequest->address));
        if (titlebarPopup)
            qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst())->show();
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    } else {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        std::function<void(const QStringList &)> handleRequest;
        if (titlebarPopup) {
            auto *layer = LayerShellQt::Window::get(window);
            layer->setScope("omagami-snap-dropdown");
            layer->setLayer(LayerShellQt::Window::LayerOverlay);
            layer->setAnchors(LayerShellQt::Window::Anchors{LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorLeft});
            layer->setExclusiveZone(-1);
            layer->setDesiredSize(window->size());
            layer->setCloseOnDismissed(true);
            layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);

            // Hyprland's event socket reports workspace moves, but not drag geometry.
            // Sample its local IPC only for the lifetime of this dropdown.
            const auto runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
            auto *anchor = new SnapAnchor(window, layer, runtime + "/hypr/" + signature + "/.socket.sock");
            QObject::connect(&backend, &Backend::workspaceSwitched, anchor, &SnapAnchor::refreshOutputsNow);
            auto *interactivityTimer = new QTimer(window);
            interactivityTimer->setSingleShot(true);
            interactivityTimer->setInterval(160);
            QObject::connect(interactivityTimer, &QTimer::timeout, layer, [layer] {
                layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
            });
            const auto openSnap = [window, layer, anchor, interactivityTimer](const SnapRequest &request) {
                QScreen *output = nullptr;
                for (auto *screen : QGuiApplication::screens()) {
                    if (screen->name() == request.output) {
                        output = screen;
                        break;
                    }
                }
                if (!output)
                    return false;

                anchor->attach(request, output);
                window->setProperty("motionEnabled", request.animate);
                QMetaObject::invokeMethod(window, "showSnapForAddress", QVariant(request.address));
                layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityExclusive);
                window->show();
                interactivityTimer->start();
                return true;
            };

            handleRequest = [window, openSnap](const QStringList &fields) {
                const auto request = SnapRequest::parse(fields);
                if (!request)
                    return;
                if (window->isVisible() && window->property("snapAddress").toString() == request->address) {
                    window->close();
                    return;
                }
                openSnap(*request);
            };
            // Closing the dropdown only hides it: the next one opens warm.
            app.setQuitOnLastWindowClosed(false);
            if (snapRequest && !openSnap(*snapRequest))
                return 1;
        } else {
            // Closing the window only hides it: the app stays warm, so opening
            // it again is instant instead of a fresh Qt and QML start.
            app.setQuitOnLastWindowClosed(false);
            const auto bringToFront = [window, signature, &backend]() {
                if (!window->isVisible())
                    backend.refresh();
                window->show();
                window->raise();
                window->requestActivate();
                if (!signature.isEmpty()) {
                    QProcess::startDetached(
                        QStringLiteral("hyprctl"),
                        {QStringLiteral("eval"), QStringLiteral("if o.omagami_raise then o.omagami_raise() end")});
                }
            };
            handleRequest = [window, bringToFront](const QStringList &fields) {
                if (fields.size() == 1) {
                    if (fields[0] == "toggle") {
                        if (window->isVisible())
                            window->close();
                        else
                            bringToFront();
                        return;
                    }
                    if (fields[0] == "raise") {
                        // Opened from the launcher: start at Home.
                        if (!window->isVisible())
                            QMetaObject::invokeMethod(window, "showHome");
                        bringToFront();
                        return;
                    }
                    if (fields[0] == "search") {
                        QMetaObject::invokeMethod(window, "openSearch");
                        bringToFront();
                        return;
                    }
                    if (fields[0] == "displays") {
                        QMetaObject::invokeMethod(window, "showDisplays");
                        bringToFront();
                        return;
                    }
                    if (fields[0] == "themes") {
                        QMetaObject::invokeMethod(window, "showThemes");
                        bringToFront();
                        return;
                    }
                    if (fields[0] == "workspaces") {
                        QMetaObject::invokeMethod(window, "showWorkspaces");
                        bringToFront();
                        return;
                    }
                    if (fields[0] == "settings") {
                        QMetaObject::invokeMethod(window, "showSettings");
                        bringToFront();
                        return;
                    }
                }
                if (fields.size() != 2)
                    return;
                bool valid = false;
                const int workspace = fields[0].toInt(&valid);
                if (!valid)
                    return;
                QMetaObject::invokeMethod(window, "cycleWindows", QVariant(workspace), QVariant(fields[1]));
                bringToFront();
            };
            if (cycleArgument >= 0) {
                handleRequest(cycleFields);
            } else {
                if (searchArgument)
                    QMetaObject::invokeMethod(window, "openSearch");
                else if (displaysArgument)
                    QMetaObject::invokeMethod(window, "showDisplays");
                else if (themesArgument)
                    QMetaObject::invokeMethod(window, "showThemes");
                else if (workspacesArgument)
                    QMetaObject::invokeMethod(window, "showWorkspaces");
                else if (settingsArgument)
                    QMetaObject::invokeMethod(window, "showSettings");
                else if (!backgroundArgument)
                    QMetaObject::invokeMethod(window, "showHome");
                if (!backgroundArgument)
                    QTimer::singleShot(0, window, bringToFront);
            }
        }
        QObject::connect(&server, &QLocalServer::newConnection, &app, [&server, handleRequest] {
            while (auto *client = server.nextPendingConnection()) {
                client->setReadBufferSize(128);
                const auto read = [client, handleRequest] {
                    if (client->canReadLine()) {
                        const auto line = client->readLine(128).trimmed();
                        handleRequest(QString::fromLatin1(line).split('\t'));
                        client->disconnectFromServer();
                    } else if (client->bytesAvailable() >= 127) {
                        client->abort();
                    }
                };
                QObject::connect(client, &QLocalSocket::readyRead, client, read);
                QObject::connect(client, &QLocalSocket::disconnected, client, &QObject::deleteLater);
                QTimer::singleShot(750, client, &QObject::deleteLater);
                read();
            }
        });
        backend.refresh();
    }

    return app.exec();
}
