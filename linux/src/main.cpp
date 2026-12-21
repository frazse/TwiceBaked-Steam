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
#include <QPainter>
#include <QMouseEvent>
#include <QImageReader>
#include <QBuffer>
#include <QHash>
#include <QFontMetricsF>
#include <QImage>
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

static QColor color(const QString &input, const QColor &fallback = QColor("#e6e9ef")) {
    const auto c = QColor("#" + input);
    return c.isValid() && input.size() == 6 ? c : fallback;
}
static QImage readIcon(const QJsonObject &obj) {
    auto encoded=obj.value("png").toString().toLatin1();
    if(encoded.isEmpty() || encoded.size()>45000) return {};
    QByteArray bytes=QByteArray::fromBase64(encoded);
    QBuffer buffer(&bytes); buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer,"PNG");
    auto size=reader.size();
    if(!size.isValid() || size.width()>64 || size.height()>64) return {};
    return reader.read();
}

class Panel final : public QWidget {
public:
    Panel(quint16 port, QString token) : token_(std::move(token)) {
        setWindowTitle("TwiceBaked Steam");
        resize(640, 640);
        setMinimumSize(320,320);
        setAttribute(Qt::WA_OpaquePaintEvent);
        if (!sock_.bind(QHostAddress::LocalHost, port, QUdpSocket::DontShareAddress))
            std::fprintf(stderr,"Could not bind telemetry port\n");
        else connect(&sock_, &QUdpSocket::readyRead, this, [this]{
            bool changed=false;
            while(sock_.hasPendingDatagrams()) {
                auto len=sock_.pendingDatagramSize();
                if (len<=0 || len>60000) { char discard; sock_.readDatagram(&discard,1); continue; }
                QByteArray data(int(len), '\0');
                QHostAddress sender;
                auto n=sock_.readDatagram(data.data(), data.size(), &sender);
                if (n!=data.size() || !sender.isLoopback()) continue;
                auto parsed=decode(data,token_);
                if (parsed.isEmpty()) continue;
                if(parsed.value("scene").toString()=="icon") {
                    auto id=parsed.value("id").toString();
                    auto img=readIcon(parsed);
                    if(id.isEmpty() || id.size()>32 || img.isNull()) continue;
                    if(icons_.size()>=512 && !icons_.contains(id)) icons_.clear();
                    icons_.insert(id,img);
                    changed=true;
                } else if(parsed.value("scene").toString()=="items") {
                    if(!age_.isValid() || state_.value("scene").toString()=="menu") continue;
                    if(!parsed.value("items").isArray() || parsed.value("items").toArray().size()>128) continue;
                    inventory_=parsed; inventoryAge_.restart(); changed=true;
                } else {
                    if(parsed.value("scene").toString()=="menu") { inventory_={}; inventoryAge_.invalidate(); }
                    if(!age_.isValid()) std::fprintf(stderr,"Connected to Brotato telemetry\n");
                    state_=parsed; age_.restart(); changed=true;
                }
            }
            if(changed) update();
        });
        auto *timer = new QTimer(this);
        connect(timer, &QTimer::timeout, this, [this]{
            if (age_.isValid() && age_.elapsed()>2500) {
                state_={}; age_.invalidate(); inventory_={}; inventoryAge_.invalidate(); update();
            }
            if(inventoryAge_.isValid() && inventoryAge_.elapsed()>3500) {
                inventory_={}; inventoryAge_.invalidate(); update();
            }
        });
        timer->start(300);
    }

