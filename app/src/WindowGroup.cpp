#include "WindowGroup.h"

#include "TitleBar.h"

#include <QScreen>
#include <QWindow>

QRectF WindowGroup::available(QWindow *window)
{
    QScreen *screen = window ? window->screen() : nullptr;
    return screen ? QRectF(screen->availableGeometry()) : QRectF(0, 0, 1440, 900);
}

void WindowGroup::attach(QWindow *parent, QWindow *child)
{
    if (!parent || !child)
        return;
    child->setTransientParent(parent);
    attachWindow(parent, child);
}

void WindowGroup::keepAspect(QWindow *window, double aspect)
{
    if (window && aspect > 0)
        keepWindowAspect(window, aspect);
}

void WindowGroup::showKeys(QWindow *window, bool shown)
{
    if (window)
        showWindowKeys(window, shown);
}
