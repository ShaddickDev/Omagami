// Wallhaven (wallhaven.cc) wallpapers for the Themes page: a search over the
// public API with every sorting it offers, and downloads kept in the current
// theme's user backgrounds folder (~/.config/omarchy/backgrounds/<theme>/),
// where Omarchy's own wallpaper cycling picks them up as well.
//
// Everything the API returns is untrusted: ids, hosts and file types are
// checked against what Wallhaven actually serves before anything is shown,
// fetched or written, and a download is capped in size and must start like
// the image it claims to be.

#include "backend.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSaveFile>
#include <QTimer>
#include <QUrlQuery>
#include <algorithm>

namespace {

constexpr qint64 maxSearchBytes = 2 * 1024 * 1024;
constexpr qint64 maxImageBytes = 80 * 1024 * 1024;
constexpr int maxQueryLength = 100;

const QStringList sortings{"toplist", "hot", "date_added", "views", "favorites", "random", "relevance"};
const QStringList topRanges{"1d", "3d", "1w", "1M", "3M", "6M", "1y"};
const QStringList ratioChoices{"landscape", "portrait", "16x9", "16x10", "21x9", "32x9", "48x9",
                               "9x16", "10x16", "9x18", "1x1", "3x2", "4x3", "5x4"};
// The colors Wallhaven can search by; it ignores any other.
const QStringList colorChoices{"660000", "990000", "cc0000", "cc3333", "ea4c88", "993399", "663399",
                               "333399", "0066cc", "0099cc", "66cccc", "77cc33", "669900", "336600",
                               "666600", "999900", "cccc33", "ffff00", "ffcc33", "ff9900", "ff6600",
                               "cc6633", "996633", "663300", "000000", "999999", "cccccc", "ffffff",
                               "424153"};

bool isWallhavenId(const QString &id) {
    static const QRegularExpression rx(R"(\A[a-z0-9]{1,16}\z)");
    return rx.match(id).hasMatch();
}

// A full image: https://w.wallhaven.cc/full/<first two of id>/wallhaven-<id>.<ext>
bool isWallhavenFullUrl(const QString &url, const QString &id) {
    static const QRegularExpression rx(R"(\Ahttps://w\.wallhaven\.cc/full/([a-z0-9]{2})/wallhaven-([a-z0-9]{1,16})\.(jpg|png)\z)");
    const auto m = rx.match(url);
    return m.hasMatch() && m.captured(2) == id && id.startsWith(m.captured(1));
}

bool isWallhavenThumbUrl(const QString &url) {
    static const QRegularExpression rx(R"(\Ahttps://th\.wallhaven\.cc/(small|lg|orig)/[a-z0-9]{2}/[a-z0-9]{1,16}\.(jpg|png)\z)");
    return rx.match(url).hasMatch();
}

const QRegularExpression &libraryFileRx() {
    static const QRegularExpression rx(R"(\Awallhaven-([a-z0-9]{1,16})\.(jpg|png)\z)");
    return rx;
}

QString cleanQuery(const QString &raw) {
    QString out;
    for (const QChar c : raw) {
        if (c.isPrint())
            out += c;
    }
    return out.simplified().left(maxQueryLength);
}

} // namespace

