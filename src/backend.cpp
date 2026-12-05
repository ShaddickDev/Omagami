#include "backend.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>
#include <algorithm>

namespace {
constexpr auto defaultShortcut = "Super+Tab";
const QStringList modifiers{"Super", "Ctrl", "Alt", "Shift"};
const QList<int> modifierMasks{64, 4, 8, 1};

QByteArray readPreference(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.read(128).trimmed() : QByteArray{};
}
}

Backend::Backend(const QString &configDirectory, QObject *parent)
    : QObject(parent),
      m_directory(configDirectory.isEmpty()
                      ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/omaview-workspaces"
                      : configDirectory),
      m_shortcut(normalizeShortcut(QString::fromLatin1(readPreference(m_directory + "/shortcut")))),
      m_glass(readPreference(m_directory + "/glass") != "off") {
    const auto state = qEnvironmentVariable("XDG_STATE_HOME", QDir::homePath() + "/.local/state") + "/omarchy";
    m_modesDirectory = configDirectory.isEmpty() ? state + "/workspace-layouts" : configDirectory + "/layouts";
    if (configDirectory.isEmpty() && !qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT")) {
        m_stationJournal = state + "/station/workspace-map.json";
        const auto signature = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
        const auto runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (!signature.isEmpty() && !runtime.isEmpty()) {
            const auto socket = runtime + "/hypr/" + signature + "/.socket2.sock";
            m_refreshTimer.setSingleShot(true);
            m_refreshTimer.setInterval(100);
            m_eventReconnect.setSingleShot(true);
            m_eventReconnect.setInterval(1500);
            connect(&m_refreshTimer, &QTimer::timeout, this, &Backend::refresh);
            connect(&m_eventReconnect, &QTimer::timeout, this, [this, socket] { m_events.connectToServer(socket); });
            connect(&m_events, &QLocalSocket::disconnected, &m_eventReconnect, qOverload<>(&QTimer::start));
            connect(&m_events, &QLocalSocket::errorOccurred, this, [this] { m_eventReconnect.start(); });
            connect(&m_events, &QLocalSocket::readyRead, this, [this] {
                while (m_events.canReadLine()) {
                    const auto kind = m_events.readLine().split('>').value(0);
                    if (kind == "openwindow" || kind == "closewindow" || kind == "movewindowv2"
                        || kind == "windowtitlev2" || kind == "workspacev2" || kind == "focusedmon"
                        || kind == "configreloaded" || kind == "monitoraddedv2" || kind == "monitorremoved")
                        m_refreshTimer.start();
                }
            });
            m_events.connectToServer(socket);
        }
    }
    connect(&m_modeWatcher, &QFileSystemWatcher::directoryChanged, this, &Backend::updateWorkspaceSettings);
    connect(&m_modeWatcher, &QFileSystemWatcher::fileChanged, this, &Backend::updateWorkspaceSettings);
    if (m_shortcut.isEmpty())
        m_shortcut = defaultShortcut;
}

QString Backend::normalizeShortcut(const QString &text) {
    const auto parts = text.trimmed().split('+');
    if (parts.size() < 2 || parts.size() > 5)
        return {};
    static const QRegularExpression keyPattern("^(?:[A-Z0-9]|F(?:[1-9]|1[0-9]|2[0-4])|TAB|SPACE)$");
    auto key = parts.last().trimmed().toUpper();
    if (!keyPattern.match(key).hasMatch())
        return {};
    if (key == "TAB" || key == "SPACE")
        key = key[0] + key.mid(1).toLower();
    QSet<QString> selected;
    for (qsizetype i = 0; i < parts.size() - 1; ++i) {
        const auto part = parts[i].trimmed().toLower();
        const auto modifier = part.isEmpty() ? QString{} : part[0].toUpper() + part.mid(1);
        if (!modifiers.contains(modifier) || selected.contains(modifier))
            return {};
        selected.insert(modifier);
    }
    QStringList normalized;
    for (const auto &modifier : modifiers)
        if (selected.contains(modifier))
            normalized << modifier;
    return (normalized << key).join('+');
}

void Backend::hyprctl(const QStringList &args, std::function<void(bool, QByteArray)> callback) {
    runCommand("hyprctl", args, std::move(callback));
}

