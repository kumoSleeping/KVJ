#include "Poster.h"

#include "Decoder.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QQuickTextureFactory>
#include <QRunnable>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrl>

#include <algorithm>
#include <cmath>

namespace {

QThreadPool *pool()
{
    static QThreadPool *shared = [] {
        auto *p = new QThreadPool;
        p->setMaxThreadCount(2);
        return p;
    }();
    return shared;
}

QString cacheDir()
{
    static const QString dir = [] {
        const QString d = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/posters");
        QDir().mkpath(d);
        return d;
    }();
    return dir;
}

// How much a frame holds: its mean brightness and how much it varies (0–255).
struct Look
{
    double mean = 0;
    double spread = 0;
};

Look lookAt(const QImage &frame)
{
    const QImage small = frame.scaled(64, 36, Qt::IgnoreAspectRatio, Qt::FastTransformation)
                             .convertToFormat(QImage::Format_RGB32);
    double sum = 0, squares = 0;
    int n = 0;
    for (int y = 0; y < small.height(); ++y) {
        const auto *row = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const double l = 0.299 * qRed(row[x]) + 0.587 * qGreen(row[x]) + 0.114 * qBlue(row[x]);
            sum += l;
            squares += l * l;
            ++n;
        }
    }
    Look look;
    if (n) {
        look.mean = sum / n;
        look.spread = std::sqrt(std::max(0.0, squares / n - look.mean * look.mean));
    }
    return look;
}

QImage makePoster(const QString &path)
{
    auto decoder = createDecoder();
    if (!decoder)
        return {};
    DecodeOptions options;
    options.maxHeight = 360;
    QString error;
    if (!decoder->open(path, options, &error))
        return {};
    const double duration = decoder->duration();
    // Spread over the video, its middle first; the ends last (often black).
    static const double at[] = {0.35, 0.5, 0.2, 0.65, 0.8, 0.1, 0.92, 0.03};
    QImage best;
    double bestScore = -1;
    QImage brightest;
    double brightestMean = -1;
    for (double share : at) {
        const double t = duration > 0 ? share * duration : 0;
        if (duration > 0)
            decoder->seek(t);
        VideoFrame frame;
        if (!decoder->next(&frame, t - 0.001) || frame.image.isNull())
            continue;
        const Look look = lookAt(frame.image);
        if (look.mean > brightestMean) {
            brightestMean = look.mean;
            brightest = frame.image;
        }
        // Not black and not flat: kept at once.
        const bool full = look.mean > 28 && look.spread > 18;
        const double score = look.spread + std::min(look.mean, 128.0) * 0.25;
        if (full && score > bestScore) {
            bestScore = score;
            best = frame.image;
            if (look.spread > 40)
                break;
        }
        if (duration <= 0)
            break;
    }
    return best.isNull() ? brightest : best;
}

class PosterResponse : public QQuickImageResponse, public QRunnable
{
public:
    PosterResponse(const QString &id, const QSize &size)
        : m_id(id)
        , m_size(size)
    {
        setAutoDelete(false);
    }
    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }
    void run() override
    {
        // The id is the file's URL, escaped once more by the caller.
        const QString url = m_id.startsWith(QLatin1String("file:")) ? m_id : QUrl::fromPercentEncoding(m_id.toUtf8());
        const QString path = QUrl(url).toLocalFile();
        const QFileInfo info(path);
        if (info.exists()) {
            const QByteArray key = QCryptographicHash::hash(
                (path + QLatin1Char('|') + QString::number(info.size()) + QLatin1Char('|')
                 + QString::number(info.lastModified().toMSecsSinceEpoch()))
                    .toUtf8(),
                QCryptographicHash::Sha1);
            const QString file = cacheDir() + QLatin1Char('/') + QString::fromLatin1(key.toHex()) + QStringLiteral(".jpg");
            if (!m_image.load(file)) {
                m_image = makePoster(path);
                if (!m_image.isNull())
                    m_image.save(file, "JPG", 85);
            }
            if (!m_image.isNull() && m_size.isValid() && !m_size.isEmpty())
                m_image = m_image.scaled(m_size, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
        }
        emit finished();
    }

private:
    QString m_id;
    QSize m_size;
    QImage m_image;
};

} // namespace

PosterProvider::PosterProvider() = default;

QQuickImageResponse *PosterProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new PosterResponse(id, requestedSize);
    pool()->start(response);
    return response;
}