QUrl Backend::wallhavenSearchUrl(const QVariantMap &filters, int page, const QString &seed) {
    QUrlQuery query;
    const QString q = cleanQuery(filters.value("query").toString());
    if (!q.isEmpty())
        query.addQueryItem("q", q);

    QString categories = filters.value("categories").toString();
    static const QRegularExpression categoriesRx(R"(\A[01]{3}\z)");
    if (!categoriesRx.match(categories).hasMatch() || categories == "000")
        categories = "111";
    query.addQueryItem("categories", categories);
    // Safe for work only: the rest needs a Wallhaven account's API key.
    query.addQueryItem("purity", "100");

    QString sorting = filters.value("sorting").toString();
    if (!sortings.contains(sorting))
        sorting = "toplist";
    // Relevance ranks by the search words, so without any it means nothing.
    if (sorting == "relevance" && q.isEmpty())
        sorting = "date_added";
    query.addQueryItem("sorting", sorting);

    const QString order = filters.value("order").toString() == "asc" ? "asc" : "desc";
    query.addQueryItem("order", order);

    if (sorting == "toplist") {
        const QString range = filters.value("topRange").toString();
        query.addQueryItem("topRange", topRanges.contains(range) ? range : QStringLiteral("1M"));
    }

    static const QRegularExpression resolutionRx(R"(\A[1-9][0-9]{2,4}x[1-9][0-9]{2,4}\z)");
    const QString atleast = filters.value("atleast").toString();
    if (resolutionRx.match(atleast).hasMatch())
        query.addQueryItem("atleast", atleast);

    QStringList ratios;
    for (const QString &r : filters.value("ratios").toString().split(',', Qt::SkipEmptyParts)) {
        if (ratioChoices.contains(r) && !ratios.contains(r))
            ratios << r;
    }
    if (!ratios.isEmpty())
        query.addQueryItem("ratios", ratios.join(','));

    const QString color = filters.value("color").toString().toLower().remove('#');
    if (colorChoices.contains(color))
        query.addQueryItem("colors", color);

    static const QRegularExpression seedRx(R"(\A[A-Za-z0-9]{6}\z)");
    if (sorting == "random" && seedRx.match(seed).hasMatch())
        query.addQueryItem("seed", seed);

    query.addQueryItem("page", QString::number(std::clamp(page, 1, 10000)));

    QUrl url(QStringLiteral("https://wallhaven.cc/api/v1/search"));
    url.setQuery(query);
    return url;
}

QVariantMap Backend::parseWallhavenSearchJson(const QByteArray &data, const QSet<QString> &downloadedIds) {
    QVariantMap out;
    const auto doc = QJsonDocument::fromJson(data);
    if (!doc.isObject())
        return out;
    const QJsonObject root = doc.object();
    const QJsonObject meta = root.value("meta").toObject();

    QVariantList items;
    for (const auto &value : root.value("data").toArray()) {
        if (items.size() >= 100)
            break;
        const QJsonObject o = value.toObject();
        const QString id = o.value("id").toString();
        const QString path = o.value("path").toString();
        const QString thumb = o.value("thumbs").toObject().value("small").toString();
        const QString large = o.value("thumbs").toObject().value("large").toString();
        if (!isWallhavenId(id) || !isWallhavenFullUrl(path, id) || !isWallhavenThumbUrl(thumb))
            continue;
        if (o.value("purity").toString() != "sfw")
            continue;

        const int width = std::clamp(o.value("dimension_x").toInt(), 0, 100000);
        const int height = std::clamp(o.value("dimension_y").toInt(), 0, 100000);
        QStringList colors;
        static const QRegularExpression hexRx(R"(\A#[0-9a-fA-F]{6}\z)");
        for (const auto &c : o.value("colors").toArray()) {
            if (colors.size() < 5 && hexRx.match(c.toString()).hasMatch())
                colors << c.toString();
        }
        static const QStringList categories{"general", "anime", "people"};
        const QString category = o.value("category").toString();
        static const QRegularExpression dateRx(R"(\A\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\z)");
        const QString created = o.value("created_at").toString();

        QVariantMap item;
        item["id"] = id;
        item["path"] = path;
        item["thumb"] = thumb;
        item["thumbLarge"] = isWallhavenThumbUrl(large) ? large : thumb;
        item["url"] = QStringLiteral("https://wallhaven.cc/w/") + id;
        item["width"] = width;
        item["height"] = height;
        item["resolution"] = QStringLiteral("%1×%2").arg(width).arg(height);
        item["favorites"] = std::max(0, o.value("favorites").toInt());
        item["views"] = std::max(0, o.value("views").toInt());
        item["fileSize"] = std::max<qint64>(0, static_cast<qint64>(o.value("file_size").toDouble()));
        item["category"] = categories.contains(category) ? category : QString{};
        item["createdAt"] = dateRx.match(created).hasMatch() ? created : QString{};
        item["colors"] = colors;
        item["downloaded"] = downloadedIds.contains(id);
        items << item;
    }
    out["items"] = items;
    out["page"] = std::max(1, meta.value("current_page").toInt(1));
    out["lastPage"] = std::max(1, meta.value("last_page").toInt(1));
    out["total"] = std::max(0, meta.value("total").toInt());
    static const QRegularExpression seedRx(R"(\A[A-Za-z0-9]{6}\z)");
    const QString seed = meta.value("seed").toString();
    out["seed"] = seedRx.match(seed).hasMatch() ? seed : QString{};
    return out;
}

