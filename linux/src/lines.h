// The lines of text the window and Retroglow's engine say to each other: one message a
// line, a word for what it is and then key=value pairs. docs/ENGINE.md describes them, and
// docs/engine-lines.txt holds the examples this window's tests and the engine's both read.
#pragma once

#include <QColor>
#include <QList>
#include <QString>
#include <optional>
#include <variant>

// What Retroglow remembers between runs.
struct Settings {
    // Whether Retroglow paints the mouse with `color`, rather than leaving the lights to the
    // mode the mouse runs by itself.
    bool custom = false;
    QColor color = QColor(0xFF, 0x42, 0x00);
    // Percent.
    int brightness = 100;
    // What the DPI light under the mouse shows while painted: "dpi", "lit" or "off".
    QString indicator = QStringLiteral("dpi");
    // Whether the engine starts at login to put the color back.
    bool helper = false;

    bool operator==(const Settings &other) const;
};

// What the engine knows of the mouse.
struct Status {
    bool connected = false;
    // Empty until the mouse has said.
    QString firmware;
    // The lighting mode the mouse runs by itself: "cycle", "breathe", "interactive",
    // "static" or "off". Empty when not known.
    QString mode;
    // The DPI step in use, counted from 1. 0 when not known.
    int step = 0;
    // The DPI of each step. Empty when not known.
    QList<int> dpi;
    // What stands in the way, in words for the user. Empty when nothing does.
    QString problem;

    bool operator==(const Status &other) const;
};

// The engine asking the window to close, because another is opening.
struct Close {};

using Message = std::variant<Settings, Status, Close>;

namespace lines {

// Reads a line the engine said. Nothing for a line this window doesn't know, which a newer
// engine might say.
std::optional<Message> read(const QString &line);

// The lines the window says.
QString apply(const Settings &settings);
QString mode(const QString &key);
// `step` counted from 1.
QString step(int step);
QString value(int step, int dpi);

} // namespace lines
