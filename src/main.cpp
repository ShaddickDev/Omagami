// OmaView switches between Hyprland windows and workspaces.

#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLockFile>
#include <QStandardPaths>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("omaview-workspaces");
    app.setApplicationVersion("0.1.0");

    // Matches the window to omaview-workspaces.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("omaview-workspaces");
    app.setWindowIcon(QIcon::fromTheme("omaview-workspaces", QIcon(":/omaview-workspaces.svg")));

    QQuickStyle::setStyle("Material");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend;

    const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT");
    const QString socket = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    QLockFile lock(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                   + "/omaview-workspaces-" + socket + ".lock");
    if (shot.isEmpty() && !lock.tryLock())
        return 0;

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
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
        if (app.arguments().contains("--workspaces"))
            QMetaObject::invokeMethod(engine.rootObjects().constFirst(), "showWorkspaces");
        backend.refresh();
    }

    return app.exec();
}