bool Backend::isWallhavenImage(const QByteArray &head) {
    return head.startsWith("\xFF\xD8\xFF") || head.startsWith("\x89PNG\r\n\x1A\n");
}

QVariantList Backend::scanWallhavenLibrary(const QString &directory, const QString &currentBackground) {
    QVariantList out;
    if (directory.isEmpty())
        return out;
    // Reading a size opens the file's header only; still, a theme switch or
    // wallpaper change rescans, so sizes are kept until the file changes.
    static QHash<QString, QPair<qint64, QSize>> sizes;
    const QDir dir(directory);
    for (const QFileInfo &info : dir.entryInfoList(QDir::Files | QDir::NoSymLinks, QDir::Name)) {
        const auto m = libraryFileRx().match(info.fileName());
        if (!m.hasMatch())
            continue;
        const qint64 stamp = info.lastModified().toMSecsSinceEpoch();
        QSize size;
        const auto cached = sizes.constFind(info.filePath());
        if (cached != sizes.constEnd() && cached->first == stamp) {
            size = cached->second;
        } else {
            size = QImageReader(info.filePath()).size();
            sizes.insert(info.filePath(), {stamp, size});
        }
        const QString id = m.captured(1);
        QVariantMap item;
        item["id"] = id;
        item["path"] = info.filePath();
        item["fileUrl"] = QUrl::fromLocalFile(info.filePath()).toString();
        item["url"] = QStringLiteral("https://wallhaven.cc/w/") + id;
        item["width"] = size.isValid() ? size.width() : 0;
        item["height"] = size.isValid() ? size.height() : 0;
        item["pixels"] = size.isValid() ? static_cast<qint64>(size.width()) * size.height() : 0;
        item["resolution"] = size.isValid() ? QStringLiteral("%1×%2").arg(size.width()).arg(size.height()) : QString{};
        item["fileSize"] = info.size();
        item["modified"] = stamp;
        item["active"] = !currentBackground.isEmpty() && info.canonicalFilePath() == currentBackground;
        out << item;
    }
    return out;
}

QString Backend::wallhavenDirectory() const {
    if (m_userBackgroundsDir.isEmpty() || m_currentTheme.isEmpty() || m_currentTheme.contains('/')
        || m_currentTheme.startsWith('.'))
        return {};
    return m_userBackgroundsDir + '/' + m_currentTheme;
}

void Backend::refreshWallhavenLibrary() {
    m_wallhavenLibraryTheme = m_currentTheme;
    m_wallhavenLibrary = scanWallhavenLibrary(wallhavenDirectory(), m_currentBackground);
    emit wallhavenLibraryChanged();
    patchWallhavenDownloaded();
}

void Backend::patchWallhavenDownloaded() {
    QSet<QString> have;
    for (const auto &v : m_wallhavenLibrary)
        have.insert(v.toMap().value("id").toString());
    bool changed = false;
    for (auto &v : m_wallhavenResults) {
        auto m = v.toMap();
        const bool downloaded = have.contains(m.value("id").toString());
        if (m.value("downloaded").toBool() != downloaded) {
            m["downloaded"] = downloaded;
            v = m;
            changed = true;
        }
    }
    if (changed)
        emit wallhavenChanged();
}

