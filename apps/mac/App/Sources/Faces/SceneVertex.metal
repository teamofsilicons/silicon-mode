#include "SceneTypes.h"
using namespace face;

vertex Vertex sceneVertex(uint id [[vertex_id]], uint index [[instance_id]],
                          constant Frame &f [[buffer(0)]], constant Quad *objects [[buffer(1)]]) {
    float4 rect = objects[index].rect;
    float2 unit = float2(id&1, id>>1)*2.-1.;
    float2 point = rect.xy + unit*rect.zw;
    return Vertex{float4(point*float2(2.,-2.)/f.display.xy,0.,1.),point,index};
}
