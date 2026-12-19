#include "engine.h"
#include "window.h"

#include <QApplication>
#include <QCommandLineParser>
#include <QIcon>

int main(int argc, char **argv)
{
    QApplication app(argc, argv);
    QApplication::setApplicationName(QStringLiteral("retroglow"));
    QApplication::setApplicationDisplayName(QStringLiteral("Retroglow"));
    QApplication::setApplicationVersion(QStringLiteral(RETROGLOW_VERSION));
    // What the desktop matches to retroglow.desktop, for the window's name and icon.
    QApplication::setDesktopFileName(QStringLiteral("retroglow"));
    QApplication::setWindowIcon(QIcon::fromTheme(QStringLiteral("retroglow"), QIcon(QStringLiteral(":/retroglow.png"))));

    QCommandLineParser arguments;
    arguments.setApplicationDescription(QStringLiteral("Lighting and DPI control for the Ducky Secret M Retro mouse."));
    arguments.addHelpOption();
    arguments.addVersionOption();
    arguments.process(app);

    Engine engine(Engine::find());
    Window window(&engine);
    window.show();
    engine.start();
    return QApplication::exec();
}
