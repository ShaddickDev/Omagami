#pragma once

#include <QObject>
#include <QFileSystemWatcher>
#include <QJsonArray>
#include <QJsonObject>
#include <QLocalSocket>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <functional>

class QNetworkReply;
class QProcess;

class QNetworkReply;
class QProcess;

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList results READ results NOTIFY resultsChanged)
    Q_PROPERTY(int totalFrameCount READ totalFrameCount NOTIFY resultsChanged)
    Q_PROPERTY(QString shortcut READ shortcut NOTIFY shortcutChanged)
    Q_PROPERTY(QString searchShortcut READ searchShortcut NOTIFY searchShortcutChanged)
    Q_PROPERTY(QString spotlightShortcut READ spotlightShortcut NOTIFY spotlightShortcutChanged)
    Q_PROPERTY(QVariantMap spotlightPrefixes READ spotlightPrefixes NOTIFY spotlightPrefixesChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QVariantList workspaces READ workspaces NOTIFY workspacesChanged)
    Q_PROPERTY(int activeWorkspace READ activeWorkspace NOTIFY workspacesChanged)
    Q_PROPERTY(bool stationActive READ stationActive NOTIFY workspacesChanged)
    Q_PROPERTY(QString stationMode READ stationMode NOTIFY workspacesChanged)
    Q_PROPERTY(QVariantList monitors READ monitors NOTIFY monitorsChanged)
    Q_PROPERTY(QString displayMode READ displayMode NOTIFY monitorsChanged)
    Q_PROPERTY(QString primaryMonitor READ primaryMonitor NOTIFY monitorsChanged)
    Q_PROPERTY(QString activeBarId READ activeBarId NOTIFY monitorsChanged)
    Q_PROPERTY(bool barsSynced READ barsSynced NOTIFY monitorsChanged)
    // "island" when the Omagami bar runs as the Island, else "".
    Q_PROPERTY(QString barVariant READ barVariant NOTIFY monitorsChanged)
    Q_PROPERTY(QVariantMap dock READ dock NOTIFY monitorsChanged)
    // Colours from the wallpaper: "off", "omagami" (Omagami's own parts) or "system" (everything).
    Q_PROPERTY(QString wallpaperColors READ wallpaperColors NOTIFY wallpaperColorsChanged)
    // "omagami" (floating windows, snap layouts, edge tiling) or "stock"
    // (Omarchy's tiling, without Omagami's window handling).
    Q_PROPERTY(QString desktopStyle READ desktopStyle NOTIFY desktopStyleChanged)
    Q_PROPERTY(bool desktopStylePending READ desktopStylePending NOTIFY desktopStyleChanged)
    Q_PROPERTY(QString wallpaperColorsPending READ wallpaperColorsPending NOTIFY wallpaperColorsChanged)
    Q_PROPERTY(bool matugenInstalled READ matugenInstalled NOTIFY wallpaperColorsChanged)
    // The Island's own options: unfold ("hover"/"click"), card, activity.
    Q_PROPERTY(QVariantMap islandOptions READ islandOptions NOTIFY monitorsChanged)
    Q_PROPERTY(int previewSeconds READ previewSeconds NOTIFY previewChanged)
    Q_PROPERTY(bool previewActive READ previewActive NOTIFY previewChanged)
    Q_PROPERTY(bool glass READ glass WRITE setGlass NOTIFY glassChanged)
    Q_PROPERTY(bool systemBlur READ systemBlur WRITE setSystemBlur NOTIFY settingsChanged)
    Q_PROPERTY(bool glassTerminals READ glassTerminals WRITE setGlassTerminals NOTIFY settingsChanged)
    Q_PROPERTY(bool glassWindowToggle READ glassWindowToggle WRITE setGlassWindowToggle NOTIFY settingsChanged)
    Q_PROPERTY(QStringList glassApps READ glassApps NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList glassAppEntries READ glassAppEntries NOTIFY glassAppEntriesChanged)
    Q_PROPERTY(int glassOpacity READ glassOpacity WRITE setGlassOpacity NOTIFY settingsChanged)
    Q_PROPERTY(int blurStrength READ blurStrength WRITE setBlurStrength NOTIFY settingsChanged)
    Q_PROPERTY(int accentTint READ accentTint WRITE setAccentTint NOTIFY settingsChanged)
    Q_PROPERTY(int blurVibrancy READ blurVibrancy WRITE setBlurVibrancy NOTIFY settingsChanged)
    Q_PROPERTY(int blurBrightness READ blurBrightness WRITE setBlurBrightness NOTIFY settingsChanged)
    Q_PROPERTY(int blurNoise READ blurNoise WRITE setBlurNoise NOTIFY settingsChanged)
    Q_PROPERTY(int cornerStrength READ cornerStrength WRITE setCornerStrength NOTIFY settingsChanged)
    Q_PROPERTY(int borderStrength READ borderStrength WRITE setBorderStrength NOTIFY settingsChanged)
    Q_PROPERTY(QString windowSize READ windowSize WRITE setWindowSize NOTIFY settingsChanged)
    // How big the theme and wallpaper galleries draw their tiles: large, medium or small.
    Q_PROPERTY(QString galleryView READ galleryView WRITE setGalleryView NOTIFY settingsChanged)
    Q_PROPERTY(bool animations READ animations WRITE setAnimations NOTIFY settingsChanged)
    // "full", "reduced" or "off"; animations is true unless it is "off".
    Q_PROPERTY(QString motion READ motion WRITE setMotion NOTIFY settingsChanged)
    Q_PROPERTY(bool showWorkspacesInSearch READ showWorkspacesInSearch WRITE setShowWorkspacesInSearch NOTIFY settingsChanged)
    Q_PROPERTY(bool showAppSubtitle READ showAppSubtitle WRITE setShowAppSubtitle NOTIFY settingsChanged)
    Q_PROPERTY(bool showFooterHints READ showFooterHints WRITE setShowFooterHints NOTIFY settingsChanged)
    Q_PROPERTY(QString sortOrder READ sortOrder WRITE setSortOrder NOTIFY settingsChanged)
    Q_PROPERTY(bool autoArrangeCompanions READ autoArrangeCompanions WRITE setAutoArrangeCompanions NOTIFY settingsChanged)
    Q_PROPERTY(bool edgeTileOnDrag READ edgeTileOnDrag WRITE setEdgeTileOnDrag NOTIFY settingsChanged)
    Q_PROPERTY(QVariantList themes READ themes NOTIFY themesChanged)
    Q_PROPERTY(QString currentTheme READ currentTheme NOTIFY themesChanged)
    Q_PROPERTY(QString currentBackground READ currentBackground NOTIFY themesChanged)
    Q_PROPERTY(QVariantList currentThemeBackgrounds READ currentThemeBackgrounds NOTIFY themesChanged)
    Q_PROPERTY(QString themeBusySlug READ themeBusySlug NOTIFY themesChanged)
    // True while an install (or its omarchytheme.com lookup) runs and can be cancelled.
    Q_PROPERTY(bool themeInstalling READ themeInstalling NOTIFY themesChanged)
    Q_PROPERTY(QString themeAnimationMode READ themeAnimationMode WRITE setThemeAnimationMode NOTIFY themeAnimationChanged)
    Q_PROPERTY(bool themeLoopActive READ themeLoopActive NOTIFY themeAnimationChanged)
    Q_PROPERTY(QVariantList catalogThemes READ catalogThemes NOTIFY catalogChanged)
    Q_PROPERTY(bool catalogLoading READ catalogLoading NOTIFY catalogChanged)
    Q_PROPERTY(QString catalogError READ catalogError NOTIFY catalogChanged)
    Q_PROPERTY(QVariantList wallhavenResults READ wallhavenResults NOTIFY wallhavenChanged)
    Q_PROPERTY(bool wallhavenLoading READ wallhavenLoading NOTIFY wallhavenChanged)
    Q_PROPERTY(QString wallhavenError READ wallhavenError NOTIFY wallhavenChanged)
    Q_PROPERTY(int wallhavenPage READ wallhavenPage NOTIFY wallhavenChanged)
    Q_PROPERTY(int wallhavenLastPage READ wallhavenLastPage NOTIFY wallhavenChanged)
    Q_PROPERTY(int wallhavenTotal READ wallhavenTotal NOTIFY wallhavenChanged)
    Q_PROPERTY(QVariantList wallhavenLibrary READ wallhavenLibrary NOTIFY wallhavenLibraryChanged)
    Q_PROPERTY(QStringList wallhavenDownloading READ wallhavenDownloading NOTIFY wallhavenLibraryChanged)
    // id -> fraction downloaded (0..1), or -1 while the size is unknown.
    Q_PROPERTY(QVariantMap wallhavenProgress READ wallhavenProgress NOTIFY wallhavenProgressChanged)

