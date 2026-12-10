#include <QAccessible>
#include <QDir>
#include <QDirIterator>
#include <cmath>
#include <functional>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QScopeGuard>
#include <QTemporaryDir>
#include <QImage>
#include <QUrlQuery>
#include <QtTest>

#include "backend.h"
#include "theme.h"
#include "prismwallpaper.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

bool hasItemWithText(QQuickItem *from, const QString &text) {
    for (auto *child : from->childItems()) {
        if (child->property("text").toString() == text)
            return true;
        if (hasItemWithText(child, text))
            return true;
    }
    return false;
}


// Every Tab stop on the shown page: (what it is, a problem or empty).
// A stop must be visible, have an accessible name, and show the focus ring
// (a text field shows its caret instead). Stops after the walk returns to
// where it began, or after 400 steps, which would mean a focus trap.
QStringList tabStopProblems(QQuickWindow *window, const QString &where, int *stops) {
    QStringList problems;
    QSet<QQuickItem *> seen;
    QQuickItem *first = nullptr;
    *stops = 0;
    for (int i = 0; i < 400; ++i) {
        QTest::keyClick(window, Qt::Key_Tab);
        QQuickItem *focus = window->activeFocusItem();
        if (!focus || focus == window->contentItem())
            continue;
        if (focus == first || seen.contains(focus))
            return problems;
        if (!first)
            first = focus;
        seen.insert(focus);
        ++*stops;
        const QString what = QString("%1: %2 \"%3\"").arg(where, QString::fromLatin1(focus->metaObject()->className()),
                                                           focus->objectName());
        if (!focus->isVisible() || focus->opacity() <= 0)
            problems << what + " is focused while hidden";
        QAccessibleInterface *a11y = QAccessible::queryAccessibleInterface(focus);
        const bool textInput = focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextEdit");
        if (!a11y || a11y->text(QAccessible::Name).trimmed().isEmpty())
            problems << what + " has no accessible name";
        if (!textInput) {
            bool ringShown = false;
            std::function<void(QQuickItem *)> look = [&](QQuickItem *node) {
                for (auto *child : node->childItems()) {
                    if (QString::fromLatin1(child->metaObject()->className()).startsWith("FocusRing")
                        && child->property("shown").toBool())
                        ringShown = true;
                    look(child);
                }
            };
            look(window->contentItem());
            if (!ringShown)
                problems << what + " shows no focus ring";
        }
    }
    problems << where + ": Tab never came back round (focus trap?)";
    return problems;
}


