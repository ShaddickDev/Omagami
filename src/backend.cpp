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
                      ? QStandardPaths::writableLocation(QStandardPaths::ConfigLocation) + "/night-relay"
                      : configDirectory),
      m_shortcut(normalizeShortcut(QString::fromLatin1(readPreference(m_directory + "/shortcut")))),
      m_glass(readPreference(m_directory + "/glass") != "off") {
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
    process->start("hyprctl", args);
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
    setError({});
    hyprctl({"-j", "clients"}, [this](bool ok, const QByteArray &output) {
        const auto clients = QJsonDocument::fromJson(output);
        if (!ok || !clients.isArray()) {
            setError(tr("Could not read windows from Hyprland."));
            return;
        }
        hyprctl({"-j", "workspaces"}, [this, clients](bool ok, const QByteArray &output) {
            const auto workspaces = QJsonDocument::fromJson(output);
            if (!ok || !workspaces.isArray()) {
                setError(tr("Could not read workspaces from Hyprland."));
                return;
            }
            loadEntries(clients.array(), workspaces.array());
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
        if (app == "night-relay" || !client.value("mapped").toBool(true) || !addressPattern.match(address).hasMatch())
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
            setError(tr("Could not save your Night Relay settings."));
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
        setError(tr("Could not save your Night Relay settings."));
        emit glassChanged();
        return;
    }
    m_glass = glass;
    emit glassChanged();
}