    bool testInventory(const QImage &sample) {
        QJsonArray items;
        for(int i=0;i<30;++i)
            items.append(QJsonObject{{"label",QString("Item %1").arg(i)},{"icon","sample"},{"tier",i%4},{"count",2}});
        inventory_.insert("items",items);
        inventory_.insert("item_count",60);
        icons_.insert("sample",sample);
        viewMode_=2;
        if(grab().isNull() || nextPage_.isEmpty()) return false;
        itemPage_=1;
        return !grab().isNull() && !previousPage_.isEmpty() && nextPage_.isEmpty();
    }

protected:
    void mousePressEvent(QMouseEvent *e) override {
        if(e->button()!=Qt::LeftButton) return;
        auto at=e->position()/scale();
        if(primaryTab_.contains(at)) {viewMode_=0;update();e->accept();}
        else if(secondaryTab_.contains(at)) {viewMode_=1;update();e->accept();}
        else if(itemTab_.contains(at)) {viewMode_=2;update();e->accept();}
        else if(viewMode_==2 && previousPage_.contains(at)) {--itemPage_;update();e->accept();}
        else if(viewMode_==2 && nextPage_.contains(at)) {++itemPage_;update();e->accept();}
        else QWidget::mousePressEvent(e);
    }

    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.fillRect(rect(),QColor("#121722"));
        p.setRenderHint(QPainter::Antialiasing,true);
        const qreal factor=scale();
        p.scale(factor,factor);
        const qreal w=width()/factor,h=height()/factor;
        const qreal margin=18, inner=w-2*margin;
        const QColor muted("#a6b0c5"), bright("#f0f3f8");
        auto scene=state_.value("scene").toString();
        bool live=!state_.isEmpty();
        auto status=!live ? (sock_.state()==QAbstractSocket::BoundState ? "Waiting for Brotato" : "Port unavailable")
                           : state_.value("paused").toBool() ? "Paused" : scene=="shop" ? "Shop" : scene=="run" ? "Live" : "Connected";
        auto wave=state_.value("wave_label").toString("TWICEBAKED");
        int secs=state_.value("wave_time_left").toInt(-1);
        if(secs>=0) wave += QString("  ·  %1s").arg(secs);
        text(p,QRectF(margin,10,inner*.61,42),wave,27,bright,true);
        text(p,QRectF(margin+inner*.61,10,inner*.39,42),status,17,muted,false,Qt::AlignRight);
        bool hasHealth=state_.contains("hp") && state_.value("hp_bar").toBool(true);
        int hp=std::max(0,state_.value("hp").toInt()), maxHp=std::max(0,state_.value("max_hp").toInt());
        auto shields=state_.value("shields").toInt();
        text(p,QRectF(margin,52,inner,29),hasHealth
             ? QString("HP  %1 / %2%3").arg(hp).arg(maxHp).arg(shields>0 ? QString("     Shields %1").arg(shields) : QString())
             : QString("Health —"),20,bright,true);
        card(p,QRectF(margin,86,inner,14),QColor("#303849"),7);
        if(hasHealth && maxHp>0) {
            qreal fraction=std::clamp(double(hp)/maxHp,0.0,1.0);
            if(fraction>0) card(p,QRectF(margin,86,inner*fraction,14),shields>0?QColor("#b28cf3"):QColor("#54c9a7"),7);
        }
        QJsonArray weapons=state_.value("weapons").toArray();
        auto count=state_.value("weapon_count").toInt(weapons.size());
        auto weaponSlots=state_.value("weapon_slots").toInt(6);
        text(p,QRectF(margin,108,inner,30),QString("Weapons  %1 / %2").arg(count).arg(weaponSlots),19,bright,true);
        constexpr int visible=6;
        qreal gap=8, cell=(inner-(visible-1)*gap)/visible;
        for(int i=0;i<visible;++i) {
            QRectF r(margin+i*(cell+gap),142,cell,104);
            auto weapon=i<weapons.size()?weapons.at(i).toObject():QJsonObject{};
            int tier=weapon.value("tier").toInt(0);
            static const QColor colors[]={QColor("#8792a8"),QColor("#559ade"),QColor("#be70e8"),QColor("#f37470")};
            QColor tierColor=color(weapon.value("color").toString(),colors[std::clamp(tier,0,3)]);
            QColor bg=weapon.isEmpty()?QColor("#1a202d"):tierColor.darker(350);
            card(p,r,bg,9,weapon.isEmpty()?QColor("#2b3445"):tierColor);
            if(weapon.isEmpty()) {
                text(p,r,QString("—"),21,muted,false,Qt::AlignHCenter);
                continue;
            }
            auto image=icons_.value(weapon.value("icon").toString());
            if(!image.isNull()) drawIcon(p,image,QRectF(r.x()+9,r.y()+5,r.width()-18,57));
            else text(p,QRectF(r.x()+4,r.y()+5,r.width()-8,57),weapon.value("label").toString("Weapon"),17,bright,true,Qt::AlignHCenter);
            static const char *ranks[]={"I","II","III","IV"};
            QString rank=tier>=0 && tier<4?QString::fromLatin1(ranks[tier]):QString::number(tier+1);
            text(p,QRectF(r.x()+3,r.y()+63,r.width()-6,24),rank,20,tierColor.lighter(145),true,Qt::AlignHCenter);
            if(!image.isNull()) text(p,QRectF(r.x()+3,r.y()+85,r.width()-6,17),weapon.value("label").toString(),12,bright,false,Qt::AlignHCenter);
        }
        primaryTab_=QRectF(margin,259,(inner-20)/3,42);
        secondaryTab_=QRectF(primaryTab_.right()+10,259,primaryTab_.width(),42);
        itemTab_=QRectF(secondaryTab_.right()+10,259,primaryTab_.width(),42);
        previousPage_=nextPage_=QRectF();
        const QColor active("#28636a"), idle("#263040");
        card(p,primaryTab_,viewMode_==0?active:idle,7);
        card(p,secondaryTab_,viewMode_==1?active:idle,7);
        card(p,itemTab_,viewMode_==2?active:idle,7);
        text(p,primaryTab_,"Primary",21,bright,true,Qt::AlignHCenter);
        text(p,secondaryTab_,"Secondary",21,bright,true,Qt::AlignHCenter);
        text(p,itemTab_,QString("Items %1").arg(inventory_.value("item_count").toInt()),21,bright,true,Qt::AlignHCenter);
        if(viewMode_==2) {drawItems(p,margin,inner,h,bright,muted);return;}
        auto columns=state_.value(viewMode_==1?"secondary":"primary").toArray();
        QJsonArray rows[2];
        for(int col=0;col<2;++col) {
            if(col<columns.size()) rows[col]=columns.at(col).toArray();
            if(viewMode_==0) {
                auto extra=state_.value(col==0?"evolution":"curse");
                if(extra.isObject()) rows[col].prepend(extra);
            }
        }
        int totalRows=std::clamp(int(std::max(rows[0].size(),rows[1].size())),1,12);
        qreal rowH=(h-321-margin)/totalRows;
        qreal colW=(inner-12)/2;
        for(int col=0;col<2;++col) {
            qreal x=margin+col*(colW+12);
            for(int i=0;i<totalRows;++i) {
                QRectF r(x,315+i*rowH,colW,rowH-4);
                if(i>=rows[col].size()) continue;
                auto item=rows[col].at(i).toObject();
                card(p,r,i%2?QColor("#1b2331"):QColor("#202a39"),5);
                qreal iconSize=std::min(qreal(27),r.height()-6);
                auto image=icons_.value(item.value("icon").toString());
                qreal nameX=r.x()+8;
                if(!image.isNull() && iconSize>0) {
                    drawIcon(p,image,QRectF(nameX,r.center().y()-iconSize/2,iconSize,iconSize));
                    nameX+=iconSize+5;
                }
                qreal fontSize=std::clamp(rowH*.55, qreal(15),qreal(21));
                qreal valWidth=std::min(qreal(87),colW*.32);
                text(p,QRectF(nameX,r.y(),std::max(qreal(0),r.right()-valWidth-nameX),r.height()),
                     item.value("label").toString(),fontSize,bright,false);
                text(p,QRectF(r.right()-valWidth,r.y(),valWidth-8,r.height()),item.value("value").toString(),
                     fontSize,color(item.value("color").toString()),true,Qt::AlignRight);
            }
        }
        if(rows[0].isEmpty() && rows[1].isEmpty())
            text(p,QRectF(margin,320,inner,h-340),live?"Start a run to see your stats":"Waiting for the Brotato mod",24,muted,false,Qt::AlignHCenter);
    }

