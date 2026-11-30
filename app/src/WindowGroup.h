#pragma once

// The operator's three windows as one: the picture's window, the side (the
// rails of reactions and effects) at its right and the timeline under both.
// They move together and are only sized. Where the system allows it (macOS)
// the other two are the picture window's children, so they go with it as it
// is dragged; the picture window keeps the picture's shape; its own buttons
// come out with the top bar.

#include <QObject>
#include <QRectF>
#include <QWindow>
#include <QtQml/qqmlregistration.h>

class WindowGroup : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    // The room the window's screen leaves for windows (no menu bar, no Dock
    // or taskbar), in logical pixels.
    Q_INVOKABLE static QRectF available(QWindow *window);
    // `child` moves with `parent` (macOS: a child window; elsewhere it only
    // stays over it).
    Q_INVOKABLE static void attach(QWindow *parent, QWindow *child);
    // The window's content keeps this width / height as it is sized (macOS).
    Q_INVOKABLE static void keepAspect(QWindow *window, double aspect);
    // The window's own buttons shown or hidden (macOS).
    Q_INVOKABLE static void showKeys(QWindow *window, bool shown);
};
