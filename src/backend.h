#pragma once

#include <QObject>
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonObject>
#include <QLocalSocket>
#include <QTimer>
#include <QVariantList>
#include <functional>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList results READ results NOTIFY resultsChanged)
    Q_PROPERTY(QString shortcut READ shortcut NOTIFY shortcutChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QVariantList workspaces READ workspaces NOTIFY workspacesChanged)
    Q_PROPERTY(int activeWorkspace READ activeWorkspace NOTIFY workspacesChanged)
    Q_PROPERTY(bool glass READ glass WRITE setGlass NOTIFY glassChanged)

public:
    explicit Backend(const QString &configDirectory = {}, QObject *parent = nullptr);
    QVariantList results() const { return m_results; }
    QString shortcut() const { return m_shortcut; }
    QString error() const { return m_error; }
    bool busy() const { return m_busy; }
    QVariantList workspaces() const { return m_workspaces; }
    int activeWorkspace() const { return m_activeWorkspace; }
    bool glass() const { return m_glass; }

    static QString normalizeShortcut(const QString &text);
    void loadEntries(const QJsonArray &clients, const QJsonArray &workspaces);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void activate(int index);
    Q_INVOKABLE void saveShortcut(const QString &text);
    Q_INVOKABLE void setWorkspaceMode(int id, const QString &mode);
    Q_INVOKABLE void setSnapGap(int id, int gap);
    Q_INVOKABLE void setEdgeSnap(int id, bool enabled);
    Q_INVOKABLE void snapWindow(const QString &address, int column, int row, int columns, int rows, int span);
    void setGlass(bool glass);

signals:
    void resultsChanged();
    void shortcutChanged();
    void errorChanged();
    void busyChanged();
    void glassChanged();
    void switched();
    void workspacesChanged();

private:
    void runCommand(const QString &program, const QStringList &args, std::function<void(bool, QByteArray)> callback);
    void hyprctl(const QStringList &args, std::function<void(bool, QByteArray)> callback);
    void updateWorkspaceSettings();
    bool saveSnapPreference(int id, const QString &key, int value);
    void setError(const QString &error);
    void setBusy(bool busy);
    bool writePreference(const QString &name, const QByteArray &data);

    QString m_directory;
    QString m_shortcut;
    QString m_query;
    QString m_error;
    QString m_modesDirectory;
    QString m_stationJournal;
    QLocalSocket m_events;
    QTimer m_refreshTimer;
    QTimer m_eventReconnect;
    bool m_refreshing = false;
    QFileSystemWatcher m_modeWatcher;
    QJsonArray m_workspaceData;
    QVariantList m_workspaces;
    int m_activeWorkspace = 0;
    QVariantList m_entries;
    QVariantList m_results;
    bool m_busy = false;
    bool m_glass = true;
};
