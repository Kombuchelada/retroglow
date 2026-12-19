#include "engine.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>
#include <cstdio>

namespace {
const QString name = QStringLiteral("retroglow-engine");
}

Engine::Engine(const QString &program, QObject *parent)
    : QObject(parent)
    , program_(program)
{
    connect(&process_, &QProcess::readyReadStandardOutput, this, &Engine::readLines);
    connect(&process_, &QProcess::readyReadStandardError, this, &Engine::readComplaints);
    connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            emit failed(tr("Could not start Retroglow's engine (%1): %2").arg(program_, process_.errorString()));
        }
    });
    connect(&process_, &QProcess::finished, this, [this] {
        if (stopping_) {
            return;
        }
        readComplaints();
        emit failed(complaint_.isEmpty() ? tr("Retroglow's engine stopped. Close this window and open it again.") : complaint_);
    });
}

Engine::~Engine()
{
    stop();
}

QString Engine::find()
{
    const QString beside = QDir(QCoreApplication::applicationDirPath()).filePath(name);
    if (QFileInfo(beside).isExecutable()) {
        return beside;
    }
    return QStandardPaths::findExecutable(name);
}

void Engine::start()
{
    if (program_.isEmpty()) {
        emit failed(tr("Retroglow's engine (%1) is missing. Install Retroglow again.").arg(name));
        return;
    }
    process_.start(program_, {QStringLiteral("--serve")});
}

void Engine::stop()
{
    if (stopping_ || process_.state() == QProcess::NotRunning) {
        return;
    }
    stopping_ = true;
    // The end of its input is how the engine knows the window has closed.
    process_.closeWriteChannel();
    if (!process_.waitForFinished(5000)) {
        process_.kill();
        process_.waitForFinished(1000);
    }
}

void Engine::apply(const Settings &settings)
{
    say(lines::apply(settings));
}

void Engine::setMode(const QString &key)
{
    say(lines::mode(key));
}

void Engine::setStep(int step)
{
    say(lines::step(step));
}

void Engine::setStepValue(int step, int dpi)
{
    say(lines::value(step, dpi));
}

void Engine::say(const QString &line)
{
    if (process_.state() != QProcess::NotRunning && !stopping_) {
        process_.write(line.toUtf8() + '\n');
    }
}

void Engine::readLines()
{
    while (process_.canReadLine()) {
        const QString line = QString::fromUtf8(process_.readLine()).trimmed();
        const std::optional<Message> message = lines::read(line);
        if (!message) {
            continue;
        }
        if (const auto *settings = std::get_if<Settings>(&*message)) {
            emit settingsReceived(*settings);
        } else if (const auto *status = std::get_if<Status>(&*message)) {
            emit statusReceived(*status);
        } else {
            emit closeRequested();
        }
    }
}

void Engine::readComplaints()
{
    const QByteArray said = process_.readAllStandardError();
    if (said.isEmpty()) {
        return;
    }
    // Passed on to whoever is reading this program's own standard error.
    std::fwrite(said.constData(), 1, static_cast<size_t>(said.size()), stderr);
    const QList<QByteArray> lines = said.trimmed().split('\n');
    QString last = QString::fromUtf8(lines.last()).trimmed();
    const QString prefix = name + QStringLiteral(": ");
    if (last.startsWith(prefix)) {
        last.remove(0, prefix.size());
    }
    if (!last.isEmpty()) {
        complaint_ = last;
    }
}