void Backend::searchWallhaven(const QVariantMap &filters, int page) {
    page = std::max(1, page);
    if (m_wallhavenReply) {
        auto *old = m_wallhavenReply.data();
        m_wallhavenReply.clear();
        old->disconnect(this);
        old->abort();
        old->deleteLater();
    }
    if (page == 1)
        m_wallhavenSeed.clear();
    m_wallhavenError.clear();

    if (m_isolatedTest || qEnvironmentVariableIsSet("OMARCHY_LOOK_SCREENSHOT")) {
        m_wallhavenLoading = false;
        emit wallhavenChanged();
        return;
    }

    m_wallhavenLoading = true;
    emit wallhavenChanged();

    QNetworkRequest req(wallhavenSearchUrl(filters, page, m_wallhavenSeed));
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Omagami/0.1"));
    req.setTransferTimeout(20000);
    m_wallhavenReply = m_network.get(req);
    connect(m_wallhavenReply, &QNetworkReply::finished, this, [this, page] {
        auto *reply = m_wallhavenReply.data();
        m_wallhavenReply.clear();
        m_wallhavenLoading = false;
        if (!reply) {
            emit wallhavenChanged();
            return;
        }
        reply->deleteLater();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status == 429) {
            m_wallhavenError = tr("Wallhaven is limiting requests. Wait a minute and try again.");
            emit wallhavenChanged();
            return;
        }
        if (reply->error() != QNetworkReply::NoError) {
            m_wallhavenError = tr("Couldn't reach wallhaven.cc. Check your connection and try again.");
            emit wallhavenChanged();
            return;
        }
        const QByteArray payload = reply->read(maxSearchBytes + 1);
        if (payload.isEmpty() || payload.size() > maxSearchBytes) {
            m_wallhavenError = tr("Wallhaven sent back something unexpected. Try again in a moment.");
            emit wallhavenChanged();
            return;
        }
        QSet<QString> have;
        for (const auto &v : m_wallhavenLibrary)
            have.insert(v.toMap().value("id").toString());
        const QVariantMap parsed = parseWallhavenSearchJson(payload, have);
        const QVariantList items = parsed.value("items").toList();
        if (page == 1) {
            m_wallhavenResults.clear();
            m_wallhavenById.clear();
        }
        for (const auto &v : items) {
            const auto m = v.toMap();
            const QString id = m.value("id").toString();
            if (m_wallhavenById.contains(id))
                continue; // a later page can repeat one as rankings shift
            m_wallhavenById.insert(id, m);
            m_wallhavenResults << m;
        }
        m_wallhavenPage = parsed.value("page").toInt();
        m_wallhavenLastPage = parsed.value("lastPage").toInt();
        m_wallhavenTotal = parsed.value("total").toInt();
        if (!parsed.value("seed").toString().isEmpty())
            m_wallhavenSeed = parsed.value("seed").toString();
        emit wallhavenChanged();
    });
}

