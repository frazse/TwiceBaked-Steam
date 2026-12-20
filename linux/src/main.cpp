#include <QApplication>
#include <QCommandLineParser>
#include <QCommandLineOption>
#include <QColor>
#include <QStringList>
#include <utility>
#include <QElapsedTimer>
#include <QGridLayout>
#include <QHBoxLayout>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLabel>
#include <QProgressBar>
#include <QPushButton>
#include <QSizePolicy>
#include <QTimer>
#include <QUdpSocket>
#include <QVBoxLayout>
#include <QWidget>
#include <QGuiApplication>
#include "bottom_claim.h"
#include <algorithm>
#include <cstdio>

static QJsonObject decode(const QByteArray &packet, const QString &token) {
    if (packet.size() > 60000 || token.isEmpty()) return {};
    QJsonParseError err;
    auto d = QJsonDocument::fromJson(packet, &err);
    if (err.error != QJsonParseError::NoError || !d.isObject()) return {};
    auto o = d.object();
    if (o.value("v").toInt() != 1 || o.value("token").toString() != token ||
        !o.value("scene").isString()) return {};
    return o;
}

static QLabel *label(const QString &text = {}, const QString &style = {}) {
    auto *l = new QLabel(text);
    l->setTextFormat(Qt::PlainText);
    if (!style.isEmpty()) l->setStyleSheet(style);
    return l;
}
static QString color(const QString &input) {
    const auto c = QColor("#" + input);
    return c.isValid() && input.size() == 6 ? c.name() : QString("#e6e9ef");
}

class Panel final : public QWidget {
public:
    Panel(quint16 port, QString token) : token_(std::move(token)) {
        setWindowTitle("TwiceBaked Steam");
        resize(640, 480);
        setStyleSheet("QWidget { background:#151922;color:#e6e9ef;font-family:sans-serif;font-size:15px; }"
                      "QPushButton { background:#2b3240;border:1px solid #495268;border-radius:6px;padding:7px; }"
                      "QPushButton:checked { background:#346671;border-color:#76d3df; }"
                      "QProgressBar { background:#2b3240;border:0;border-radius:5px;height:12px; }"
                      "QProgressBar::chunk { background:#56c5a1;border-radius:5px; }");
        auto *root = new QVBoxLayout(this);
        root->setContentsMargins(12, 9, 12, 9);
        root->setSpacing(6);
        auto *header = new QHBoxLayout;
        status_ = label("Waiting for Brotato", "color:#94a1b6;font-size:13px;");
        wave_ = label("TWICEBAKED", "font-size:20px;font-weight:bold;");
        header->addWidget(wave_); header->addStretch(); header->addWidget(status_);
        root->addLayout(header);
        hp_ = label("Health —");
        bar_ = new QProgressBar; bar_->setTextVisible(false); bar_->setRange(0, 100);
        root->addWidget(hp_); root->addWidget(bar_);
        weapons_ = label("Weapons —", "color:#a8b6c8;font-size:14px;");
        weapons_->setWordWrap(true); root->addWidget(weapons_);
        auto *tabs = new QHBoxLayout;
        primary_ = new QPushButton("Primary"); secondary_ = new QPushButton("Secondary");
        primary_->setCheckable(true); secondary_->setCheckable(true); primary_->setChecked(true);
        primary_->setFocusPolicy(Qt::NoFocus); secondary_->setFocusPolicy(Qt::NoFocus);
        tabs->addWidget(primary_); tabs->addWidget(secondary_); root->addLayout(tabs);
        auto *stats = new QGridLayout;
        stats->setHorizontalSpacing(14); stats->setVerticalSpacing(3);
        for (int col=0; col<2; ++col) {
            stats->setColumnStretch(col*2, 1);
            for (int row=0; row<12; ++row) {
                auto *name = label({}, "font-size:14px;");
                auto *value = label({}, "font-size:14px;font-weight:bold;");
                value->setAlignment(Qt::AlignRight | Qt::AlignVCenter);
                names_[col][row]=name; values_[col][row]=value;
                stats->addWidget(name,row,col*2); stats->addWidget(value,row,col*2+1);
            }
        }
        root->addLayout(stats); root->addStretch(1);
        connect(primary_, &QPushButton::clicked, this, [this]{ secondaryMode_=false; render(); });
        connect(secondary_, &QPushButton::clicked, this, [this]{ secondaryMode_=true; render(); });
        if (!sock_.bind(QHostAddress::LocalHost, port, QUdpSocket::DontShareAddress)) {
            status_->setText("Port unavailable"); std::fprintf(stderr,"Could not bind telemetry port\n");
        } else {
            connect(&sock_, &QUdpSocket::readyRead, this, [this]{
                while(sock_.hasPendingDatagrams()) {
                    auto len=sock_.pendingDatagramSize();
                    if (len<=0 || len>60000) { char discard; sock_.readDatagram(&discard,1); continue; }
                    QByteArray data(int(len), '\0');
                    QHostAddress sender;
                    auto n=sock_.readDatagram(data.data(), data.size(), &sender);
                    if (n!=data.size() || !sender.isLoopback()) continue;
                    auto parsed=decode(data,token_);
                    if (!parsed.isEmpty()) { state_=parsed; age_.restart(); render(); }
                }
            });
        }
        auto *timer = new QTimer(this);
        connect(timer, &QTimer::timeout, this, [this]{
            if (age_.isValid() && age_.elapsed()>2500) {
                state_={}; age_.invalidate(); render();
            }
        });
        timer->start(300);
        render();
    }

private:
    void render() {
        primary_->setChecked(!secondaryMode_); secondary_->setChecked(secondaryMode_);
        auto scene=state_.value("scene").toString();
        bool live=!state_.isEmpty();
        status_->setText(!live ? (sock_.state()==QAbstractSocket::BoundState ? "Waiting for Brotato" : "Port unavailable")
                               : state_.value("paused").toBool() ? "Paused" : scene=="shop" ? "Shop" : scene=="run" ? "Live" : "Connected");
        auto wave=state_.value("wave_label").toString("TWICEBAKED");
        int secs=state_.value("wave_time_left").toInt(-1);
        if(secs>=0) wave += QString("  ·  %1s").arg(secs);
        wave_->setText(wave);
        bool hasHealth=state_.contains("hp") && state_.value("hp_bar").toBool(true);
        int hp=std::max(0,state_.value("hp").toInt()), maxHp=std::max(0,state_.value("max_hp").toInt());
        auto shields=state_.value("shields").toInt();
        hp_->setText(hasHealth ? QString("HP  %1 / %2%3").arg(hp).arg(maxHp).arg(shields>0 ? QString("   Shields %1").arg(shields) : QString()) : QString("Health —"));
        bar_->setValue(hasHealth && maxHp>0 ? int(std::clamp(double(hp)/maxHp,0.0,1.0)*100) : 0);
        bar_->setVisible(hasHealth);
        QStringList weapons;
        for(auto w : state_.value("weapons").toArray()) {
            auto obj=w.toObject();
            auto text=obj.value("label").toString("Weapon");
            weapons.append(QString("%1 [%2]").arg(text).arg(obj.value("tier").toInt()+1));
        }
        weapons_->setText(weapons.isEmpty() ? "Weapons —" : "Weapons: "+weapons.join("  ·  "));
        auto columns=state_.value(secondaryMode_ ? "secondary" : "primary").toArray();
        for(int col=0;col<2;++col) {
            QJsonArray rows;
            if(col<columns.size()) rows=columns.at(col).toArray();
            if(!secondaryMode_) {
                auto extra=state_.value(col==0 ? "evolution" : "curse");
                if(extra.isObject()) rows.prepend(extra);
            }
            for(int row=0;row<12;++row) {
                bool present=row<rows.size() && rows.at(row).isObject();
                auto obj=present ? rows.at(row).toObject() : QJsonObject{};
                names_[col][row]->setVisible(present); values_[col][row]->setVisible(present);
                names_[col][row]->setText(obj.value("label").toString());
                values_[col][row]->setText(obj.value("value").toString());
                values_[col][row]->setStyleSheet("font-size:14px;font-weight:bold;color:"+color(obj.value("color").toString()));
            }
        }
    }
    QString token_; QUdpSocket sock_; QElapsedTimer age_; QJsonObject state_;
    QLabel *status_, *wave_, *hp_, *weapons_, *names_[2][12], *values_[2][12];
    QProgressBar *bar_; QPushButton *primary_,*secondary_; bool secondaryMode_=false;
};

