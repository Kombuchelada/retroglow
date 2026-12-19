#include "lines.h"

#include <QHash>
#include <QStringList>

bool Settings::operator==(const Settings &other) const
{
    return custom == other.custom && color == other.color && brightness == other.brightness && indicator == other.indicator
        && helper == other.helper;
}

bool Status::operator==(const Status &other) const
{
    return connected == other.connected && firmware == other.firmware && mode == other.mode && step == other.step && dpi == other.dpi
        && problem == other.problem;
}

namespace {

// The key=value pairs of a line, after its first word. A pair called `problem` is the last
// one: its value runs to the end of the line, spaces and all.
QHash<QString, QString> pairs(const QString &rest)
{
    QHash<QString, QString> found;
    qsizetype at = 0;
    while (at < rest.size()) {
        if (rest[at] == QLatin1Char(' ')) {
            ++at;
            continue;
        }
        const qsizetype equals = rest.indexOf(QLatin1Char('='), at);
        if (equals < 0) {
            break;
        }
        const QString key = rest.mid(at, equals - at);
        if (key == QLatin1String("problem")) {
            found.insert(key, rest.mid(equals + 1));
            break;
        }
        qsizetype end = rest.indexOf(QLatin1Char(' '), equals);
        if (end < 0) {
            end = rest.size();
        }
        found.insert(key, rest.mid(equals + 1, end - equals - 1));
        at = end;
    }
    return found;
}

QString hex(const QColor &color)
{
    return QStringLiteral("%1%2%3")
        .arg(color.red(), 2, 16, QLatin1Char('0'))
        .arg(color.green(), 2, 16, QLatin1Char('0'))
        .arg(color.blue(), 2, 16, QLatin1Char('0'))
        .toUpper();
}

QString onOff(bool on)
{
    return on ? QStringLiteral("on") : QStringLiteral("off");
}

} // namespace

std::optional<Message> lines::read(const QString &line)
{
    const qsizetype space = line.indexOf(QLatin1Char(' '));
    const QString word = space < 0 ? line : line.left(space);
    const QHash<QString, QString> values = pairs(space < 0 ? QString() : line.mid(space + 1));

    if (word == QLatin1String("close")) {
        return Close{};
    }
    if (word == QLatin1String("settings")) {
        Settings settings;
        settings.custom = values.value(QStringLiteral("custom")) == QLatin1String("on");
        const QColor color(QLatin1Char('#') + values.value(QStringLiteral("color")));
        if (color.isValid()) {
            settings.color = color;
        }
        settings.brightness = values.value(QStringLiteral("brightness"), QStringLiteral("100")).toInt();
        settings.indicator = values.value(QStringLiteral("indicator"), QStringLiteral("dpi"));
        settings.helper = values.value(QStringLiteral("helper")) == QLatin1String("on");
        return settings;
    }
    if (word == QLatin1String("status")) {
        Status status;
        status.connected = values.value(QStringLiteral("connected")) == QLatin1String("yes");
        status.firmware = values.value(QStringLiteral("firmware"));
        status.mode = values.value(QStringLiteral("mode"));
        status.step = values.value(QStringLiteral("step")).toInt();
        const QStringList steps = values.value(QStringLiteral("dpi")).split(QLatin1Char(','), Qt::SkipEmptyParts);
        for (const QString &dpi : steps) {
            status.dpi.append(dpi.toInt());
        }
        status.problem = values.value(QStringLiteral("problem"));
        return status;
    }
    return std::nullopt;
}

QString lines::apply(const Settings &settings)
{
    return QStringLiteral("apply custom=%1 color=%2 brightness=%3 indicator=%4 helper=%5")
        .arg(onOff(settings.custom), hex(settings.color))
        .arg(settings.brightness)
        .arg(settings.indicator, onOff(settings.helper));
}

QString lines::mode(const QString &key)
{
    return QStringLiteral("mode %1").arg(key);
}

QString lines::step(int step)
{
    return QStringLiteral("step %1").arg(step);
}

QString lines::value(int step, int dpi)
{
    return QStringLiteral("value %1 %2").arg(step).arg(dpi);
}