// WCAG contrast of a over b, and colour a laid at alpha over b.
double wcagLum(const QColor &c) {
    auto lin = [](double v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
    return 0.2126 * lin(c.redF()) + 0.7152 * lin(c.greenF()) + 0.0722 * lin(c.blueF());
}
double contrast(const QColor &a, const QColor &b) {
    const double x = wcagLum(a), y = wcagLum(b);
    return (std::max(x, y) + 0.05) / (std::min(x, y) + 0.05);
}
QColor over(const QColor &c, double alpha, const QColor &base) {
    return QColor::fromRgbF(c.redF() * alpha + base.redF() * (1 - alpha), c.greenF() * alpha + base.greenF() * (1 - alpha),
                            c.blueF() * alpha + base.blueF() * (1 - alpha));
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    QDirIterator files(folder, {"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files, QDirIterator::Subdirectories);
    while (files.hasNext()) {
        const QFileInfo info(files.next());
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class OmagamiTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void shortcutIsValidatedAndNormalized() {
        QCOMPARE(Backend::normalizeShortcut("shift + super + tab"), QString("Super+Shift+Tab"));
        QCOMPARE(Backend::normalizeShortcut("Ctrl+Alt+F12"), QString("Ctrl+Alt+F12"));
        QCOMPARE(Backend::normalizeShortcut("meta + `"), QString("Super+Grave"));
        QCOMPARE(Backend::normalizeShortcut("control+enter"), QString("Ctrl+Return"));
        QCOMPARE(Backend::normalizeShortcut("win+page_up"), QString("Super+PageUp"));
        QCOMPARE(Backend::normalizeShortcut("alt+/"), QString("Alt+Slash"));
        QVERIFY(Backend::normalizeShortcut("Super+Super+Tab").isEmpty());
        QVERIFY(Backend::normalizeShortcut("B").isEmpty());
        QVERIFY(Backend::normalizeShortcut("Ctrl+A; exec").isEmpty());
    }

    void shortcutRecordsFromKeyEvents() {
        QCOMPARE(Backend::shortcutFromKeyEvent(Qt::Key_J, Qt::ControlModifier | Qt::AltModifier),
                 QString("Ctrl+Alt+J"));
        QCOMPARE(Backend::shortcutFromKeyEvent(Qt::Key_Tab, Qt::MetaModifier), QString("Super+Tab"));
        QCOMPARE(Backend::shortcutFromKeyEvent(Qt::Key_Backtab, Qt::MetaModifier | Qt::ShiftModifier),
                 QString("Super+Shift+Tab"));
        QCOMPARE(Backend::shortcutFromKeyEvent(Qt::Key_Exclam, Qt::MetaModifier | Qt::ShiftModifier),
                 QString("Super+Shift+1"));
        QCOMPARE(Backend::shortcutFromKeyEvent(Qt::Key_QuoteLeft, Qt::AltModifier), QString("Alt+Grave"));
        QVERIFY(Backend::shortcutFromKeyEvent(Qt::Key_A, Qt::NoModifier).isEmpty());
        QVERIFY(Backend::shortcutFromKeyEvent(Qt::Key_Meta, Qt::MetaModifier).isEmpty());
        QCOMPARE(Backend::modifiersFromMask(Qt::MetaModifier | Qt::ShiftModifier),
                 (QStringList{"Super", "Shift"}));
        QCOMPARE(Backend::shortcutParts("Super+Shift+Tab"), (QStringList{"Super", "Shift", "Tab"}));
    }

    void legacyPluginIdsMigrateOnceTheNewPluginIsInstalled() {
        QTemporaryDir dir;
        auto write = [&](const QString &rel, const QByteArray &data) {
            QDir().mkpath(QFileInfo(dir.path() + "/" + rel).absolutePath());
            QFile f(dir.path() + "/" + rel);
            QVERIFY(f.open(QIODevice::WriteOnly));
            f.write(data);
        };
        const QByteArray legacy = R"({"bar":{"id":"luke.omagami","layout":{"left":["acme.menu","luke.omagami"],
            "tray":["luke.omagami-widget"]}},"plugins":{"luke.omagami":{"x":1}}})";
        write("shell.json", legacy);
        // Plugin not updated yet: the config must keep pointing at what is installed.
        write("plugins/luke.omagami/manifest.json", R"({"id":"luke.omagami"})");
        Backend backend(dir.path());
        QVERIFY(!backend.migrateLegacyPluginIds());
        QFile same(dir.path() + "/shell.json");
        QVERIFY(same.open(QIODevice::ReadOnly));
        QCOMPARE(same.readAll(), legacy);
        same.close();

        // `omarchy plugin update` brought the new manifest into the old folder.
        write("plugins/luke.omagami/manifest.json", R"({"id":"omagami.bar"})");
        write("plugins/luke.omagami-widget/manifest.json", R"({"id":"omagami.widget"})");
        QVERIFY(backend.migrateLegacyPluginIds());
        QVERIFY(QFileInfo::exists(dir.path() + "/plugins/omagami.bar/manifest.json"));
        QVERIFY(QFileInfo::exists(dir.path() + "/plugins/omagami.widget/manifest.json"));
        QVERIFY(!QFileInfo::exists(dir.path() + "/plugins/luke.omagami"));
        QFile out(dir.path() + "/shell.json");
        QVERIFY(out.open(QIODevice::ReadOnly));
        const QJsonObject cfg = QJsonDocument::fromJson(out.readAll()).object();
        const QJsonObject bar = cfg.value("bar").toObject();
        QCOMPARE(bar.value("id").toString(), QString("omagami.bar"));
        QCOMPARE(bar.value("layout").toObject().value("left").toArray().at(0).toString(), QString("acme.menu"));
        QCOMPARE(bar.value("layout").toObject().value("left").toArray().at(1).toString(), QString("omagami.bar"));
        QCOMPARE(bar.value("layout").toObject().value("tray").toArray().at(0).toString(), QString("omagami.widget"));
        QVERIFY(cfg.value("plugins").toObject().contains("omagami.bar"));
        QVERIFY(!QString::fromUtf8(QJsonDocument(cfg).toJson()).contains("luke.omagami"));
        QVERIFY(!backend.migrateLegacyPluginIds());
    }

    void settingsPersistAndAffectSearchAndSnap() {
        QTemporaryDir dir;
        {
            Backend backend(dir.path());
            QCOMPARE(backend.glassOpacity(), 78);
            QCOMPARE(backend.accentTint(), 15);
            QCOMPARE(backend.windowSize(), QString("standard"));
            QVERIFY(backend.animations());
            QVERIFY(backend.showWorkspacesInSearch());
            QVERIFY(backend.showAppSubtitle());
            QVERIFY(backend.showFooterHints());
            QCOMPARE(backend.sortOrder(), QString("recent"));
            QVERIFY(backend.autoArrangeCompanions());
            QVERIFY(backend.edgeTileOnDrag());

            backend.setGlassOpacity(90);
            backend.setAccentTint(25);
            backend.setWindowSize("spacious");
            backend.setAnimations(false);
            backend.setShowWorkspacesInSearch(false);
            backend.setShowAppSubtitle(false);
            backend.setShowFooterHints(false);
            backend.setSortOrder("title");
            backend.setAutoArrangeCompanions(false);
            backend.setEdgeTileOnDrag(false);
        }

        Backend reloaded(dir.path());
        QCOMPARE(reloaded.glassOpacity(), 90);
        QCOMPARE(reloaded.accentTint(), 25);
        QCOMPARE(reloaded.windowSize(), QString("spacious"));
        QVERIFY(!reloaded.animations());
        QVERIFY(!reloaded.showWorkspacesInSearch());
        QVERIFY(!reloaded.showAppSubtitle());
        QVERIFY(!reloaded.showFooterHints());
        QCOMPARE(reloaded.sortOrder(), QString("title"));
        QVERIFY(!reloaded.autoArrangeCompanions());
        QVERIFY(!reloaded.edgeTileOnDrag());
        QFile edgePref(dir.filePath("edge-tile"));
        QVERIFY(edgePref.open(QIODevice::ReadOnly));
        QCOMPARE(edgePref.readAll().trimmed(), QByteArray("off"));

        reloaded.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x11","class":"Term","title":"Zeta","floating":true,"workspace":{"id":2},"focusHistoryID":0},
            {"address":"0x12","class":"Browser","title":"Alpha","floating":true,"workspace":{"id":1},"focusHistoryID":1}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"},{"id":2,"name":"2"}])").array());

        // Workspaces hidden and sorted alphabetically by title.
        QCOMPARE(reloaded.results().size(), 2);
        QCOMPARE(reloaded.results().at(0).toMap().value("title").toString(), QString("Alpha"));
        QCOMPARE(reloaded.results().at(1).toMap().value("title").toString(), QString("Zeta"));

        // Snap with autoArrangeCompanions disabled passes empty remaining slots.
        const auto previousPath = qgetenv("PATH");
        const auto restorePath = qScopeGuard([previousPath] { qputenv("PATH", previousPath); });
        const auto fakeHypr = dir.filePath("hyprctl");
        const auto hyprLog = dir.filePath("hyprctl-snap");
        QVERIFY(write(fakeHypr, "#!/bin/sh\nprintf '%s\\n' \"$2\" > '" + hyprLog.toUtf8() + "'\necho ok\n"));
        QVERIFY(QFile::setPermissions(fakeHypr, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("PATH", dir.path().toUtf8() + ':' + previousPath);

        const QVariantList halves{QVariantList{0, 0, 1}, QVariantList{1, 0, 1}};
        QSignalSpy switched(&reloaded, &Backend::switched);
        reloaded.snapWindow("0x11", 2, 1, halves, 0);
        QTRY_COMPARE(switched.count(), 1);
        QFile log(hyprLog);
        QVERIFY(log.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(log.readAll()).trimmed(),
                 QString("assert(o.omagami_snap(\"0x11\", 0, 0, 2, 1, 1, {}))"));

        reloaded.resetSettings();
        QCOMPARE(reloaded.glassOpacity(), 78);
        QCOMPARE(reloaded.accentTint(), 15);
        QCOMPARE(reloaded.windowSize(), QString("standard"));
        QVERIFY(reloaded.animations());
        QVERIFY(reloaded.showWorkspacesInSearch());
        QCOMPARE(reloaded.sortOrder(), QString("recent"));
        QVERIFY(reloaded.autoArrangeCompanions());
        QVERIFY(reloaded.edgeTileOnDrag());
        QFile edgePrefReset(dir.filePath("edge-tile"));
        QVERIFY(edgePrefReset.open(QIODevice::ReadOnly));
        QCOMPARE(edgePrefReset.readAll().trimmed(), QByteArray("on"));
        // Workspaces re-appear and recent sort restores Zeta first.
        QCOMPARE(reloaded.results().size(), 4);
        QCOMPARE(reloaded.results().at(0).toMap().value("title").toString(), QString("Zeta"));
    }

    void motionSettingHasThreeLevelsAndReadsTheOldToggle() {
        // Full, Reduced or Off (docs/interaction-language-plan.md §6). A
        // settings file from before keeps its choice: animations:false is Off.
        QTemporaryDir dir;
        QVERIFY(write(dir.filePath("settings.json"), R"({"animations":false})"));
        {
            Backend backend(dir.path());
            QCOMPARE(backend.motion(), QString("off"));
            QVERIFY(!backend.animations());
            backend.setMotion("reduced");
            QVERIFY(backend.animations());
            backend.setMotion("sideways");
            QCOMPARE(backend.motion(), QString("reduced"));
        }
        Backend reloaded(dir.path());
        QCOMPARE(reloaded.motion(), QString("reduced"));
        reloaded.setAnimations(true);
        QCOMPARE(reloaded.motion(), QString("full"));
    }

    void resetSettingsCanBeUndone() {
        // Reset acts at once and offers Undo (plan §6), so undoing must put
        // back every value and preference file it replaced, and stay put.
        QTemporaryDir dir;
        {
            Backend backend(dir.path());
            backend.setWindowSize("spacious");
            backend.setMotion("reduced");
            backend.setEdgeTileOnDrag(false);
            backend.setGlassOpacity(90);
            backend.resetSettings();
            QCOMPARE(backend.windowSize(), QString("standard"));
            QCOMPARE(backend.motion(), QString("full"));
            QVERIFY(backend.edgeTileOnDrag());
            backend.undoResetSettings();
            QCOMPARE(backend.windowSize(), QString("spacious"));
            QCOMPARE(backend.motion(), QString("reduced"));
            QVERIFY(!backend.edgeTileOnDrag());
            QCOMPARE(backend.glassOpacity(), 90);
            backend.undoResetSettings();  // a second undo has nothing to undo
            QCOMPARE(backend.windowSize(), QString("spacious"));
        }
        Backend reloaded(dir.path());
        QCOMPARE(reloaded.windowSize(), QString("spacious"));
        QCOMPARE(reloaded.motion(), QString("reduced"));
        QVERIFY(!reloaded.edgeTileOnDrag());
    }

    void snapExpressionFormatsRemainingLayoutSlots() {
        const QVariantList halves{QVariantList{0, 0, 1}, QVariantList{1, 0, 1}};
        QCOMPARE(Backend::snapExpression("0x1a", 2, 1, halves, 0),
                 QString("assert(o.omagami_snap(\"0x1a\", 0, 0, 2, 1, 1, {{1, 0, 1}}))"));

        const QVariantList wideRight{QVariantList{0, 0, 1}, QVariantList{1, 0, 2}};
        QCOMPARE(Backend::snapExpression("0x1a", 3, 1, wideRight, 0),
                 QString("assert(o.omagami_snap(\"0x1a\", 0, 0, 3, 1, 1, {{1, 0, 2}}))"));

        const QVariantList thirds{QVariantList{0, 0, 1}, QVariantList{1, 0, 1}, QVariantList{2, 0, 1}};
        QCOMPARE(Backend::snapExpression("0x1a", 3, 1, thirds, 1),
                 QString("assert(o.omagami_snap(\"0x1a\", 1, 0, 3, 1, 1, {{0, 0, 1}, {2, 0, 1}}))"));

        const QVariantList quarters{QVariantList{0, 0, 1}, QVariantList{1, 0, 1},
                                    QVariantList{0, 1, 1}, QVariantList{1, 1, 1}};
        QCOMPARE(Backend::snapExpression("0x1a", 2, 2, quarters, 3),
                 QString("assert(o.omagami_snap(\"0x1a\", 1, 1, 2, 2, 1, {{0, 0, 1}, {1, 0, 1}, {0, 1, 1}}))"));

        QVERIFY(Backend::snapExpression("not-an-address", 2, 1, halves, 0).isEmpty());
        QVERIFY(Backend::snapExpression("0x1a", 2, 1, halves, 2).isEmpty());
        QVERIFY(Backend::snapExpression("0x1a", 2, 1, {}, 0).isEmpty());
        QVERIFY(Backend::snapExpression("0x1a", 2, 1, {QVariantList{1, 0, 2}}, 0).isEmpty());
    }

    void ranksResultsAndSkipsItsOwnWindow() {
        QTemporaryDir dir;
        Backend backend(dir.path());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x11","class":"Editor","title":"Project","workspace":{"id":2}},
            {"address":"0x12","class":"omagami","title":"Omagami","workspace":{"id":2}}
        ])").array(), QJsonDocument::fromJson(R"([{"id":2,"name":"2"}])").array());
        QCOMPARE(backend.results().size(), 2);
        backend.search("#2");
        QVERIFY(backend.results().first().toMap().value("address").toString().isEmpty());
        backend.search("EDITOR");
        QCOMPARE(backend.results().size(), 1);
        QCOMPARE(backend.results().first().toMap().value("address").toString(), QString("0x11"));
    }

    void workspaceSettingsFollowOmarchysModeFile() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("layouts"));
        QVERIFY(write(dir.path() + "/layouts/7.lua", R"(o.workspace_mode({ workspace = "7", mode = "floating" }))"));
        QVERIFY(write(dir.path() + "/snap-gap-7", "12"));
        Backend backend(dir.path());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x11","class":"Term","title":"Shell","workspace":{"id":7},"focusHistoryID":0},
            {"address":"0x12","class":"Browser","title":"Docs","workspace":{"id":7},"focusHistoryID":1}
        ])").array(), QJsonDocument::fromJson(R"([
            {"id":7,"name":"7","monitor":"DP-1","tiledLayout":"dwindle"},
            {"id":8,"name":"8","monitor":"DP-2","tiledLayout":"scrolling"}
        ])").array());
        QCOMPARE(backend.workspaces().at(0).toMap().value("mode").toString(), QString("floating"));
        QCOMPARE(backend.workspaces().at(0).toMap().value("gap").toInt(), 12);
        QCOMPARE(backend.workspaces().at(0).toMap().value("windowCount").toInt(), 2);
        QCOMPARE(backend.workspaces().at(1).toMap().value("mode").toString(), QString("scrolling"));
        QCOMPARE(backend.workspaces().at(1).toMap().value("windowCount").toInt(), 0);
        QVERIFY(write(dir.path() + "/layouts/7.lua", R"(o.workspace_mode({ workspace = "7", mode = "scrolling" }))"));
        QTRY_COMPARE(backend.workspaces().at(0).toMap().value("mode").toString(), QString("scrolling"));
    }

    void stationSyncFollowsMapAndConfigLive() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("station"));
        QVERIFY(write(dir.path() + "/station/workspace-map.json", R"({
            "mapping": {"outputs": ["DP-3", "DP-4"]},
            "pending": null,
            "preview": null
        })"));
        QVERIFY(write(dir.path() + "/station/config.json", R"({"windows": {"innerGap": 14}})"));

        Backend backend(dir.path());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x11","class":"Browser","title":"Docs","floating":true,"workspace":{"id":3},"focusHistoryID":0}
        ])").array(), QJsonDocument::fromJson(R"([
            {"id":1,"name":"1","monitor":"DP-3"},
            {"id":2,"name":"2","monitor":"DP-4"},
            {"id":3,"name":"3","monitor":"DP-3"},
            {"id":4,"name":"4","monitor":"DP-4"},
            {"id":11,"name":"11","monitor":"DP-4"}
        ])").array());

        QVERIFY(backend.stationActive());
        QCOMPARE(backend.stationMode(), QString("station"));
        QCOMPARE(backend.workspaces().at(0).toMap().value("station").toInt(), 1);
        QCOMPARE(backend.workspaces().at(1).toMap().value("station").toInt(), 1);
        QCOMPARE(backend.workspaces().at(2).toMap().value("station").toInt(), 2);
        QCOMPARE(backend.workspaces().at(3).toMap().value("station").toInt(), 2);
        QCOMPARE(backend.workspaces().at(0).toMap().value("gap").toInt(), 7);

        backend.search("s2");
        QCOMPARE(backend.results().size(), 3);
        QCOMPARE(backend.results().first().toMap().value("station").toInt(), 2);

        // Live switch to Repetitive mode and a new inner gap updates without restart.
        QVERIFY(write(dir.path() + "/station/workspace-map.json", R"({
            "mapping": {"outputs": ["DP-3", "DP-4"], "mode": "repetitive", "blocks": [0, 1], "counts": [3, 3]},
            "pending": null,
            "preview": null
        })"));
        QVERIFY(write(dir.path() + "/station/config.json", R"({"windows": {"innerGap": 20}})"));
        QTRY_COMPARE(backend.stationMode(), QString("repetitive"));
        QCOMPARE(backend.workspaces().at(0).toMap().value("gap").toInt(), 10);
        QCOMPARE(backend.workspaces().at(4).toMap().value("station").toInt(), 0);
        QCOMPARE(backend.workspaces().at(4).toMap().value("displayNumber").toInt(), 1);
    }

    void stationActivationUsesStationIpc() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("station"));
        QVERIFY(write(dir.path() + "/station/workspace-map.json", R"({
            "mapping": {"outputs": ["DP-3", "DP-4"]},
            "pending": null,
            "preview": null
        })"));
        const auto previousPath = qgetenv("PATH");
        const auto restorePath = qScopeGuard([previousPath] { qputenv("PATH", previousPath); });
        const auto shellCmd = dir.filePath("omarchy-shell");
        const auto shellLog = dir.filePath("shell-args");
        QVERIFY(write(shellCmd, "#!/bin/sh\nprintf '%s\\n' \"$*\" > '" + shellLog.toUtf8() + "'\n"));
        QVERIFY(QFile::setPermissions(shellCmd, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("PATH", dir.path().toUtf8() + ':' + previousPath);

        Backend backend(dir.path());
        backend.loadEntries({}, QJsonDocument::fromJson(R"([
            {"id":1,"name":"1","monitor":"DP-3"},
            {"id":3,"name":"3","monitor":"DP-3"}
        ])").array());
        QSignalSpy switched(&backend, &Backend::switched);
        backend.activate(1);
        QTRY_COMPARE(switched.count(), 1);
        QFile log(shellLog);
        QVERIFY(log.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(log.readAll()).trimmed(), QString("yakumy.station switchStation 2"));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeFollowsTheWallpapersLight() {
        // The Prism wallpaper publishes its light beside omarchy/current; the
        // app's mark reads it live and goes back to its own colors when it goes.
        QTemporaryDir dir;
        const QString current = dir.path() + "/omarchy/current";
        QVERIFY(QDir().mkpath(current + "/theme"));
        QVERIFY(QDir().mkpath(dir.path() + "/omagami"));
        QVERIFY(write(dir.path() + "/omagami/mark-light", "aurora\n"));
        Theme theme(current);
        QCOMPARE(theme.markLight(), QString("aurora"));
        QSignalSpy spy(&theme, &Theme::markLightChanged);
        QVERIFY(write(dir.path() + "/omagami/mark-light", "ember\n"));
        QTRY_COMPARE(theme.markLight(), QString("ember"));
        QVERIFY(QFile::remove(dir.path() + "/omagami/mark-light"));
        QTRY_COMPARE(theme.markLight(), QString());
        QVERIFY(spy.count() >= 2);
    }

    void themeAccentTextEnsuresContrast() {
        auto relLum = [](const QColor &c) {
            auto lin = [](double v) { return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4); };
            return 0.2126 * lin(c.redF()) + 0.7152 * lin(c.greenF()) + 0.0722 * lin(c.blueF());
        };
        auto ratio = [&](const QColor &a, const QColor &b) {
            const double l1 = relLum(a), l2 = relLum(b);
            return (std::max(l1, l2) + 0.05) / (std::min(l1, l2) + 0.05);
        };

        // Dark theme with muted/dark accent (#7b534e on #000000) lifts accentText toward foreground.
        {
            QTemporaryDir dir;
            QVERIFY(QDir(dir.path()).mkpath("theme"));
            QVERIFY(write(dir.filePath("theme/colors.toml"),
                          "accent = \"#7b534e\"\n"
                          "background = \"#000000\"\n"
                          "foreground = \"#d9afa7\"\n"));
            Theme theme(dir.path());
            QCOMPARE(theme.accent(), QColor("#7b534e"));
            QVERIFY(theme.accentText() != theme.accent());
            QVERIFY(ratio(theme.accentText(), theme.background()) >= 6.4);
        }

        // Light theme with pale accent darkens accentText for legibility.
        {
            QTemporaryDir dir;
            QVERIFY(QDir(dir.path()).mkpath("theme"));
            QVERIFY(write(dir.filePath("theme/colors.toml"),
                          "accent = \"#e0af68\"\n"
                          "background = \"#ffffff\"\n"
                          "foreground = \"#1e1e2e\"\n"));
            Theme theme(dir.path());
            QVERIFY(theme.accentText() != theme.accent());
            QVERIFY(ratio(theme.accentText(), theme.background()) >= 6.4);
        }

        // An accent that already reads well moves no more than it must: here
        // a hair, so it also reads on its own selected tint (4.5:1).
        {
            QTemporaryDir dir;
            QVERIFY(QDir(dir.path()).mkpath("theme"));
            QVERIFY(write(dir.filePath("theme/colors.toml"),
                          "accent = \"#7aa2f7\"\n"
                          "background = \"#1a1b26\"\n"
                          "foreground = \"#c0caf5\"\n"));
            Theme theme(dir.path());
            const QColor a = theme.accentText(), b("#7aa2f7");
            QVERIFY(std::abs(a.red() - b.red()) <= 3 && std::abs(a.green() - b.green()) <= 3
                    && std::abs(a.blue() - b.blue()) <= 3);
            QVERIFY(ratio(a, over(theme.accent(), 0.23, theme.background())) >= 4.5);
        }
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        // The fake Hyprland lives outside the theme directory, whose changes
        // the Theme also follows.
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        // Once on start (no redundant duplicate call on initial event socket connect).
        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 1);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 1);
        // Events arrive in pieces; only a whole configreloaded line counts.
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 1);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void themeFollowsStationRoundingWithoutReload() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        const QString stationConfig = dir.filePath("station/config.json");
        QVERIFY(QDir(dir.path()).mkpath("station"));
        QVERIFY(write(stationConfig, R"({"windows":{"rounding":4}})"));

        Theme theme(dir.path(), nullptr, command, {}, stationConfig);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":12}"));
        QVERIFY(write(stationConfig, R"({"windows":{"rounding":12}})"));
        QTRY_COMPARE(theme.radius(), 12);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        // Before the first pick there is no ~/.config/omarchy to watch.
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        // An untranslated counted string falls back to English, with English rules.
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void motionUsesInteractionTokens() {
        // Timings come from Interaction.js (docs/interaction-language-plan.md),
        // so the app keeps one motion scale. motion(1) only asks whether
        // animations are on; the recording pulse is the one ambient effect.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        const QRegularExpression raw(R"(motion\((?!1\))\d+\)|duration:\s*(?!550\b)\d+)");
        QStringList problems;
        QDirIterator qml(sources, {"*.qml"}, QDir::Files, QDirIterator::Subdirectories);
        while (qml.hasNext()) {
            const QString name = QDir(sources).relativeFilePath(qml.next());
            QFile file(sources + "/" + name);
            QVERIFY(file.open(QIODevice::ReadOnly));
            const QStringList lines = QString::fromUtf8(file.readAll()).split('\n');
            for (int i = 0; i < lines.size(); ++i)
                if (raw.match(lines[i]).hasMatch())
                    problems << QString("%1:%2: %3").arg(name).arg(i + 1).arg(lines[i].trimmed());
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void prismWallpaperSceneMakesSense() {
        using namespace PrismScene;
        // The background picks the light
        QCOMPARE(lightForBackground("/t/backgrounds/1-dark-side.png"), int(DarkSide));
        QCOMPARE(lightForBackground("/t/backgrounds/3-Aurora.jpg"), int(Aurora));
        QCOMPARE(lightForBackground("/t/backgrounds/5-neon.png"), int(Neon));
        QCOMPARE(lightForBackground("/t/backgrounds/holiday.jpg"), int(DarkSide));

        // A table, a crown of twelve triangles, a pavilion of six; every corner
        // lies on or inside every face
        QCOMPARE(planes().size(), 19);
        for (const QVector3D &corner : sparkCorners())
            for (const Plane &face : planes())
                QVERIFY(QVector3D::dotProduct(face.normal, corner) <= face.offset + 1e-4f);

        // The stone sits under the centre of the screen, not the corner
        const Rotation r = rotation(0.3f, 0.17f);
        QVERIFY(coversPoint(r, stoneCentre()));
        QVERIFY(!coversPoint(r, QVector2D(0.8f, 0.45f)));

        // The beam meets the stone, enters on its left and leaves on its right
        // as a spread of colour, for any turn of it
        for (float yaw = 0.0f; yaw < 6.28f; yaw += 0.37f) {
            const BeamPath beam = traceBeam(rotation(yaw, 0.17f), 16.0f / 9.0f);
            QVERIFY(beam.hit);
            QVERIFY(beam.entry.x() < stoneCentre().x());
            QVERIFY(std::abs(beam.fanRed.length() - 1.0f) < 1e-3f);
            QVERIFY(std::abs(beam.fanViolet.length() - 1.0f) < 1e-3f);
        }
    }

    void barPluginSharesTheInteractionLanguage() {
        // Phase 5: the bar plugin and the tray widget ship a copy of the app's
        // tokens (a plugin can't import from the app), time everything through
        // Style.duration(Ix.<token>) so Omarchy's animation switch still rules,
        // and the two BarWidget copies differ only in their module name.
        const QString root = QFileInfo(QFINDTESTDATA("../src/Interaction.js")).absolutePath() + "/..";
        auto read = [](const QString &path) {
            QFile file(path);
            return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll()) : QString();
        };
        const QString tokens = read(root + "/src/Interaction.js");
        QVERIFY(!tokens.isEmpty());
        QCOMPARE(read(root + "/share/shell-plugin/Interaction.js"), tokens);
        QCOMPARE(read(root + "/share/shell-widget/Interaction.js"), tokens);

        QString widget = read(root + "/share/shell-widget/BarWidget.qml");
        widget.replace("moduleName: \"omagami.widget\"", "moduleName: \"omagami.bar\"");
        QCOMPARE(widget, read(root + "/share/shell-plugin/BarWidget.qml"));

        // Omagami's shell parts share one palette, wallpaper colours included.
        const QString tone = read(root + "/share/shell-plugin/Tone.qml");
        QVERIFY(tone.contains("pragma Singleton"));
        for (const QString &dir : {QStringLiteral("shell-widget"), QStringLiteral("dock"), QStringLiteral("spotlight")})
            QCOMPARE(read(root + "/share/" + dir + "/Tone.qml"), tone);

        const QRegularExpression raw(R"(Style\.duration\((?!1\)|Ix\.)|duration:\s*\d|Easing\.(In[A-Z]|OutBack))");
        QStringList problems;
        for (const QString &dir : {QStringLiteral("shell-plugin"), QStringLiteral("shell-widget")}) {
            for (const QFileInfo &info : QDir(root + "/share/" + dir).entryInfoList({"*.qml"}, QDir::Files)) {
                const QStringList lines = read(info.filePath()).split('\n');
                for (int i = 0; i < lines.size(); ++i)
                    if (raw.match(lines[i]).hasMatch())
                        problems << QString("%1/%2:%3: %4").arg(dir, info.fileName()).arg(i + 1).arg(lines[i].trimmed());
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void englishCatalogListsEveryString() {
        // en.json is what translators work from: every text the sources
        // translate is in it, as itself or, when counted, as its English
        // plural forms, and nothing else is.
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        // A catalog may lack a string (it shows in English meanwhile), but what
        // it has translates something in en.json, with the same placeholders,
        // and a counted string has every form its language uses.
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            // Some languages reach a form only at a million ("many" in French).
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    // A form other than "other" may say its number in words.
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        // A temp language and theme, so the test never depends on the desktop's.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x10","class":"Terminal","title":"Shell","workspace":{"id":1},"focusHistoryID":0},
            {"address":"0x20","class":"Browser","title":"Docs","workspace":{"id":2},"focusHistoryID":1}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"},{"id":2,"name":"2"}])").array());

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *results = item(window->contentItem(), "results");
        auto *search = item(window->contentItem(), "searchField");
        auto *pages = item(window->contentItem(), "pages");
        QVERIFY(results);
        QVERIFY(search);
        QVERIFY(pages);
        QCOMPARE(results->property("count").toInt(), 2);
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(results->property("currentIndex").toInt(), 1);
        QTest::keyClick(window, Qt::Key_2);
        QCOMPARE(results->property("count").toInt(), 2);
        QTest::keyClick(window, Qt::Key_F4);
        QCOMPARE(pages->property("currentIndex").toInt(), 1);
        auto *shortcut = item(window->contentItem(), "shortcutField");
        QVERIFY(shortcut);
        QCOMPARE(shortcut->property("text").toString(), QString("Super+Tab"));

        // Keybind recording captures a chord and Escape cancels recording without leaving Settings.
        auto *recordBtn = item(window->contentItem(), "recordShortcutButton");
        auto *recorder = item(window->contentItem(), "shortcutRecorder");
        QVERIFY(recordBtn && recorder);
        const QPoint recordPos = recordBtn->mapToScene({recordBtn->width() / 2, recordBtn->height() / 2}).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, recordPos);
        QVERIFY(window->property("recordingShortcut").toBool());
        QVERIFY(recorder->isVisible());
        QTest::keyClick(window, Qt::Key_Escape);
        QVERIFY(!window->property("recordingShortcut").toBool());
        QCOMPARE(pages->property("currentIndex").toInt(), 1);
        QTRY_VERIFY(!recorder->isVisible());

        const QPoint recordPos2 = recordBtn->mapToScene({recordBtn->width() / 2, recordBtn->height() / 2}).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, recordPos2);
        QVERIFY(window->property("recordingShortcut").toBool());
        QTest::keyClick(window, Qt::Key_J, Qt::ControlModifier | Qt::AltModifier);
        QVERIFY(!window->property("recordingShortcut").toBool());
        QCOMPARE(shortcut->property("text").toString(), QString("Ctrl+Alt+J"));

        // Settings is the admin side: Shortcuts, then Advanced.
        auto *shortcutsTab = item(window->contentItem(), "settingsTabShortcuts");
        auto *advancedTab = item(window->contentItem(), "settingsTabAdvanced");
        QVERIFY(shortcutsTab && advancedTab);
        QVERIFY(!item(window->contentItem(), "settingsTabAppearance"));
        QTRY_VERIFY(advancedTab->isVisible() && advancedTab->y() > shortcutsTab->y());
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          advancedTab->mapToScene({advancedTab->width() / 2, advancedTab->height() / 2}).toPoint());
        QCOMPARE(window->property("settingsTab").toInt(), 1);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          shortcutsTab->mapToScene({shortcutsTab->width() / 2, shortcutsTab->height() / 2}).toPoint());
        QCOMPARE(window->property("settingsTab").toInt(), 0);

        // Glass and Behavior live under Desktop.
        QTest::keyClick(window, Qt::Key_F3);
        auto *glassTab = item(window->contentItem(), "themesSectionGlass");
        auto *behaviorTab = item(window->contentItem(), "themesSectionBehavior");
        QVERIFY(glassTab && behaviorTab);
        QTRY_VERIFY(glassTab->isVisible() && behaviorTab->y() > glassTab->y());
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          glassTab->mapToScene({glassTab->width() / 2, glassTab->height() / 2}).toPoint());
        QCOMPARE(window->property("themesTab").toInt(), 5);
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier,
                          behaviorTab->mapToScene({behaviorTab->width() / 2, behaviorTab->height() / 2}).toPoint());
        QCOMPARE(window->property("themesTab").toInt(), 6);

        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(pages->property("currentIndex").toInt(), 0);
        QVERIFY(search->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_F1);
        QCOMPARE(pages->property("currentIndex").toInt(), 0);
        auto *workspacePicker = item(window->contentItem(), "workspacePicker");
        QVERIFY(workspacePicker);
        QVERIFY(workspacePicker->hasActiveFocus());
        QCOMPARE(workspacePicker->property("count").toInt(), 2);
        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(pages->property("currentIndex").toInt(), 0);
        QVERIFY(search->hasActiveFocus());

        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, Qt::Key_F6);
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x01","class":"Terminal","workspace":{"id":1},"focusHistoryID":0},
            {"address":"0x02","class":"Browser","workspace":{"id":1},"focusHistoryID":1},
            {"address":"0x03","class":"Editor","workspace":{"id":2},"focusHistoryID":2}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"},{"id":2,"name":"2"}])").array());
        QVERIFY(QMetaObject::invokeMethod(window, "cycleWindows", QVariant(1), QVariant(QString("0x01"))));
        QVERIFY(window->property("hudMode").toBool());
        auto *cycleHud = item(window->contentItem(), "cycleHud");
        QVERIFY(cycleHud && cycleHud->isVisible());
        QVERIFY(window->height() < 300);
        QTRY_COMPARE(results->property("count").toInt(), 2);
        QTRY_COMPARE(results->property("currentIndex").toInt(), 1);
        QVERIFY(QMetaObject::invokeMethod(window, "cycleWindows", QVariant(1), QVariant(QString("-"))));
        QCOMPARE(results->property("currentIndex").toInt(), 0);
        QTest::keyClick(window, Qt::Key_Right);
        QCOMPARE(window->property("cycleWorkspace").toInt(), 2);
        QCOMPARE(results->property("count").toInt(), 1);
        QTest::keyClick(window, Qt::Key_Left);
        QCOMPARE(window->property("cycleWorkspace").toInt(), 1);
        QCOMPARE(results->property("count").toInt(), 2);

        engine.setInitialProperties({{"titlebarPopup", true}, {"visible", true}});
        engine.load(QUrl("qrc:/Main.qml"));
        QCOMPARE(engine.rootObjects().size(), 2);
        auto *dropdown = qobject_cast<QQuickWindow *>(engine.rootObjects().last());
        QVERIFY(dropdown);
        QVERIFY(QTest::qWaitForWindowExposed(dropdown));
        dropdown->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(dropdown));
        QCOMPARE(dropdown->size(), QSize(386, 224));
        auto *choices = item(dropdown->contentItem(), "popupChoices");
        QVERIFY(choices && choices->isVisible());
        QVERIFY(choices->mapToScene({0, choices->height()}).y() <= dropdown->height());
        QVERIFY(!hasItemWithText(dropdown->contentItem(), QStringLiteral("×")));
        QTest::keyClick(dropdown, Qt::Key_Escape);
        QTRY_VERIFY(!dropdown->isVisible());
        QVERIFY(window->isVisible());

        const auto previousPath = qgetenv("PATH");
        const auto restorePath = qScopeGuard([previousPath] { qputenv("PATH", previousPath); });
        const auto tileCommand = dir.filePath("omarchy-hyprland-window-tile");
        QVERIFY(write(tileCommand, "#!/bin/sh\ntest \"$1\" = 0x01\n"));
        QVERIFY(QFile::setPermissions(tileCommand, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        const auto fakeHypr = dir.filePath("hyprctl");
        const auto hyprLog = dir.filePath("hyprctl-args");
        QVERIFY(write(fakeHypr, "#!/bin/sh\nprintf '%s\\n' \"$2\" > '" + hyprLog.toUtf8() + "'\necho ok\n"));
        QVERIFY(QFile::setPermissions(fakeHypr, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("PATH", dir.path().toUtf8() + ':' + previousPath);

        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x01","class":"Terminal","floating":true,"workspace":{"id":1},"focusHistoryID":0},
            {"address":"0x02","class":"Browser","floating":true,"workspace":{"id":1},"focusHistoryID":1},
            {"address":"0x04","class":"Notes","floating":true,"hidden":true,"workspace":{"id":1},"focusHistoryID":2},
            {"address":"0x05","class":"Video","floating":true,"fullscreen":2,"workspace":{"id":1},"focusHistoryID":3},
            {"address":"0x06","class":"Tiled","floating":false,"workspace":{"id":1},"focusHistoryID":4},
            {"address":"0x03","class":"Editor","floating":true,"workspace":{"id":2},"focusHistoryID":5}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"},{"id":2,"name":"2"}])").array());

        QVERIFY(QMetaObject::invokeMethod(dropdown, "showSnapForAddress", QVariant(QString("0x01"))));
        QCOMPARE(dropdown->property("snapCompanionCount").toInt(), 1);
        dropdown->show();
        QVERIFY(QTest::qWaitForWindowExposed(dropdown));
        auto *firstSnap = item(choices, "firstSnapAction");
        QVERIFY(firstSnap && firstSnap->isEnabled());
        const QPoint snapPosition = firstSnap->mapToScene({firstSnap->width() / 2, firstSnap->height() / 2}).toPoint();
        QTest::mouseClick(dropdown, Qt::LeftButton, Qt::NoModifier, snapPosition);
        QTRY_VERIFY(!dropdown->isVisible());
        QFile recorded(hyprLog);
        QVERIFY(recorded.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(recorded.readAll()).trimmed(),
                 QString("assert(o.omagami_snap(\"0x01\", 0, 0, 2, 1, 1, {{1, 0, 1}}))"));

        QVERIFY(QMetaObject::invokeMethod(dropdown, "showSnapForAddress", QVariant(QString("0x01"))));
        dropdown->show();
        QVERIFY(QTest::qWaitForWindowExposed(dropdown));
        auto *tileAction = item(choices, "tileAction");
        QVERIFY(tileAction && tileAction->isEnabled());
        const QPoint tilePosition = tileAction->mapToScene({tileAction->width()/2, tileAction->height()/2}).toPoint();
        QTest::mouseClick(dropdown, Qt::LeftButton, Qt::NoModifier, tilePosition);
        QTRY_VERIFY(!dropdown->isVisible());
        QFile recordedTile(hyprLog);
        QVERIFY(recordedTile.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(recordedTile.readAll()).trimmed(),
                 QString("assert(o.omagami_tile_frame(\"0x01\", true))"));

        // Opening another shell overlay (Wheely, Station panel) dismisses the snap dropdown.
        QVERIFY(QMetaObject::invokeMethod(dropdown, "showSnapForAddress", QVariant(QString("0x01"))));
        dropdown->show();
        QVERIFY(QTest::qWaitForWindowExposed(dropdown));
        emit backend.overlayOpened();
        QTRY_VERIFY(!dropdown->isVisible());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void homeReachesEveryPageWithoutTheRail() {
        // Home shows no rail, so its cards (and Change theme) are the way to
        // every page and section, and each one has to land there.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        auto *pages = window->findChild<QObject *>("pages");
        auto *folio = window->findChild<QQuickItem *>("folio");
        QVERIFY(pages && folio);

        struct Way { const char *card; const char *signal; int page; const char *tab; int index; };
        const Way ways[] = {
            {"homeSpaces", "opened", 0, nullptr, 0},
            {"homeDisplays", "opened", 3, nullptr, 0},
            {"homeTheme", "opened", 4, "themesTab", 1},
            {"homeChangeTheme", "clicked", 4, "themesTab", 1},
            {"homeBar", "opened", 4, "themesTab", 0},
            {"homeDock", "opened", 4, "themesTab", 4},
            {"homeShortcuts", "opened", 1, "settingsTab", 0},
            {"homeGlass", "opened", 4, "themesTab", 5},
            {"homeBehavior", "opened", 4, "themesTab", 6},
            {"homeAdvanced", "opened", 1, "settingsTab", 1},
        };
        QStringList problems;
        for (const Way &way : ways) {
            QMetaObject::invokeMethod(window, "showHome");
            QTest::qWait(20);
            if (pages->property("currentIndex").toInt() != 5 || folio->isVisible())
                problems << QString("%1: Home didn't open without the rail").arg(way.card);
            auto *target = window->findChild<QObject *>(way.card);
            if (!target) { problems << QString("%1: not on Home").arg(way.card); continue; }
            QMetaObject::invokeMethod(target, way.signal);
            QTest::qWait(20);
            const int page = pages->property("currentIndex").toInt();
            if (page != way.page)
                problems << QString("%1: opened page %2, not %3").arg(way.card).arg(page).arg(way.page);
            if (way.tab && window->property(way.tab).toInt() != way.index)
                problems << QString("%1: opened section %2, not %3").arg(way.card)
                                .arg(window->property(way.tab).toInt()).arg(way.index);
            if (!folio->isVisible())
                problems << QString("%1: the rail didn't come back").arg(way.card);
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void everyTabStopIsNamedAndShowsFocus() {
        // Phase 2 of docs/interaction-language-plan.md: walk Tab through each
        // page and sub-tab; every stop is reachable, named and visibly focused.
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x10","class":"Terminal","title":"Shell","workspace":{"id":1},"focusHistoryID":0},
            {"address":"0x20","class":"Browser","title":"Docs","workspace":{"id":2},"focusHistoryID":1}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"},{"id":2,"name":"2"}])").array());

        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        QStringList problems;
        int total = 0;
        auto walk = [&](const QString &where) {
            QTest::qWait(50);
            int stops = 0;
            problems << tabStopProblems(window, where, &stops);
            if (stops < 2)
                problems << where + QString(": only %1 Tab stop(s)").arg(stops);
            total += stops;
        };
        walk("Spaces");
        QTest::keyClick(window, Qt::Key_F4);
        for (int tab = 0; tab < 2; ++tab) {
            QMetaObject::invokeMethod(window, "switchSubTab", Q_ARG(QVariant, tab));
            walk(QString("Settings tab %1").arg(tab));
        }
        QMetaObject::invokeMethod(window, "showDisplays");
        walk("Displays");
        QMetaObject::invokeMethod(window, "showThemes");
        for (int tab : {0, 1, 2, 4, 5, 6}) {
            QMetaObject::invokeMethod(window, "switchSubTab", Q_ARG(QVariant, tab));
            walk(QString("Themes tab %1").arg(tab));
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
        QVERIFY(total > 30);
    }

    void stateLayersKeepContrastInEveryInstalledTheme() {
        // Phase 5 of docs/interaction-language-plan.md: the state layers are
        // alpha over the theme, so check them against every theme Omarchy has
        // installed: text 4.5:1, focus ring 3:1 (WCAG 1.4.3, 1.4.11).
        QStringList roots{"/usr/share/omarchy/themes",
                          QDir::homePath() + "/.config/omarchy/themes"};
        QStringList problems;
        int checked = 0;
        for (const QString &root : roots) {
            for (const QFileInfo &info : QDir(root).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot)) {
                if (!QFileInfo::exists(info.filePath() + "/colors.toml"))
                    continue;
                QTemporaryDir dir;
                QVERIFY(QFile::link(info.canonicalFilePath(), dir.path() + "/theme"));
                Theme theme(dir.path());
                const QColor bg = theme.background(), fg = theme.foreground();
                const QColor danger = theme.dangerText();
                const QColor hoverCard = over(fg, theme.light() ? 0.08 : 0.09, bg);
                const QColor pressed = over(fg, 0.07 + 0.10, bg);
                const QColor ring = contrast(theme.accentText(), bg) >= 3 ? theme.accentText() : fg;
                struct Pair { const char *what; double got; double need; };
                const Pair pairs[] = {
                    {"text on a pressed button", contrast(fg, pressed), 4.5},
                    {"subtle text on a hovered card", contrast(theme.subtleText(), hoverCard), 4.5},
                    {"selected label on its tint", contrast(theme.accentText(), over(theme.accent(), 0.18 + 0.05, bg)), 4.5},
                    {"primary button label", contrast(theme.accentForeground(), theme.accent()), 4.5},
                    {"danger label on its tint", contrast(danger, over(danger, 0.09 + 0.10, bg)), 4.5},
                    {"focus ring", contrast(ring, bg), 3.0},
                };
                for (const Pair &p : pairs)
                    if (p.got + 1e-9 < p.need)
                        problems << QString("%1: %2 is %3:1, needs %4:1").arg(info.fileName(), p.what)
                                        .arg(p.got, 0, 'f', 2).arg(p.need);
                ++checked;
            }
        }
        if (!checked)
            QSKIP("No Omarchy themes installed here");
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void safeApplyRevertsOnEscapeAndArrowsMoveWithinGroups() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));
        auto run = [&](const QString &code) {
            QQmlExpression expression(qmlContext(window), window, code);
            const QVariant result = expression.evaluate();
            if (expression.hasError())
                qWarning() << expression.error().toString();
            return result;
        };

        // A risky change waits for Keep; Esc puts it back (plan §6, Safe apply).
        backend.setWindowSize("spacious");
        run("applySafely('Test', function() { backend.windowSize = 'compact' })");
        QVERIFY(window->property("safeApply").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QCOMPARE(backend.windowSize(), QString("compact"));
        QVERIFY(!window->property("safeApply").toBool());
        // Keep leaves it.
        run("applySafely('Test', function() { backend.windowSize = 'standard' })");
        run("finishUndo(true)");
        QCOMPARE(backend.windowSize(), QString("compact"));

        // Motion is a detent: one Tab stop, arrows step along the scale and stop at its ends.
        QTest::keyClick(window, Qt::Key_F3);
        QMetaObject::invokeMethod(window, "switchSubTab", Q_ARG(QVariant, 5));
        QTest::qWait(50);
        auto *selector = item(window->contentItem(), "motionSelector");
        QVERIFY(selector);
        selector->forceActiveFocus(Qt::TabFocusReason);
        QCOMPARE(backend.motion(), QString("full"));
        QTest::keyClick(window, Qt::Key_Right);
        QCOMPARE(backend.motion(), QString("reduced"));
        QTest::keyClick(window, Qt::Key_End);
        QCOMPARE(backend.motion(), QString("off"));
        QTest::keyClick(window, Qt::Key_Right);
        QCOMPARE(backend.motion(), QString("off"));
        QTest::keyClick(window, Qt::Key_Home);
        QCOMPARE(backend.motion(), QString("full"));
    }

    void dockSettingsPerDisplayAndShared() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/shell.json", R"({
            "version": 1,
            "dock": { "pinned": ["folio"], "position": "bottom", "visibility": "always" }
        })"));
        Backend backend(dir.path());
        auto saved = [&] {
            QFile f(dir.path() + "/shell.json");
            return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object().value("dock").toObject() : QJsonObject{};
        };
        QCOMPARE(backend.dock().value("visibility").toString(), QString("always"));
        QCOMPARE(backend.dock().value("background").toString(), QString("auto"));
        QVERIFY(backend.dock().value("synced").toBool());

        // One display keeps its own setting; the rest follow the dock's.
        backend.setDockSetting("position", "left", "DP-3");
        QVERIFY(!backend.dock().value("synced").toBool());
        const QVariantMap dp3 = backend.dock().value("monitors").toMap().value("DP-3").toMap();
        QCOMPARE(dp3.value("position").toString(), QString("left"));
        QCOMPARE(dp3.value("visibility").toString(), QString("always"));
        QCOMPARE(backend.dock().value("position").toString(), QString("bottom"));
        QCOMPARE(saved().value("pinned").toArray().size(), 1);

        // A shared change clears that key from every display.
        backend.setDockSetting("visibility", "hidden", "DP-3");
        backend.setDockSetting("position", "top");
        QCOMPARE(saved().value("position").toString(), QString("top"));
        QCOMPARE(saved().value("monitors").toObject().value("DP-3").toObject().keys(), QStringList{"visibility"});

        // Same dock on all displays: everyone takes DP-3's, and the per-display entries go.
        backend.syncDockToAll("DP-3");
        QVERIFY(backend.dock().value("synced").toBool());
        QCOMPARE(saved().value("visibility").toString(), QString("hidden"));
        QVERIFY(!saved().contains("monitors"));

        // Values the dock doesn't know are ignored.
        backend.setDockSetting("position", "middle");
        QCOMPARE(saved().value("position").toString(), QString("top"));
    }

    void monitorsLuaAndBarSettingsPersistCleanly() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/shell.json", R"({
            "version": 1,
            "bar": {
                "id": "yakumy.station",
                "position": "top",
                "background": "opaque",
                "layout": { "left": [{"id": "omarchy.menu"}], "right": [{"id": "omarchy.tray"}] },
                "monitors": {
                    "DP-3": { "enabled": true, "position": "top", "width": 92, "background": "solid", "style": "default" },
                    "DP-4": { "enabled": true, "position": "top", "width": 100, "background": "transparent", "style": "default" }
                }
            },
            "dock": { "pinned": ["folio"] },
            "idle": { "lock": 300 }
        })"));

        Backend backend(dir.path());
        backend.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":0,"name":"DP-3","description":"ASUS XG27","make":"ASUSTek","model":"XG27","serial":"S1","width":2560,"height":1440,"refreshRate":279.96,"x":4480,"y":-50,"scale":1.25,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@279.96Hz","2560x1440@120.00Hz"]},
            {"id":1,"name":"DP-4","description":"Samsung G3","make":"Samsung","model":"G3","serial":"S2","width":1920,"height":1080,"refreshRate":119.98,"x":2560,"y":22,"scale":1.0,"transform":0,"disabled":false,"focused":false,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["1920x1080@119.98Hz","1920x1080@60.00Hz"]}
        ])").array());

        QCOMPARE(backend.monitors().size(), 2);
        QCOMPARE(backend.displayMode(), QString("extend"));
        QCOMPARE(backend.activeBarId(), QString("yakumy.station"));
        // Sorted by x: DP-4 (2560) first, DP-3 (4480) second.
        QCOMPARE(backend.monitors().at(0).toMap().value("name").toString(), QString("DP-4"));
        QCOMPARE(backend.monitors().at(1).toMap().value("name").toString(), QString("DP-3"));
        QCOMPARE(backend.monitors().at(1).toMap().value("bar").toMap().value("width").toInt(), 92);

        const QString lua = Backend::generateMonitorsLua(backend.monitors());
        QVERIFY(lua.contains("output = \"DP-3\""));
        QVERIFY(lua.contains("mode = \"2560x1440@279.96Hz\""));
        QVERIFY(lua.contains("scale = 1.25"));
        QVERIFY(lua.contains("output = \"DP-4\""));

        // Editing a per-monitor bar setting switches ownership to omagami.bar and preserves dock/idle/layout.
        backend.setMonitorBarSetting("DP-4", "background", "blur");
        QCOMPARE(backend.activeBarId(), QString("omagami.bar"));
        QCOMPARE(backend.monitors().at(0).toMap().value("bar").toMap().value("background").toString(), QString("blur"));

        QFile shellFile(dir.path() + "/shell.json");
        QVERIFY(shellFile.open(QIODevice::ReadOnly));
        const auto saved = QJsonDocument::fromJson(shellFile.readAll()).object();
        QCOMPARE(saved.value("bar").toObject().value("id").toString(), QString("omagami.bar"));
        QCOMPARE(saved.value("dock").toObject().value("pinned").toArray().at(0).toString(), QString("folio"));
        QCOMPARE(saved.value("idle").toObject().value("lock").toInt(), 300);

        // Cannot disable the bar on every active display.
        backend.setMonitorBarSetting("DP-4", "enabled", false);
        QVERIFY(backend.error().isEmpty());
        backend.setMonitorBarSetting("DP-3", "enabled", false);
        QVERIFY(!backend.error().isEmpty());
        QVERIFY(backend.monitors().at(1).toMap().value("bar").toMap().value("enabled").toBool());

        // Mismatched per-monitor bar settings report barsSynced == false until synced.
        QVERIFY(!backend.barsSynced());
        backend.syncBarSettingsToAll("DP-3");
        QVERIFY(backend.barsSynced());
        QCOMPARE(backend.monitors().at(0).toMap().value("bar").toMap().value("width").toInt(), 92);
        QCOMPARE(backend.monitors().at(1).toMap().value("bar").toMap().value("width").toInt(), 92);
        QCOMPARE(backend.monitors().at(0).toMap().value("bar").toMap().value("background").toString(), QString("solid"));
        QVERIFY(backend.monitors().at(0).toMap().value("bar").toMap().value("enabled").toBool());

        // Applying a bar setting with applyToAll updates every monitor together.
        backend.setMonitorBarSetting("DP-3", "width", 100, true);
        QVERIFY(backend.barsSynced());
        QCOMPARE(backend.monitors().at(0).toMap().value("bar").toMap().value("width").toInt(), 100);
        QCOMPARE(backend.monitors().at(1).toMap().value("bar").toMap().value("width").toInt(), 100);

        // Switching to the default bar moves Omagami into bar.layout.tray and restores omarchy.workspaces.
        backend.activateDefaultBar();
        QCOMPARE(backend.activeBarId(), QString("omarchy.bar"));
        {
            QFile sf(dir.path() + "/shell.json");
            QVERIFY(sf.open(QIODevice::ReadOnly));
            const auto doc = QJsonDocument::fromJson(sf.readAll()).object();
            const auto barObj = doc.value("bar").toObject();
            QCOMPARE(barObj.value("id").toString(), QString("omarchy.bar"));
            const auto tray = barObj.value("layout").toObject().value("tray").toArray();
            bool foundOmagami = false;
            for (const auto &item : tray) {
                if (item.toObject().value("id").toString() == "omagami.widget")
                    foundOmagami = true;
            }
            QVERIFY(foundOmagami);
        }

        // Switching back to the Omagami bar removes omagami.widget from bar.layout.tray.
        backend.activateOmagamiBar();
        QCOMPARE(backend.activeBarId(), QString("omagami.bar"));
        {
            QFile sf(dir.path() + "/shell.json");
            QVERIFY(sf.open(QIODevice::ReadOnly));
            const auto doc = QJsonDocument::fromJson(sf.readAll()).object();
            const auto barObj = doc.value("bar").toObject();
            QCOMPARE(barObj.value("id").toString(), QString("omagami.bar"));
            const auto tray = barObj.value("layout").toObject().value("tray").toArray();
            for (const auto &item : tray)
                QVERIFY(item.toObject().value("id").toString() != "omagami.bar");
        }
    }

    void monitorLayoutPackingEliminatesGapsAndOverlaps() {
        const QVariantList gapped{
            QVariantMap{{"name", "DP-4"}, {"currentMode", "1920x1080@119.98Hz"}, {"width", 1920}, {"height", 1080},
                        {"x", -1920}, {"y", 70}, {"scale", 1.0}, {"transform", 0}, {"disabled", false}, {"mirrorOf", ""}},
            QVariantMap{{"name", "DP-3"}, {"currentMode", "2560x1440@279.96Hz"}, {"width", 2560}, {"height", 1440},
                        {"x", 65}, {"y", -125}, {"scale", 1.0}, {"transform", 0}, {"disabled", false}, {"mirrorOf", ""}},
        };

        const QVariantList packed = Backend::normalizeMonitorLayout(gapped);
        QCOMPARE(packed.size(), 2);
        const auto dp4 = packed.at(0).toMap();
        const auto dp3 = packed.at(1).toMap();
        // DP-4 and DP-3 touch flush at x = 1920 with normalized origin (0, 0) and centered Y alignment.
        QCOMPARE(dp4.value("x").toInt(), 0);
        QCOMPARE(dp4.value("y").toInt(), 180);
        QCOMPARE(dp3.value("x").toInt(), 1920);
        QCOMPARE(dp3.value("y").toInt(), 0);

        // Dragging DP-3 to the left of DP-4 with a huge gap snaps flush to DP-4's left edge and normalizes to 0x0.
        const QVariantList swapped = Backend::snapMonitorDrop(packed, "DP-3", -2900, 100);
        const auto dp4After = swapped.at(0).toMap();
        const auto dp3After = swapped.at(1).toMap();
        QCOMPARE(dp3After.value("x").toInt(), 0);
        QCOMPARE(dp4After.value("x").toInt(), 2560);

        // Gentle snapping preserves manual vertical offsets > 20px instead of yanking them to center/top.
        const QVariantList offsetDrop = Backend::snapMonitorDrop(packed, "DP-3", 1920, 65, 20);
        QCOMPARE(offsetDrop.at(1).toMap().value("x").toInt(), 1920);
        QCOMPARE(offsetDrop.at(1).toMap().value("y").toInt(), 0);
        QCOMPARE(offsetDrop.at(0).toMap().value("y").toInt(), 115);
    }

    void defaultMonitorPersistsAndOrdersLuaFirst() {
        QTemporaryDir dir;
        Backend backend(dir.path());
        backend.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":1,"name":"DP-4","description":"Samsung","make":"Samsung","model":"G3","serial":"S2","width":1920,"height":1080,"refreshRate":119.98,"x":0,"y":180,"scale":1.0,"transform":0,"disabled":false,"focused":false,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["1920x1080@119.98Hz"]},
            {"id":0,"name":"DP-3","description":"ASUS","make":"ASUSTek","model":"XG27","serial":"S1","width":2560,"height":1440,"refreshRate":279.96,"x":1920,"y":0,"scale":1.0,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@279.96Hz"]}
        ])").array());

        backend.setPrimaryMonitor("DP-3");
        QCOMPARE(backend.primaryMonitor(), QString("DP-3"));
        QVERIFY(backend.monitors().at(1).toMap().value("primary").toBool());
        QVERIFY(!backend.monitors().at(0).toMap().value("primary").toBool());

        const QString lua = Backend::generateMonitorsLua(backend.monitors());
        QVERIFY(lua.indexOf("output = \"DP-3\"") < lua.indexOf("output = \"DP-4\""));

        Backend reloaded(dir.path());
        reloaded.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":1,"name":"DP-4","description":"Samsung","make":"Samsung","model":"G3","serial":"S2","width":1920,"height":1080,"refreshRate":119.98,"x":0,"y":180,"scale":1.0,"transform":0,"disabled":false,"focused":false,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["1920x1080@119.98Hz"]},
            {"id":0,"name":"DP-3","description":"ASUS","make":"ASUSTek","model":"XG27","serial":"S1","width":2560,"height":1440,"refreshRate":279.96,"x":1920,"y":0,"scale":1.0,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@279.96Hz"]}
        ])").array());
        QCOMPARE(reloaded.primaryMonitor(), QString("DP-3"));
    }

    void staleStationIgnoredWhenOmagamiBarOwnsShell() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("station"));
        QVERIFY(write(dir.path() + "/station/workspace-map.json", R"({
            "mapping": {"outputs": ["DP-3", "DP-4"]},
            "pending": null,
            "preview": null
        })"));
        QVERIFY(write(dir.path() + "/shell.json", R"({
            "version": 1,
            "bar": { "id": "omagami.bar", "position": "top", "background": "opaque" }
        })"));
        QVERIFY(write(dir.path() + "/omarchy-monitors-workspaces",
                      "0\tDP-3\tASUS\n1\tDP-4\tSamsung\n"));

        const auto previousPath = qgetenv("PATH");
        const auto restorePath = qScopeGuard([previousPath] { qputenv("PATH", previousPath); });
        const auto fakeHypr = dir.filePath("hyprctl");
        const auto hyprLog = dir.filePath("hyprctl-ws");
        QVERIFY(write(fakeHypr, "#!/bin/sh\nprintf '%s\\n' \"$2\" > '" + hyprLog.toUtf8() + "'\necho ok\n"));
        QVERIFY(QFile::setPermissions(fakeHypr, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        qputenv("PATH", dir.path().toUtf8() + ':' + previousPath);

        Backend backend(dir.path());
        backend.loadEntries({}, QJsonDocument::fromJson(R"([
            {"id":1,"name":"1","monitor":"DP-3"},
            {"id":11,"name":"11","monitor":"DP-4"}
        ])").array());

        QVERIFY(!backend.stationActive());
        QCOMPARE(backend.workspaces().at(0).toMap().value("displayNumber").toInt(), 1);
        QCOMPARE(backend.workspaces().at(1).toMap().value("displayNumber").toInt(), 1);

        QSignalSpy switched(&backend, &Backend::switched);
        backend.focusWorkspace(12);
        QTRY_COMPARE(switched.count(), 1);
        QFile log(hyprLog);
        QVERIFY(log.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(log.readAll()).trimmed(), QString("o.workspaces.focus(2, \"DP-4\")"));
    }

    void displaysTabLoadsCleanly() {
        QTemporaryDir dir;
        Translator translator(dir.path());
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        backend.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":0,"name":"DP-1","description":"Primary","make":"A","model":"M1","serial":"1","width":2560,"height":1440,"physicalWidth":600,"physicalHeight":340,"refreshRate":144.0,"x":0,"y":0,"scale":1.25,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@144.00Hz"]}
        ])").array());

        QCOMPARE(backend.monitors().at(0).toMap().value("physicalWidth").toInt(), 600);
        QCOMPARE(backend.monitors().at(0).toMap().value("physicalHeight").toInt(), 340);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, &engine, [&warnings](const QList<QQmlError> &list) {
            for (const auto &e : list)
                warnings << e.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(window);
        QVERIFY(QMetaObject::invokeMethod(window, "showDisplays"));
        auto *pages = window->findChild<QObject *>("pages");
        QVERIFY(pages);
        QCOMPARE(pages->property("currentIndex").toInt(), 3);

        auto *summary = window->findChild<QObject *>("scaleSummaryLabel");
        auto *hint = window->findChild<QObject *>("scaleHintLabel");
        auto *physical = window->findChild<QObject *>("scalePhysicalLabel");
        auto *scaleSelector = window->findChild<QObject *>("scaleSelector");
        auto *rotationControl = window->findChild<QObject *>("rotationControl");
        auto *rotationSummary = window->findChild<QObject *>("rotationSummaryLabel");
        auto *rotationPreview = window->findChild<QObject *>("rotationPreviewMonitor");
        QVERIFY(summary && hint && physical && scaleSelector && rotationControl && rotationSummary && rotationPreview);
        QCOMPARE(summary->property("text").toString(), QString("Looks like 2048×1152 · 125%"));
        QCOMPARE(hint->property("text").toString(), QString("Clean pixel division · Larger UI & crisp layout"));
        QCOMPARE(physical->property("text").toString(), QString("Native 2560×1440 · 27.2″ · 87 PPI"));
        QCOMPARE(rotationSummary->property("text").toString(), QString("0° · 2048×1152"));
        QCOMPARE(rotationPreview->property("rotation").toReal(), 0.0);

        // Locked scale detent commit (index 2 -> 1.5x)
        QVERIFY(QMetaObject::invokeMethod(scaleSelector, "commitScaleIndex", Q_ARG(QVariant, 2)));
        QCOMPARE(summary->property("text").toString(), QString("Looks like 1707×960 · 150%"));
        QCOMPARE(hint->property("text").toString(), QString("Fractional scaling · Larger UI, non-integer pixels"));

        // Interactive rotation commit (transform 1 -> 90° Portrait, swapping logical dimensions)
        QVERIFY(QMetaObject::invokeMethod(rotationControl, "commitTransform", Q_ARG(QVariant, 1)));
        QCOMPARE(rotationSummary->property("text").toString(), QString("90° · 960×1707"));
        QCOMPARE(summary->property("text").toString(), QString("Looks like 960×1707 · 150%"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void framesAndSpacesAreDistinctAndSpecialWorkspacesLabeled() {
        QTemporaryDir dir;
        Translator translator(dir.path());
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        backend.loadEntries(
            QJsonDocument::fromJson(R"([
                {"address":"0x01","class":"org.omarchy.agent","title":"Antigravity","workspace":{"id":1,"name":"1"},"floating":true,"focusHistoryID":0},
                {"address":"0x02","class":"org.omarchy.agent","title":"Antigravity","workspace":{"name":"special:minimized"},"floating":true,"focusHistoryID":1},
                {"address":"0x03","class":"org.omarchy.agent","title":"Antigravity","workspace":{"name":"special:qconsole"},"floating":false,"focusHistoryID":2}
            ])").array(),
            QJsonDocument::fromJson(R"([
                {"id":1,"name":"1","monitor":"DP-3","tiledLayout":"floating"},
                {"id":2,"name":"2","monitor":"DP-4","tiledLayout":"dwindle"}
            ])").array());

        // Special workspaces are searchable by their name (e.g. minimized).
        backend.search("minimized");
        QCOMPARE(backend.results().size(), 1);
        QCOMPARE(backend.results().at(0).toMap().value("address").toString(), QString("0x02"));
        backend.search("");
        QCOMPARE(backend.results().size(), 5);

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, &engine, [&warnings](const QList<QQmlError> &list) {
            for (const auto &e : list)
                warnings << e.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));

        auto *results = item(window->contentItem(), "results");
        auto *spaceControls = item(window->contentItem(), "spaceControlsCard");
        QVERIFY(results && spaceControls);
        // At rest ("All spaces"), right pane shows only open frames — no duplicate Spaces rows or stray space controls.
        QCOMPARE(results->property("count").toInt(), 3);
        QVERIFY(!spaceControls->isVisible());

        auto *liveBadge = item(window->contentItem(), "frameBadge_0");
        auto *minBadge = item(window->contentItem(), "frameBadge_1");
        auto *qconsoleBadge = item(window->contentItem(), "frameBadge_2");
        QVERIFY(liveBadge && minBadge && qconsoleBadge);
        QCOMPARE(liveBadge->property("text").toString(), QString("#1 · DP-3"));
        QCOMPARE(minBadge->property("text").toString(), QString("Minimized"));
        QCOMPARE(qconsoleBadge->property("text").toString(), QString("qconsole"));

        // Searching surfaces matching workspaces cleanly with distinct titles, subtitles, and badges.
        auto *searchField = item(window->contentItem(), "searchField");
        QVERIFY(searchField);
        searchField->setProperty("text", QString("DP-"));
        QTRY_COMPARE(results->property("count").toInt(), 3);

        auto *ws1Title = item(window->contentItem(), "workspaceTitle_1");
        auto *ws1Subtitle = item(window->contentItem(), "workspaceSubtitle_1");
        auto *ws1Badge = item(window->contentItem(), "workspaceBadge_1");
        auto *ws2Subtitle = item(window->contentItem(), "workspaceSubtitle_2");
        QVERIFY(ws1Title && ws1Subtitle && ws1Badge && ws2Subtitle);
        QCOMPARE(ws1Title->property("text").toString(), QString("Space 1 · DP-3"));
        QCOMPARE(ws1Subtitle->property("text").toString(), QString("1 frame · Floating"));
        QCOMPARE(ws1Badge->property("text").toString(), QString("Space #1"));
        QCOMPARE(ws2Subtitle->property("text").toString(), QString("Empty · Tiling"));
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void firstIslandCarriesTheBarsWidgetsIntoTheTrayDrawer() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/shell.json", R"({
            "version": 1,
            "bar": { "id": "omarchy.bar", "layout": {
                "left": [{"id":"luke.menu"},{"id":"omarchy.workspaces"}],
                "center": [{"id":"omarchy.clock"},{"id":"omarchy.weather"}],
                "right": [{"id":"omarchy.tray"},{"id":"vendor.vpn","mode":"x"},{"id":"omarchy.agents"},{"id":"omarchy.audio"}],
                "tray": [{"id":"superwhisper.panel"}]
            } }
        })"));
        {
            Backend backend(dir.path());
            backend.activateIslandBar();
        }
        QFile f(dir.path() + "/shell.json");
        QVERIFY(f.open(QIODevice::ReadOnly));
        const QJsonObject bar = QJsonDocument::fromJson(f.readAll()).object().value("bar").toObject();
        const QJsonObject layout = bar.value("layout").toObject();
        QCOMPARE(bar.value("variant").toString(), QString("island"));
        QStringList right, drawer;
        for (const auto &v : layout.value("right").toArray()) right << v.toObject().value("id").toString();
        for (const auto &v : layout.value("tray").toArray()) drawer << v.toObject().value("id").toString();
        QCOMPARE(right, QStringList({"omarchy.tray", "omarchy.audio", "omarchy.network", "omarchy.power"}));
        QCOMPARE(drawer, QStringList({"vendor.vpn", "omarchy.agents", "superwhisper.panel"}));
        // Its settings come along.
        QCOMPARE(layout.value("tray").toArray().at(0).toObject().value("mode").toString(), QString("x"));
    }

    void blurSettingsSyncLauncherAndAllowCompactBarWidth() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/colors.toml", "background = \"#202020\"\naccent = \"#a06020\"\n"));
        QVERIFY(write(dir.path() + "/shell.toml", "[font]\nbase-size = 14\n"));
        QVERIFY(write(dir.path() + "/shell.json", R"({
            "version": 1,
            "bar": { "id": "omagami.bar", "position": "top", "background": "opaque" }
        })"));

        {
            Backend backend(dir.path());
            QCOMPARE(backend.blurStrength(), 50);
            QCOMPARE(backend.systemBlur(), false);
            QCOMPARE(backend.blurVibrancy(), 35);
            QCOMPARE(backend.blurBrightness(), 85);
            QCOMPARE(backend.blurNoise(), 1);
            backend.setSystemBlur(true);
            backend.setGlassOpacity(30);
            backend.setBlurStrength(80);
            backend.setAccentTint(50);
            backend.setBlurVibrancy(65);
            backend.setBlurBrightness(105);
            backend.setBlurNoise(4);

            QCOMPARE(backend.systemBlur(), true);
            QCOMPARE(backend.glassOpacity(), 30);
            QCOMPARE(backend.blurStrength(), 80);
            QCOMPARE(backend.accentTint(), 50);
            QCOMPARE(backend.blurVibrancy(), 65);
            QCOMPARE(backend.blurBrightness(), 105);
            QCOMPARE(backend.blurNoise(), 4);

            backend.loadMonitors(QJsonDocument::fromJson(R"([
                {"id":0,"name":"DP-3","description":"ASUS","make":"ASUS","model":"XG27","serial":"S1","width":2560,"height":1440,"refreshRate":240.0,"x":0,"y":0,"scale":1.0,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@240.00Hz"]}
            ])").array());
            backend.setMonitorBarSetting("DP-3", "width", 22);
            QCOMPARE(backend.monitors().at(0).toMap().value("bar").toMap().value("width").toInt(), 22);
        }

        // Verify shell.toml preserves [font], clears launcher scrim-alpha (no blur around card), and syncs popups/notifications
        QFile shellToml(dir.path() + "/shell.toml");
        QVERIFY(shellToml.open(QIODevice::ReadOnly));
        const QString toml = QString::fromUtf8(shellToml.readAll());
        QVERIFY(toml.contains("[font]\nbase-size = 14"));
        QVERIFY(toml.contains("[menu]"));
        QVERIFY(toml.contains("background = \"#604020\""));
        QVERIFY(toml.contains("background-alpha = 0.30"));
        QVERIFY(toml.contains("scrim-alpha = 0.0"));
        QVERIFY(toml.contains("[popups]"));
        QVERIFY(toml.contains("[notifications]"));

        // Verify settings persist across reloads
        {
            Backend reloaded(dir.path());
            QCOMPARE(reloaded.glass(), true);
            QCOMPARE(reloaded.systemBlur(), true);
            QCOMPARE(reloaded.glassOpacity(), 30);
            QCOMPARE(reloaded.blurStrength(), 80);
            QCOMPARE(reloaded.accentTint(), 50);
            QCOMPARE(reloaded.blurVibrancy(), 65);
            QCOMPARE(reloaded.blurBrightness(), 105);
            QCOMPARE(reloaded.blurNoise(), 4);

            // Turning frosted glass OFF removes the managed # >>> omagami-blur >>> block cleanly.
            reloaded.setGlass(false);
            QCOMPARE(reloaded.glass(), false);
        }

        {
            QFile sf(dir.path() + "/shell.toml");
            QVERIFY(sf.open(QIODevice::ReadOnly));
            const QString stripped = QString::fromUtf8(sf.readAll());
            QVERIFY(stripped.contains("[font]\nbase-size = 14"));
            QVERIFY(!stripped.contains("omagami-blur"));
            QVERIFY(!stripped.contains("scrim-alpha"));

            // Reloading picks up glass=false from settings.json cleanly.
            Backend offReloaded(dir.path());
            QCOMPARE(offReloaded.glass(), false);
        }

        // Malformed shell.json must never be clobbered by bar config writes.
        {
            QVERIFY(write(dir.path() + "/shell.json", "{ invalid json"));
            Backend guarded(dir.path());
            guarded.activateDefaultBar();
            QVERIFY(!guarded.error().isEmpty());
            QFile sf(dir.path() + "/shell.json");
            QVERIFY(sf.open(QIODevice::ReadOnly));
            QCOMPARE(QString::fromUtf8(sf.readAll()), QString("{ invalid json"));
        }
    }

    void perAppGlassOptInDefaultsOffAndSyncsBlurFiles() {
        QTemporaryDir dir;
        QDir root(dir.path());
        QVERIFY(root.mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/ghostty.conf", "background = #111111\nforeground = #eeeeee\n"));
        QVERIFY(write(dir.path() + "/theme/foot.ini", "[colors-dark]\nbackground=111111\n"));

        {
            Backend backend(dir.path());
            // Agent & terminals and Super+Backspace window toggle default ON under Frosted glass;
            // All apps and per-app glass default OFF until stated otherwise.
            QCOMPARE(backend.systemBlur(), false);
            QCOMPARE(backend.glassTerminals(), true);
            QCOMPARE(backend.glassWindowToggle(), true);
            QVERIFY(backend.glassApps().isEmpty());

            backend.loadEntries(QJsonDocument::fromJson(R"([
                {"address":"0x1","class":"org.omarchy.agent","title":"Agent","tags":["terminal*"],"workspace":{"id":1,"name":"1"},"focusHistoryID":0},
                {"address":"0x2","class":"google-chrome","title":"Browser","tags":[],"workspace":{"id":1,"name":"1"},"focusHistoryID":1}
            ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1"}])").array());

            QCOMPARE(backend.glassAppEntries().size(), 1);
            QCOMPARE(backend.glassAppEntries().at(0).toMap().value("id").toString(), QString("google-chrome"));
            QCOMPARE(backend.glassAppEntries().at(0).toMap().value("enabled").toBool(), false);

            // While Frosted glass is active with Agent & terminals / window shortcut on, Ghostty/Foot/GTK4 blur hooks sync.
            backend.syncLauncherGlass();
            {
                QFile gf(dir.path() + "/theme/ghostty.conf");
                QVERIFY(gf.open(QIODevice::ReadOnly));
                const QString ghostty = QString::fromUtf8(gf.readAll());
                QVERIFY(ghostty.contains("# >>> omagami-glass >>>"));
                QVERIFY(ghostty.contains("gtk-custom-css = "));

                QFile ff(dir.path() + "/theme/foot.ini");
                QVERIFY(ff.open(QIODevice::ReadOnly));
                QVERIFY(QString::fromUtf8(ff.readAll()).contains("blur=yes"));

                QFile css(dir.path() + "/gtk-4.0/gtk.css");
                QVERIFY(css.open(QIODevice::ReadOnly));
                const QString gtkCss = QString::fromUtf8(css.readAll());
                QVERIFY(gtkCss.contains("/* >>> omagami-glass >>> */"));
                QVERIFY(gtkCss.contains("glass.css"));
            }

            // Opting in an app class persists in settings.json and appears in glassAppEntries.
            backend.addGlassApp("folio");
            backend.setGlassWindowToggle(false);
            QCOMPARE(backend.glassApps(), QStringList({"folio"}));
            QCOMPARE(backend.glassAppEntries().size(), 2);
            QCOMPARE(backend.glassAppEntries().at(1).toMap().value("id").toString(), QString("folio"));
            QCOMPARE(backend.glassAppEntries().at(1).toMap().value("removable").toBool(), true);
        }

        // Persists across reload and strips blur hooks cleanly when Frosted glass is turned off.
        {
            Backend reloaded(dir.path());
            QCOMPARE(reloaded.glassApps(), QStringList({"folio"}));
            QCOMPARE(reloaded.glassTerminals(), true);
            QCOMPARE(reloaded.glassWindowToggle(), false);

            reloaded.setGlass(false);
            {
                QFile gf(dir.path() + "/theme/ghostty.conf");
                QVERIFY(gf.open(QIODevice::ReadOnly));
                QVERIFY(!QString::fromUtf8(gf.readAll()).contains("omagami-glass"));

                QFile ff(dir.path() + "/theme/foot.ini");
                QVERIFY(ff.open(QIODevice::ReadOnly));
                QVERIFY(!QString::fromUtf8(ff.readAll()).contains("omagami-glass"));

                QFile css(dir.path() + "/gtk-4.0/gtk.css");
                QVERIFY(css.open(QIODevice::ReadOnly));
                QVERIFY(!QString::fromUtf8(css.readAll()).contains("omagami-glass"));
            }

            reloaded.resetSettings();
            QCOMPARE(reloaded.glass(), true);
            QCOMPARE(reloaded.systemBlur(), false);
            QCOMPARE(reloaded.glassTerminals(), true);
            QCOMPARE(reloaded.glassWindowToggle(), true);
            QVERIFY(reloaded.glassApps().isEmpty());
        }
    }

    void themeManagerDiscoversThemesAndAnimationModes() {
        QTemporaryDir dir;
        QDir root(dir.path());
        QVERIFY(root.mkpath("stock-themes/everforest/backgrounds/intros"));
        QVERIFY(root.mkpath("stock-themes/everforest/backgrounds/loops"));
        QVERIFY(root.mkpath("stock-themes/catppuccin-latte/backgrounds"));
        QVERIFY(root.mkpath("themes/night-relay/backgrounds"));

        QVERIFY(write(dir.path() + "/stock-themes/everforest/colors.toml",
                      "mode = \"dark\"\nbackground = \"#2d353b\"\nforeground = \"#d3c6aa\"\naccent = \"#7fbbb3\"\nred = \"#e67e80\"\ngreen = \"#a7c080\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/backgrounds/1-tree-tops.webp", "fake"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/backgrounds/intros/1-tree-tops.mp4", "fake"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/backgrounds/loops/1-tree-tops.mp4", "fake"));

        QVERIFY(write(dir.path() + "/stock-themes/catppuccin-latte/colors.toml",
                      "mode = \"light\"\nbackground = \"#eff1f5\"\nforeground = \"#4c4f69\"\naccent = \"#1e66f5\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/catppuccin-latte/backgrounds/1-sky.png", "fake"));

        QVERIFY(write(dir.path() + "/themes/night-relay/colors.toml",
                      "mode = \"dark\"\nbackground = \"#111318\"\nforeground = \"#e6e9ef\"\naccent = \"#f5a97f\"\n"));
        QVERIFY(write(dir.path() + "/themes/night-relay/backgrounds/1-relay.jpg", "fake"));

        QVERIFY(write(dir.path() + "/theme.name", "everforest\n"));

        {
            Backend backend(dir.path());
            QCOMPARE(backend.currentTheme(), QString("everforest"));
            QCOMPARE(backend.themes().size(), 3);
            QCOMPARE(backend.currentThemeBackgrounds().size(), 1);
            QCOMPARE(backend.currentThemeBackgrounds().at(0).toMap().value("hasIntro").toBool(), true);
            QCOMPARE(backend.currentThemeBackgrounds().at(0).toMap().value("hasLoop").toBool(), true);

            QVariantMap everforest;
            QVariantMap latte;
            QVariantMap custom;
            for (const auto &v : backend.themes()) {
                const auto m = v.toMap();
                if (m.value("slug").toString() == "everforest") everforest = m;
                else if (m.value("slug").toString() == "catppuccin-latte") latte = m;
                else if (m.value("slug").toString() == "night-relay") custom = m;
            }
            QCOMPARE(everforest.value("active").toBool(), true);
            QCOMPARE(everforest.value("source").toString(), QString("stock"));
            // Built-in themes can be set aside, but not while in use.
            QCOMPARE(everforest.value("removable").toBool(), true);
            QCOMPARE(everforest.value("hasIntro").toBool(), true);
            QCOMPARE(everforest.value("hasLoop").toBool(), true);
            QCOMPARE(latte.value("light").toBool(), true);
            QCOMPARE(custom.value("source").toString(), QString("custom"));
            QCOMPARE(custom.value("removable").toBool(), true);

            // Boot-only pauses loops while keeping boot intros enabled
            backend.setThemeAnimationMode("boot-only");
            QCOMPARE(backend.themeAnimationMode(), QString("boot-only"));
            QVERIFY(!QFileInfo::exists(dir.path() + "/toggles/background-intros-off"));

            // Off disables boot intros too
            backend.setThemeAnimationMode("off");
            QCOMPARE(backend.themeAnimationMode(), QString("off"));
            QVERIFY(QFileInfo::exists(dir.path() + "/toggles/background-intros-off"));

            // Validation guards: the theme in use can't be removed
            backend.removeTheme("everforest");
            QVERIFY(!backend.error().isEmpty());
            backend.clearError();

            // A built-in theme is hidden, not deleted, and comes back
            const auto hiddenOf = [&backend](const QString &slug) {
                for (const auto &v : backend.themes())
                    if (v.toMap().value("slug").toString() == slug)
                        return v.toMap().value("hidden").toBool();
                return false;
            };
            backend.removeTheme("catppuccin-latte");
            QVERIFY(backend.error().isEmpty());
            QVERIFY(hiddenOf("catppuccin-latte"));
            backend.restoreTheme("catppuccin-latte");
            QVERIFY(!hiddenOf("catppuccin-latte"));
            backend.removeTheme("catppuccin-latte");
            QVERIFY(hiddenOf("catppuccin-latte"));
            backend.installTheme("javascript:alert(1)");
            QVERIFY(!backend.error().isEmpty());
        }

        // Persistence across reload
        Backend reloaded(dir.path());
        QCOMPARE(reloaded.themeAnimationMode(), QString("off"));
        {
            bool stillHidden = false;
            for (const auto &v : reloaded.themes())
                if (v.toMap().value("slug").toString() == "catppuccin-latte")
                    stillHidden = v.toMap().value("hidden").toBool();
            QVERIFY(stillHidden);
        }
        reloaded.setThemeAnimationMode("all");
        QCOMPARE(reloaded.themeAnimationMode(), QString("all"));
        QVERIFY(!QFileInfo::exists(dir.path() + "/toggles/background-intros-off"));
    }

    void themesPageLoadsCleanlyInQml() {
        QTemporaryDir dir;
        QDir root(dir.path());
        QVERIFY(root.mkpath("stock-themes/everforest/backgrounds/intros"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/colors.toml",
                      "background = \"#2d353b\"\nforeground = \"#d3c6aa\"\naccent = \"#7fbbb3\"\n"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/backgrounds/intros/1-tree.mp4", "fake"));
        QVERIFY(write(dir.path() + "/theme.name", "everforest\n"));

        Translator translator(dir.path(), "en");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path(), nullptr, fakeHyprctl(dir.path()), dir.path() + "/missing.sock");
        Backend backend(dir.path());

        QQmlApplicationEngine engine;
        QStringList warnings;
        QObject::connect(&engine, &QQmlApplicationEngine::warnings, [&](const QList<QQmlError> &list) {
            for (const auto &err : list)
                warnings << err.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.setInitialProperties({{"titlebarPopup", false}});
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));

        QMetaObject::invokeMethod(window, "showThemes");
        QTest::qWait(50);

        auto *pages = item(window->contentItem(), "pages");
        auto *themesPage = item(window->contentItem(), "themesPage");
        auto *themesTabBar = item(window->contentItem(), "themesTabBar");
        auto *modeBar = item(window->contentItem(), "themeAnimModeBar");
        auto *searchField = item(window->contentItem(), "themeSearchField");
        QVERIFY(pages && themesPage && themesTabBar && modeBar && searchField);
        QCOMPARE(pages->property("currentIndex").toInt(), 4);
        // Desktop: Theme, Bar & Dock, Glass and Behavior, one level deep. Theme's
        // own views (Installed, Discover, Wallpapers) and Bar & Dock's two are
        // tabs on their page.
        QCOMPARE(window->property("themesTab").toInt(), 0);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("bardock"));
        const QVariantList tabItems = themesTabBar->property("items").toList();
        QCOMPARE(tabItems.size(), 4);
        const QStringList railKeys{"theme", "bardock", "glass", "behavior"};
        for (int i = 0; i < railKeys.size(); ++i)
            QCOMPARE(tabItems.at(i).toMap().value("key").toString(), railKeys.at(i));
        auto *themeViews = item(window->contentItem(), "themeViewsBar");
        QVERIFY(themeViews);
        QVERIFY(!themeViews->isVisible());
        auto *barDockViews = item(window->contentItem(), "barDockViewsBar");
        QVERIFY(barDockViews);
        QVERIFY(barDockViews->isVisible());
        QCOMPARE(barDockViews->property("currentId").toString(), QString("bar"));
        QMetaObject::invokeMethod(window, "openSection", Q_ARG(QVariant, QVariant(QString("themes"))), Q_ARG(QVariant, QVariant(QString("dock"))));
        QTest::qWait(50);
        QCOMPARE(window->property("themesTab").toInt(), 4);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("bardock"));
        QCOMPARE(barDockViews->property("currentId").toString(), QString("dock"));
        QMetaObject::invokeMethod(window, "openSection", Q_ARG(QVariant, QVariant(QString("themes"))), Q_ARG(QVariant, QVariant(QString("bar"))));
        QTest::qWait(50);

        QMetaObject::invokeMethod(window, "openInstalledThemes");
        QTest::qWait(50);
        QCOMPARE(window->property("themesTab").toInt(), 1);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("theme"));
        QVERIFY(themeViews->isVisible());
        QCOMPARE(themeViews->property("currentId").toString(), QString("installed"));
        QCOMPARE(modeBar->property("currentId").toString(), QString("all"));

        // Exercise Discover tab loading from warm cache
        const QJsonArray sampleCatalog{
            QJsonObject{
                {"slug", "catppuccin"},
                {"name", "Catppuccin"},
                {"author", "omacom"},
                {"builtin", true},
                {"stars", 48000},
                {"repository", "https://github.com/omacom/omarchy/tree/v4.6.0/themes/catppuccin"},
                {"install_command", "omarchy-theme-install https://github.com/omacom/omarchy/tree/v4.6.0/themes/catppuccin.git"},
                {"colors", QJsonObject{{"background", "#1e1e2e"}, {"foreground", "#cdd6f4"}, {"accent", "#89b4fa"}}},
            },
            QJsonObject{
                {"slug", "aetheria"},
                {"name", "Aetheria"},
                {"author", "JJDizz1L"},
                {"builtin", false},
                {"stars", 137},
                {"repository", "https://github.com/JJDizz1L/aetheria"},
                {"install_command", "omarchy-theme-install https://github.com/JJDizz1L/aetheria.git"},
                {"colors", QJsonObject{{"background", "#050508"}, {"foreground", "#14b9b5"}, {"accent", "#be3f50"}, {"color1", "#c8e967"}}},
                {"updated_at", "2026-08-17T18:50:04Z"},
            },
            QJsonObject{
                {"slug", "everforest-community"},
                {"name", "Everforest"},
                {"author", "tester"},
                {"builtin", false},
                {"stars", 50},
                {"repository", "https://github.com/tester/omarchy-everforest-theme"},
                {"install_command", "omarchy-theme-install https://github.com/tester/omarchy-everforest-theme.git"},
                {"colors", QJsonObject{{"background", "#2d353b"}, {"foreground", "#d3c6aa"}, {"accent", "#7fbbb3"}}},
                {"updated_at", "2026-09-01T00:00:00Z"},
            },
        };
        const QByteArray catalogJson = QJsonDocument(QJsonObject{{"count", 3}, {"themes", sampleCatalog}}).toJson();
        QVERIFY(write(dir.path() + "/omarchytheme-catalog.json", catalogJson));

        QCOMPARE(Backend::deriveInstalledSlug("https://github.com/OldJobobo/omarchy-lumon-theme.git"), QString("lumon"));
        QCOMPARE(Backend::deriveInstalledSlug("https://github.com/JJDizz1L/aetheria.git"), QString("aetheria"));
        QCOMPARE(Backend::deriveInstalledSlug("git@github.com:user/omarchy-blue-theme.git"), QString("blue"));

        QMetaObject::invokeMethod(window, "openDiscoverThemes");
        QTest::qWait(50);
        QCOMPARE(window->property("themesTab").toInt(), 2);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("theme"));
        QCOMPARE(themeViews->property("currentId").toString(), QString("discover"));

        QCOMPARE(backend.catalogThemes().size(), 2);
        QCOMPARE(backend.catalogThemes().at(0).toMap().value("slug").toString(), QString("aetheria"));
        QCOMPARE(backend.catalogThemes().at(0).toMap().value("oled").toBool(), true);
        QCOMPARE(backend.catalogThemes().at(0).toMap().value("installed").toBool(), false);
        QCOMPARE(backend.catalogThemes().at(1).toMap().value("installedSlug").toString(), QString("everforest"));
        QCOMPARE(backend.catalogThemes().at(1).toMap().value("installed").toBool(), true);
        QCOMPARE(backend.catalogThemes().at(1).toMap().value("active").toBool(), true);

        // Verify omarchytheme.com page URL is accepted by installTheme()
        backend.installTheme("https://omarchytheme.com/themes/aetheria/");
        QVERIFY(backend.error().isEmpty());

        auto *discoverTab = item(window->contentItem(), "discoverThemesTab");
        auto *discoverGrid = item(window->contentItem(), "discoverThemeGrid");
        QVERIFY(discoverTab && discoverGrid);
        QCOMPARE(discoverGrid->property("count").toInt(), 2);

        // Wallpapers · wallhaven.cc lists this theme's downloads
        QVERIFY(root.mkpath("backgrounds/everforest"));
        QImage pixel(4, 3, QImage::Format_RGB32);
        pixel.fill(Qt::darkGreen);
        QVERIFY(pixel.save(dir.path() + "/backgrounds/everforest/wallhaven-abc123.png"));
        QMetaObject::invokeMethod(window, "openWallhaven");
        QTest::qWait(50);
        QCOMPARE(window->property("themesTab").toInt(), 3);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("theme"));
        QCOMPARE(themeViews->property("currentId").toString(), QString("wallhaven"));
        QVERIFY(item(window->contentItem(), "wallhavenTab"));
        window->setProperty("wallhavenView", "library");
        QTest::qWait(50);
        auto *libraryGrid = item(window->contentItem(), "wallhavenLibraryGrid");
        QVERIFY(libraryGrid);
        QCOMPARE(libraryGrid->property("count").toInt(), 1);

        // Exercise Bar tab under Themes (including multi-display selector)
        backend.loadMonitors(QJsonDocument::fromJson(R"([
            {"id":0,"name":"DP-1","description":"Primary","make":"A","model":"M1","serial":"1","width":2560,"height":1440,"refreshRate":144.0,"x":0,"y":0,"scale":1.0,"transform":0,"disabled":false,"focused":true,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["2560x1440@144.00Hz"]},
            {"id":1,"name":"DP-2","description":"Side","make":"B","model":"M2","serial":"2","width":1920,"height":1080,"refreshRate":60.0,"x":2560,"y":0,"scale":1.0,"transform":0,"disabled":false,"focused":false,"mirrorOf":"none","currentFormat":"XRGB8888","availableModes":["1920x1080@60.00Hz"]}
        ])").array());
        QMetaObject::invokeMethod(window, "openThemeBar");
        QTest::qWait(50);

        auto *themeBarTab = item(window->contentItem(), "themeBarTab");
        auto *barModeSelector = item(window->contentItem(), "barModeSelector");
        auto *barDisplaySelector = item(window->contentItem(), "barDisplaySelector");
        QVERIFY(themesTabBar && themeBarTab && barModeSelector && barDisplaySelector);
        QCOMPARE(themesTabBar->property("currentId").toString(), QString("bardock"));
        QCOMPARE(window->property("themesTab").toInt(), 0);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void wallhavenSearchUrlOffersEverySortingAndChecksFilters() {
        auto query = [](const QVariantMap &filters, int page = 1, const QString &seed = {}) {
            const QUrl url = Backend::wallhavenSearchUrl(filters, page, seed);
            [&] { QCOMPARE(url.host(), QString("wallhaven.cc")); QCOMPARE(url.scheme(), QString("https")); }();
            return QUrlQuery(url);
        };
        for (const QString sorting : {"toplist", "hot", "date_added", "views", "favorites", "random"})
            QCOMPARE(query({{"sorting", sorting}}).queryItemValue("sorting"), sorting);
        QCOMPARE(query({{"sorting", "relevance"}, {"query", "lake"}}).queryItemValue("sorting"), QString("relevance"));
        // Relevance needs words to rank by; anything unknown is the toplist.
        QCOMPARE(query({{"sorting", "relevance"}}).queryItemValue("sorting"), QString("date_added"));
        QCOMPARE(query({{"sorting", "evil"}}).queryItemValue("sorting"), QString("toplist"));

        const QUrlQuery top = query({{"sorting", "toplist"}, {"topRange", "1y"}, {"order", "asc"}});
        QCOMPARE(top.queryItemValue("topRange"), QString("1y"));
        QCOMPARE(top.queryItemValue("order"), QString("asc"));
        QCOMPARE(query({{"topRange", "forever"}}).queryItemValue("topRange"), QString("1M"));
        QVERIFY(!query({{"sorting", "views"}, {"topRange", "1y"}}).hasQueryItem("topRange"));
        QCOMPARE(query({{"order", "sideways"}}).queryItemValue("order"), QString("desc"));

        // Safe for work only, and filters outside what Wallhaven knows are dropped.
        const QUrlQuery filtered = query({{"categories", "010"}, {"atleast", "2560x1440"},
                                          {"ratios", "21x9,bogus,16x9,21x9"}, {"color", "#0066CC"},
                                          {"query", QString("dunes\n\t") + QString(300, 'x')}});
        QCOMPARE(filtered.queryItemValue("purity"), QString("100"));
        QCOMPARE(filtered.queryItemValue("categories"), QString("010"));
        QCOMPARE(filtered.queryItemValue("atleast"), QString("2560x1440"));
        QCOMPARE(filtered.queryItemValue("ratios"), QString("21x9,16x9"));
        QCOMPARE(filtered.queryItemValue("colors"), QString("0066cc"));
        QVERIFY(filtered.queryItemValue("q", QUrl::FullyDecoded).size() <= 100);
        QVERIFY(!filtered.queryItemValue("q", QUrl::FullyDecoded).contains('\n'));
        const QUrlQuery junk = query({{"categories", "000"}, {"atleast", "big"}, {"color", "123456"}});
        QCOMPARE(junk.queryItemValue("categories"), QString("111"));
        QVERIFY(!junk.hasQueryItem("atleast"));
        QVERIFY(!junk.hasQueryItem("colors"));

        // A random order keeps its seed from page to page, and only a random one.
        QCOMPARE(query({{"sorting", "random"}}, 2, "fWO7kX").queryItemValue("seed"), QString("fWO7kX"));
        QVERIFY(!query({{"sorting", "views"}}, 2, "fWO7kX").hasQueryItem("seed"));
        QVERIFY(!query({{"sorting", "random"}}, 2, "&q=x").hasQueryItem("seed"));
        QCOMPARE(query({}, 3).queryItemValue("page"), QString("3"));
        QCOMPARE(query({}, -4).queryItemValue("page"), QString("1"));
    }

    void wallhavenResultsAreCheckedBeforeUse() {
        auto entry = [](const QString &id, const QString &path, const QString &purity = "sfw") {
            return QJsonObject{
                {"id", id}, {"purity", purity}, {"category", "general"}, {"path", path},
                {"dimension_x", 3840}, {"dimension_y", 2160}, {"favorites", 119}, {"views", 11165},
                {"file_size", 9790507}, {"created_at", "2026-11-08 18:17:39"},
                {"colors", QJsonArray{"#66cccc", "url(x)", "#333399"}},
                {"thumbs", QJsonObject{{"small", "https://th.wallhaven.cc/small/" + id.left(2) + "/" + id + ".jpg"},
                                       {"large", "https://evil.example/lg.jpg"}}},
            };
        };
        const QJsonObject response{
            {"data", QJsonArray{
                entry("yqw577", "https://w.wallhaven.cc/full/yq/wallhaven-yqw577.png"),
                entry("k7abcd", "https://w.wallhaven.cc/full/k7/wallhaven-k7abcd.jpg"),
                entry("zz1111", "https://evil.example/full/zz/wallhaven-zz1111.jpg"),
                entry("ab2222", "https://w.wallhaven.cc/full/ab/wallhaven-OTHER1.jpg"),
                entry("cd3333", "https://w.wallhaven.cc/full/cd/wallhaven-cd3333.jpg", "nsfw"),
                entry("../etc", "https://w.wallhaven.cc/full/../wallhaven-../etc.jpg"),
            }},
            {"meta", QJsonObject{{"current_page", 2}, {"last_page", 9}, {"total", 196}, {"seed", "bad seed!"}}},
        };
        const QVariantMap parsed = Backend::parseWallhavenSearchJson(QJsonDocument(response).toJson(), {"k7abcd"});
        const QVariantList items = parsed.value("items").toList();
        QCOMPARE(items.size(), 2);
        const QVariantMap first = items.at(0).toMap();
        QCOMPARE(first.value("id").toString(), QString("yqw577"));
        QCOMPARE(first.value("url").toString(), QString("https://wallhaven.cc/w/yqw577"));
        QCOMPARE(first.value("resolution").toString(), QString("3840×2160"));
        QCOMPARE(first.value("thumbLarge").toString(), first.value("thumb").toString());
        QCOMPARE(first.value("colors").toStringList(), QStringList({"#66cccc", "#333399"}));
        QCOMPARE(first.value("downloaded").toBool(), false);
        QCOMPARE(items.at(1).toMap().value("downloaded").toBool(), true);
        QCOMPARE(parsed.value("page").toInt(), 2);
        QCOMPARE(parsed.value("lastPage").toInt(), 9);
        QCOMPARE(parsed.value("total").toInt(), 196);
        QVERIFY(parsed.value("seed").toString().isEmpty());
        QVERIFY(Backend::parseWallhavenSearchJson("<html>", {}).value("items").toList().isEmpty());

        QVERIFY(Backend::isWallhavenImage(QByteArray("\xFF\xD8\xFF\xE0rest", 8)));
        QVERIFY(Backend::isWallhavenImage(QByteArray("\x89PNG\r\n\x1A\n", 8)));
        QVERIFY(!Backend::isWallhavenImage("<!doctype html>"));
    }

    void wallhavenDownloadsAreManagedInTheThemeFolder() {
        QTemporaryDir dir;
        QDir root(dir.path());
        QVERIFY(root.mkpath("stock-themes/everforest/backgrounds"));
        QVERIFY(root.mkpath("backgrounds/everforest"));
        QVERIFY(write(dir.path() + "/stock-themes/everforest/colors.toml", "background = \"#2d353b\"\n"));
        QVERIFY(write(dir.path() + "/theme.name", "everforest\n"));
        QImage image(64, 36, QImage::Format_RGB32);
        image.fill(Qt::darkCyan);
        QVERIFY(image.save(dir.path() + "/backgrounds/everforest/wallhaven-abc123.png"));
        QVERIFY(image.scaled(32, 18).save(dir.path() + "/backgrounds/everforest/wallhaven-def456.jpg"));
        QVERIFY(write(dir.path() + "/backgrounds/everforest/my-own.jpg", "mine"));
        QVERIFY(write(dir.path() + "/keep.png", "outside"));
        QVERIFY(QFile::link(dir.path() + "/keep.png", dir.path() + "/backgrounds/everforest/wallhaven-link00.png"));

        Backend backend(dir.path());
        QCOMPARE(backend.wallhavenLibrary().size(), 2);
        QVariantMap big;
        for (const auto &v : backend.wallhavenLibrary())
            if (v.toMap().value("id") == "abc123")
                big = v.toMap();
        QCOMPARE(big.value("width").toInt(), 64);
        QCOMPARE(big.value("height").toInt(), 36);
        QCOMPARE(big.value("pixels").toLongLong(), 64 * 36);
        QCOMPARE(big.value("url").toString(), QString("https://wallhaven.cc/w/abc123"));

        // Only a Wallhaven download in this theme's folder can be deleted.
        backend.deleteWallhaven(dir.path() + "/backgrounds/everforest/my-own.jpg");
        QVERIFY(!backend.error().isEmpty());
        backend.clearError();
        backend.deleteWallhaven(dir.path() + "/backgrounds/everforest/../../keep.png");
        QVERIFY(!backend.error().isEmpty());
        backend.clearError();
        backend.deleteWallhaven(dir.path() + "/backgrounds/everforest/wallhaven-link00.png");
        QVERIFY(!backend.error().isEmpty());
        QVERIFY(QFileInfo::exists(dir.path() + "/keep.png"));
        QVERIFY(QFileInfo::exists(dir.path() + "/backgrounds/everforest/my-own.jpg"));
        backend.clearError();

        backend.deleteWallhaven(big.value("path").toString());
        QVERIFY(backend.error().isEmpty());
        QVERIFY(!QFileInfo::exists(big.value("path").toString()));
        QCOMPARE(backend.wallhavenLibrary().size(), 1);

        // A download needs an id the search returned.
        backend.downloadWallhaven("zzz999");
        QVERIFY(!backend.error().isEmpty());
        backend.clearError();
        backend.downloadWallhaven("../../x");
        QVERIFY(backend.error().isEmpty());
        QVERIFY(backend.wallhavenDownloading().isEmpty());
    }

    void hudSwitcherCyclesAllWindowsMruAndCommitsOnRelease() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QVERIFY(write(dir.filePath("theme/colors.toml"),
            "background = \"#1e1e2e\"\nforeground = \"#cdd6f4\"\naccent = \"#89b4fa\"\n"));
        QVERIFY(write(dir.filePath("settings.json"), R"({"sortOrder":"workspace","animations":false})"));

        Translator translator(dir.path());
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        // Deliberately mix workspaces and focusHistoryIDs so workspace order != MRU order.
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0x03","class":"Editor","title":"Notes.md","monitor":1,"workspace":{"id":3,"name":"3"},"focusHistoryID":2},
            {"address":"0x01","class":"Terminal","title":"Shell","monitor":0,"workspace":{"id":1,"name":"1"},"focusHistoryID":0},
            {"address":"0x02","class":"Browser","title":"Docs","monitor":1,"workspace":{"id":2,"name":"2"},"focusHistoryID":1}
        ])").array(), QJsonDocument::fromJson(R"([
            {"id":1,"name":"1","monitor":"DP-3"},
            {"id":2,"name":"2","monitor":"DP-4"},
            {"id":3,"name":"3","monitor":"DP-4"}
        ])").array());

        QQmlApplicationEngine engine;
        QStringList warnings;
        QObject::connect(&engine, &QQmlApplicationEngine::warnings, &engine, [&warnings](const QList<QQmlError> &list) {
            for (const auto &err : list)
                warnings << err.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.setInitialProperties({{"motionEnabled", false}});
        engine.load(QUrl("qrc:/Hud.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *hud = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(hud);
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QCOMPARE(hud->isVisible(), false);

        auto *titleLabel = item(hud->contentItem(), "hudActiveTitle");
        auto *subtitleLabel = item(hud->contentItem(), "hudActiveSubtitle");
        QVERIFY(titleLabel && subtitleLabel);

        // Step 1 from focused 0x01 (MRU #0) -> selects 0x02 (MRU #1) even though sortOrder is "workspace".
        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(1), QVariant(QString("0x01")), QVariant(10)));
        QCOMPARE(hud->property("hudActive").toBool(), true);
        QCOMPARE(hud->property("selectedIndex").toInt(), 1);
        QCOMPARE(titleLabel->property("text").toString(), QString("Docs"));
        QVERIFY(subtitleLabel->property("text").toString().contains("Browser"));

        // Step forward again -> 0x03 (MRU #2); step backward -> back to 0x02.
        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(1), QVariant(QString("-")), QVariant(10)));
        QCOMPARE(hud->property("selectedIndex").toInt(), 2);
        QCOMPARE(titleLabel->property("text").toString(), QString("Notes.md"));

        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(-1), QVariant(QString("-")), QVariant(10)));
        QCOMPARE(hud->property("selectedIndex").toInt(), 1);
        QCOMPARE(titleLabel->property("text").toString(), QString("Docs"));

        // Cancel clears session cleanly.
        QVERIFY(QMetaObject::invokeMethod(hud, "cancel", QVariant(10)));
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QCOMPARE(hud->isVisible(), false);

        // Fast-flick race: commit arrives BEFORE step for the same session -> auto-commits immediately.
        QVERIFY(QMetaObject::invokeMethod(hud, "commit", QVariant(11)));
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(1), QVariant(QString("0x01")), QVariant(11)));
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QCOMPARE(hud->isVisible(), false);

        // Next session starts cleanly and commits on release.
        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(1), QVariant(QString("0x01")), QVariant(12)));
        QCOMPARE(hud->property("hudActive").toBool(), true);
        QCOMPARE(hud->property("selectedIndex").toInt(), 1);
        QVERIFY(QMetaObject::invokeMethod(hud, "commit", QVariant(12)));
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QCOMPARE(hud->isVisible(), false);

        // Late out-of-order step for already-completed session 12 must NOT resurrect the HUD.
        QVERIFY(QMetaObject::invokeMethod(hud, "step", QVariant(1), QVariant(QString("0x01")), QVariant(12)));
        QCOMPARE(hud->property("hudActive").toBool(), false);
        QCOMPARE(hud->isVisible(), false);

        // Verify totalFrameCount stays stable (3) even when backend search filters down to 1 result.
        backend.search("Notes");
        QCOMPARE(backend.totalFrameCount(), 3);
        backend.search({});

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void desktopStyleSwitchesAndPersists() {
        QTemporaryDir dir;
        {
            Backend backend(dir.path());
            QCOMPARE(backend.desktopStyle(), QString("omagami"));
            backend.setDesktopStyle("bogus");
            QCOMPARE(backend.desktopStyle(), QString("omagami"));
            backend.setDesktopStyle("stock");
            QCOMPARE(backend.desktopStyle(), QString("stock"));
            QVERIFY(QFileInfo::exists(dir.filePath("stock-tiling")));
        }
        {
            Backend backend(dir.path());
            QCOMPARE(backend.desktopStyle(), QString("stock"));
            backend.setDesktopStyle("omagami");
            QCOMPARE(backend.desktopStyle(), QString("omagami"));
            QVERIFY(!QFileInfo::exists(dir.filePath("stock-tiling")));
        }
    }

    void globalKillSwitchSuspendsAndRestoresDesktopIntegration() {
        QTemporaryDir dir;
        QDir(dir.path()).mkpath("theme");
        QVERIFY(write(dir.filePath("theme/colors.toml"),
            "background = \"#1e1e2e\"\nforeground = \"#cdd6f4\"\naccent = \"#89b4fa\"\n"));
        QVERIFY(write(dir.filePath("shell.json"), R"({
            "version": 1,
            "bar": {
                "id": "omagami.bar",
                "layout": {
                    "left": [{"id": "omarchy.menu"}],
                    "right": [{"id": "omarchy.tray"}],
                    "tray": [{"id": "omagami.widget"}]
                }
            }
        })"));
        QVERIFY(write(dir.filePath("shell.toml"),
            "[custom]\nfoo = 1\n\n# >>> omagami-blur >>>\n[launcher]\nbackground-alpha = 0.78\n# <<< omagami-blur <<<\n"));

        Translator translator(dir.path());
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        Backend backend(dir.path());
        QCOMPARE(backend.enabled(), true);
        QCOMPARE(backend.activeBarId(), QString("omagami.bar"));

        QQmlApplicationEngine engine;
        QStringList warnings;
        QObject::connect(&engine, &QQmlApplicationEngine::warnings, &engine, [&warnings](const QList<QQmlError> &list) {
            for (const auto &err : list)
                warnings << err.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.setInitialProperties({{"titlebarPopup", false}, {"motionEnabled", false}});
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());

        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));

        // Navigate to Settings -> Advanced and verify Kill Omagami & Remove Omagami gating.
        QVERIFY(QMetaObject::invokeMethod(window, "showSettingsTab", QVariant(1)));
        QTest::qWait(50);
        auto *advancedTab = item(window->contentItem(), "settingsTabAdvanced");
        auto *killSwitch = item(window->contentItem(), "globalEnableSwitch");
        auto *removeButton = item(window->contentItem(), "removeOmagamiButton");
        QVERIFY(advancedTab && killSwitch && removeButton);
        QCOMPARE(window->property("settingsTab").toInt(), 1);
        QCOMPARE(killSwitch->property("checked").toBool(), false);
        QCOMPARE(removeButton->isEnabled(), false);
        QCOMPARE(backend.removeOmagami(), false);

        // Engage Kill Omagami: creates disabled marker, ungreys Remove Omagami, strips blur & bar.
        backend.setEnabled(false);
        QCOMPARE(backend.enabled(), false);
        QCOMPARE(killSwitch->property("checked").toBool(), true);
        QCOMPARE(removeButton->isEnabled(), true);
        QVERIFY(QFileInfo::exists(dir.filePath("disabled")));

        QFile tomlAfterDisable(dir.filePath("shell.toml"));
        QVERIFY(tomlAfterDisable.open(QIODevice::ReadOnly));
        const QString tomlDisabled = QString::fromUtf8(tomlAfterDisable.readAll());
        QVERIFY(tomlDisabled.contains("foo = 1"));
        QVERIFY(!tomlDisabled.contains("omagami-blur"));

        QFile shellAfterDisable(dir.filePath("shell.json"));
        QVERIFY(shellAfterDisable.open(QIODevice::ReadOnly));
        const QJsonObject shellObjDisabled = QJsonDocument::fromJson(shellAfterDisable.readAll()).object();
        QCOMPARE(shellObjDisabled.value("bar").toObject().value("id").toString(), QString("omarchy.bar"));
        QVERIFY(shellObjDisabled.value("bar").toObject().value("layout").toObject().value("tray").toArray().isEmpty());

        // Reloading backend from disk remembers disabled state and restoreOmagamiBar flag.
        Backend reloaded(dir.path());
        QCOMPARE(reloaded.enabled(), false);

        // Re-enable Omagami: removes disabled marker, restores omagami-blur block and omagami.bar bar.
        reloaded.setEnabled(true);
        QCOMPARE(reloaded.enabled(), true);
        QVERIFY(!QFileInfo::exists(dir.filePath("disabled")));

        QFile tomlAfterEnable(dir.filePath("shell.toml"));
        QVERIFY(tomlAfterEnable.open(QIODevice::ReadOnly));
        QVERIFY(QString::fromUtf8(tomlAfterEnable.readAll()).contains("omagami-blur"));

        QFile shellAfterEnable(dir.filePath("shell.json"));
        QVERIFY(shellAfterEnable.open(QIODevice::ReadOnly));
        const QJsonObject shellObjEnabled = QJsonDocument::fromJson(shellAfterEnable.readAll()).object();
        QCOMPARE(shellObjEnabled.value("bar").toObject().value("id").toString(), QString("omagami.bar"));

        // Verify Remove Omagami cleans up bindings.lua and installed files inside the isolated root.
        QDir(dir.path()).mkpath(".config/hypr");
        QDir(dir.path()).mkpath(".config/omarchy/hooks/theme-set.d");
        QDir(dir.path()).mkpath(".config/omarchy/plugins/omagami.bar");
        QDir(dir.path()).mkpath(".local/bin");
        QDir(dir.path()).mkpath(".local/share/omagami");
        QVERIFY(write(dir.filePath(".config/hypr/bindings.lua"),
            "o.bind(\"SUPER + W\", \"Close\", hl.dsp.window.close())\n"
            "dofile(os.getenv(\"HOME\") .. \"/.local/share/omagami/hyprland.lua\")\n"));
        QVERIFY(write(dir.filePath(".config/omarchy/hooks/theme-set.d/20-omagami-sync"), "#!/bin/sh\n"));
        QVERIFY(write(dir.filePath(".config/omarchy/plugins/omagami.bar/manifest.json"), "{}\n"));
        QDir(dir.path()).mkpath(".config/omarchy/plugins/omagami.dock");
        QVERIFY(write(dir.filePath(".config/omarchy/plugins/omagami.dock/manifest.json"), "{}\n"));
        QVERIFY(write(dir.filePath(".local/bin/omagami"), "bin"));
        QVERIFY(write(dir.filePath(".local/share/omagami/hyprland.lua"), "-- lua"));

        reloaded.setEnabled(false);
        QVERIFY(reloaded.removeOmagami());
        QVERIFY(!QFileInfo::exists(dir.filePath(".local/bin/omagami")));
        QVERIFY(!QFileInfo::exists(dir.filePath(".local/share/omagami")));
        QVERIFY(!QFileInfo::exists(dir.filePath(".config/omarchy/plugins/omagami.bar")));
        QVERIFY(!QFileInfo::exists(dir.filePath(".config/omarchy/plugins/omagami.dock")));
        QVERIFY(!QFileInfo::exists(dir.filePath(".config/omarchy/hooks/theme-set.d/20-omagami-sync")));
        QFile cleanedBindings(dir.filePath(".config/hypr/bindings.lua"));
        QVERIFY(cleanedBindings.open(QIODevice::ReadOnly));
        const QString bindingsText = QString::fromUtf8(cleanedBindings.readAll());
        QVERIFY(bindingsText.contains("SUPER + W"));
        QVERIFY(!bindingsText.contains("omagami/hyprland.lua"));

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

    void cornerAndBorderStrengthPersistAndDriveHudCorners() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"),
            "{\"option\":\"decoration:rounding\",\"int\":12,\"set\":true}\n\n"
            "{\"option\":\"general:border_size\",\"int\":3,\"set\":true}\n"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(theme.radius(), 12);
        QTRY_COMPARE(theme.borderSize(), 3);

        Translator translator(dir.path());
        QCoreApplication::installTranslator(&translator);
        Backend backend(dir.path());
        QCOMPARE(backend.cornerStrength(), -1);
        QCOMPARE(backend.borderStrength(), -1);

        backend.setCornerStrength(16);
        backend.setBorderStrength(4);
        QCOMPARE(backend.cornerStrength(), 16);
        QCOMPARE(backend.borderStrength(), 4);
        // Bounds clamping + negative resets to -1 (Follow theme)
        backend.setCornerStrength(99);
        QCOMPARE(backend.cornerStrength(), 24);
        backend.setBorderStrength(99);
        QCOMPARE(backend.borderStrength(), 8);
        backend.setCornerStrength(14);
        backend.setBorderStrength(2);
        QTest::qWait(180);

        {
            Backend reloaded(dir.path());
            QCOMPARE(reloaded.cornerStrength(), 14);
            QCOMPARE(reloaded.borderStrength(), 2);
            reloaded.resetSettings();
            QCOMPARE(reloaded.cornerStrength(), -1);
            QCOMPARE(reloaded.borderStrength(), -1);
        }

        // Verify Super+Tab HUD follows desktop radius & borderSize live.
        QQmlApplicationEngine hudEngine;
        QStringList warnings;
        QObject::connect(&hudEngine, &QQmlApplicationEngine::warnings, &hudEngine,
                         [&warnings](const QList<QQmlError> &list) {
            for (const auto &err : list)
                warnings << err.toString();
        });
        hudEngine.rootContext()->setContextProperty("translator", &translator);
        hudEngine.rootContext()->setContextProperty("theme", &theme);
        hudEngine.rootContext()->setContextProperty("backend", &backend);
        hudEngine.setInitialProperties({{"motionEnabled", false}});
        hudEngine.load(QUrl("qrc:/Hud.qml"));
        QVERIFY(!hudEngine.rootObjects().isEmpty());
        auto *hudWin = qobject_cast<QQuickWindow *>(hudEngine.rootObjects().constFirst());
        QVERIFY(hudWin);
        auto *pill = item(hudWin->contentItem(), "hudPill");
        QVERIFY(pill);
        QCOMPARE(pill->property("radius").toInt(), 12);
        QCOMPARE(pill->property("border").value<QObject *>()->property("width").toInt(), 3);

        // Live desktop change to sharp & borderless updates HUD immediately.
        QVERIFY(write(hypr.filePath("response.json"),
            "{\"option\":\"decoration:rounding\",\"int\":0,\"set\":true}\n\n"
            "{\"option\":\"general:border_size\",\"int\":0,\"set\":true}\n"));
        hyprland->write("configreloaded>>\n");
        hyprland->flush();
        QTRY_COMPARE(theme.radius(), 0);
        QTRY_COMPARE(theme.borderSize(), 0);
        QCOMPARE(pill->property("radius").toInt(), 0);
        QCOMPARE(pill->property("border").value<QObject *>()->property("width").toInt(), 0);

        // Verify Appearance tab exposes both sliders cleanly.
        QQmlApplicationEngine mainEngine;
        QObject::connect(&mainEngine, &QQmlApplicationEngine::warnings, &mainEngine,
                         [&warnings](const QList<QQmlError> &list) {
            for (const auto &err : list)
                warnings << err.toString();
        });
        mainEngine.rootContext()->setContextProperty("translator", &translator);
        mainEngine.rootContext()->setContextProperty("theme", &theme);
        mainEngine.rootContext()->setContextProperty("backend", &backend);
        mainEngine.setInitialProperties({{"titlebarPopup", false}, {"motionEnabled", false}});
        mainEngine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!mainEngine.rootObjects().isEmpty());
        auto *mainWin = qobject_cast<QQuickWindow *>(mainEngine.rootObjects().constFirst());
        QVERIFY(mainWin);
        QVERIFY(QMetaObject::invokeMethod(mainWin, "openSection", QVariant(QString("themes")), QVariant(QString("glass"))));
        QTest::qWait(50);
        QVERIFY(item(mainWin->contentItem(), "cornerStrengthSlider"));
        QVERIFY(item(mainWin->contentItem(), "borderStrengthSlider"));

        // Verify scratch/dropdown terminal (special:qconsole) is omitted from Super+Tab HUD
        // so it never collides with regular Workspace AI agent instances.
        const QByteArray oldPath = qgetenv("PATH");
        qputenv("PATH", dir.path().toUtf8());
        backend.loadEntries(QJsonDocument::fromJson(R"([
            {"address":"0xaa","class":"org.omarchy.agent","title":"◆ Antigravity","workspace":{"address":"special:qconsole","type":"special","name":"special:qconsole"},"monitor":0,"focusHistoryID":0},
            {"address":"0xbb","class":"org.omarchy.agent","title":"◆ Antigravity","workspace":{"id":1,"name":"1"},"monitor":0,"focusHistoryID":1},
            {"address":"0xcc","class":"google-chrome","title":"Docs","workspace":{"id":1,"name":"1"},"monitor":0,"focusHistoryID":2}
        ])").array(), QJsonDocument::fromJson(R"([{"id":1,"name":"1","monitor":"DP-1"}])").array());
        QVERIFY(QMetaObject::invokeMethod(hudWin, "step", QVariant(1), QVariant(QString("0xbb")), QVariant(1)));
        const auto hudFrames = hudWin->property("displayFrames").toList();
        QCOMPARE(hudFrames.size(), 2);
        for (const auto &frame : hudFrames)
            QVERIFY(frame.toMap().value("address").toString() != QLatin1String("0xaa"));
        QCOMPARE(hudWin->property("selectedIndex").toInt(), 1);
        qputenv("PATH", oldPath);

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(OmagamiTests)
#include "omagami_tests.moc"
