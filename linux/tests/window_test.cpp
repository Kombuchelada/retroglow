// The window with an engine behind it that is a stand-in program: it says what a test has it
// say, and keeps what the window says to it. So what is checked is what the real engine
// would be told when the controls are used, and what the controls show for what it says.
#include "engine.h"
#include "window.h"

#include <QAbstractButton>
#include <QCheckBox>
#include <QComboBox>
#include <QFile>
#include <QGroupBox>
#include <QLabel>
#include <QRadioButton>
#include <QSlider>
#include <QSpinBox>
#include <QTemporaryDir>
#include <QTest>

namespace {

const char connectedLine[] = "status connected=yes firmware=V1.00.07 mode=breathe step=2 dpi=400,800,1200,1600,2400,3200,5000";

// A window on a stand-in engine that says `lines` and then listens.
struct Fixture {
    QTemporaryDir folder;
    std::unique_ptr<Engine> engine;
    std::unique_ptr<Window> window;

    explicit Fixture(const QStringList &lines)
    {
        QFile program(folder.filePath(QStringLiteral("engine")));
        if (!program.open(QIODevice::WriteOnly)) {
            qFatal("the stand-in engine can't be written");
        }
        QByteArray script = "#!/bin/sh\n";
        for (const QString &line : lines) {
            script += "echo '" + line.toUtf8() + "'\n";
        }
        script += "exec cat > '" + folder.filePath(QStringLiteral("heard")).toUtf8() + "'\n";
        program.write(script);
        program.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        program.close();

        engine = std::make_unique<Engine>(program.fileName());
        window = std::make_unique<Window>(engine.get());
        window->show();
        engine->start();
    }

    template <typename Widget>
    Widget *find(const char *name) const
    {
        auto *widget = window->findChild<Widget *>(QLatin1String(name));
        if (!widget) {
            qFatal("the window has nothing called %s", name);
        }
        return widget;
    }

    // What the engine was told, once the window has closed and the engine with it.
    QStringList heard()
    {
        window->close();
        QFile file(folder.filePath(QStringLiteral("heard")));
        if (!file.open(QIODevice::ReadOnly)) {
            return {};
        }
        return QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    }
};

} // namespace

class WindowTest : public QObject {
    Q_OBJECT

private slots:
    void theMouseIsShownAsTheEngineDescribesIt()
    {
        Fixture fixture({QStringLiteral("settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off"),
                         QLatin1String(connectedLine)});
        QTRY_COMPARE(fixture.find<QLabel>("connection")->text(), QStringLiteral("● Mouse connected"));
        QCOMPARE(fixture.find<QLabel>("firmware")->text(), QStringLiteral("Firmware V1.00.07"));
        QVERIFY(fixture.find<QRadioButton>("mode-breathe")->isChecked());
        QVERIFY(!fixture.find<QRadioButton>("mode-custom")->isChecked());
        QVERIFY(!fixture.find<QComboBox>("color")->isEnabled());
        QVERIFY(fixture.find<QRadioButton>("step-2")->isChecked());
        QCOMPARE(fixture.find<QRadioButton>("step-7")->text(), QStringLiteral("5000"));
        QCOMPARE(fixture.find<QSpinBox>("value")->value(), 800);
        QVERIFY(fixture.find<QLabel>("problem")->isHidden());
    }

    void withNoMouseOnlyTheCustomColorCanBeSet()
    {
        Fixture fixture({QStringLiteral("settings custom=on color=0000FF brightness=40 indicator=lit helper=on"),
                         QStringLiteral("status connected=no problem=No permission to open /dev/hidraw2.")});
        QTRY_COMPARE(fixture.find<QLabel>("problem")->text(), QStringLiteral("No permission to open /dev/hidraw2."));
        QCOMPARE(fixture.find<QLabel>("connection")->text(), QStringLiteral("○ No mouse connected"));
        QVERIFY(!fixture.find<QLabel>("problem")->isHidden());
        QVERIFY(!fixture.find<QRadioButton>("mode-breathe")->isEnabled());
        QVERIFY(!fixture.find<QRadioButton>("step-1")->isEnabled());
        QVERIFY(!fixture.find<QSpinBox>("value")->isEnabled());

        // The saved settings are shown, and can be changed for when the mouse is back.
        QVERIFY(fixture.find<QRadioButton>("mode-custom")->isChecked());
        QCOMPARE(fixture.find<QComboBox>("color")->currentText(), QStringLiteral("Blue"));
        QCOMPARE(fixture.find<QSlider>("brightness")->value(), 40);
        QCOMPARE(fixture.find<QComboBox>("indicator")->currentText(), QStringLiteral("Fully lit"));
        QVERIFY(fixture.find<QCheckBox>("helper")->isChecked());
        QVERIFY(fixture.find<QSlider>("brightness")->isEnabled());
    }

    void aColorThatHasNoNameIsShownByItsHex()
    {
        Fixture fixture({QStringLiteral("settings custom=on color=12AB34 brightness=100 indicator=dpi helper=off")});
        QTRY_COMPARE(fixture.find<QComboBox>("color")->currentText(), QStringLiteral("Other (#12AB34)…"));
    }

