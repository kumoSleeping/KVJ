#include "Engine.h"

#include "Awake.h"
#include "Ending.h"
#include "SystemSound.h"
#include "WaveStrip.h"
#include "kvj.h"

#include <QClipboard>
#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QJsonArray>
#include <QLockFile>
#include <QMimeData>
#include <QJsonDocument>
#include <QPointer>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QThreadPool>

#include <algorithm>
#include <utility>

namespace {

// One JSON round trip through the C ABI: {"ok": …} or {"error": "…"}.
QJsonObject roundTrip(KvjEngine *engine, const QJsonObject &request)
{
    const QByteArray text = QJsonDocument(request).toJson(QJsonDocument::Compact);
    char *reply = kvj_call(engine, text.constData());
    if (!reply)
        return {{"error", QStringLiteral("引擎没有回应")}};
    const QJsonObject result = QJsonDocument::fromJson(QByteArray(reply)).object();
    kvj_string_free(reply);
    return result;
}

} // namespace

Engine::Engine(QObject *parent)
    : QObject(parent)
{
    m_edits.setMaxThreadCount(1);
    m_dataDir = defaultDataDir();
    QDir().mkpath(m_dataDir);
    m_lock = std::make_unique<QLockFile>(QDir(m_dataDir).filePath(QStringLiteral("kvj.lock")));
    const bool alone = m_lock->tryLock(0);
    // Logs older than two weeks go.
    const QDir logs(QDir(m_dataDir).filePath(QStringLiteral("logs")));
    const QStringList old = logs.entryList({QStringLiteral("kvj-*.log")}, QDir::Files, QDir::Name | QDir::Reversed);
    for (int i = 14; i < old.size(); ++i)
        QFile::remove(logs.filePath(old.at(i)));
    // 详细日志 files are large: a week of them.
    const QStringList detailed = logs.entryList({QStringLiteral("detail-*.log")}, QDir::Files, QDir::Name | QDir::Reversed);
    for (int i = 7; i < detailed.size(); ++i)
        QFile::remove(logs.filePath(detailed.at(i)));
    // Sound symphonia cannot read (AC-3, PCM as FFmpeg writes it in MP4, …)
    // is read by the system's decoders into WAVs kept here.
    useSystemSound(QDir(m_dataDir).filePath(QStringLiteral("cache/sound")));
    m_engine = kvj_engine_new(QDir::toNativeSeparators(m_dataDir).toUtf8().constData(), &Engine::onEvent, this);
    if (m_engine)
        m_version = roundTrip(m_engine, {{"cmd", "version"}}).value("ok").toString();
    QCoreApplication::setApplicationVersion(m_version);

    call({{"cmd", "document"}}, [this](const QJsonValue &ok) {
        m_document = ok.toObject().toVariantMap();
        emit documentChanged();
    }, false);
    // Entries saved as silent whose sound the system reads (since this build)
    // are heard again, out of the way of the window.
    ask({{"cmd", "rehear"}}, [this](const QJsonObject &reply) {
        const QVariantMap document = reply.value("ok").toObject().toVariantMap();
        if (document.isEmpty() || document.value("revision").toLongLong() <= m_document.value("revision").toLongLong())
            return;
        m_document = document;
        emit documentChanged();
    });
    refreshDevices();

    m_poll.setInterval(250);
    connect(&m_poll, &QTimer::timeout, this, &Engine::poll);
    // Moving an entry to another track changes what counts as alike.
    connect(this, &Engine::documentChanged, this, &Engine::fetchAlike);
    m_poll.start();
    m_updatePoll.setInterval(250);
    connect(&m_updatePoll, &QTimer::timeout, this, &Engine::pollUpdate);
    // The rows asking at once (a folder opened) are asked about together.
    m_analysedSoon.setSingleShot(true);
    m_analysedSoon.setInterval(30);
    connect(&m_analysedSoon, &QTimer::timeout, this, &Engine::askAnalysed);
    // A video placed and indexed, or taken off: what is analysed is asked anew.
    connect(this, &Engine::documentChanged, this, [this] {
        m_analysed.clear();
        ++m_analysedRevision;
        emit analysedChanged();
    });
    if (!alone)
        setError(QStringLiteral("另一个 SyncVJ Player 正在使用同一份 Set 数据：请只开一个，两个会互相覆盖改动"));
}

