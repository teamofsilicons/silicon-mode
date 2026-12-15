#pragma once
#include "SceneTypes.h"
namespace field {
using namespace face;
using Surface = texture2d<half,access::write>;
inline float2 st(uint2 id,Surface output) {return (float2(id)+.5)/float2(output.get_width(),output.get_height());}
inline float2 octave(float2 p) { return float2(1.604*p.x-1.285*p.y,1.285*p.x+1.604*p.y)+float2(17.6,89.1); }
inline float cloud(float2 p) {
    float a=.54*noise(p); p=octave(p);
    a+=.26*noise(p); p=octave(p);
    a+=.13*noise(p); p=octave(p);
    return a+.07*noise(p);
}
inline float ridge(float2 p) {
    float a=0.,amp=.54;
    for(int i=0;i<5;i++){ a+=amp*abs(2.*noise(p)-1.); p=octave(p); amp*=.51; }
    return a;
}
inline float petal(float2 p,float len,float width,float n) {
    float a=atan2(p.y,p.x);
    float sector=tau/n;
    float u=(fract(a/sector+.5)-.5)*sector;
    float2 v=float2(cos(u),sin(u))*length(p);
    return length(float2(v.x-len*.49,v.y*len/width))-len*.5;
}
inline void put(Surface output,uint2 id,float3 c,float a=1.){output.write(half4(half3(saturate(c)),half(a)),id);}
}
