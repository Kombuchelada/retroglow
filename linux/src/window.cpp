#include "window.h"

#include "engine.h"

#include <QButtonGroup>
#include <QCheckBox>
#include <QCloseEvent>
#include <QColorDialog>
#include <QComboBox>
#include <QFontDatabase>
#include <QFormLayout>
#include <QGridLayout>
#include <QGroupBox>
#include <QHBoxLayout>
#include <QLabel>
#include <QPainter>
#include <QRadioButton>
#include <QSignalBlocker>
#include <QSlider>
#include <QSpinBox>
#include <QTimer>
#include <QVBoxLayout>

namespace {

struct Mode {
    const char *key;
    const char *name;
    const char *hint;
};

// The lighting modes the mouse has of its own, in the order its button steps through them.
const Mode modes[] = {
    {"cycle", QT_TRANSLATE_NOOP("Window", "Color cycle"), QT_TRANSLATE_NOOP("Window", "Fades through the colors")},
    {"breathe", QT_TRANSLATE_NOOP("Window", "Breathe"), QT_TRANSLATE_NOOP("Window", "Pulses, changing color with each pulse")},
    {"interactive", QT_TRANSLATE_NOOP("Window", "On click"), QT_TRANSLATE_NOOP("Window", "Lights up when you click")},
    {"static", QT_TRANSLATE_NOOP("Window", "Steady"), QT_TRANSLATE_NOOP("Window", "The mouse's own steady color")},
    {"off", QT_TRANSLATE_NOOP("Window", "Off"), QT_TRANSLATE_NOOP("Window", "Lights off; the DPI light stays on")},
};
const int modeCount = static_cast<int>(std::size(modes));
// The radio button after the mouse's own modes: a color painted by Retroglow.
const int customId = modeCount;

struct Preset {
    const char *name;
    QRgb color;
};

// The colors offered by name. The names are part of what makes them usable without telling
// hues apart.
const Preset presets[] = {
    {QT_TRANSLATE_NOOP("Window", "Red"), 0xFF0000},    {QT_TRANSLATE_NOOP("Window", "Orange"), 0xFF4200},
    {QT_TRANSLATE_NOOP("Window", "Yellow"), 0xFFC800}, {QT_TRANSLATE_NOOP("Window", "Green"), 0x00FF00},
    {QT_TRANSLATE_NOOP("Window", "Cyan"), 0x00FFFF},   {QT_TRANSLATE_NOOP("Window", "Blue"), 0x0000FF},
    {QT_TRANSLATE_NOOP("Window", "Purple"), 0x8000FF}, {QT_TRANSLATE_NOOP("Window", "Pink"), 0xFF0080},
    {QT_TRANSLATE_NOOP("Window", "White"), 0xFFFFFF},
};
const int presetCount = static_cast<int>(std::size(presets));

const int dpiSteps = 7;
const int dpiMin = 100;
const int dpiMax = 16000;
const int brightnessMin = 5;

// A square of `color` with an outline, for beside its name.
QIcon swatch(const QColor &color, const QPalette &palette)
{
    QPixmap pixmap(32, 32);
    pixmap.fill(Qt::transparent);
    QPainter painter(&pixmap);
    painter.setPen(QPen(palette.color(QPalette::WindowText), 2));
    painter.setBrush(color);
    painter.drawRect(3, 3, 26, 26);
    return QIcon(pixmap);
}

QLabel *hint(const QString &text)
{
    auto *label = new QLabel(text);
    label->setFont(QFontDatabase::systemFont(QFontDatabase::SmallestReadableFont));
    label->setWordWrap(true);
    return label;
}

} // namespace