void Engine::writeLog(const QStringList &lines)
{
    append(QStringLiteral("kvj"), lines);
    if (s_detail)
        append(QStringLiteral("detail"), lines);
}

void Engine::append(const QString &kind, const QStringList &lines)
{
    if (lines.isEmpty())
        return;
    const QDir dir(QDir(defaultDataDir()).filePath(QStringLiteral("logs")));
    if (!dir.exists() && !QDir().mkpath(dir.path()))
        return;
    const QDateTime now = QDateTime::currentDateTime();
    QFile file(dir.filePath(QStringLiteral("%1-%2.log").arg(kind, now.toString(QStringLiteral("yyyy-MM-dd")))));
    if (!file.open(QIODevice::Append | QIODevice::Text))
        return;
    const QString at = now.toString(QStringLiteral("HH:mm:ss.zzz "));
    for (const QString &line : lines)
        file.write((at + line + QLatin1Char('\n')).toUtf8());
}

void Engine::setDetailLog(bool on)
{
    if (s_detail == on)
        return;
    // The mark goes into the detail file on both sides of it.
    if (!on)
        writeLog({QStringLiteral("[info] 详细日志已关闭")});
    s_detail = on;
    if (on)
        writeLog({QStringLiteral("[info] 详细日志已开启")});
    call({{"cmd", "detail_log"}, {"on", on}}, [](const QJsonValue &) {}, false);
    emit detailLogChanged();
}

// What each entry shares, from the engine's scan, with the other's title.
void Engine::fetchAlike()
{
    call({{"cmd", "alike"}}, [this](const QJsonValue &ok) {
        QHash<QString, QString> titles;
        for (const QVariant &set : m_document.value("sets").toList())
            for (const QVariant &e : set.toMap().value("entries").toList())
                titles.insert(e.toMap().value("id").toString(), e.toMap().value("title").toString());
        const auto clock = [](double s) {
            const int t = int(std::max(0.0, s));
            return QStringLiteral("%1:%2").arg(t / 60).arg(t % 60, 2, 10, QLatin1Char('0'));
        };
        QVariantMap alike;
        for (const QJsonValue &v : ok.toArray()) {
            const QJsonObject s = v.toObject();
            const QString id = s.value("entry").toString();
            const QString line = QStringLiteral("和「%1」有一段声音相同（这里 %2 起，那里 %3 起）")
                                     .arg(titles.value(s.value("other").toString()),
                                          clock(s.value("at").toDouble()), clock(s.value("other_at").toDouble()));
            const QString before = alike.value(id).toString();
            alike.insert(id, before.isEmpty() ? line : before + QLatin1Char('\n') + line);
        }
        if (alike != m_alike) {
            m_alike = alike;
            emit alikeChanged();
        }
    }, true);
}

void Engine::detail(const QString &line)
{
    if (s_detail)
        append(QStringLiteral("detail"), {QStringLiteral("[detail] ") + line});
}

Engine::~Engine()
{
    m_poll.stop();
    // Background commands hold the raw engine pointer; let them finish first.
    QThreadPool::globalInstance()->waitForDone();
    m_edits.waitForDone();
    // Joins the worker: no event can reach this object afterwards.
    kvj_engine_free(m_engine);
    m_engine = nullptr;
}

QString Engine::defaultDataDir()
{
    const QString dir = qEnvironmentVariable("KVJ_DATA_DIR");
    return dir.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) : dir;
}

bool Engine::isFolder(const QUrl &url)
{
    return url.isLocalFile() && QFileInfo(url.toLocalFile()).isDir();
}

