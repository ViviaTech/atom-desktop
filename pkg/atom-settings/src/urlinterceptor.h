#pragma once

#include <QList>
#include <QQmlAbstractUrlInterceptor>
#include <QString>
#include <QUrl>

class UrlInterceptor : public QQmlAbstractUrlInterceptor
{
public:
    explicit UrlInterceptor(const QString &repoRoot);

    QUrl intercept(const QUrl &url, DataType type) override;

    bool enabled = true;
    bool log = false;

private:
    struct Rule {
        QString suffix;
        QUrl target;
    };

    QList<Rule> m_rules;
};