public:
    enum class Mode { Full, Hud, Popup, Cli };

    explicit Backend(const QString &configDirectory = {}, QObject *parent = nullptr, Mode mode = Mode::Full);
    ~Backend() override;
    // Moves shell.json off the plugin ids Omagami used to ship under
    // (luke.omagami, luke.omagami-widget) once the installed plugin carries
    // the new ones. Returns whether anything changed.
    bool migrateLegacyPluginIds();
    QVariantList results() const { return m_results; }
    int totalFrameCount() const { return m_totalFrameCount; }
    QString shortcut() const { return m_shortcut; }
    QString searchShortcut() const { return m_searchShortcut; }
    QString spotlightShortcut() const { return m_spotlightShortcut; }
    QVariantMap spotlightPrefixes() const { return m_spotlightPrefixes; }
    QString error() const { return m_error; }
    bool busy() const { return m_busy; }
    bool enabled() const { return m_enabled; }
    QVariantList workspaces() const { return m_workspaces; }
    int activeWorkspace() const { return m_activeWorkspace; }
    bool stationActive() const { return m_stationActive; }
    QString stationMode() const { return m_stationMode; }
    QVariantList monitors() const { return m_monitors; }
    QString displayMode() const { return m_displayMode; }
    QString primaryMonitor() const { return m_primaryMonitor; }
    QString activeBarId() const { return m_activeBarId; }
    bool barsSynced() const { return m_barsSynced; }
    QString barVariant() const { return m_barVariant; }
    QVariantMap dock() const { return m_dock; }
    QString wallpaperColors() const { return m_wallpaperColors; }
    QString desktopStyle() const { return m_desktopStyle; }
    bool desktopStylePending() const { return m_desktopStylePending; }
    QString wallpaperColorsPending() const { return m_wallpaperColorsPending; }
    bool matugenInstalled() const { return m_matugenInstalled; }
    QVariantMap islandOptions() const { return m_islandOptions; }
    int previewSeconds() const { return m_previewSeconds; }
    bool previewActive() const { return m_previewSeconds > 0; }
    bool glass() const { return m_glass; }
    bool systemBlur() const { return m_systemBlur; }
    bool glassTerminals() const { return m_glassTerminals; }
    bool glassWindowToggle() const { return m_glassWindowToggle; }
    QStringList glassApps() const { return m_glassApps; }
    QVariantList glassAppEntries() const { return m_glassAppEntries; }
    int glassOpacity() const { return m_glassOpacity; }
    int blurStrength() const { return m_blurStrength; }
    int accentTint() const { return m_accentTint; }
    int blurVibrancy() const { return m_blurVibrancy; }
    int blurBrightness() const { return m_blurBrightness; }
    int blurNoise() const { return m_blurNoise; }
    int cornerStrength() const { return m_cornerStrength; }
    int borderStrength() const { return m_borderStrength; }
    QString windowSize() const { return m_windowSize; }
    QString galleryView() const { return m_galleryView; }
    bool animations() const { return m_motion != QLatin1String("off"); }
    QString motion() const { return m_motion; }
    bool showWorkspacesInSearch() const { return m_showWorkspacesInSearch; }
    bool showAppSubtitle() const { return m_showAppSubtitle; }
    bool showFooterHints() const { return m_showFooterHints; }
    QString sortOrder() const { return m_sortOrder; }
    bool autoArrangeCompanions() const { return m_autoArrangeCompanions; }
    bool edgeTileOnDrag() const { return m_edgeTileOnDrag; }
    QVariantList themes() const { return m_themes; }
    QString currentTheme() const { return m_currentTheme; }
    QString currentBackground() const { return m_currentBackground; }
    QVariantList currentThemeBackgrounds() const { return m_currentThemeBackgrounds; }
    QString themeBusySlug() const { return m_themeBusySlug; }
    bool themeInstalling() const;
    QString themeAnimationMode() const { return m_themeAnimationMode; }
    bool themeLoopActive() const { return m_themeLoopActive; }
    QVariantList catalogThemes() const { return m_catalogThemes; }
    bool catalogLoading() const { return m_catalogLoading; }
    QString catalogError() const { return m_catalogError; }
    QVariantList wallhavenResults() const { return m_wallhavenResults; }
    bool wallhavenLoading() const { return m_wallhavenLoading; }
    QString wallhavenError() const { return m_wallhavenError; }
    int wallhavenPage() const { return m_wallhavenPage; }
    int wallhavenLastPage() const { return m_wallhavenLastPage; }
    int wallhavenTotal() const { return m_wallhavenTotal; }
    QVariantList wallhavenLibrary() const { return m_wallhavenLibrary; }
    QStringList wallhavenDownloading() const { return QStringList(m_wallhavenDownloading.begin(), m_wallhavenDownloading.end()); }
    QVariantMap wallhavenProgress() const { return m_wallhavenProgress; }

    Q_INVOKABLE static QString normalizeShortcut(const QString &text);
    Q_INVOKABLE static QString shortcutFromKeyEvent(int key, int modifiers);
    Q_INVOKABLE static QStringList modifiersFromMask(int modifiers);
    Q_INVOKABLE static QStringList shortcutParts(const QString &text);
    static QString snapExpression(const QString &address, int columns, int rows,
                                  const QVariantList &zones, int chosenIndex);
    static QString monitorLuaRule(const QVariantMap &monitor);
    static QString generateMonitorsLua(const QVariantList &monitors);
    Q_INVOKABLE static QVariantList normalizeMonitorLayout(const QVariantList &monitors,
                                                           const QString &anchorName = {},
                                                           int alignSnap = 20);
    Q_INVOKABLE static QVariantList snapMonitorDrop(const QVariantList &monitors, const QString &name,
                                                    int targetX, int targetY, int alignSnap = 20);
    void loadEntries(const QJsonArray &clients, const QJsonArray &workspaces);
    void loadMonitors(const QJsonArray &monitors);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void search(const QString &query);
    Q_INVOKABLE void activate(int index);
    Q_INVOKABLE void focusWorkspace(int id);
    Q_INVOKABLE void focusMonitor(const QString &monitorName);
    Q_INVOKABLE void setPrimaryMonitor(const QString &monitorName);
    Q_INVOKABLE void applyMonitorLayout(const QVariantList &draftMonitors);
    Q_INVOKABLE void keepMonitorLayout();
    Q_INVOKABLE void revertMonitorLayout();
    Q_INVOKABLE void setMonitorBarSetting(const QString &monitorName, const QString &key, const QVariant &value,
                                          bool applyToAll = false);
    Q_INVOKABLE void syncBarSettingsToAll(const QString &sourceMonitorName);
    Q_INVOKABLE void activateOmagamiBar();
    Q_INVOKABLE void activateIslandBar();
    Q_INVOKABLE void previewBarWidth(const QString &monitorName, bool applyToAll, int percent);
    Q_INVOKABLE void setIslandOption(const QString &key, const QVariant &value);
    Q_INVOKABLE void activateDefaultBar();
    Q_INVOKABLE void saveShortcut(const QString &text);
    Q_INVOKABLE void saveSearchShortcut(const QString &text);
    Q_INVOKABLE void saveSpotlightShortcut(const QString &text);
    Q_INVOKABLE bool setSpotlightPrefix(const QString &source, const QString &prefix);
    Q_INVOKABLE void resetSpotlightPrefixes();
    Q_INVOKABLE void openSpotlight();
    Q_INVOKABLE void clearError();
    Q_INVOKABLE void resetSettings();
    // Puts back what the last resetSettings() replaced (the Undo toast).
    Q_INVOKABLE void undoResetSettings();
    Q_INVOKABLE void setWorkspaceMode(int id, const QString &mode);
    Q_INVOKABLE void setSnapGap(int id, int gap);
    Q_INVOKABLE void setEdgeSnap(int id, bool enabled);
    Q_INVOKABLE void tileWindow(const QString &address);
    // Hyprland keeps a floating window at the size it opened at, so a new
    // size is asked of it, and the window re-centred.
    Q_INVOKABLE void fitAppWindow(int width, int height);
    Q_INVOKABLE void snapWindow(const QString &address, int columns, int rows,
                                const QVariantList &zones, int chosenIndex);
    void setGlass(bool glass);
    void setSystemBlur(bool enabled);
    void setGlassTerminals(bool enabled);
    void setGlassWindowToggle(bool enabled);
    Q_INVOKABLE void setAppGlassEnabled(const QString &appId, bool enabled);
    Q_INVOKABLE void addGlassApp(const QString &appClass);
    Q_INVOKABLE void removeGlassApp(const QString &appClass);
    void setGlassOpacity(int opacity);
    void setBlurStrength(int strength);
    void setAccentTint(int tint);
    void setBlurVibrancy(int vibrancy);
    void setBlurBrightness(int brightness);
    void setBlurNoise(int noise);
    void setCornerStrength(int strength);
    void setBorderStrength(int strength);
    Q_INVOKABLE void syncLauncherGlass();
    // Browsers in the theme's exact colours while on; Omarchy's colour when off.
    void syncBrowserTheme(bool on);
    Q_INVOKABLE void applyGlassNow(bool synchronous = false);
    void setEnabled(bool enabled);
    void setEnabledNow(bool enabled);
    Q_INVOKABLE bool removeOmagami();
    void setWindowSize(const QString &size);
    void setGalleryView(const QString &view);
    void setAnimations(bool animations);
    void setMotion(const QString &motion);
    void setShowWorkspacesInSearch(bool show);
    void setShowAppSubtitle(bool show);
    void setShowFooterHints(bool show);
    void setSortOrder(const QString &order);
    void setAutoArrangeCompanions(bool enabled);
    void setEdgeTileOnDrag(bool enabled);
    Q_INVOKABLE void refreshThemes();
    Q_INVOKABLE void applyTheme(const QString &slug);
    Q_INVOKABLE void setBackground(const QString &path);
    Q_INVOKABLE void nextBackground();
    Q_INVOKABLE void removeBackground(const QString &path);
    // Empty monitorName: every display. Otherwise that display alone.
    Q_INVOKABLE void setDockSetting(const QString &key, const QString &value, const QString &monitorName = QString());
    Q_INVOKABLE void syncDockToAll(const QString &monitorName);
    Q_INVOKABLE void setWallpaperColors(const QString &mode);
    Q_INVOKABLE void setDesktopStyle(const QString &style);
    Q_INVOKABLE void refreshCurrentTheme();
    Q_INVOKABLE void installTheme(const QString &gitUrl);
    Q_INVOKABLE void installCatalogTheme(const QString &slug, const QString &gitUrl);
    Q_INVOKABLE void removeTheme(const QString &slug);
    // Puts back a built-in theme that was set aside.
    Q_INVOKABLE void restoreTheme(const QString &slug);
    Q_INVOKABLE void fetchThemeCatalog(bool forceRefresh = false);
    // Wallhaven (wallhaven.cc): search with every sorting the API offers, and
    // keep downloads in the current theme's user backgrounds folder, where
    // Omarchy's own wallpaper cycling finds them too.
    Q_INVOKABLE void searchWallhaven(const QVariantMap &filters, int page = 1);
    Q_INVOKABLE void downloadWallhaven(const QString &id, bool apply = false);
    Q_INVOKABLE void deleteWallhaven(const QString &path);
    Q_INVOKABLE void refreshWallhavenLibrary();
    // Stop work the person no longer wants (plan §4.5: anything long can be cancelled).
    Q_INVOKABLE void cancelWallhavenDownload(const QString &id);
    Q_INVOKABLE void cancelWallhavenSearch();
    Q_INVOKABLE void cancelThemeInstall();
    void setThemeAnimationMode(const QString &mode);
    Q_INVOKABLE void applyThemeAnimationPolicy(bool waitForIntro = false);
    Q_INVOKABLE void probeOweStatus();
    static QString normalizeThemeAnimationMode(const QString &mode);
    static QString deriveInstalledSlug(const QString &gitUrl);
    static QUrl wallhavenSearchUrl(const QVariantMap &filters, int page, const QString &seed = {});
    static QVariantMap parseWallhavenSearchJson(const QByteArray &data, const QSet<QString> &downloadedIds);
    static QVariantList scanWallhavenLibrary(const QString &directory, const QString &currentBackground);
    static bool isWallhavenImage(const QByteArray &head);
    static QVariantList parseThemeCatalogJson(const QByteArray &data,
                                              const QSet<QString> &installedSlugs,
                                              const QString &currentTheme);

