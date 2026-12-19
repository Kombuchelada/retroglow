// Retroglow's window: the controls, and nothing of what they do. What is asked in it goes to
// the engine, and what the engine says is shown in it.
//
// Nothing here is told apart by color alone: what is chosen is a filled radio button, the
// colors carry their names, and the first line has a filled or a hollow dot.
#pragma once

#include "lines.h"

#include <QWidget>

class Engine;
class QButtonGroup;
class QCheckBox;
class QComboBox;
class QGroupBox;
class QLabel;
class QRadioButton;
class QSlider;
class QSpinBox;
class QTimer;

class Window : public QWidget {
    Q_OBJECT

public:
    explicit Window(Engine *engine, QWidget *parent = nullptr);

protected:
    void closeEvent(QCloseEvent *event) override;

private:
    void take(const Settings &settings);
    void take(const Status &status);
    void fail(const QString &problem);

    void chooseMode(int id);
    void chooseColor(int index);
    void chooseStep(int step);
    void sendStepValue();
    // Sends the settings as the controls now have them.
    void changed();

    void showMode();
    void showColor();
    void showProblem();
    void showSteps();

    Engine *engine_;
    Settings settings_;
    Status status_;
    // Why the engine isn't running. Empty while it is.
    QString failure_;

    QLabel *connection_;
    QLabel *firmware_;
    QLabel *problem_;
    QGroupBox *lighting_;
    QButtonGroup *modes_;
    QWidget *customControls_;
    QComboBox *color_;
    QSlider *brightness_;
    QLabel *brightnessValue_;
    QComboBox *indicator_;
    QCheckBox *helper_;
    QGroupBox *dpi_;
    QButtonGroup *steps_;
    QLabel *valueLabel_;
    QSpinBox *value_;
    // Runs while a step's DPI is being stepped through, so the mouse saves the value that
    // is settled on and not each one on the way.
    QTimer *valueSettled_;
};