void Backend::runCommand(const QString &program, const QStringList &args,
                         std::function<void(bool, QByteArray)> callback) {
    auto *process = new QProcess(this);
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
    timeout->start(3000);
    process->start(program, args);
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

void Backend::refresh() {
    if (m_refreshing)
        return;
    m_refreshing = true;
    hyprctl({"-j", "clients"}, [this](bool ok, const QByteArray &output) {
        const auto clients = QJsonDocument::fromJson(output);
        if (!ok || !clients.isArray()) {
            m_refreshing = false;
            setError(tr("Could not read windows from Hyprland."));
            return;
        }
        hyprctl({"-j", "workspaces"}, [this, clients](bool ok, const QByteArray &output) {
            const auto workspaces = QJsonDocument::fromJson(output);
            if (!ok || !workspaces.isArray()) {
                m_refreshing = false;
                setError(tr("Could not read workspaces from Hyprland."));
                return;
            }
            loadEntries(clients.array(), workspaces.array());
            hyprctl({"-j", "activeworkspace"}, [this](bool ok, const QByteArray &output) {
                m_refreshing = false;
                if (ok) {
                    m_activeWorkspace = QJsonDocument::fromJson(output).object().value("id").toInt();
                    emit workspacesChanged();
                }
            });
        });
    });
}

void Backend::loadEntries(const QJsonArray &clients, const QJsonArray &workspaces) {
    static const QRegularExpression addressPattern("^0x[0-9a-fA-F]+$");
    m_entries.clear();
    for (const auto &value : clients) {
        const auto client = value.toObject();
        const auto address = client.value("address").toString();
        const auto app = client.value("class").toString();
        if (app == "omaview-workspaces" || !client.value("mapped").toBool(true) || !addressPattern.match(address).hasMatch())
            continue;
        m_entries.append(QVariantMap{
            {"address", address}, {"title", client.value("title").toString().left(512)},
            {"app", app.left(128)}, {"workspace", client.value("workspace").toObject().value("id").toInt()},
            {"recent", client.value("focusHistoryID").toInt(9999)}});
    }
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
        workspaceEntries.append(QVariantMap{{"address", QString{}}, {"title", name}, {"app", QString{}}, {"workspace", id}});
    }
    std::sort(workspaceEntries.begin(), workspaceEntries.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value("workspace").toInt() < right.toMap().value("workspace").toInt();
    });
    m_entries += workspaceEntries;
    m_workspaceData = workspaces;
    updateWorkspaceSettings();
    search(m_query);
}

void Backend::search(const QString &query) {
    m_query = query;
    const auto terms = query.toLower().split(QRegularExpression("\\s+"), Qt::SkipEmptyParts);
    QList<QPair<int, QVariant>> ranked;
    for (const auto &value : m_entries) {
        const auto entry = value.toMap();
        const auto title = entry.value("title").toString().toLower();
        const auto app = entry.value("app").toString().toLower();
        const QString workspace = "#" + entry.value("workspace").toString();
        const bool isWorkspace = entry.value("address").toString().isEmpty();
        const QString haystack = title + ' ' + app + ' ' + workspace + ' ' + tr("Workspace").toLower();
        if (!std::all_of(terms.begin(), terms.end(), [&](const QString &term) { return haystack.contains(term); }))
            continue;
        int score = 0;
        for (const auto &term : terms) {
            if (isWorkspace && term == workspace)
                score += 40;
            else if (term == title || term == app)
                score += 20;
            else if (title.startsWith(term) || app.startsWith(term))
                score += 10;
        }
        ranked.append({score, value});
    }
    std::stable_sort(ranked.begin(), ranked.end(), [](const auto &left, const auto &right) {
        return left.first > right.first;
    });
    m_results.clear();
    for (const auto &row : ranked)
        m_results.append(row.second);
    emit resultsChanged();
}

void Backend::activate(int index) {
    if (m_busy || index < 0 || index >= m_results.size())
        return;
    const auto row = m_results[index].toMap();
    const auto address = row.value("address").toString();
    const auto target = address.isEmpty() ? "workspace = \"" + row.value("workspace").toString() + "\""
                                         : "window = \"address:" + address + "\"";
    setBusy(true);
    hyprctl({"dispatch", "hl.dsp.focus({ " + target + " })"}, [this](bool ok, const QByteArray &output) {
        setBusy(false);
        if (ok && output.trimmed() == "ok")
            emit switched();
        else
            setError(tr("Could not switch to the selected window or workspace."));
    });
}