Window::Window(Engine *engine, QWidget *parent)
    : QWidget(parent)
    , engine_(engine)
{
    setWindowTitle(tr("Retroglow"));
    auto *root = new QVBoxLayout(this);
    // As big as what it shows, whatever that is.
    root->setSizeConstraint(QLayout::SetFixedSize);

    auto *top = new QHBoxLayout;
    connection_ = new QLabel;
    connection_->setObjectName(QStringLiteral("connection"));
    QFont strong = connection_->font();
    strong.setBold(true);
    connection_->setFont(strong);
    firmware_ = new QLabel;
    firmware_->setObjectName(QStringLiteral("firmware"));
    top->addWidget(connection_);
    top->addStretch();
    top->addWidget(firmware_);
    root->addLayout(top);

    problem_ = new QLabel;
    problem_->setObjectName(QStringLiteral("problem"));
    problem_->setWordWrap(true);
    problem_->setTextInteractionFlags(Qt::TextSelectableByMouse);
    problem_->setFrameShape(QFrame::StyledPanel);
    problem_->setMargin(6);
    problem_->hide();
    root->addWidget(problem_);

    lighting_ = new QGroupBox(tr("Lighting"));
    auto *lightingLayout = new QVBoxLayout(lighting_);
    auto *modeGrid = new QGridLayout;
    modes_ = new QButtonGroup(this);
    for (int id = 0; id < modeCount; ++id) {
        auto *button = new QRadioButton(tr(modes[id].name));
        button->setObjectName(QStringLiteral("mode-") + QLatin1String(modes[id].key));
        button->setToolTip(tr(modes[id].hint));
        modes_->addButton(button, id);
        modeGrid->addWidget(button, id / 3, id % 3);
    }
    auto *custom = new QRadioButton(tr("Custom color"));
    custom->setObjectName(QStringLiteral("mode-custom"));
    custom->setToolTip(tr("One color of your choosing, painted on by Retroglow"));
    modes_->addButton(custom, customId);
    modeGrid->addWidget(custom, customId / 3, customId % 3);
    lightingLayout->addLayout(modeGrid);

    customControls_ = new QWidget;
    auto *customForm = new QFormLayout(customControls_);
    customForm->setContentsMargins(0, 0, 0, 0);
    color_ = new QComboBox;
    color_->setObjectName(QStringLiteral("color"));
    for (const Preset &preset : presets) {
        color_->addItem(swatch(QColor(preset.color), palette()), tr(preset.name));
    }
    color_->addItem(QString());
    customForm->addRow(tr("Color:"), color_);

    auto *brightnessRow = new QHBoxLayout;
    brightness_ = new QSlider(Qt::Horizontal);
    brightness_->setObjectName(QStringLiteral("brightness"));
    brightness_->setRange(brightnessMin, 100);
    brightness_->setPageStep(10);
    brightness_->setMinimumWidth(220);
    brightnessValue_ = new QLabel;
    brightnessValue_->setMinimumWidth(fontMetrics().horizontalAdvance(QStringLiteral("100%")));
    brightnessValue_->setAlignment(Qt::AlignRight | Qt::AlignVCenter);
    brightnessRow->addWidget(brightness_);
    brightnessRow->addWidget(brightnessValue_);
    customForm->addRow(tr("Brightness:"), brightnessRow);

    indicator_ = new QComboBox;
    indicator_->setObjectName(QStringLiteral("indicator"));
    indicator_->addItem(tr("Shows the DPI step"), QStringLiteral("dpi"));
    indicator_->addItem(tr("Fully lit"), QStringLiteral("lit"));
    indicator_->addItem(tr("Off"), QStringLiteral("off"));
    indicator_->setToolTip(tr("The four-segment light on the underside of the mouse"));
    customForm->addRow(tr("DPI light:"), indicator_);

    helper_ = new QCheckBox(tr("Keep this color after replugging or restarting"));
    helper_->setObjectName(QStringLiteral("helper"));
    helper_->setToolTip(tr("Starts a small Retroglow helper when you log in, which paints the color again whenever the mouse is "
                           "plugged in and keeps the DPI light in step. Without it the color lasts until the mouse loses power."));
    customForm->addRow(helper_);
    lightingLayout->addWidget(customControls_);
    lightingLayout->addWidget(hint(tr("The mouse keeps its own lighting modes. A custom color is painted on by Retroglow.")));
    root->addWidget(lighting_);

    dpi_ = new QGroupBox(tr("DPI"));
    auto *dpiForm = new QFormLayout(dpi_);
    auto *stepRow = new QHBoxLayout;
    steps_ = new QButtonGroup(this);
    for (int step = 1; step <= dpiSteps; ++step) {
        auto *button = new QRadioButton(QStringLiteral("–"));
        button->setObjectName(QStringLiteral("step-%1").arg(step));
        button->setToolTip(tr("Use step %1 of %2").arg(step).arg(dpiSteps));
        steps_->addButton(button, step);
        stepRow->addWidget(button);
    }
    dpiForm->addRow(tr("Step in use:"), stepRow);
    valueLabel_ = new QLabel;
    value_ = new QSpinBox;
    value_->setObjectName(QStringLiteral("value"));
    value_->setRange(dpiMin, dpiMax);
    value_->setSingleStep(100);
    // Told of a typed number when it is finished, not at every digit.
    value_->setKeyboardTracking(false);
    value_->setToolTip(tr("How far the pointer moves on the step in use. Saved in the mouse."));
    valueLabel_->setBuddy(value_);
    dpiForm->addRow(valueLabel_, value_);
    dpiForm->addRow(hint(tr("The DPI button on the mouse steps through these. They are saved in the mouse.")));
    root->addWidget(dpi_);

    valueSettled_ = new QTimer(this);
    valueSettled_->setSingleShot(true);
    valueSettled_->setInterval(400);

    connect(modes_, &QButtonGroup::idClicked, this, &Window::chooseMode);
    connect(color_, &QComboBox::activated, this, &Window::chooseColor);
    connect(brightness_, &QSlider::valueChanged, this, [this](int percent) {
        settings_.brightness = percent;
        brightnessValue_->setText(tr("%1%").arg(percent));
        changed();
    });
    connect(indicator_, &QComboBox::activated, this, [this](int index) {
        settings_.indicator = indicator_->itemData(index).toString();
        changed();
    });
    connect(helper_, &QCheckBox::clicked, this, [this](bool on) {
        settings_.helper = on;
        changed();
    });
    connect(steps_, &QButtonGroup::idClicked, this, &Window::chooseStep);
    connect(value_, &QSpinBox::valueChanged, valueSettled_, qOverload<>(&QTimer::start));
    connect(valueSettled_, &QTimer::timeout, this, &Window::sendStepValue);

    connect(engine_, &Engine::settingsReceived, this, qOverload<const Settings &>(&Window::take));
    connect(engine_, &Engine::statusReceived, this, qOverload<const Status &>(&Window::take));
    connect(engine_, &Engine::closeRequested, this, &QWidget::close);
    connect(engine_, &Engine::failed, this, &Window::fail);

    take(Settings());
    take(Status());
}

