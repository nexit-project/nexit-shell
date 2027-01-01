#pragma once

#include <QObject>
#include <QtQmlIntegration/qqmlintegration.h>

namespace nexit {

/// The beginning of a text file, for a preview.
class TextHead : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString path MEMBER m_path WRITE setPath NOTIFY changed) ///< Empty: nothing.
    Q_PROPERTY(QString text MEMBER m_text NOTIFY changed)
    Q_PROPERTY(bool failed MEMBER m_failed NOTIFY changed) ///< Cannot be read, or is no text.

public:
    using QObject::QObject;
    void setPath(const QString &path);

signals:
    void changed();

private:
    QString m_path, m_text;
    bool m_failed = false;
};

} // namespace nexit
