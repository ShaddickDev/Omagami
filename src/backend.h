#pragma once

#include <QObject>
#include <QVariantList>
#include <functional>

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList results READ results NOTIFY resultsChanged)
    Q_PROPERTY(QString shortcut READ shortcut NOTIFY shortcutChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool glass READ glass WRITE setGlass NOTIFY glassChanged)

public:
    explicit Backend(const QString &configDirectory = {}, QObject *parent = nullptr);
    QVariantList results() const { return m_results; }
    QString shortcut() const { return m_shortcut; }
    QString error() const { return m_error; }
    bool busy() const { return m_busy; }
    bool glass() const { return m_glass; }

    static QString normalizeShortcut(const QString &text);
    void loadEntries(const QJsonArray &clients, const QJsonArray &workspaces);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void activate(int index);
    Q_INVOKABLE void saveShortcut(const QString &text);
    void setGlass(bool glass);

signals:
    void resultsChanged();
    void shortcutChanged();
    void errorChanged();
    void busyChanged();
    void glassChanged();
    void switched();

private:
    void hyprctl(const QStringList &args, std::function<void(bool, QByteArray)> callback);
    void setError(const QString &error);
    void setBusy(bool busy);
    bool writePreference(const QString &name, const QByteArray &data);

    QString m_directory;
    QString m_shortcut;
    QString m_query;
    QString m_error;
    QVariantList m_entries;
    QVariantList m_results;
    bool m_busy = false;
    bool m_glass = true;
};