void Window::closeEvent(QCloseEvent *event)
{
    if (valueSettled_->isActive()) {
        valueSettled_->stop();
        sendStepValue();
    }
    engine_->stop();
    event->accept();
}

void Window::take(const Settings &settings)
{
    settings_ = settings;
    {
        const QSignalBlocker quiet(brightness_);
        brightness_->setValue(settings_.brightness);
    }
    brightnessValue_->setText(tr("%1%").arg(settings_.brightness));
    indicator_->setCurrentIndex(qMax(0, indicator_->findData(settings_.indicator)));
    helper_->setChecked(settings_.helper);
    showColor();
    showMode();
}

void Window::take(const Status &status)
{
    status_ = status;
    // A dot beside the words: filled when a mouse is connected, hollow when not.
    connection_->setText(status_.connected ? tr("● Mouse connected") : tr("○ No mouse connected"));
    firmware_->setText(status_.firmware.isEmpty() ? QString() : tr("Firmware %1").arg(status_.firmware));
    showProblem();
    showMode();
    showSteps();
}

void Window::fail(const QString &problem)
{
    failure_ = problem;
    lighting_->setEnabled(false);
    take(Status());
}

void Window::chooseMode(int id)
{
    if (id == customId) {
        settings_.custom = true;
        changed();
    } else {
        // One of the mouse's own modes takes the place of a painted color.
        settings_.custom = false;
        status_.mode = QLatin1String(modes[id].key);
        engine_->setMode(status_.mode);
    }
    showMode();
}

