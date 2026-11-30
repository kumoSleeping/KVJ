#pragma once

// A video's poster for 素材 (AddPop): image://poster/<file URL>. A few frames
// spread over the video are looked at and the one with the most in it is
// kept: not black, not one flat colour (a VJ video often opens and closes on
// black); if every one is dark, the brightest. Made on two low-priority
// threads, small, and kept on disk by the file's name, size and time, so a
// video is looked at once.

#include <QQuickAsyncImageProvider>

class PosterProvider : public QQuickAsyncImageProvider
{
public:
    PosterProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;
};
