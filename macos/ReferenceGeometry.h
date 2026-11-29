#ifndef BS_TETHER_GEOMETRY_H
#define BS_TETHER_GEOMETRY_H

#include <math.h>
#include <stddef.h>

typedef struct { double x, y; } BSTPoint;
typedef struct { double x, y, w, h; } BSTRect;
typedef struct { BSTPoint point; int edge; double fraction; double distance; } BSTContact;

static inline double BSTClamp(double value, double low, double high) {
    return fmin(high, fmax(low, value));
}

static inline BSTPoint BSTAnchor(BSTRect r, int edge, double t) {
    switch (edge) {
        case 0: return (BSTPoint){r.x, r.y + t * r.h};
        case 1: return (BSTPoint){r.x + r.w, r.y + t * r.h};
        case 2: return (BSTPoint){r.x + t * r.w, r.y};
        default: return (BSTPoint){r.x + t * r.w, r.y + r.h};
    }
}

static inline BSTContact BSTNearest(BSTRect r, BSTPoint foot) {
    BSTContact best = {{0, 0}, -1, 0, INFINITY};
    for (int edge = 0; edge < 4; edge++) {
        double t = edge < 2 ? (foot.y - r.y) / r.h : (foot.x - r.x) / r.w;
        t = BSTClamp(t, 0, 1);
        BSTPoint point = BSTAnchor(r, edge, t);
        double d = hypot(point.x - foot.x, point.y - foot.y);
        if (d < best.distance) best = (BSTContact){point, edge, t, d};
    }
    return best;
}

static inline size_t BSTFreeFoot(size_t count, const size_t *used, size_t usedCount) {
    for (size_t foot = 0; foot < count; foot++) {
        size_t i = 0;
        while (i < usedCount && used[i] != foot) i++;
        if (i == usedCount) return foot;
    }
    return count;
}

static inline int BSTBreakaway(double distance, double speed, int dragging) {
    return dragging && distance > 85 && speed > 950;
}

#endif
