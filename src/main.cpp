// GymDesk — gym membership and RFID attendance desk.

#include <QCommandLineParser>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

namespace {

int pageFromName(const QString &name) {
    static const QStringList names{"overview", "checkin", "members", "plans", "payments", "attendance", "settings"};
    const QString key = name.trimmed().toLower();
    const int byName = names.indexOf(key);
    if (byName >= 0)
        return byName;
    bool ok = false;
    const int number = key.toInt(&ok);
    if (ok && number >= 0 && number < names.size())
        return number;
    return -1;
}

} // namespace

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("gymdesk");
    app.setApplicationVersion("1.0.0");
    app.setOrganizationName("GymDesk");

    QCommandLineParser parser;
    parser.setApplicationDescription(QStringLiteral("Gym membership and RFID attendance desk"));
    parser.addHelpOption();
    parser.addVersionOption();
    const QCommandLineOption dbOption(QStringList{"d", "db"}, QStringLiteral("Use a specific SQLite database file."), "path");
    const QCommandLineOption pageOption(QStringList{"p", "page"}, QStringLiteral("Open on a page (name or 0-6)."), "page");
    parser.addOption(dbOption);
    parser.addOption(pageOption);
    parser.process(app);

    // Matches the window to gymdesk.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("gymdesk");
    app.setWindowIcon(QIcon::fromTheme("gymdesk", QIcon(":/gymdesk.svg")));

    QQuickStyle::setStyle("Material");

#ifdef Q_OS_WIN
    QFont appFont(QStringLiteral("Segoe UI"));
#else
    QFont appFont(QStringLiteral("Adwaita Sans"));
#endif
    appFont.setPixelSize(13);
    app.setFont(appFont);

    // Font Awesome Free 7 Solid, bundled as a resource, for the icon set.
    const int iconFontId = QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/fa-solid-900.woff2"));
    const QStringList iconFamilies = QFontDatabase::applicationFontFamilies(iconFontId);
    // The font registers two families; the "Solid" one carries the full icon set.
    QString iconFontFamily = QStringLiteral("Font Awesome 7 Free Solid");
    for (const QString &family : iconFamilies) {
        if (family.contains(QStringLiteral("Solid"))) {
            iconFontFamily = family;
            break;
        }
    }

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend(parser.value(dbOption));

    int initialPage = 0;
    if (parser.isSet(pageOption)) {
        const int parsed = pageFromName(parser.value(pageOption));
        if (parsed >= 0)
            initialPage = parsed;
    }

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.rootContext()->setContextProperty("iconFontFamily", iconFontFamily);
    engine.rootContext()->setContextProperty("initialPage", initialPage);
    QObject::connect(&engine, &QQmlEngine::warnings, [](const QList<QQmlError> &warnings) {
        for (const QQmlError &w : warnings)
            fprintf(stderr, "QML: %s\n", qPrintable(w.toString()));
    });
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty()) {
        fprintf(stderr, "GymDesk: no root objects\n");
        return 1;
    }

    // `omarchy agent look app` runs the app offscreen with these set, to see
    // the window without a display: size it to OMARCHY_LOOK_SIZE when given,
    // press the keys in OMARCHY_LOOK_KEYS through the window's Shortcuts,
    // save it once it has settled, and quit.
    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
                    if (qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()
                        && QKeySequence(shortcut->property("sequence").toString()) == key) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()))
                window->grabWindow().save(shot);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