signals:
    void resultsChanged();
    void shortcutChanged();
    void searchShortcutChanged();
    void spotlightShortcutChanged();
    void spotlightPrefixesChanged();
    void errorChanged();
    void busyChanged();
    void enabledChanged();
    void glassChanged();
    void glassAppEntriesChanged();
    void settingsChanged();
    void appearanceApplied();
    void switched();
    void workspacesChanged();
    void monitorsChanged();
    void wallpaperColorsChanged();
    void desktopStyleChanged();
    void previewChanged();
    void overlayOpened();
    void workspaceSwitched();
    void themesChanged();
    void themeAnimationChanged();
    void catalogChanged();
    void wallhavenChanged();
    void wallhavenLibraryChanged();
    void wallhavenProgressChanged();

private:
    // ownGroup runs it in a process group of its own, so cancelling stops
    // its children (git under omarchy-theme-install) as well.
    QProcess *runCommand(const QString &program, const QStringList &args, std::function<void(bool, QByteArray)> callback,
                         int timeoutMs = 3000, bool ownGroup = false);
    void hyprctl(const QStringList &args, std::function<void(bool, QByteArray)> callback);
    void hyprIpc(const QByteArray &command, const QStringList &fallbackArgs,
                 std::function<void(bool, QByteArray)> callback);
    void updateWorkspaceSettings(bool rearmWatchers = false);
    void updateMonitorBarSettings();
    void applyMonitorsLive(const QVariantList &monitors, std::function<void(bool)> callback);
    bool persistOmarchyMonitorSettings(const QVariantList &monitors);
    QJsonObject readShellConfig(bool *parseError = nullptr) const;
    bool writeShellConfig(const QJsonObject &config);
    void watchStationFiles();
    int stationForWorkspace(int id) const;
    void switchStation(int station, std::function<void(bool)> callback);
    bool saveSnapPreference(int id, const QString &key, int value);
    void setError(const QString &error);
    void setBusy(bool busy);
    bool writePreference(const QString &name, const QByteArray &data);
    void saveExtraShortcut(const QString &text, QString Backend::*member, const QString &file,
                           const QString &bindDescription, void (Backend::*changed)(),
                           const QString &otherExtra, const QString &otherName);
    void loadSpotlightPrefixes();
    void applyEnabledState(bool enabled, bool synchronous);
    void stripOmagamiFromBar();
    QString m_pluginsDir;
    void scheduleGlassApply();
    void syncAppGlassFiles();
    void rebuildGlassAppEntries();
    void clearAppOpaqueInHyprland(const QString &appId);
    void scheduleSettingsFlush(bool syncBlurStrength = false, bool syncLauncher = false);
    void flushPendingSettings();
    void loadSettings();
    bool saveSettings();
    void watchThemeFiles();
    bool applyIntroToggleFile(bool disableIntros);
    void rebuildCatalogFromRaw();
    void patchCatalogFlags();
    void runThemeInstall(const QString &busyKey, const QString &gitUrl);
    QString wallhavenDirectory() const;
    void patchWallhavenDownloaded();

    QString m_directory;
    bool m_isolatedTest = false;
    Mode m_mode = Mode::Full;
    QString m_hyprSocket;
    QString m_shortcut;
    QString m_searchShortcut;
    QString m_spotlightShortcut;
    QVariantMap m_spotlightPrefixes;
    QString m_query;
    QString m_error;
    QString m_modesDirectory;
    QString m_stationJournal;
    QString m_stationConfig;
    QString m_shellConfig;
    QString m_shellToml;
    QString m_themeColorsFile;
    QString m_themeDir;
    QString m_gtk4CssFile;
    QString m_omarchyGlassCss;
    QString m_userThemesDir;
    QString m_stockThemesDir;
    QString m_packagedThemesDir;
    QString m_userBackgroundsDir;
    QString m_currentThemeNameFile;
    QString m_currentBackgroundLink;
    QString m_introsOffFile;
    QString m_wallColorsModeFile;
    QString m_wallColorsScript;
    QString m_wallColorsOursFile;
    QString m_wallpaperColors = QStringLiteral("off");
    QString m_wallpaperColorsPending;
    QString m_desktopStyle = QStringLiteral("omagami");
    bool m_desktopStylePending = false;
    QString m_desktopStyleScript;
    bool m_matugenInstalled = false;
    void readWallpaperColors();
    QString m_catalogCacheFile;
    QByteArray m_catalogRawJson;
    QVariantList m_catalogThemes;
    bool m_catalogLoading = false;
    QString m_catalogError;
    QVariantList m_wallhavenResults;
    QHash<QString, QVariantMap> m_wallhavenById;
    bool m_wallhavenLoading = false;
    QString m_wallhavenError;
    int m_wallhavenPage = 0;
    int m_wallhavenLastPage = 0;
    int m_wallhavenTotal = 0;
    QString m_wallhavenSeed;
    QVariantList m_wallhavenLibrary;
    QSet<QString> m_wallhavenDownloading;
    QVariantMap m_wallhavenProgress;
    QHash<QString, QPointer<QNetworkReply>> m_wallhavenDownloads;
    QSet<QString> m_wallhavenCancelled;
    QPointer<QProcess> m_themeProcess;
    QPointer<QNetworkReply> m_themeLookup;
    bool m_themeCancelled = false;
    QString m_wallhavenLibraryTheme;
    QPointer<QNetworkReply> m_wallhavenReply;
    QString m_omarchyMonitorSettings;
    QString m_omarchyMonitorWorkspaces;
    QHash<QString, int> m_omarchyBlocks;
    QJsonArray m_workspaceData;
    QJsonArray m_monitorData;
    QVariantList m_workspaces;
    QVariantList m_monitors;
    QVariantList m_previousMonitors;
    QVariantList m_pendingMonitors;
    QVariantList m_themes;
    QVariantList m_currentThemeBackgrounds;
    QString m_currentTheme;
    QString m_currentBackground;
    QString m_themeBusySlug;
    QString m_themeAnimationMode = QStringLiteral("all");
    bool m_themeLoopActive = false;
    QString m_displayMode = QStringLiteral("extend");
    QString m_primaryMonitor;
    QString m_activeBarId;
    bool m_barsSynced = true;
    // Plugins on the bar whose menu, panel or service must stay on while the
    // Island (with its own layout) is showing: listed in shell.json plugins.
    void keepIslandPluginsEnabled(QJsonObject &config, const QJsonObject &bar, bool entering) const;
    QString m_barVariant;
    QVariantMap m_dock;
    QVariantMap m_islandOptions;
    int m_previewSeconds = 0;
    int m_activeWorkspace = 0;
    bool m_stationActive = false;
    QString m_stationMode;
    QVariantList m_entries;
    QVariantList m_results;
    int m_totalFrameCount = 0;
    bool m_busy = false;
    bool m_enabled = true;
    bool m_restoreOmagamiBar = false;
    bool m_glass = true;
    bool m_systemBlur = false;
    bool m_glassTerminals = true;
    bool m_glassWindowToggle = true;
    QStringList m_glassApps;
    QVariantList m_glassAppEntries;
    int m_glassOpacity = 78;
    int m_blurStrength = 50;
    int m_accentTint = 15;
    int m_blurVibrancy = 35;
    int m_blurBrightness = 85;
    int m_blurNoise = 1;
    int m_cornerStrength = -1;
    int m_borderStrength = -1;
    QString m_windowSize = QStringLiteral("standard");
    QString m_galleryView = QStringLiteral("medium");
    // Built-in themes set aside: they ship with Omarchy, so they are hidden, not deleted.
    QStringList m_hiddenThemes;
    QString m_motion = QStringLiteral("full");
    QHash<QString, QByteArray> m_resetSnapshot;
    bool m_showWorkspacesInSearch = true;
    bool m_showAppSubtitle = true;
    bool m_showFooterHints = true;
    QString m_sortOrder = QStringLiteral("recent");
    bool m_autoArrangeCompanions = true;
    bool m_edgeTileOnDrag = true;
    bool m_refreshing = false;
    bool m_refreshAgain = false;
    bool m_hadEventDisconnect = false;
    bool m_pendingSettingsSave = false;
    bool m_pendingBlurStrengthSave = false;
    bool m_pendingLauncherSync = false;
    int m_policyGeneration = 0;
    QPointer<QProcess> m_policyProcess;
    QPointer<QNetworkReply> m_catalogReply;
    QNetworkAccessManager m_network;
    QLocalSocket m_events;
    QTimer m_refreshTimer;
    QTimer m_stationDebounce;
    QTimer m_modeDebounce;
    QTimer m_themeDebounce;
    QTimer m_eventReconnect;
    QTimer m_previewTimer;
    QTimer m_glassApplyTimer;
    QTimer m_settingsFlushTimer;
    QFileSystemWatcher m_modeWatcher;
    QFileSystemWatcher m_stationWatcher;
    QFileSystemWatcher m_themeWatcher;
};