void Window::chooseColor(int index)
{
    if (index < presetCount) {
        settings_.color = QColor(presets[index].color);
    } else {
        const QColor chosen = QColorDialog::getColor(settings_.color, this, tr("Choose a color"));
        if (chosen.isValid()) {
            settings_.color = chosen;
        }
    }
    showColor();
    changed();
}

void Window::chooseStep(int step)
{
    if (valueSettled_->isActive()) {
        valueSettled_->stop();
        sendStepValue();
    }
    status_.step = step;
    engine_->setStep(step);
    showSteps();
}

void Window::sendStepValue()
{
    if (status_.step < 1 || status_.step > status_.dpi.size()) {
        return;
    }
    // The mouse takes hundreds.
    const int dpi = qBound(dpiMin, (value_->value() + 50) / 100 * 100, dpiMax);
    status_.dpi[status_.step - 1] = dpi;
    engine_->setStepValue(status_.step, dpi);
    showSteps();
}

void Window::changed()
{
    engine_->apply(settings_);
}

void Window::showMode()
{
    customControls_->setEnabled(settings_.custom);
    int chosen = -1;
    for (int id = 0; id < modeCount; ++id) {
        // The mouse keeps these, so there has to be one to tell.
        modes_->button(id)->setEnabled(status_.connected);
        if (!settings_.custom && status_.mode == QLatin1String(modes[id].key)) {
            chosen = id;
        }
    }
    if (settings_.custom) {
        chosen = customId;
    }
    if (chosen >= 0) {
        modes_->button(chosen)->setChecked(true);
    } else if (QAbstractButton *checked = modes_->checkedButton()) {
        // Nothing is known to be chosen: a group of radio buttons only lets go of its
        // choice while it isn't being one.
        modes_->setExclusive(false);
        checked->setChecked(false);
        modes_->setExclusive(true);
    }
}

void Window::showColor()
{
    int index = presetCount;
    for (int preset = 0; preset < presetCount; ++preset) {
        if (QColor(presets[preset].color) == settings_.color) {
            index = preset;
        }
    }
    const QString hex = settings_.color.name(QColor::HexRgb).toUpper();
    color_->setItemText(presetCount, index == presetCount ? tr("Other (%1)…").arg(hex) : tr("Other…"));
    color_->setItemIcon(presetCount, index == presetCount ? swatch(settings_.color, palette()) : QIcon());
    color_->setCurrentIndex(index);
}

void Window::showProblem()
{
    const QString problem = failure_.isEmpty() ? status_.problem : failure_;
    problem_->setText(problem);
    problem_->setVisible(!problem.isEmpty());
}

void Window::showSteps()
{
    const bool known = status_.connected && status_.dpi.size() == dpiSteps && status_.step >= 1 && status_.step <= dpiSteps;
    dpi_->setEnabled(known);
    for (int step = 1; step <= dpiSteps; ++step) {
        steps_->button(step)->setText(known ? QString::number(status_.dpi[step - 1]) : QStringLiteral("–"));
    }
    valueLabel_->setText(known ? tr("DPI of step %1:").arg(status_.step) : tr("DPI of the step:"));
    if (!known) {
        if (QAbstractButton *checked = steps_->checkedButton()) {
            steps_->setExclusive(false);
            checked->setChecked(false);
            steps_->setExclusive(true);
        }
        return;
    }
    steps_->button(status_.step)->setChecked(true);
    // A value being stepped through is the user's until it is sent.
    if (!valueSettled_->isActive()) {
        const QSignalBlocker quiet(value_);
        value_->setValue(status_.dpi[status_.step - 1]);
    }
}