void Backend::downloadWallhaven(const QString &id, bool apply) {
    if (!isWallhavenId(id) || m_wallhavenDownloading.contains(id))
        return;
    for (const auto &v : m_wallhavenLibrary) {
        const auto m = v.toMap();
        if (m.value("id").toString() == id) {
            if (apply)
                setBackground(m.value("path").toString());
            return;
        }
    }
    const QVariantMap item = m_wallhavenById.value(id);
    const QString source = item.value("path").toString();
    if (!isWallhavenFullUrl(source, id)) {
        setError(tr("That wallpaper isn't in the results any more. Search again to find it."));
        return;
    }
    if (item.value("fileSize").toLongLong() > maxImageBytes) {
        setError(tr("That wallpaper is too large to download here. Pick a smaller one, or set a resolution filter."));
        return;
    }
    const QString directory = wallhavenDirectory();
    if (directory.isEmpty() || !QDir().mkpath(directory)) {
        setError(tr("Couldn't create a wallpaper folder for this theme. Check that the theme folder is writable."));
        return;
    }
    setError({});
    const QString target = directory + "/wallhaven-" + id + '.' + QFileInfo(source).suffix();

    m_wallhavenDownloading.insert(id);
    emit wallhavenLibraryChanged();
    if (m_isolatedTest) {
        m_wallhavenDownloading.remove(id);
        emit wallhavenLibraryChanged();
        return;
    }

    QNetworkRequest req{QUrl(source)};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("Omagami/0.1"));
    req.setTransferTimeout(120000);
    auto *reply = m_network.get(req);
    m_wallhavenDownloads.insert(id, reply);
    m_wallhavenProgress.insert(id, -1.0);
    emit wallhavenProgressChanged();
    connect(reply, &QNetworkReply::downloadProgress, this, [this, reply, id](qint64 received, qint64 total) {
        if (received > maxImageBytes || total > maxImageBytes) {
            reply->abort();
            return;
        }
        m_wallhavenProgress.insert(id, total > 0 ? double(received) / double(total) : -1.0);
        emit wallhavenProgressChanged();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, id, target, apply] {
        reply->deleteLater();
        m_wallhavenDownloading.remove(id);
        m_wallhavenDownloads.remove(id);
        m_wallhavenProgress.remove(id);
        emit wallhavenProgressChanged();
        if (m_wallhavenCancelled.remove(id)) {
            emit wallhavenLibraryChanged();
            return;
        }
        const QByteArray body = reply->error() == QNetworkReply::NoError ? reply->read(maxImageBytes + 1) : QByteArray{};
        if (body.isEmpty() || body.size() > maxImageBytes || !isWallhavenImage(body.left(8))) {
            emit wallhavenLibraryChanged();
            setError(tr("Couldn't download that wallpaper from wallhaven.cc. Check your connection and try again."));
            return;
        }
        QSaveFile out(target);
        if (!out.open(QIODevice::WriteOnly) || out.write(body) != body.size() || !out.commit()) {
            emit wallhavenLibraryChanged();
            setError(tr("Couldn't save the wallpaper to the theme folder. Check there's free disk space and try again."));
            return;
        }
        refreshWallhavenLibrary();
        refreshThemes();
        if (apply)
            setBackground(target);
    });
}

void Backend::cancelWallhavenDownload(const QString &id) {
    const QPointer<QNetworkReply> reply = m_wallhavenDownloads.value(id);
    if (!reply)
        return;
    m_wallhavenCancelled.insert(id);
    reply->abort();
}

void Backend::cancelWallhavenSearch() {
    if (!m_wallhavenReply)
        return;
    auto *reply = m_wallhavenReply.data();
    m_wallhavenReply.clear();
    reply->disconnect(this);
    reply->abort();
    reply->deleteLater();
    m_wallhavenLoading = false;
    emit wallhavenChanged();
}

void Backend::deleteWallhaven(const QString &path) {
    const QString directory = wallhavenDirectory();
    const QFileInfo info(path);
    const QString parent = QFileInfo(directory).canonicalFilePath();
    if (directory.isEmpty() || parent.isEmpty() || info.isSymLink() || !info.isFile()
        || QFileInfo(info.absolutePath()).canonicalFilePath() != parent
        || !libraryFileRx().match(info.fileName()).hasMatch()) {
        setError(tr("Only wallpapers downloaded from wallhaven.cc can be deleted here. Remove other files in your file manager."));
        return;
    }
    const bool wasActive = !m_currentBackground.isEmpty() && info.canonicalFilePath() == m_currentBackground;
    if (!QFile::remove(info.absoluteFilePath())) {
        setError(tr("Couldn't delete that wallpaper. Check you have permission to change the theme folder."));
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
