#include <SwiftUI/SwiftUI_Metal.h>
#include <metal_stdlib>
using namespace metal;

// The content of a layer being sucked into `center`: its ends ahead of its
// middle, narrowing, and swirling as it nears the point: `lift` above the
// middle of the content's top edge. `bounds` is the content's frame.
// `progress` is 0 at rest and 1 when all of it is gone; `turn` is the angle,
// clockwise, the whole has turned round the point.
[[ stitchable ]] half4 tcSuction(float2 position, SwiftUI::Layer layer,
                                 float4 bounds, float lift,
                                 float progress, float lead, float narrowing,
                                 float twist, float swirlRadius, float turn) {
    float2 size = bounds.zw;
    float2 center = float2(bounds.x + size.x * 0.5, bounds.y + lift);
    float p = clamp(progress, 0.0, 1.0);
    if (p <= 0.0) { return layer.sample(position); }

    // Undo the turn of the whole round the point, and the swirl: the nearer
    // the point, the more it has turned besides.
    float2 d = position - center;
    float angle = -(turn + twist * p * exp(-length(d) / swirlRadius));
    float c = cos(angle);
    float s = sin(angle);
    float2 q = center + float2(c * d.x - s * d.y, s * d.x + c * d.y);

    // Undo the narrowing towards the point's column.
    float keep = 1.0 - narrowing * p;
    float x = center.x + (q.x - center.x) / keep;
    float halfWidth = size.x * 0.5;
    float away = abs(x - center.x) / halfWidth;
    if (away > 1.0) { return half4(0.0); }

    // Undo the pull: a column this far from the middle is this far along.
    float local = min(1.0, p * (1.0 + lead * away * away));
    if (local >= 0.999) { return half4(0.0); }
    float y = (q.y - center.y * local) / (1.0 - local);
    if (y < bounds.y || y > bounds.y + size.y) { return half4(0.0); }

    return layer.sample(float2(x, y)) * half(1.0 - local * local);
}