bool Backend::writePreference(const QString &name, const QByteArray &data) {
    if (!QDir().mkpath(m_directory))
        return false;
    QSaveFile file(m_directory + '/' + name);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}

void Backend::saveShortcut(const QString &text) {
    if (m_busy)
        return;
    const auto shortcut = normalizeShortcut(text);
    setError({});
    if (shortcut.isEmpty()) {
        setError(tr("Enter a modifier and a letter, number, function key, Tab, or Space."));
        return;
    }
    if (shortcut == m_shortcut)
        return;

    setBusy(true);
    hyprctl({"-j", "binds"}, [this, shortcut](bool ok, const QByteArray &output) {
        const auto binds = QJsonDocument::fromJson(output);
        if (!ok || !binds.isArray()) {
            setBusy(false);
            setError(tr("Could not check the existing Hyprland shortcuts."));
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
            if (bind.value("modmask").toInt() != mask || !bind.value("submap").toString().isEmpty()
                || bind.value("key").toString().compare(parts.last(), Qt::CaseInsensitive) != 0)
                continue;
            if (shortcut == defaultShortcut && description == "Next workspace")
                continue;
            setBusy(false);
            setError(tr("This shortcut is already in use."));
            return;
        }

        if (!writePreference("shortcut", shortcut.toLatin1() + '\n')) {
            setBusy(false);
            setError(tr("Could not save your OmaView settings."));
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
                setError(tr("Hyprland could not reload the shortcut."));
            });
        });
    });
}

void Backend::setGlass(bool glass) {
    if (m_glass == glass)
        return;
    if (!writePreference("glass", glass ? "on\n" : "off\n")) {
        setError(tr("Could not save your OmaView settings."));
        emit glassChanged();
        return;
    }
    m_glass = glass;
    emit glassChanged();
}

void Backend::updateWorkspaceSettings() {
    QString folder = m_modesDirectory;
    while (!QFileInfo(folder).isDir() && folder != "/")
        folder = QFileInfo(folder).absolutePath();
    if (!m_modeWatcher.directories().contains(folder))
        m_modeWatcher.addPath(folder);

    static const QRegularExpression defaultPattern("default = \"(dwindle|scrolling|floating)\"");
    static const QRegularExpression modePattern("mode = \"(dwindle|scrolling|floating)\"");
    const QString defaultPath = m_modesDirectory + "/default.lua";
    const auto defaultMode = defaultPattern.match(QString::fromLatin1(readPreference(defaultPath))).captured(1);
    if (QFile::exists(defaultPath) && !m_modeWatcher.files().contains(defaultPath))
        m_modeWatcher.addPath(defaultPath);

    QJsonObject stationMapping;
    QFile journal(m_stationJournal);
    if (!m_stationJournal.isEmpty() && journal.open(QIODevice::ReadOnly)) {
        const auto document = QJsonDocument::fromJson(journal.read(65536)).object();
        if (document.value("pending").isNull() && document.value("preview").isNull())
            stationMapping = document.value("mapping").toObject();
    }
    const auto outputs = stationMapping.value("outputs").toArray();
    const auto blocks = stationMapping.value("blocks").toArray();
    const auto stationMode = stationMapping.value("mode").toString();
    if (!m_stationJournal.isEmpty()) {
        const auto stationFolder = QFileInfo(m_stationJournal).absolutePath();
        if (QFileInfo(stationFolder).isDir() && !m_modeWatcher.directories().contains(stationFolder))
            m_modeWatcher.addPath(stationFolder);
    }
    QVariantList rows;
    for (const auto &value : m_workspaceData) {
        const auto object = value.toObject();
        const int id = object.value("id").toInt();
        if (id <= 0)
            continue;
        const auto idText = QString::number(id);
        const QString path = m_modesDirectory + '/' + idText + ".lua";
        const auto savedMode = modePattern.match(QString::fromLatin1(readPreference(path))).captured(1);
        if (QFile::exists(path) && !m_modeWatcher.files().contains(path))
            m_modeWatcher.addPath(path);
        QString mode = savedMode;
        if (mode.isEmpty())
            mode = defaultMode == "floating" ? defaultMode : object.value("tiledLayout").toString(defaultMode);
        if (mode != "floating" && mode != "scrolling")
            mode = "dwindle";
        bool validGap = false;
        const int gap = readPreference(m_directory + "/snap-gap-" + idText).toInt(&validGap);
        const auto monitor = object.value("monitor").toString();
        int station = 0;
        if (stationMode != "nonrepetitive" && !outputs.isEmpty()) {
            const bool blocked = stationMode == "repetitive" && !blocks.isEmpty();
            for (int lane = 0; lane < outputs.size(); ++lane) {
                if (outputs.at(lane).toString() != monitor)
                    continue;
                if (blocked && blocks.at(lane).toInt(-1) == (id - 1) / 10)
                    station = (id - 1) % 10 + 1;
                else if (!blocked && lane == (id - 1) % outputs.size() && id <= 10 * outputs.size())
                    station = (id - 1) / outputs.size() + 1;
                break;
            }
        }
        rows.append(QVariantMap{{"id", id}, {"name", object.value("name").toString()},
                                {"monitor", monitor}, {"mode", mode}, {"station", station},
                                {"edgeSnap", readPreference(m_directory + "/edge-snap-" + idText) != "0"},
                                {"gap", validGap ? std::clamp(gap, 0, 32) : 8}});
    }
    std::sort(rows.begin(), rows.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value("id").toInt() < right.toMap().value("id").toInt();
    });
    m_workspaces = rows;
    emit workspacesChanged();
}

