// The lines this window reads and writes, against the examples in docs/engine-lines.txt
// that the engine's own tests hold to mean the same things.
#include "lines.h"

#include <QFile>
#include <QTest>

namespace {

// The example called `name`.
QString example(const QString &name)
{
    QFile examples(QStringLiteral(ENGINE_LINES));
    if (!examples.open(QIODevice::ReadOnly)) {
        qFatal("docs/engine-lines.txt can't be read");
    }
    const QString prefix = name + QStringLiteral(": ");
    while (!examples.atEnd()) {
        const QString line = QString::fromUtf8(examples.readLine()).trimmed();
        if (line.startsWith(prefix)) {
            return line.mid(prefix.size());
        }
    }
    qFatal("docs/engine-lines.txt has no example called %s", qPrintable(name));
    return {};
}

template <typename Kind>
Kind read(const QString &name)
{
    const std::optional<Message> message = lines::read(example(name));
    if (!message || !std::holds_alternative<Kind>(*message)) {
        qFatal("%s isn't read as what it is", qPrintable(name));
    }
    return std::get<Kind>(*message);
}

Settings custom()
{
    Settings settings;
    settings.custom = true;
    settings.color = QColor(0x00, 0xFF, 0x80);
    settings.brightness = 35;
    settings.indicator = QStringLiteral("lit");
    settings.helper = true;
    return settings;
}

} // namespace

class LinesTest : public QObject {
    Q_OBJECT

private slots:
    void theEngineSettingsAreRead()
    {
        QCOMPARE(read<Settings>(QStringLiteral("settings-default")), Settings());
        QCOMPARE(read<Settings>(QStringLiteral("settings-custom")), custom());
    }

    void whatTheEngineKnowsOfTheMouseIsRead()
    {
        Status connected;
        connected.connected = true;
        connected.firmware = QStringLiteral("V1.00.07");
        connected.mode = QStringLiteral("breathe");
        connected.step = 2;
        connected.dpi = {400, 800, 1200, 1600, 2400, 3200, 5000};
        QCOMPARE(read<Status>(QStringLiteral("status-connected")), connected);

        QCOMPARE(read<Status>(QStringLiteral("status-absent")), Status());

        Status noPermission;
        noPermission.problem = QStringLiteral("No permission to open /dev/hidraw2. Replug the mouse.");
        QCOMPARE(read<Status>(QStringLiteral("status-no-permission")), noPermission);

        Status refused;
        refused.connected = true;
        refused.firmware = QStringLiteral("V1.00.07");
        refused.mode = QStringLiteral("static");
        refused.problem = QStringLiteral("The mouse refused command 52 40.");
        QCOMPARE(read<Status>(QStringLiteral("status-refused")), refused);
    }

    void aProblemKeepsItsSpacesAndEqualsSigns()
    {
        const std::optional<Message> message = lines::read(QStringLiteral("status connected=no problem=Set a=b, then  retry"));
        QVERIFY(message && std::holds_alternative<Status>(*message));
        QCOMPARE(std::get<Status>(*message).problem, QStringLiteral("Set a=b, then  retry"));
    }

    void theEngineAskingToCloseIsRead()
    {
        read<Close>(QStringLiteral("close"));
    }

    void aLineFromANewerEngineIsPassedOver()
    {
        QVERIFY(!lines::read(QStringLiteral("battery level=80")));
        QVERIFY(!lines::read(QString()));
    }

    void whatTheWindowSaysIsWhatTheEngineReads()
    {
        QCOMPARE(lines::apply(custom()), example(QStringLiteral("apply")));
        Settings off;
        off.indicator = QStringLiteral("off");
        QCOMPARE(lines::apply(off), example(QStringLiteral("apply-off")));
        QCOMPARE(lines::mode(QStringLiteral("breathe")), example(QStringLiteral("mode-breathe")));
        QCOMPARE(lines::step(3), example(QStringLiteral("step")));
        QCOMPARE(lines::value(7, 16000), example(QStringLiteral("value")));
    }
};

QTEST_APPLESS_MAIN(LinesTest)
#include "lines_test.moc"
