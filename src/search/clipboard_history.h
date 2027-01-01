#pragma once

#include "core/shell_controller.h"

#include <QImage>
#include <QMimeData>
#include <QQmlEngine>
#include <QQuickImageProvider>

#include <vector>

namespace nexit {

/// What was copied last, latest first. Only in memory: it may be private.
class ClipboardHistory : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool open READ isOpen NOTIFY openChanged)
    Q_PROPERTY(bool remember READ remember WRITE setRemember NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)

public:
    static constexpr int kMost = 50;
    /// Bytes of all pictures together, as PNG.
    static constexpr qint64 kMostPictures = 48 << 20;

    /// `config` has the switch (~/.config/klara/clipboard.json).
    ClipboardHistory(ShellController *shell, QString config, QObject *parent = nullptr);
    ~ClipboardHistory() override;

    /// The one that `main` made.
    static ClipboardHistory *create(QQmlEngine *, QJSEngine *);

    [[nodiscard]] bool isOpen() const { return m_open; }
    [[nodiscard]] bool remember() const { return m_remember; }
    void setRemember(bool on);
    [[nodiscard]] int count() const { return int(m_items.size()); }

    void show();
    Q_INVOKABLE void close();
    /// {number, text} or {number, picture}; a query finds texts only.
    Q_INVOKABLE [[nodiscard]] QVariantList find(const QString &query) const;
    Q_INVOKABLE void remove(int number);
    Q_INVOKABLE void clear();
    /// Copies it again and pastes it where the person was.
    Q_INVOKABLE void choose(int number);

    void add(const QMimeData *data);
    void addText(const QString &text);
    void addPicture(const QByteArray &png);
    [[nodiscard]] QByteArray pictureOf(int number) const;

signals:
    void openChanged();
    void changed();

private:
    struct Item {
        int number;
        QString text;
        QByteArray png; ///< Instead of a text.
    };
    void put(Item item);

    ShellController *m_shell;
    QString m_config;
    std::vector<Item> m_items;
    int m_last = 0;
    bool m_open = false, m_remember = true;
};

/// image://copied/<number>
class CopiedPictures : public QQuickImageProvider {
public:
    explicit CopiedPictures(ClipboardHistory *history) : QQuickImageProvider(Image), m_history(history) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requested) override;

private:
    ClipboardHistory *m_history;
};

} // namespace nexit
