// Windows: the system's title bar stays; the top bar sits under it.

#include "../../TitleBar.h"

TitleBarInset unifyTitleBar(QWindow *)
{
    return {};
}

void showWindowKeys(QWindow *, bool)
{
}

void attachWindow(QWindow *, QWindow *)
{
}

void keepWindowAspect(QWindow *, double)
{
}
