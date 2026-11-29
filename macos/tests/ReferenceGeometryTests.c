#include "../ReferenceGeometry.h"
#include <assert.h>

int main(void) {
    BSTRect frame = {100, 200, 200, 120};
    BSTContact edge = BSTNearest(frame, (BSTPoint){96, 260});
    assert(edge.edge == 0 && edge.fraction == 0.5 && edge.distance == 4);
    BSTContact corner = BSTNearest(frame, (BSTPoint){95, 195});
    assert(corner.point.x == 100 && corner.point.y == 200 && corner.fraction == 0);
    BSTPoint resized = BSTAnchor((BSTRect){100, 200, 200, 180}, edge.edge, edge.fraction);
    assert(resized.x == 100 && resized.y == 290);

    size_t occupied[] = {0, 2};
    assert(BSTFreeFoot(3, occupied, 2) == 1);
    assert(BSTFreeFoot(1, occupied, 2) == 1);
    assert(BSTFreeFoot(3, occupied + 1, 1) == 0);

    assert(!BSTBreakaway(120, 1500, 0));
    assert(!BSTBreakaway(80, 1500, 1));
    assert(!BSTBreakaway(120, 700, 1));
    assert(BSTBreakaway(120, 1500, 1));
}
