#include "core/layout.h"

#include <QTest>

#include <set>

using namespace nexit;

namespace {
bool close(double a, double b, double by = 1e-6) { return std::abs(a - b) <= by; }
}

class LayoutTest : public QObject {
    Q_OBJECT
    const QRectF area{0, 0, 1400, 800};
    const QRectF from{200, 100, 800, 500}, to{900, 820, 60, 60};
    const std::vector<bool> kinds{true, true, true, true, true, false, true, true};
    const DockMetrics m;

private slots:
    void spreadEmpty() { QVERIFY(spreadLayout({}, area).empty()); }

    void spreadSmallWindowIsCentredAndNotScaledUp()
    {
        const std::vector<QRectF> one{{10, 10, 400, 300}};
        const auto r = spreadLayout(one, area).at(0);
        QCOMPARE(r.size(), QSizeF(400, 300));
        QCOMPARE(r.center(), area.center());
    }

    void spreadFitsKeepsAspectAndNeverOverlaps()
    {
        std::vector<QRectF> wins;
        for (int i = 0; i < 7; ++i) wins.emplace_back(100 + i * 30, 80 + i * 30, 760, 470);
        const auto out = spreadLayout(wins, area);
        const QRectF room = area.adjusted(-0.5, -0.5, 0.5, 0.5);
        for (std::size_t i = 0; i < out.size(); ++i) {
            QVERIFY(room.contains(out[i]));
            QVERIFY(close(out[i].width() / out[i].height(), 760.0 / 470));
            for (std::size_t j = i + 1; j < out.size(); ++j) QVERIFY(!out[i].intersects(out[j]));
        }
    }

    void spreadKeepsLeftRightOrder()
    {
        const std::vector<QRectF> wins{{900, 100, 800, 500}, {0, 100, 800, 500}};
        const auto out = spreadLayout(wins, area);
        QVERIFY(out[1].left() < out[0].left());
    }

    void spreadChoosesMoreRows()
    {
        const std::vector<QRectF> wins(9, QRectF(0, 0, 800, 500));
        std::set<int> rows;
        for (const auto &r : spreadLayout(wins, area)) rows.insert(qRound(r.top()));
        QVERIFY(rows.size() > 1);
    }

    void funnelEnds()
    {
        const auto start = funnelMesh(from, to, 0), end = funnelMesh(from, to, 1);
        QCOMPARE(start.front(), from.topLeft());
        QCOMPARE(start.back(), QPointF(from.right(), from.bottom()));
        QCOMPARE(end.front(), to.topLeft());
        QCOMPARE(end.back(), QPointF(to.right(), to.bottom()));
    }

    void funnelBottomLeads()
    {
        const auto mid = funnelMesh(from, to, 0.5);
        const double top = mid.front().y() - from.top(), bottom = mid.back().y() - from.bottom();
        QVERIFY(bottom / (to.bottom() - from.bottom()) > top / (to.top() - from.top()));
        QVERIFY(mid.back().x() - mid[mid.size() - 2].x() < mid[1].x() - mid[0].x());
    }

    void funnelNeverFolds()
    {
        for (const double p : {0.1, 0.3, 0.5, 0.7, 0.9}) {
            const auto mesh = funnelMesh(from, to, p);
            for (std::size_t i = 2; i < mesh.size(); i += 2) QVERIFY(mesh[i].y() >= mesh[i - 2].y() - 1e-9);
        }
    }

    void dockAtRest()
    {
        const auto r = dockLayout(kinds, m, 100, 0);
        QCOMPARE(r.left, 0.0);
        QVERIFY(close(r.width, dockBaseWidth(kinds, m)));
        for (const auto &s : r.slots_) QCOMPARE(s.scale, 1.0);
    }

    void dockIconUnderPointerIsLargest()
    {
        const double slot = m.iconSize + m.gap;
        const auto r = dockLayout(kinds, m, slot * 2.5, 1);
        QVERIFY(close(r.slots_[2].scale, m.maxScale));
        QCOMPARE(r.slots_[5].scale, 1.0);
        QVERIFY(r.slots_[1].scale < m.maxScale && r.slots_[1].scale > 1);
    }

    void dockPointUnderPointerStays()
    {
        const double base = dockBaseWidth(kinds, m);
        const auto rest = dockLayout(kinds, m, std::nullopt, 0);
        for (const double p : {5.0, 77.0, base / 2, base - 13}) {
            const auto r = dockLayout(kinds, m, p, 1);
            std::size_t i = 0;
            while (p < rest.slots_[i].left || p >= rest.slots_[i].right()) ++i;
            const double f = (p - rest.slots_[i].left) / rest.slots_[i].width;
            QVERIFY(close(r.slots_[i].left + f * r.slots_[i].width, p));
        }
    }

    void dockGrowsOnBothSides()
    {
        const double base = dockBaseWidth(kinds, m);
        const auto r = dockLayout(kinds, m, base / 2, 1);
        QVERIFY(r.width > base && r.left < 0 && r.right() > base);
    }

    void springArrives()
    {
        const SpringSolution s(320, 0.86, 0, 1, 0);
        QVERIFY(close(s.x(0), 0) && close(s.dx(0), 0) && !s.done(0));
        QVERIFY(close(s.x(3), 1, 1e-3) && s.done(3));
    }
};

QTEST_GUILESS_MAIN(LayoutTest)
#include "layout_test.moc"