void Backend::setWorkspaceMode(int id, const QString &mode) {
    if (m_busy || id <= 0 || (mode != "dwindle" && mode != "scrolling" && mode != "floating"))
        return;
    const auto idText = QString::number(id);
    const QString path = m_modesDirectory + '/' + idText + ".lua";
    const QString expression = "o.workspace_mode({ workspace = \"" + idText + "\", mode = \"" + mode
                               + "\" }); if o.omaview_edge_snap then o.omaview_edge_snap() end";
    const QString record = "o.workspace_mode({ workspace = \"" + idText + "\", mode = \"" + mode + "\" })\n";
    const bool existed = QFile::exists(path);
    const auto previous = readPreference(path);
    QSaveFile file(path);
    const auto contents = record.toLatin1();
    if (!QDir().mkpath(m_modesDirectory) || !file.open(QIODevice::WriteOnly)
        || file.write(contents) != contents.size() || !file.commit()) {
        setError(tr("Could not save the workspace layout."));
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
            setError(tr("Hyprland could not apply the workspace layout."));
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
        setError(tr("Could not save the workspace snap settings."));
        return false;
    }
    setError({});
    updateWorkspaceSettings();
    return true;
}

void Backend::setSnapGap(int id, int gap) {
    if (saveSnapPreference(id, "snap-gap", std::clamp(gap, 0, 32)))
        hyprctl({"eval", "o.omaview_edge_snap()"}, [this](bool ok, const QByteArray &) {
            if (!ok)
                setError(tr("Hyprland could not update edge snapping."));
        });
}

void Backend::setEdgeSnap(int id, bool enabled) {
    if (!saveSnapPreference(id, "edge-snap", enabled ? 1 : 0))
        return;
    hyprctl({"eval", "o.omaview_edge_snap()"}, [this](bool ok, const QByteArray &) {
        if (!ok)
            setError(tr("Hyprland could not update edge snapping."));
    });
}

void Backend::snapWindow(const QString &address, int column, int row, int columns, int rows, int span) {
    if (m_busy || address.isEmpty()
        || columns < 1 || columns > 3 || rows < 1 || rows > 2 || column < 0 || row < 0 || row >= rows
        || span < 1 || column + span > columns)
        return;
    const auto entry = std::find_if(m_entries.cbegin(), m_entries.cend(), [&address](const QVariant &row) {
        return row.toMap().value("address").toString() == address;
    });
    if (entry == m_entries.cend()) {
        setError(tr("The selected window is no longer open."));
        return;
    }
    const auto args = QStringList{QString::number(column), QString::number(row), QString::number(columns),
                                  QString::number(rows), QString::number(span)};
    const QString expression = "assert(o.omaview_snap(\"" + address + "\", " + args.join(", ") + "))";
    setBusy(true);
    setError({});
    hyprctl({"eval", expression}, [this](bool ok, const QByteArray &output) {
        setBusy(false);
        if (ok && output.trimmed() == "ok")
            emit switched();
        else
            setError(tr("The window could not be snapped. Select a window on a floating workspace."));
    });
}