QList<QUrl> Engine::mediaIn(const QList<QUrl> &folders)
{
    static const QStringList kinds{
        QStringLiteral("*.mp4"), QStringLiteral("*.m4v"), QStringLiteral("*.mkv"), QStringLiteral("*.mov"),
        QStringLiteral("*.webm"), QStringLiteral("*.png"), QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"),
        QStringLiteral("*.gif"), QStringLiteral("*.webp"), QStringLiteral("*.svg"), QStringLiteral("*.bmp")};
    QList<QUrl> out;
    for (const QUrl &folder : folders) {
        if (!folder.isLocalFile())
            continue;
        QStringList found;
        QDirIterator it(folder.toLocalFile(), kinds, QDir::Files | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
        while (it.hasNext() && found.size() < 2000)
            found.append(it.next());
        std::sort(found.begin(), found.end());
        for (const QString &path : std::as_const(found)) {
            const QUrl url = QUrl::fromLocalFile(path);
            if (!out.contains(url))
                out.append(url);
        }
    }
    return out;
}

QList<QUrl> Engine::pastedImages()
{
    QList<QUrl> out;
    const QMimeData *mime = QGuiApplication::clipboard()->mimeData();
    if (!mime)
        return out;
    static const QRegularExpression picture(QStringLiteral("\\.(png|jpe?g|gif|webp|svg|bmp)$"),
                                            QRegularExpression::CaseInsensitiveOption);
    if (mime->hasUrls()) {
        for (const QUrl &url : mime->urls())
            if (url.isLocalFile() && picture.match(url.toLocalFile()).hasMatch())
                out << url;
        // Files copied that are no pictures: nothing (not their icon).
        if (!out.isEmpty() || std::any_of(mime->urls().cbegin(), mime->urls().cend(), [](const QUrl &u) { return u.isLocalFile(); }))
            return out;
    }
    if (!mime->hasImage())
        return out;
    const QImage image = qvariant_cast<QImage>(mime->imageData());
    if (image.isNull())
        return out;
    QDir dir(defaultDataDir() + QStringLiteral("/pasted"));
    if (!dir.mkpath(QStringLiteral(".")))
        return out;
    const QString path = dir.filePath(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")) + QStringLiteral(".png"));
    if (image.save(path, "PNG"))
        out << QUrl::fromLocalFile(path);
    else
        note(QStringLiteral("粘贴的图片没能存下：") + path);
    return out;
}

void Engine::note(const QString &line)
{
    qInfo().noquote() << line;
    const QStringList lines{QStringLiteral("[info] ") + line};
    append(QStringLiteral("kvj"), lines);
    if (s_detail)
        append(QStringLiteral("detail"), lines);
}

double Engine::clockMs()
{
    return kvj_clock_ms();
}

void Engine::onEvent(void *user, const char *json)
{
    auto *self = static_cast<Engine *>(user);
    const QByteArray data(json);
    QMetaObject::invokeMethod(self, [self, data] {
        self->applyPresented(QJsonDocument::fromJson(data).object());
    }, Qt::QueuedConnection);
}

void Engine::call(const QJsonObject &request, Done done, bool background, std::function<void()> finally,
                  QThreadPool *pool)
{
    if (!m_engine)
        return;
    if (!background) {
        const QJsonObject reply = roundTrip(m_engine, request);
        if (reply.contains("error"))
            setError(reply.value("error").toString());
        else if (done)
            done(reply.value("ok"));
        if (finally)
            finally();
        return;
    }
    ++m_busy;
    emit busyChanged();
    QPointer<Engine> guard(this);
    KvjEngine *engine = m_engine;
    (pool ? pool : QThreadPool::globalInstance())->start([guard, engine, request, done, finally] {
        const QJsonObject reply = roundTrip(engine, request);
        QMetaObject::invokeMethod(guard, [guard, reply, done, finally] {
            if (!guard)
                return;
            --guard->m_busy;
            emit guard->busyChanged();
            if (reply.contains("error"))
                guard->setError(reply.value("error").toString());
            else if (done)
                done(reply.value("ok"));
            if (finally)
                finally();
        }, Qt::QueuedConnection);
    });
}

void Engine::ask(const QJsonObject &request, std::function<void(const QJsonObject &reply)> done)
{
    if (!m_engine)
        return;
    QPointer<Engine> guard(this);
    KvjEngine *engine = m_engine;
    QThreadPool::globalInstance()->start([guard, engine, request, done] {
        const QJsonObject reply = roundTrip(engine, request);
        QMetaObject::invokeMethod(guard, [guard, reply, done] {
            if (guard)
                done(reply);
        }, Qt::QueuedConnection);
    });
}

void Engine::analyse(const QList<QUrl> &urls)
{
    QStringList roots;
    for (const QUrl &url : urls) {
        if (url.isLocalFile())
            roots.append(url.toLocalFile());
    }
    if (roots.isEmpty() || !m_engine)
        return;
    // Folders are searched here, as the library lists them: a file's name
    // reaches the engine as it does when the file is placed (on the Mac a
    // name may be stored decomposed, and the caches go by the name).
    QPointer<Engine> guard(this);
    KvjEngine *engine = m_engine;
    QThreadPool::globalInstance()->start([guard, engine, roots] {
        static const QStringList videos{QStringLiteral("*.mp4"), QStringLiteral("*.m4v"), QStringLiteral("*.mkv"),
                                        QStringLiteral("*.mov"), QStringLiteral("*.webm")};
        QJsonArray paths;
        for (const QString &root : roots) {
            const QFileInfo info(root);
            if (!info.isDir()) {
                paths.append(QDir::toNativeSeparators(info.absoluteFilePath()));
                continue;
            }
            QStringList found;
            QDirIterator it(root, videos, QDir::Files | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
            while (it.hasNext() && found.size() < 5000)
                found.append(it.next());
            std::sort(found.begin(), found.end());
            for (const QString &path : std::as_const(found))
                paths.append(QDir::toNativeSeparators(path));
        }
        if (paths.isEmpty())
            return;
        const QJsonObject reply = roundTrip(engine, {{"cmd", "analyse"}, {"paths", paths}});
        QMetaObject::invokeMethod(guard, [guard, reply] {
            if (!guard)
                return;
            if (reply.contains("error"))
                guard->setError(reply.value("error").toString());
            guard->poll();
        }, Qt::QueuedConnection);
    });
}

void Engine::stopAnalysis()
{
    call({{"cmd", "analysis_stop"}}, [this](const QJsonValue &) { poll(); }, false);
}

void Engine::dropAnalysis(const QList<QUrl> &urls)
{
    QJsonArray paths;
    for (const QUrl &url : urls) {
        if (url.isLocalFile())
            paths.append(QDir::toNativeSeparators(url.toLocalFile()));
    }
    if (!paths.isEmpty())
        call({{"cmd", "analysis_drop"}, {"paths", paths}}, [this](const QJsonValue &) { poll(); }, false);
}

bool Engine::isAnalysed(const QUrl &url)
{
    if (!url.isLocalFile())
        return false;
    const QString path = QDir::toNativeSeparators(url.toLocalFile());
    const auto known = m_analysed.constFind(path);
    if (known != m_analysed.constEnd())
        return known.value();
    if (!m_analysedAsking.contains(path) && !m_analysedAsk.contains(path)) {
        m_analysedAsk.append(path);
        m_analysedSoon.start();
    }
    return false;
}

void Engine::askAnalysed()
{
    if (m_analysedAsk.isEmpty())
        return;
    const QStringList paths = std::exchange(m_analysedAsk, {});
    QJsonArray list;
    for (const QString &path : paths) {
        list.append(path);
        m_analysedAsking.insert(path);
    }
    const qint64 generation = m_analysisRevision;
    ask({{"cmd", "analysed"}, {"paths", list}}, [this, paths, generation](const QJsonObject &reply) {
        for (const QString &path : paths)
            m_analysedAsking.remove(path);
        // Asked before a file was done: what it says may be old; asked again.
        if (generation != m_analysisRevision) {
            for (const QString &path : paths) {
                if (!m_analysed.contains(path) && !m_analysedAsk.contains(path))
                    m_analysedAsk.append(path);
            }
            m_analysedSoon.start();
            return;
        }
        const QJsonArray answers = reply.value("ok").toArray();
        bool changed = false;
        for (int i = 0; i < paths.size(); ++i) {
            const bool done = i < answers.size() && answers.at(i).toBool();
            m_analysed.insert(paths.at(i), done);
            changed = changed || done;
        }
        if (changed) {
            ++m_analysedRevision;
            emit analysedChanged();
        }
    });
}

void Engine::checkUpdate(bool quiet)
{
    if (m_checkingUpdate)
        return;
    m_checkingUpdate = true;
    if (!quiet)
        m_updateError.clear();
    emit updateChanged();
    ask({{"cmd", "update_check"}}, [this, quiet](const QJsonObject &reply) {
        m_checkingUpdate = false;
        if (reply.contains("error")) {
            if (!quiet)
                m_updateError = reply.value("error").toString();
        } else {
            m_update = reply.value("ok").toObject().toVariantMap();
            m_updateError.clear();
        }
        emit updateChanged();
    });
}

void Engine::downloadUpdate()
{
    ask({{"cmd", "update_download"}}, [this](const QJsonObject &reply) {
        if (reply.contains("error")) {
            const QString error = reply.value("error").toString();
            writeLog({QStringLiteral("[error] 更新：") + error});
            m_updateJob = {{"phase", "failed"}, {"error", error}};
            emit updateJobChanged();
            return;
        }
        pollUpdate();
        m_updatePoll.start();
    });
}

void Engine::cancelUpdate()
{
    ask({{"cmd", "update_cancel"}}, [this](const QJsonObject &) { pollUpdate(); });
}

void Engine::pollUpdate()
{
    call({{"cmd", "update_status"}}, [this](const QJsonValue &ok) {
        QVariantMap job = ok.toObject().toVariantMap();
        const QStringList lines = job.take("lines").toStringList();
        if (!lines.isEmpty())
            writeLog(lines);
        const QString phase = job.value("phase").toString();
        if (phase != "downloading" && phase != "verifying" && phase != "unpacking")
            m_updatePoll.stop();
        if (job != m_updateJob) {
            m_updateJob = job;
            emit updateJobChanged();
        }
    }, false);
}

void Engine::installUpdate()
{
    ask({{"cmd", "update_install"}}, [this](const QJsonObject &reply) {
        pollUpdate();
        if (reply.contains("error")) {
            // Nothing changed on disk; KVJ goes on as it was.
            m_updateJob.insert("error", reply.value("error").toString());
            emit updateJobChanged();
            return;
        }
        // The updater waits for this process to end before it touches anything.
        m_updateQuit = true;
        QCoreApplication::quit();
    });
}

bool Engine::quitUnasked() const
{
    return m_updateQuit || sessionEnding();
}

void Engine::settleUpdate()
{
    ask({{"cmd", "update_settle"}}, [this](const QJsonObject &reply) {
        const QString notice = reply.value("ok").toObject().value("notice").toString();
        if (notice.isEmpty())
            return;
        m_updateNotice = notice;
        emit updateJobChanged();
    });
}

void Engine::dismissUpdateNotice()
{
    if (m_updateNotice.isEmpty())
        return;
    m_updateNotice.clear();
    emit updateJobChanged();
}

void Engine::prepareReport(const QString &note)
{
    ask({{"cmd", "report_prepare"}, {"note", note}}, [this](const QJsonObject &reply) {
        if (reply.contains("error"))
            emit reportFailed(reply.value("error").toString());
        else
            emit reportReady(reply.value("ok").toObject().toVariantMap());
    });
}

void Engine::submitReport(const QString &id)
{
    ask({{"cmd", "report_submit"}, {"id", id}}, [this](const QJsonObject &reply) {
        if (reply.contains("error"))
            emit reportFailed(reply.value("error").toString());
        else
            emit reportSent(reply.value("ok").toObject().value("id").toString());
    });
}

void Engine::setKeepAwake(bool on)
{
    if (m_keepAwake == on)
        return;
    m_keepAwake = on;
    stayAwake(on);
    emit keepAwakeChanged();
}

void Engine::setError(const QString &error)
{
    if (m_error == error)
        return;
    if (!error.isEmpty())
        writeLog({QStringLiteral("[error] ") + error});
    m_error = error;
    emit errorChanged();
}

void Engine::clearError()
{
    setError({});
}

void Engine::refreshDevices()
{
    call({{"cmd", "devices"}}, [this](const QJsonValue &ok) {
        m_devices = ok.toArray().toVariantList();
        emit devicesChanged();
    }, true);
}

void Engine::edit(const QJsonObject &edit)
{
    const QJsonObject request{
        {"cmd", "edit"},
        {"revision", m_document.value("revision").toLongLong()},
        {"edit", edit},
    };
    call(request, [this](const QJsonValue &ok) {
        m_document = ok.toObject().toVariantMap();
        emit documentChanged();
    }, false);
}

void Engine::createSet(const QString &name)
{
    edit({{"kind", "create"}, {"name", name}});
}

void Engine::deleteSet(const QString &setId)
{
    edit({{"kind", "delete"}, {"set_id", setId}});
}

void Engine::moveEntry(const QString &setId, const QString &entryId, const QString &beforeId)
{
    edit({{"kind", "move"}, {"set_id", setId}, {"entry_id", entryId},
          {"before_id", beforeId.isEmpty() ? QJsonValue() : QJsonValue(beforeId)}});
}

void Engine::removeEntry(const QString &setId, const QString &entryId)
{
    edit({{"kind", "remove"}, {"set_id", setId}, {"entry_id", entryId}});
}

void Engine::enableEntries(const QString &setId, const QStringList &entryIds, bool on)
{
    if (entryIds.isEmpty())
        return;
    const QJsonObject request{
        {"cmd", "enable"},
        {"set_id", setId},
        {"entry_ids", QJsonArray::fromStringList(entryIds)},
        {"on", on},
    };
    call(request, [this](const QJsonValue &ok) {
        // An edit made meanwhile (on the GUI thread) is never undone by an
        // older document.
        const QVariantMap document = ok.toObject().toVariantMap();
        if (document.value("revision").toLongLong() < m_document.value("revision").toLongLong())
            return;
        m_document = document;
        emit documentChanged();
    }, true, {}, &m_edits);
}

void Engine::mergeSets()
{
    edit({{"kind", "merge"}});
}

void Engine::setTrack(const QString &setId, const QStringList &entryIds, int track)
{
    if (entryIds.isEmpty())
        return;
    edit({{"kind", "track"}, {"set_id", setId}, {"entry_ids", QJsonArray::fromStringList(entryIds)}, {"track", track}});
}

void Engine::placeEntries(const QString &setId, const QStringList &entryIds, int track)
{
    if (entryIds.isEmpty())
        return;
    edit({{"kind", "place"}, {"set_id", setId}, {"entry_ids", QJsonArray::fromStringList(entryIds)}, {"track", track}});
}

void Engine::importUrls(const QString &setId, const QList<QUrl> &urls, int track, bool placed)
{
    QJsonArray paths;
    for (const QUrl &url : urls) {
        if (url.isLocalFile())
            paths.append(QDir::toNativeSeparators(url.toLocalFile()));
    }
    if (paths.isEmpty())
        return;
    const QJsonObject request{
        {"cmd", "import"},
        {"set_id", setId},
        {"revision", m_document.value("revision").toLongLong()},
        {"paths", paths},
        {"track", track},
        {"placed", placed},
    };
    clearError();
    m_importing = true;
    emit importingChanged();
    call(request, [this](const QJsonValue &ok) {
        m_document = ok.toObject().toVariantMap();
        emit documentChanged();
    }, true, [this] {
        m_importing = false;
        emit importingChanged();
    });
}

void Engine::start(const QString &setId, const QString &device, int channelStart, bool room, int track)
{
    clearError();
    const QJsonObject request{
        {"cmd", "start"},
        {"set_id", setId},
        {"device", device.isEmpty() ? QStringLiteral("auto") : device},
        {"channel_start", channelStart},
        {"room", room},
        {"track", track},
    };
    call(request, [this](const QJsonValue &ok) {
        m_view = ok.toObject().toVariantMap();
        m_session = m_view.value("session").toString();
        m_logs.clear();
        m_logCursor = 0;
        emit viewChanged();
        emit logsChanged();
        // Starting removes entries whose file is gone from the Set.
        call({{"cmd", "document"}}, [this](const QJsonValue &ok) {
            const QVariantMap document = ok.toObject().toVariantMap();
            if (document != m_document) {
                m_document = document;
                emit documentChanged();
            }
        }, false);
    }, true);
}

// Off the window's thread: the engine may be busy opening an input or a tap
// just then, and the picture must not wait for it.
void Engine::stop()
{
    call({{"cmd", "stop"}}, [this](const QJsonValue &ok) {
        m_view = ok.toObject().toVariantMap();
        emit viewChanged();
    }, true);
}

void Engine::followTrack(int track)
{
    call({{"cmd", "follow_track"}, {"track", track}}, [this](const QJsonValue &ok) {
        // The match first: following lets go of the old track's picture
        // while that track is still the one followed.
        applyPresented(ok.toObject());
        m_view = ok.toObject().toVariantMap();
        emit viewChanged();
    }, false);
}

void Engine::applyPresented(const QJsonObject &view)
{
    const QVariantMap matched = view.value("matched").toObject().toVariantMap();
    if (matched != m_matched) {
        m_matched = matched;
        emit matchedChanged();
    }
}

void Engine::poll()
{
    const QJsonObject request{{"cmd", "status"}, {"after_log_id", m_logCursor}};
    call(request, [this](const QJsonValue &ok) {
        const QJsonObject status = ok.toObject();
        const QJsonArray logs = status.value("logs").toArray();
        if (!logs.isEmpty()) {
            // 详细日志's lines go to its file only, between the usual ones.
            QStringList lines, all;
            for (const QJsonValue &entry : logs) {
                const QJsonObject log = entry.toObject();
                const QString message = log.value("message").toString();
                const QString level = log.value("level").toString();
                const QString line = QStringLiteral("[%1] %2").arg(level, message);
                m_logCursor = log.value("id").toInteger();
                all.append(line);
                if (level == QLatin1String("detail"))
                    continue;
                m_logs.append(message);
                lines.append(line);
            }
            append(QStringLiteral("kvj"), lines);
            if (s_detail)
                append(QStringLiteral("detail"), all);
            while (m_logs.size() > 200)
                m_logs.removeFirst();
            emit logsChanged();
        }
        const qint64 alikeRevision = status.value("alike_revision").toInteger();
        if (alikeRevision != m_alikeRevision) {
            m_alikeRevision = alikeRevision;
            fetchAlike();
        }
        QVariantMap analysis = status.value("analysis").toObject().toVariantMap();
        // The file under way as the library's rows name it.
        const QString current = analysis.value("current").toString();
        analysis.insert("currentUrl", current.isEmpty() ? QString()
                                      : QUrl::fromLocalFile(QDir::fromNativeSeparators(current)).toString());
        const qint64 analysisRevision = analysis.value("revision").toLongLong();
        // What the engine analyses, the timeline's waveforms and tempi wait for.
        QSet<QString> held;
        for (const QVariant &file : analysis.value("files").toList())
            held.insert(file.toMap().value("path").toString());
        for (const QVariant &path : analysis.value("queued").toList())
            held.insert(path.toString());
        WaveCache::instance()->hold(held);
        if (analysis != m_analysis) {
            m_analysis = analysis;
            emit analysisChanged();
        }
        // A file done: ask anew about what is shown (it is asked about as
        // the rows read it again).
        if (analysisRevision != m_analysisRevision) {
            const bool first = m_analysisRevision < 0;
            m_analysisRevision = analysisRevision;
            if (!first) {
                m_analysed.clear();
                ++m_analysedRevision;
                emit analysedChanged();
            }
        }
        QVariantMap view = status.toVariantMap();
        view.remove("logs");
        view.remove("alike_revision");
        view.remove("analysis");
        // The clock always moves; nothing else changed means nothing to redraw.
        view.remove("clock_ms");
        if (view != m_view) {
            m_view = view;
            emit viewChanged();
        }
        // Stopped or failed: nothing is presented any more.
        const QString phase = view.value("phase").toString();
        if ((phase == "stopped" || phase == "failed") && !m_matched.isEmpty()) {
            m_matched.clear();
            emit matchedChanged();
        }
        if (phase == "failed")
            setError(view.value("error").toString());
    }, false);
}
