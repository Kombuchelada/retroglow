// Retroglow's engine, run for this window: the program that does everything with the mouse.
// The window tells it what was asked, and shows what it says.
#pragma once

#include "lines.h"

#include <QObject>
#include <QProcess>

class Engine : public QObject {
    Q_OBJECT

public:
    // `program` is the engine's file. Nothing runs until start().
    explicit Engine(const QString &program, QObject *parent = nullptr);
    ~Engine() override;

    // Where the engine is: beside this program, or else on the PATH. Empty when nowhere.
    static QString find();

    void start();
    // Lets the engine finish what it was asked and save, and waits for it to end.
    void stop();

    void apply(const Settings &settings);
    void setMode(const QString &key);
    // `step` counted from 1.
    void setStep(int step);
    void setStepValue(int step, int dpi);

signals:
    void settingsReceived(const Settings &settings);
    void statusReceived(const Status &status);
    // Another Retroglow window is opening, and this one should make way.
    void closeRequested();
    // The engine isn't running, and why. Nothing the window asks will happen.
    void failed(const QString &problem);

private:
    void say(const QString &line);
    void readLines();
    void readComplaints();

    QString program_;
    QProcess process_;
    // The last thing the engine said on its standard error: why it ended, when it ends.
    QString complaint_;
    bool stopping_ = false;
};