private:
    void drawItems(QPainter &p,qreal margin,qreal inner,qreal h,const QColor &bright,const QColor &muted) {
        auto items=inventory_.value("items").toArray();
        if(items.isEmpty()) {
            itemPage_=0;
            text(p,QRectF(margin,315,inner,h-340),inventory_.contains("items")?"No items yet":"Waiting for item data",24,muted,false,Qt::AlignHCenter);
            return;
        }
        constexpr int cols=6, rows=4, pageSize=cols*rows;
        int pages=std::max(1,(int(items.size())+pageSize-1)/pageSize);
        itemPage_=std::clamp(itemPage_,0,pages-1);
        const qreal gap=8, top=315, bottom=h-60;
        const qreal cellW=(inner-(cols-1)*gap)/cols, cellH=(bottom-top-(rows-1)*gap)/rows;
        static const QColor colors[]={QColor("#8792a8"),QColor("#559ade"),QColor("#be70e8"),QColor("#f37470")};
        for(int i=0;i<pageSize && itemPage_*pageSize+i<items.size();++i) {
            auto item=items.at(itemPage_*pageSize+i).toObject();
            QRectF r(margin+(i%cols)*(cellW+gap),top+(i/cols)*(cellH+gap),cellW,cellH);
            auto tierColor=color(item.value("color").toString(),colors[std::clamp(item.value("tier").toInt(),0,3)]);
            card(p,r,tierColor.darker(350),7,tierColor);
            auto image=icons_.value(item.value("icon").toString());
            if(!image.isNull()) {
                drawIcon(p,image,QRectF(r.x()+5,r.y()+4,r.width()-10,r.height()-24));
                text(p,QRectF(r.x()+3,r.bottom()-20,r.width()-6,18),item.value("label").toString(),13,bright,false,Qt::AlignHCenter);
            } else {
                text(p,r.adjusted(4,2,-4,-2),item.value("label").toString(),15,bright,true,Qt::AlignHCenter);
            }
            int count=item.value("count").toInt(1);
            if(count>1) {
                QRectF badge(r.right()-34,r.y()+3,31,20);
                card(p,badge,QColor("#131824"),5);
                text(p,badge,QString("x%1").arg(count),13,bright,true,Qt::AlignHCenter);
            }
        }
        if(pages>1) {
            QRectF prev(margin,h-49,inner*.28,35), next(margin+inner*.72,h-49,inner*.28,35);
            card(p,prev,QColor("#263040"),6);card(p,next,QColor("#263040"),6);
            text(p,prev,"Previous",17,itemPage_>0?bright:muted,true,Qt::AlignHCenter);
            text(p,next,"Next",17,itemPage_+1<pages?bright:muted,true,Qt::AlignHCenter);
            if(itemPage_>0) previousPage_=prev;
            if(itemPage_+1<pages) nextPage_=next;
            text(p,QRectF(prev.right(),h-49,inner*.44,35),QString("%1 / %2").arg(itemPage_+1).arg(pages),18,bright,true,Qt::AlignHCenter);
        }
        if(inventory_.value("items_truncated").toBool())
            text(p,QRectF(margin,bottom-1,inner,13),"Inventory display limited",12,muted,false,Qt::AlignHCenter);
    }
    qreal scale() const { return std::max(qreal(.1),std::min(width()/640.0,height()/640.0)); }
    static void card(QPainter &p,const QRectF &r,const QColor &fill,qreal radius,const QColor &border=Qt::transparent) {
        p.setBrush(fill); p.setPen(border==Qt::transparent?QPen(Qt::NoPen):QPen(border,1.8));
        p.drawRoundedRect(r,radius,radius);
    }
    static void text(QPainter &p,const QRectF &r,const QString &t,qreal px,const QColor &c,bool bold,Qt::Alignment horizontal=Qt::AlignLeft) {
        if(r.width()<=0 || r.height()<=0) return;
        QFont font=p.font(); font.setPixelSize(std::max(1,int(px))); font.setBold(bold);
        p.setFont(font); p.setPen(c);
        QString fit=QFontMetricsF(font).elidedText(t,Qt::ElideRight,int(r.width()));
        p.drawText(r,horizontal|Qt::AlignVCenter,fit);
    }
    static void drawIcon(QPainter &p,const QImage &image,const QRectF &area) {
        if(image.isNull()) return;
        QSizeF size=image.size(); size.scale(area.size(),Qt::KeepAspectRatio);
        QRectF target(area.center()-QPointF(size.width()/2,size.height()/2),size);
        p.setRenderHint(QPainter::SmoothPixmapTransform,false);
        p.drawImage(target,image);
    }
    QString token_; QUdpSocket sock_; QElapsedTimer age_, inventoryAge_; QJsonObject state_, inventory_;
    QHash<QString,QImage> icons_; QRectF primaryTab_,secondaryTab_,itemTab_,previousPage_,nextPage_; int viewMode_=0,itemPage_=0;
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
        QImage sample(2,2,QImage::Format_ARGB32);
        sample.fill(QColor("#00ff00"));
        QByteArray bytes;
        QBuffer buffer(&bytes);
        if(!buffer.open(QIODevice::WriteOnly) || !sample.save(&buffer,"PNG")) return 1;
        QJsonObject icon{{"png",QString::fromLatin1(bytes.toBase64())}};
        if(readIcon(icon).size()!=sample.size() || !readIcon(QJsonObject{{"png","garbage"}}).isNull()) return 1;
        Panel preview(0,token);
        preview.resize(1240,1080);
        if(preview.grab().isNull() || !preview.testInventory(sample)) return 1;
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