    void choosingOneOfTheMouseModesTellsTheEngineThatMode()
    {
        Fixture fixture({QStringLiteral("settings custom=on color=0000FF brightness=40 indicator=lit helper=off"),
                         QLatin1String(connectedLine)});
        QTRY_VERIFY(fixture.find<QRadioButton>("mode-static")->isEnabled());
        fixture.find<QRadioButton>("mode-static")->click();

        QVERIFY(!fixture.find<QComboBox>("color")->isEnabled());
        QCOMPARE(fixture.heard(), QStringList{QStringLiteral("mode static")});
    }

    void theCustomColorControlsTellTheEngineTheWholeOfTheSettings()
    {
        Fixture fixture({QStringLiteral("settings custom=off color=FF4200 brightness=100 indicator=dpi helper=off"),
                         QLatin1String(connectedLine)});
        QTRY_VERIFY(fixture.find<QRadioButton>("mode-breathe")->isChecked());

        fixture.find<QRadioButton>("mode-custom")->click();
        QVERIFY(fixture.find<QComboBox>("color")->isEnabled());
        auto *color = fixture.find<QComboBox>("color");
        color->setCurrentIndex(color->findText(QStringLiteral("Green")));
        emit color->activated(color->currentIndex());
        fixture.find<QSlider>("brightness")->setValue(60);
        auto *indicator = fixture.find<QComboBox>("indicator");
        indicator->setCurrentIndex(indicator->findText(QStringLiteral("Off")));
        emit indicator->activated(indicator->currentIndex());
        fixture.find<QCheckBox>("helper")->click();

        const QStringList expected{
            QStringLiteral("apply custom=on color=FF4200 brightness=100 indicator=dpi helper=off"),
            QStringLiteral("apply custom=on color=00FF00 brightness=100 indicator=dpi helper=off"),
            QStringLiteral("apply custom=on color=00FF00 brightness=60 indicator=dpi helper=off"),
            QStringLiteral("apply custom=on color=00FF00 brightness=60 indicator=off helper=off"),
            QStringLiteral("apply custom=on color=00FF00 brightness=60 indicator=off helper=on"),
        };
        QCOMPARE(fixture.heard(), expected);
    }

    void choosingADpiStepTellsTheEngineTheStep()
    {
        Fixture fixture({QLatin1String(connectedLine)});
        QTRY_VERIFY(fixture.find<QRadioButton>("step-2")->isChecked());
        fixture.find<QRadioButton>("step-5")->click();

        QCOMPARE(fixture.find<QSpinBox>("value")->value(), 2400);
        QCOMPARE(fixture.heard(), QStringList{QStringLiteral("step 5")});
    }

    void aDpiSteppedThroughIsSentOnceWhenItSettles()
    {
        Fixture fixture({QLatin1String(connectedLine)});
        QTRY_VERIFY(fixture.find<QRadioButton>("step-2")->isChecked());
        auto *value = fixture.find<QSpinBox>("value");
        // Up three times, as with the arrow: 900, 1000, 1100.
        value->stepUp();
        value->stepUp();
        value->stepUp();
        QTRY_COMPARE(fixture.find<QRadioButton>("step-2")->text(), QStringLiteral("1100"));

        // Every write is a save to the mouse's own storage, which wears.
        QCOMPARE(fixture.heard(), QStringList{QStringLiteral("value 2 1100")});
    }

    void aDpiStillSettlingIsSentBeforeTheWindowCloses()
    {
        Fixture fixture({QLatin1String(connectedLine)});
        QTRY_VERIFY(fixture.find<QRadioButton>("step-2")->isChecked());
        fixture.find<QSpinBox>("value")->setValue(1640);

        QCOMPARE(fixture.heard(), QStringList{QStringLiteral("value 2 1600")});
    }

    void theEngineAskingToCloseClosesTheWindow()
    {
        Fixture fixture({QLatin1String(connectedLine), QStringLiteral("close")});
        QTRY_VERIFY(!fixture.window->isVisible());
    }

    void anEngineThatEndsIsSaidWithItsLastWords()
    {
        QTemporaryDir folder;
        QFile program(folder.filePath(QStringLiteral("engine")));
        QVERIFY(program.open(QIODevice::WriteOnly));
        program.write("#!/bin/sh\necho 'retroglow-engine: A Retroglow window is already open.' >&2\nexit 1\n");
        program.setPermissions(QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        program.close();
        Engine engine(program.fileName());
        Window window(&engine);
        window.show();
        engine.start();

        auto *problem = window.findChild<QLabel *>(QStringLiteral("problem"));
        QTRY_COMPARE(problem->text(), QStringLiteral("A Retroglow window is already open."));
        QVERIFY(!window.findChild<QRadioButton *>(QStringLiteral("mode-custom"))->isEnabled());
    }

    void aMissingEngineIsSaid()
    {
        Engine engine{QString()};
        Window window(&engine);
        window.show();
        engine.start();
        QVERIFY(window.findChild<QLabel *>(QStringLiteral("problem"))->text().contains(QStringLiteral("retroglow-engine")));
    }
};

QTEST_MAIN(WindowTest)
#include "window_test.moc"