int main(int argc,char **argv) {
    QApplication app(argc,argv);
    QCommandLineParser parser; parser.addHelpOption();
    parser.addOption(QCommandLineOption("port","UDP port.","port","19428"));
    parser.addOption(QCommandLineOption("fullscreen","Fill the selected display."));
    parser.addOption(QCommandLineOption("claim-bottom","Claim Armada Gamescope bottom layer (X11 only)."));
    parser.addOption(QCommandLineOption("self-test","Check telemetry protocol."));
    parser.process(app);
    if(parser.isSet("self-test")) {
        const QString token="test";
        return decode(R"({"v":1,"scene":"run","token":"test"})",token).isEmpty()
            || !decode(R"({"v":1,"scene":"run","token":"wrong"})",token).isEmpty()
            || !decode("garbage",token).isEmpty()
            || !decode(R"({"v":2,"scene":"run","token":"test"})",token).isEmpty();
    }
    bool ok=false; int port=parser.value("port").toInt(&ok);
    QString token=qEnvironmentVariable("TWICEBAKED_TOKEN");
    if(!ok || port<1024 || port>65535 || token.isEmpty()) {
        std::fprintf(stderr,"Invalid port or missing TWICEBAKED_TOKEN\n"); return 2;
    }
    Panel panel(quint16(port),token);
    if(parser.isSet("fullscreen")) panel.showFullScreen(); else panel.show();
    std::fprintf(stderr, "TwiceBaked panel: platform=%s DISPLAY=%s WAYLAND_DISPLAY=%s port=%d\n",
        qPrintable(QGuiApplication::platformName()), qPrintable(qEnvironmentVariable("DISPLAY")),
        qPrintable(qEnvironmentVariable("WAYLAND_DISPLAY")), port);
    if (parser.isSet("claim-bottom")) {
        if (QGuiApplication::platformName() == "xcb") {
            auto *claimTimer = new QTimer(&panel);
            auto claim = [&panel, claimed=false]() mutable {
                if (panel.isVisible() && claimBottomWindow(panel.winId())) {
                    if (!claimed) std::fprintf(stderr,"Claimed bottom screen (window 0x%lx)\n",static_cast<unsigned long>(panel.winId()));
                    claimed=true;
                }
            };
            // Wait until Qt has mapped the fullscreen X11 window; reclaim periodically.
            QObject::connect(claimTimer, &QTimer::timeout, &panel, claim);
            claimTimer->start(1000);
        } else std::fprintf(stderr,"Bottom-layer claim requires QT_QPA_PLATFORM=xcb\n");
    }
    return app.exec();
}
