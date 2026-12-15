#include "Field.h"
using namespace field;
using namespace face;

// Optical depth through a warped, dusty spiral arm. Stars and all orbiting bodies
// are projected separately in the live pass so the point light sources stay sharp.
kernel void buildSMOrbit(uint2 id [[thread_position_in_grid]],Surface output [[texture(0)]]) {
    float2 p=st(id,output)-.5;
    float2 v=rot(p*float2(1.6,1),.496)+float2(.55,1.03);
    float f=cloud(v*2.3+3.);
    float2 u=v*float2(3.6,6.2);
    float2 wind=float2(cloud(u),cloud(u+float2(170,43)));
    float2 q=u+.81*(wind-.5);
    float g=cloud(q*2.9);
    float clouds=cloud(q*9.76+f*1.72);
    float dust=cloud(q*37.6+clouds*1.3);
    float arm=v.y-.961+.18*(wind.y-.5)+.066*(g-.5);
    float gas=fall(.104,arm)*(.47+.73*g)*smoothstep(.14,.81,.38*clouds+.29*dust+.33*f);
    float haze=fall(.31,arm)*(.19+.6*f);
    float3 light=mix(float3(.061,.12,.214),float3(.45,.336,.235),smoothstep(.22,.66,cloud(q*.64)));
    float3 c=float3(.004,.006,.012)+light*(gas*.53+haze*.21);
    c+=float3(.364,.454,.586)*gas*pow(saturate(.46*dust+.54*clouds),2.4);
    float extinction=smoothstep(.26,.61,clouds+.32*(g-.59)+.33*(dust-.57))*fall(.053,arm-.02);
    c*=1.-.91*extinction;
    float n=hash(float2(id));
    c+=float3(.64,.75,.93)*gas*(.019*n+.73*pow(n,34.));
    c+=float3(.074,.117,.2)*glow(p+float2(.33,.12),.192);
    put(output,id,c);
}
